import AppKit
import Carbon.HIToolbox
import Foundation

@MainActor
final class ShortcutSettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var activeButton: NSButton!
    private var fullScreenButton: NSButton!
    private var hintLabel: NSTextField!

    private var activeBinding: HotKeyBinding
    private var fullScreenBinding: HotKeyBinding
    private var recordingTarget: HotKeyAction?
    private var keyMonitor: Any?

    private let onRecordingStateChanged: (Bool) -> Void
    private let onBindingsUpdated: (HotKeyBinding, HotKeyBinding) -> Void

    init(
        activeBinding: HotKeyBinding,
        fullScreenBinding: HotKeyBinding,
        onRecordingStateChanged: @escaping (Bool) -> Void,
        onBindingsUpdated: @escaping (HotKeyBinding, HotKeyBinding) -> Void
    ) {
        self.activeBinding = activeBinding
        self.fullScreenBinding = fullScreenBinding
        self.onRecordingStateChanged = onRecordingStateChanged
        self.onBindingsUpdated = onBindingsUpdated
        super.init()
    }

    func show(activeBinding: HotKeyBinding, fullScreenBinding: HotKeyBinding) {
        self.activeBinding = activeBinding
        self.fullScreenBinding = fullScreenBinding

        let win = ensureWindow()
        refreshUI()
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.stringValue = AppStrings.shortcutHintDefault

        NSApp.activate(ignoringOtherApps: true)
        win.center()
        win.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        stopRecording()
    }

    private func ensureWindow() -> NSWindow {
        if let existing = window {
            return existing
        }

        let rect = NSRect(x: 0, y: 0, width: 350, height: 186)
        let win = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = AppStrings.shortcutWindowTitle
        win.isReleasedWhenClosed = false
        win.level = .floating
        win.delegate = self

        let content = NSView(frame: rect)

        let activeLabel = NSTextField(labelWithString: AppStrings.shortcutActiveWindowLabel)
        activeLabel.font = .systemFont(ofSize: 13, weight: .medium)

        activeButton = NSButton(title: "", target: self, action: #selector(recordActiveWindow))
        activeButton.bezelStyle = .rounded
        activeButton.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
        activeButton.widthAnchor.constraint(equalToConstant: 132).isActive = true

        let row1 = NSStackView(views: [activeLabel, NSView(), activeButton])
        row1.orientation = .horizontal
        row1.alignment = .centerY

        let fullLabel = NSTextField(labelWithString: AppStrings.shortcutFullScreenLabel)
        fullLabel.font = .systemFont(ofSize: 13, weight: .medium)

        fullScreenButton = NSButton(title: "", target: self, action: #selector(recordFullScreen))
        fullScreenButton.bezelStyle = .rounded
        fullScreenButton.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
        fullScreenButton.widthAnchor.constraint(equalToConstant: 132).isActive = true

        let row2 = NSStackView(views: [fullLabel, NSView(), fullScreenButton])
        row2.orientation = .horizontal
        row2.alignment = .centerY

        hintLabel = NSTextField(labelWithString: AppStrings.shortcutHintDefault)
        hintLabel.font = .systemFont(ofSize: 11.5)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.lineBreakMode = .byWordWrapping
        hintLabel.maximumNumberOfLines = 2

        let resetButton = NSButton(
            title: AppStrings.shortcutResetDefaults,
            target: self,
            action: #selector(resetDefaults)
        )
        resetButton.bezelStyle = .rounded

        let doneButton = NSButton(
            title: AppStrings.shortcutDone,
            target: self,
            action: #selector(closeWindow)
        )
        doneButton.bezelStyle = .rounded
        doneButton.keyEquivalent = "\r"

        let footer = NSStackView(views: [resetButton, NSView(), doneButton])
        footer.orientation = .horizontal
        footer.alignment = .centerY

        let mainStack = NSStackView(views: [row1, row2, hintLabel, footer])
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 14

        content.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            mainStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            mainStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            mainStack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            row1.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            row2.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            hintLabel.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            footer.widthAnchor.constraint(equalTo: mainStack.widthAnchor)
        ])

        win.contentView = content
        self.window = win
        return win
    }

    @objc private func recordActiveWindow() {
        startRecording(for: .activeWindow)
    }

    @objc private func recordFullScreen() {
        startRecording(for: .fullScreen)
    }

    @objc private func resetDefaults() {
        stopRecording()
        activeBinding = .defaultActiveWindow
        fullScreenBinding = .defaultFullScreen
        HotKeyStore.resetToDefaults()
        onBindingsUpdated(activeBinding, fullScreenBinding)
        refreshUI()
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.stringValue = AppStrings.shortcutResetCompleted
    }

    @objc private func closeWindow() {
        stopRecording()
        window?.close()
    }

    private func startRecording(for action: HotKeyAction) {
        if recordingTarget == action {
            stopRecording()
            return
        }

        stopRecording()
        recordingTarget = action
        onRecordingStateChanged(true)
        refreshUI()

        hintLabel.textColor = .controlAccentColor
        hintLabel.stringValue = AppStrings.shortcutHintRecording

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleRecordedKeyEvent(event)
        }
    }

    private func stopRecording() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        let wasRecording = (recordingTarget != nil)
        recordingTarget = nil
        if wasRecording {
            onRecordingStateChanged(false)
            refreshUI()
        }
    }

    private func handleRecordedKeyEvent(_ event: NSEvent) -> NSEvent? {
        guard let target = recordingTarget else { return event }

        // ESC cancels recording
        if Int(event.keyCode) == kVK_Escape {
            stopRecording()
            hintLabel.textColor = .secondaryLabelColor
            hintLabel.stringValue = AppStrings.shortcutHintDefault
            return nil
        }

        guard let newBinding = HotKeyBinding.from(event: event) else {
            hintLabel.textColor = .systemOrange
            hintLabel.stringValue = AppStrings.shortcutNeedModifier
            return nil
        }

        // Prevent duplicate shortcuts between Active Window and Full Screen
        let otherBinding = (target == .activeWindow) ? fullScreenBinding : activeBinding
        if newBinding == otherBinding {
            hintLabel.textColor = .systemOrange
            hintLabel.stringValue = AppStrings.shortcutDuplicateError
            return nil
        }

        switch target {
        case .activeWindow:
            activeBinding = newBinding
        case .fullScreen:
            fullScreenBinding = newBinding
        }

        HotKeyStore.save(activeWindow: activeBinding, fullScreen: fullScreenBinding)
        stopRecording()
        onBindingsUpdated(activeBinding, fullScreenBinding)
        refreshUI()

        hintLabel.textColor = .systemGreen
        hintLabel.stringValue = AppStrings.shortcutSaved(newBinding.displayString)
        return nil
    }

    private func refreshUI() {
        activeButton?.title = (recordingTarget == .activeWindow)
            ? AppStrings.shortcutRecordingButton
            : activeBinding.displayString
        fullScreenButton?.title = (recordingTarget == .fullScreen)
            ? AppStrings.shortcutRecordingButton
            : fullScreenBinding.displayString
    }
}
