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

    private static let includeCoordinatesDefaultsKey = "tokenlens.includeCoordinates"

    private var statusItem: NSStatusItem!
    private var statusMenuItem: NSMenuItem!
    private var permissionMenuItem: NSMenuItem!
    private var includeCoordinatesMenuItem: NSMenuItem!
    private var launchAtLoginMenuItem: NSMenuItem!

    private var includeCoordinates: Bool {
        get { UserDefaults.standard.bool(forKey: Self.includeCoordinatesDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.includeCoordinatesDefaultsKey) }
    }

    private let hotKeyManager = GlobalHotKeyManager()
    private let captureService = ScreenCaptureService()
    private let launchAtLoginManager = LaunchAtLoginManager()
    private let hudController = HotKeyHUDController()
    private var shortcutSettingsController: ShortcutSettingsWindowController?

    private var activeWindowBinding: HotKeyBinding = HotKeyStore.loadActiveWindow()
    private var fullScreenBinding: HotKeyBinding = HotKeyStore.loadFullScreen()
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

        // 1. Status display
        statusMenuItem = NSMenuItem(title: AppStrings.statusInitializing, action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)

        // 1-1. Screen Recording settings shortcut (auto-hidden once granted)
        permissionMenuItem = NSMenuItem(
            title: AppStrings.openPermissionSettings,
            action: #selector(openScreenRecordingSettings),
            keyEquivalent: ""
        )
        permissionMenuItem.target = self
        menu.addItem(permissionMenuItem)
        refreshPermissionMenuVisibility()

        menu.addItem(.separator())

        // 2. Shortcuts Settings
        let shortcutsMenuItem = NSMenuItem(
            title: AppStrings.shortcutsMenuItem,
            action: #selector(openShortcutSettings),
            keyEquivalent: ""
        )
        shortcutsMenuItem.target = self
        menu.addItem(shortcutsMenuItem)

        // 2-1. Include Coordinates Toggle (default: OFF for minimal tokens)
        includeCoordinatesMenuItem = NSMenuItem(
            title: AppStrings.includeCoordinates,
            action: #selector(toggleIncludeCoordinates),
            keyEquivalent: ""
        )
        includeCoordinatesMenuItem.target = self
        refreshIncludeCoordinatesMenuState()
        menu.addItem(includeCoordinatesMenuItem)

        // 3. Copy MCP Command
        let copyMCPMenuItem = NSMenuItem(
            title: AppStrings.copyMCPCommand,
            action: #selector(copyMCPCommand),
            keyEquivalent: ""
        )
        copyMCPMenuItem.target = self
        menu.addItem(copyMCPMenuItem)

        // 3. Launch at Login
        launchAtLoginMenuItem = NSMenuItem(
            title: AppStrings.launchAtLogin,
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchAtLoginMenuItem.target = self
        refreshLaunchAtLoginMenuState()
        menu.addItem(launchAtLoginMenuItem)

        menu.addItem(.separator())

        // 4. Quit
        let quitMenuItem = NSMenuItem(
            title: AppStrings.quit,
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitMenuItem.target = self
        menu.addItem(quitMenuItem)

        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshPermissionMenuVisibility()
        refreshIncludeCoordinatesMenuState()
        refreshLaunchAtLoginMenuState()
    }

    private func refreshIncludeCoordinatesMenuState() {
        includeCoordinatesMenuItem.state = includeCoordinates ? .on : .off
    }

    @objc private func toggleIncludeCoordinates() {
        let next = !includeCoordinates
        includeCoordinates = next
        refreshIncludeCoordinatesMenuState()
        playFeedbackSound(named: "Tink", fallback: "Pop")
        hudController.show(
            message: next ? AppStrings.hudCoordsEnabled : AppStrings.hudCoordsDisabled,
            style: .info,
            duration: 1.8
        )
        statusMenuItem.title = next ? AppStrings.statusCoordsEnabled : AppStrings.statusCoordsDisabled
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
            button.image = makeMenuBarIdleIcon()

        case .working:
            if let image = NSImage(
                systemSymbolName: "ellipsis.circle",
                accessibilityDescription: "TokenLens processing"
            ) {
                image.isTemplate = true
                button.image = image
            }

        case .success:
            if let image = NSImage(
                systemSymbolName: "checkmark.circle.fill",
                accessibilityDescription: "TokenLens copied"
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
                accessibilityDescription: "TokenLens warning"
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

    private func makeMenuBarIdleIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }

            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.setLineWidth(1.35)

            let pad: CGFloat = 2.4
            let r: CGFloat = 2.4
            let arm: CGFloat = 2.1
            let lo = pad
            let hi = 18.0 - pad

            // Bottom-left bracket
            ctx.beginPath()
            ctx.move(to: CGPoint(x: lo, y: lo + r + arm))
            ctx.addLine(to: CGPoint(x: lo, y: lo + r))
            ctx.addQuadCurve(to: CGPoint(x: lo + r, y: lo), control: CGPoint(x: lo, y: lo))
            ctx.addLine(to: CGPoint(x: lo + r + arm, y: lo))
            ctx.strokePath()

            // Bottom-right bracket
            ctx.beginPath()
            ctx.move(to: CGPoint(x: hi - r - arm, y: lo))
            ctx.addLine(to: CGPoint(x: hi - r, y: lo))
            ctx.addQuadCurve(to: CGPoint(x: hi, y: lo + r), control: CGPoint(x: hi, y: lo))
            ctx.addLine(to: CGPoint(x: hi, y: lo + r + arm))
            ctx.strokePath()

            // Top-left bracket
            ctx.beginPath()
            ctx.move(to: CGPoint(x: lo, y: hi - r - arm))
            ctx.addLine(to: CGPoint(x: lo, y: hi - r))
            ctx.addQuadCurve(to: CGPoint(x: lo + r, y: hi), control: CGPoint(x: lo, y: hi))
            ctx.addLine(to: CGPoint(x: lo + r + arm, y: hi))
            ctx.strokePath()

            // Top-right bracket
            ctx.beginPath()
            ctx.move(to: CGPoint(x: hi - r - arm, y: hi))
            ctx.addLine(to: CGPoint(x: hi - r, y: hi))
            ctx.addQuadCurve(to: CGPoint(x: hi, y: hi - r), control: CGPoint(x: hi, y: hi))
            ctx.addLine(to: CGPoint(x: hi, y: hi - r - arm))
            ctx.strokePath()

            // Two slim text lines inside
            ctx.beginPath()
            ctx.move(to: CGPoint(x: 5.5, y: 10.8))
            ctx.addLine(to: CGPoint(x: 12.5, y: 10.8))
            ctx.move(to: CGPoint(x: 5.5, y: 7.2))
            ctx.addLine(to: CGPoint(x: 10.3, y: 7.2))
            ctx.strokePath()

            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "TokenLens"
        return image
    }

    // MARK: - Global Hotkeys & Capture Pipeline

    private func setupGlobalHotKeys() {
        let result = hotKeyManager.registerAll(
            activeWindow: activeWindowBinding,
            fullScreen: fullScreenBinding
        ) { [weak self] action in
            self?.handleHotKeyTriggered(action)
        }

        statusMenuItem.title = AppStrings.statusReady(
            activeLabel: activeWindowBinding.displayString,
            fullScreenLabel: fullScreenBinding.displayString,
            activeWindowOK: result.activeWindowRegistered,
            fullScreenOK: result.fullScreenRegistered
        )
    }

    @objc private func openShortcutSettings() {
        if shortcutSettingsController == nil {
            shortcutSettingsController = ShortcutSettingsWindowController(
                activeBinding: activeWindowBinding,
                fullScreenBinding: fullScreenBinding,
                onRecordingStateChanged: { [weak self] isRecording in
                    guard let self else { return }
                    if isRecording {
                        self.hotKeyManager.unregister()
                    } else {
                        self.setupGlobalHotKeys()
                    }
                },
                onBindingsUpdated: { [weak self] newActive, newFull in
                    guard let self else { return }
                    self.activeWindowBinding = newActive
                    self.fullScreenBinding = newFull
                    self.setupGlobalHotKeys()
                    self.playFeedbackSound(named: "Tink", fallback: "Pop")
                }
            )
        }
        shortcutSettingsController?.show(
            activeBinding: activeWindowBinding,
            fullScreenBinding: fullScreenBinding
        )
    }

    private func handleHotKeyTriggered(_ action: HotKeyAction) {
        guard !isProcessingCapture else { return }
        isProcessingCapture = true

        iconResetTimer?.invalidate()
        hudController.dismissImmediately()
        setMenuBarIcon(.working)

        let modeLabel = AppStrings.modeLabel(isActiveWindow: action == .activeWindow)
        statusMenuItem.title = AppStrings.statusProcessing(modeLabel: modeLabel)

        Task { @MainActor in
            defer { self.isProcessingCapture = false }

            do {
                let ocr: OCRResult
                let withCoords = self.includeCoordinates
                switch action {
                case .activeWindow:
                    let capture = try await self.captureService.captureActiveWindowOrPrimaryDisplay()
                    ocr = try await OCRService.recognizeText(
                        in: capture.image,
                        header: .activeWindow(appName: capture.appName, windowTitle: capture.windowTitle),
                        includeCoords: withCoords
                    )
                case .fullScreen:
                    let capture = try await self.captureService.captureFullScreenAtCursorOrPrimaryDisplay()
                    ocr = try await OCRService.recognizeText(
                        in: capture.image,
                        header: .fullScreen(displayName: capture.displayName),
                        includeCoords: withCoords
                    )
                }

                self.copyToClipboard(ocr.formattedText)

                let nowText = Self.timeFormatter.string(from: Date())
                self.playFeedbackSound(named: "Tink", fallback: "Pop")
                self.flashMenuBarIcon(.success)
                self.hudController.show(
                    message: AppStrings.hudCopied(
                        modeLabel: modeLabel,
                        lines: ocr.lineCount,
                        chars: ocr.characterCount
                    ),
                    style: .success,
                    duration: 2.0
                )
                self.statusMenuItem.title = AppStrings.statusCopied(
                    modeLabel: modeLabel,
                    time: nowText,
                    lines: ocr.lineCount,
                    chars: ocr.characterCount
                )
            } catch CaptureError.screenRecordingPermissionDenied {
                self.playFeedbackSound(named: "Basso", fallback: "Funk")
                self.flashMenuBarIcon(.warning)
                self.hudController.show(
                    message: AppStrings.hudPermissionRequired,
                    style: .warning,
                    duration: 2.6
                )
                self.statusMenuItem.title = AppStrings.statusPermissionRequired
            } catch {
                self.playFeedbackSound(named: "Basso", fallback: "Funk")
                self.flashMenuBarIcon(.warning)
                self.hudController.show(
                    message: AppStrings.hudCaptureFailed(modeLabel: modeLabel),
                    style: .warning,
                    duration: 2.2
                )
                self.statusMenuItem.title = AppStrings.statusCaptureFailed(error.localizedDescription)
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
        hudController.show(message: AppStrings.hudMCPCopied, style: .success, duration: 1.8)
        statusMenuItem.title = AppStrings.statusMCPCopied
    }

    // MARK: - Launch at Login

    @objc private func toggleLaunchAtLogin() {
        let shouldEnable = !launchAtLoginManager.isEnabled
        let outcome = launchAtLoginManager.setEnabled(shouldEnable)
        refreshLaunchAtLoginMenuState()

        switch outcome {
        case .enabled:
            playFeedbackSound(named: "Tink", fallback: "Pop")
            hudController.show(message: AppStrings.hudLoginEnabled, style: .success, duration: 1.8)
            statusMenuItem.title = AppStrings.statusLoginEnabled

        case .disabled:
            playFeedbackSound(named: "Tink", fallback: "Pop")
            hudController.show(message: AppStrings.hudLoginDisabled, style: .info, duration: 1.8)
            statusMenuItem.title = AppStrings.statusLoginDisabled

        case .requiresApproval:
            playFeedbackSound(named: "Tink", fallback: "Pop")
            hudController.show(
                message: AppStrings.hudLoginApproval,
                style: .warning,
                duration: 2.6
            )
            statusMenuItem.title = AppStrings.statusLoginApproval

        case .failed(let error):
            playFeedbackSound(named: "Basso", fallback: "Funk")
            flashMenuBarIcon(.warning)
            hudController.show(
                message: AppStrings.hudLoginFailed,
                style: .warning,
                duration: 3.0
            )
            statusMenuItem.title = AppStrings.statusLoginFailed(error.localizedDescription)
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
