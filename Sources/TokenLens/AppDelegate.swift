import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum IconState {
        case idle
        case working
        case success
        case warning
    }

    private var statusItem: NSStatusItem!
    private var statusMenuItem: NSMenuItem!
    private var permissionMenuItem: NSMenuItem!
    private var launchAtLoginMenuItem: NSMenuItem!

    private let hotKeyManager = GlobalHotKeyManager()
    private let captureService = ScreenCaptureService()
    private let launchAtLoginManager = LaunchAtLoginManager()
    private let hudController = HotKeyHUDController()

    private var iconResetTimer: Timer?
    private var isProcessingCapture: Bool = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusBar()
        setupGlobalHotKeys()
    }

    func applicationWillTerminate(_ notification: Notification) {
        iconResetTimer?.invalidate()
        hotKeyManager.unregister()
    }

    // MARK: - Menu Bar Setup

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setMenuBarIcon(.idle)

        let menu = NSMenu()
        menu.delegate = self

        // 1. 상태 표시
        statusMenuItem = NSMenuItem(title: "상태: 초기화 중...", action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)

        // 1-1. 화면 기록 권한 바로가기 (권한이 없을 때만 자동 표시)
        permissionMenuItem = NSMenuItem(
            title: "화면 기록 권한 설정 열기...",
            action: #selector(openScreenRecordingSettings),
            keyEquivalent: ""
        )
        permissionMenuItem.target = self
        menu.addItem(permissionMenuItem)
        refreshPermissionMenuVisibility()

        menu.addItem(.separator())

        // 2. MCP 명령어 복사
        let copyMCPMenuItem = NSMenuItem(
            title: "MCP 명령어 복사",
            action: #selector(copyMCPCommand),
            keyEquivalent: ""
        )
        copyMCPMenuItem.target = self
        menu.addItem(copyMCPMenuItem)

        // 3. 로그인 시 자동 실행
        launchAtLoginMenuItem = NSMenuItem(
            title: "로그인 시 자동 실행",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchAtLoginMenuItem.target = self
        refreshLaunchAtLoginMenuState()
        menu.addItem(launchAtLoginMenuItem)

        menu.addItem(.separator())

        // 4. 종료(Quit)
        let quitMenuItem = NSMenuItem(
            title: "종료 (Quit)",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitMenuItem.target = self
        menu.addItem(quitMenuItem)

        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshPermissionMenuVisibility()
        refreshLaunchAtLoginMenuState()
    }

    private func refreshPermissionMenuVisibility() {
        permissionMenuItem.isHidden = CGPreflightScreenCaptureAccess()
    }

    @objc private func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func refreshLaunchAtLoginMenuState() {
        launchAtLoginMenuItem.state = launchAtLoginManager.isEnabled ? .on : .off
    }

    private func setMenuBarIcon(_ state: IconState) {
        guard let button = statusItem.button else { return }

        switch state {
        case .idle:
            if let image = NSImage(
                systemSymbolName: "camera.viewfinder",
                accessibilityDescription: "TokenLens"
            ) {
                image.isTemplate = true
                button.image = image
            } else {
                button.title = "TL"
            }

        case .working:
            if let image = NSImage(
                systemSymbolName: "ellipsis.circle",
                accessibilityDescription: "TokenLens 캡처 및 OCR 진행 중"
            ) {
                image.isTemplate = true
                button.image = image
            }

        case .success:
            if let image = NSImage(
                systemSymbolName: "checkmark.circle.fill",
                accessibilityDescription: "TokenLens 복사 완료"
            ) {
                let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
                    .applying(.init(paletteColors: [.systemGreen]))
                let configured = image.withSymbolConfiguration(config) ?? image
                configured.isTemplate = false
                button.image = configured
            } else {
                button.title = "✓"
            }

        case .warning:
            if let image = NSImage(
                systemSymbolName: "exclamationmark.triangle.fill",
                accessibilityDescription: "TokenLens 주의"
            ) {
                let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
                    .applying(.init(paletteColors: [.systemOrange]))
                let configured = image.withSymbolConfiguration(config) ?? image
                configured.isTemplate = false
                button.image = configured
            } else {
                button.title = "!"
            }
        }
    }

    // MARK: - Global Hotkeys & Capture Pipeline

    private func setupGlobalHotKeys() {
        let result = hotKeyManager.registerAll { [weak self] action in
            self?.handleHotKeyTriggered(action)
        }

        switch (result.activeWindowRegistered, result.fullScreenRegistered) {
        case (true, true):
            statusMenuItem.title = "상태: 대기 중 (⌥X 창 · ⌥Z 전체)"
        case (true, false):
            statusMenuItem.title = "상태: ⌥X 활성 · ⌥Z 등록 실패"
        case (false, true):
            statusMenuItem.title = "상태: ⌥X 등록 실패 · ⌥Z 활성"
        case (false, false):
            statusMenuItem.title = "상태: 단축키 등록 실패 (⌥X / ⌥Z 충돌 확인)"
        }
    }

    private func handleHotKeyTriggered(_ action: HotKeyAction) {
        guard !isProcessingCapture else { return }
        isProcessingCapture = true

        iconResetTimer?.invalidate()
        hudController.dismissImmediately()
        setMenuBarIcon(.working)

        let modeLabel = action == .activeWindow ? "활성 창" : "전체 화면"
        statusMenuItem.title = "상태: \(modeLabel) 캡처 및 OCR 처리 중..."

        Task { @MainActor in
            defer { self.isProcessingCapture = false }

            do {
                let ocr: OCRResult
                switch action {
                case .activeWindow:
                    let capture = try await self.captureService.captureActiveWindowOrPrimaryDisplay()
                    ocr = try await OCRService.recognizeText(
                        in: capture.image,
                        header: .activeWindow(appName: capture.appName, windowTitle: capture.windowTitle)
                    )
                case .fullScreen:
                    let capture = try await self.captureService.captureFullScreenAtCursorOrPrimaryDisplay()
                    ocr = try await OCRService.recognizeText(
                        in: capture.image,
                        header: .fullScreen(displayName: capture.displayName)
                    )
                }

                self.copyToClipboard(ocr.formattedText)

                let nowText = Self.timeFormatter.string(from: Date())
                self.playFeedbackSound(named: "Tink", fallback: "Pop")
                self.flashMenuBarIcon(.success)
                self.hudController.show(
                    message: "\(modeLabel) 복사 완료 (\(ocr.lineCount)줄 / \(ocr.characterCount)자)",
                    style: .success,
                    duration: 2.0
                )
                self.statusMenuItem.title = "상태: \(modeLabel) 복사 완료 (\(nowText) · \(ocr.lineCount)줄 / \(ocr.characterCount)자)"
            } catch CaptureError.screenRecordingPermissionDenied {
                self.playFeedbackSound(named: "Basso", fallback: "Funk")
                self.flashMenuBarIcon(.warning)
                self.hudController.show(
                    message: "화면 기록 권한 필요",
                    style: .warning,
                    duration: 2.6
                )
                self.statusMenuItem.title = "상태: 화면 기록 권한 필요 (시스템 설정에서 허용)"
            } catch {
                self.playFeedbackSound(named: "Basso", fallback: "Funk")
                self.flashMenuBarIcon(.warning)
                self.hudController.show(
                    message: "\(modeLabel) 캡처/OCR 실패",
                    style: .warning,
                    duration: 2.2
                )
                self.statusMenuItem.title = "상태: 처리 실패 (\(error.localizedDescription))"
            }
        }
    }

    // MARK: - MCP Command Copy

    @objc private func copyMCPCommand() {
        let executablePath = Bundle.main.executablePath
            ?? CommandLine.arguments.first
            ?? "/Applications/TokenLens.app/Contents/MacOS/TokenLens"

        let command: String
        if executablePath.contains(" ") {
            command = "\"\(executablePath)\" --mcp"
        } else {
            command = "\(executablePath) --mcp"
        }

        copyToClipboard(command)
        playFeedbackSound(named: "Tink", fallback: "Pop")
        flashMenuBarIcon(.success)
        hudController.show(message: "MCP 명령어 복사 완료", style: .success, duration: 1.8)
        statusMenuItem.title = "상태: MCP 명령어 복사 완료"
    }

    // MARK: - Launch at Login

    @objc private func toggleLaunchAtLogin() {
        let shouldEnable = !launchAtLoginManager.isEnabled
        let outcome = launchAtLoginManager.setEnabled(shouldEnable)
        refreshLaunchAtLoginMenuState()

        switch outcome {
        case .enabled:
            playFeedbackSound(named: "Tink", fallback: "Pop")
            hudController.show(message: "로그인 시 자동 실행 켜짐", style: .success, duration: 1.8)
            statusMenuItem.title = "상태: 로그인 시 자동 실행 등록됨"

        case .disabled:
            playFeedbackSound(named: "Tink", fallback: "Pop")
            hudController.show(message: "로그인 시 자동 실행 꺼짐", style: .info, duration: 1.8)
            statusMenuItem.title = "상태: 로그인 시 자동 실행 해제됨"

        case .requiresApproval:
            playFeedbackSound(named: "Tink", fallback: "Pop")
            hudController.show(
                message: "시스템 설정에서 로그인 항목 승인 필요",
                style: .warning,
                duration: 2.6
            )
            statusMenuItem.title = "상태: 자동 실행 승인 대기 (시스템 설정 → 로그인 항목)"

        case .failed(let error):
            playFeedbackSound(named: "Basso", fallback: "Funk")
            flashMenuBarIcon(.warning)
            hudController.show(
                message: "자동 실행 등록 실패 (앱을 응용 프로그램 폴더로 이동 권장)",
                style: .warning,
                duration: 3.0
            )
            statusMenuItem.title = "상태: 자동 실행 설정 실패 (\(error.localizedDescription))"
        }
    }

    // MARK: - Utilities

    private func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func playFeedbackSound(named primary: String, fallback: String) {
        if let sound = NSSound(named: NSSound.Name(primary)) ?? NSSound(named: NSSound.Name(fallback)) {
            sound.stop()
            sound.play()
        } else {
            NSSound.beep()
        }
    }

    private func flashMenuBarIcon(_ state: IconState) {
        iconResetTimer?.invalidate()
        setMenuBarIcon(state)

        iconResetTimer = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.setMenuBarIcon(.idle)
            }
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
