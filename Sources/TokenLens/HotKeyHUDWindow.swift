import AppKit

/// Lightweight, non-activating floating HUD toast displayed near the top-right of the screen
/// without stealing focus from the active application.
@MainActor
final class HotKeyHUDController {
    enum Style {
        case success
        case warning
        case info
    }

    private var panel: NSPanel?
    private var iconView: NSImageView?
    private var label: NSTextField?
    private var dismissTimer: Timer?

    func show(message: String, style: Style = .success, duration: TimeInterval = 1.8) {
        dismissTimer?.invalidate()

        let panel = ensurePanel()
        applyStyle(style)
        label?.stringValue = message

        resizePanel(panel, for: message)
        positionPanel(panel)

        panel.alphaValue = 0.0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            panel.animator().alphaValue = 1.0
        }

        dismissTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.hide()
            }
        }
    }

    func dismissImmediately() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        panel?.orderOut(nil)
    }

    private func hide() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.22
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, let panel = self.panel, panel.alphaValue == 0.0 else { return }
                panel.orderOut(nil)
            }
        })
    }

    private func applyStyle(_ style: Style) {
        guard let iconView else { return }
        let symbolName: String
        let color: NSColor

        switch style {
        case .success:
            symbolName = "checkmark.circle.fill"
            color = .systemGreen
        case .warning:
            symbolName = "exclamationmark.triangle.fill"
            color = .systemOrange
        case .info:
            symbolName = "camera.viewfinder"
            color = .controlAccentColor
        }

        if let icon = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
                .applying(.init(paletteColors: [color]))
            iconView.image = icon.withSymbolConfiguration(config)
        }
    }

    private func resizePanel(_ panel: NSPanel, for message: String) {
        let font = label?.font ?? .systemFont(ofSize: 13, weight: .medium)
        let textWidth = (message as NSString).size(withAttributes: [.font: font]).width
        let horizontalChrome: CGFloat = 14 + 18 + 8 + 16
        let targetWidth = min(420, max(210, ceil(textWidth + horizontalChrome)))
        panel.setContentSize(NSSize(width: targetWidth, height: 46))
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }

        let rect = NSRect(x: 0, y: 0, width: 250, height: 46)

        let panel = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false

        let effectView = NSVisualEffectView(frame: rect)
        effectView.autoresizingMask = [.width, .height]
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = 12
        effectView.layer?.masksToBounds = true
        effectView.layer?.borderWidth = 0.5
        effectView.layer?.borderColor = NSColor.separatorColor.cgColor

        let iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18)
        ])

        let textField = NSTextField(labelWithString: "")
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.font = .systemFont(ofSize: 13, weight: .medium)
        textField.textColor = .labelColor
        textField.lineBreakMode = .byTruncatingTail

        let stack = NSStackView(views: [iconView, textField])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8

        effectView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: effectView.trailingAnchor, constant: -14),
            stack.centerYAnchor.constraint(equalTo: effectView.centerYAnchor)
        ])

        panel.contentView = effectView
        self.panel = panel
        self.iconView = iconView
        self.label = textField
        return panel
    }

    private func positionPanel(_ panel: NSPanel) {
        let mouseLocation = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let visibleFrame = targetScreen?.visibleFrame else { return }

        let margin: CGFloat = 16
        let originX = visibleFrame.maxX - panel.frame.width - margin
        let originY = visibleFrame.maxY - panel.frame.height - margin
        panel.setFrameOrigin(NSPoint(x: originX, y: originY))
    }
}
