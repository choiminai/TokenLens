import AppKit
import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit

struct CaptureResult: Sendable {
    let image: CGImage
    let appName: String
    let windowTitle: String
    let isDisplayFallback: Bool
    let windowID: CGWindowID?
}

struct FullScreenCaptureResult: Sendable {
    let image: CGImage
    let displayName: String
}

struct WindowSummary: Sendable, Encodable {
    let window_id: Int
    let app_name: String
    let window_title: String
}

enum CaptureError: Error {
    case screenRecordingPermissionDenied
    case noDisplayAvailable
    case windowNotFound(CGWindowID)
    case captureFailed(Error)
}

@MainActor
final class ScreenCaptureService {
    private static let excludedSystemBundleIDs: Set<String> = [
        "com.apple.dock",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.systemuiserver",
        "com.apple.WindowManager",
        "com.apple.Spotlight",
        "com.apple.loginwindow",
        "com.apple.universalcontrol",
        "com.apple.TextInputMenuAgent"
    ]

    private static let excludedSystemAppNames: Set<String> = [
        "Window Server",
        "Dock",
        "Control Center",
        "Notification Center",
        "SystemUIServer",
        "WindowManager",
        "Spotlight"
    ]

    private var hasRequestedPermissionThisSession = false

    func captureActiveWindowOrPrimaryDisplay(
        requestPermissionIfMissing: Bool = true
    ) async throws -> CaptureResult {
        try ensureScreenCapturePermission(requestIfMissing: requestPermissionIfMissing)

        let frontmostApp = NSWorkspace.shared.frontmostApplication
        let frontmostPID = frontmostApp?.processIdentifier
        let frontmostAppName = frontmostApp?.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let zOrderMap = Self.frontToBackWindowZOrder()

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        } catch {
            if Self.isPermissionError(error) {
                throw CaptureError.screenRecordingPermissionDenied
            }
            throw CaptureError.captureFailed(error)
        }

        if let targetWindow = Self.findActiveWindow(
            in: content.windows,
            frontmostPID: frontmostPID,
            ownPID: ownPID,
            zOrderMap: zOrderMap
        ) {
            let filter = SCContentFilter(desktopIndependentWindow: targetWindow)
            let config = Self.makeStreamConfiguration(
                filter: filter,
                fallbackSize: targetWindow.frame.size,
                fallbackScale: Self.safeBackingScaleFactor()
            )

            do {
                let cgImage = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                )
                let appName = Self.nonEmpty(targetWindow.owningApplication?.applicationName)
                    ?? Self.nonEmpty(frontmostAppName)
                    ?? "Unknown"
                let windowTitle = Self.nonEmpty(targetWindow.title) ?? "Untitled"
                return CaptureResult(
                    image: cgImage,
                    appName: appName,
                    windowTitle: windowTitle,
                    isDisplayFallback: false,
                    windowID: targetWindow.windowID
                )
            } catch {
                if Self.isPermissionError(error) {
                    throw CaptureError.screenRecordingPermissionDenied
                }
                // Fall back to primary display if single-window capture fails unexpectedly
            }
        }

        // Fallback: capture primary display
        guard let primaryDisplay = Self.findPrimaryDisplay(in: content.displays) else {
            throw CaptureError.noDisplayAvailable
        }

        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
        let displayFilter = SCContentFilter(display: primaryDisplay, excludingWindows: ownWindows)
        let displayConfig = Self.makeStreamConfiguration(
            filter: displayFilter,
            fallbackSize: CGSize(width: primaryDisplay.width, height: primaryDisplay.height),
            fallbackScale: Self.safeBackingScaleFactor()
        )

        do {
            let cgImage = try await SCScreenshotManager.captureImage(
                contentFilter: displayFilter,
                configuration: displayConfig
            )
            let appName = Self.nonEmpty(frontmostAppName) ?? "Desktop"
            return CaptureResult(
                image: cgImage,
                appName: appName,
                windowTitle: "Primary Display",
                isDisplayFallback: true,
                windowID: nil
            )
        } catch {
            if Self.isPermissionError(error) {
                throw CaptureError.screenRecordingPermissionDenied
            }
            throw CaptureError.captureFailed(error)
        }
    }

    func captureFullScreenAtCursorOrPrimaryDisplay(
        preferCursorDisplay: Bool = true,
        requestPermissionIfMissing: Bool = true
    ) async throws -> FullScreenCaptureResult {
        try ensureScreenCapturePermission(requestIfMissing: requestPermissionIfMissing)

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let cursorScreen = (preferCursorDisplay && NSApp != nil) ? Self.screenContainingCursor() : nil
        let cursorDisplayID = preferCursorDisplay ? Self.displayID(for: cursorScreen) : nil

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            if Self.isPermissionError(error) {
                throw CaptureError.screenRecordingPermissionDenied
            }
            throw CaptureError.captureFailed(error)
        }

        let targetDisplay: SCDisplay
        if let cursorDisplayID,
           let matched = content.displays.first(where: { $0.displayID == cursorDisplayID }) {
            targetDisplay = matched
        } else if let primary = Self.findPrimaryDisplay(in: content.displays) {
            targetDisplay = primary
        } else {
            throw CaptureError.noDisplayAvailable
        }

        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
        let displayFilter = SCContentFilter(display: targetDisplay, excludingWindows: ownWindows)
        let displayConfig = Self.makeStreamConfiguration(
            filter: displayFilter,
            fallbackSize: CGSize(width: targetDisplay.width, height: targetDisplay.height),
            fallbackScale: cursorScreen?.backingScaleFactor ?? Self.safeBackingScaleFactor()
        )

        do {
            let cgImage = try await SCScreenshotManager.captureImage(
                contentFilter: displayFilter,
                configuration: displayConfig
            )
            let displayName: String
            if targetDisplay.displayID == CGMainDisplayID() {
                displayName = "Main"
            } else {
                displayName = Self.nonEmpty(cursorScreen?.localizedName) ?? "Display \(targetDisplay.displayID)"
            }
            return FullScreenCaptureResult(image: cgImage, displayName: displayName)
        } catch {
            if Self.isPermissionError(error) {
                throw CaptureError.screenRecordingPermissionDenied
            }
            throw CaptureError.captureFailed(error)
        }
    }

    func listOpenWindows(requestPermissionIfMissing: Bool = false) async throws -> [WindowSummary] {
        try ensureScreenCapturePermission(requestIfMissing: requestPermissionIfMissing)

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        let zOrderMap = Self.frontToBackWindowZOrder()

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        } catch {
            if Self.isPermissionError(error) {
                throw CaptureError.screenRecordingPermissionDenied
            }
            throw CaptureError.captureFailed(error)
        }

        let filtered = content.windows.filter { window in
            guard window.windowLayer == 0,
                  window.isOnScreen,
                  window.frame.width >= 50,
                  window.frame.height >= 50,
                  let app = window.owningApplication else {
                return false
            }

            if app.processID == ownPID {
                return false
            }
            if let ownBundleID, app.bundleIdentifier == ownBundleID {
                return false
            }
            if Self.excludedSystemBundleIDs.contains(app.bundleIdentifier) {
                return false
            }
            if Self.excludedSystemAppNames.contains(app.applicationName) {
                return false
            }

            let appName = Self.nonEmpty(app.applicationName)
            let title = Self.nonEmpty(window.title)
            return appName != nil || title != nil
        }

        let sorted = filtered.sorted { lhs, rhs in
            let lhsRank = zOrderMap[lhs.windowID] ?? Int.max
            let rhsRank = zOrderMap[rhs.windowID] ?? Int.max
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            return lhs.windowID < rhs.windowID
        }

        return sorted.map { window in
            WindowSummary(
                window_id: Int(window.windowID),
                app_name: Self.nonEmpty(window.owningApplication?.applicationName) ?? "Unknown",
                window_title: Self.nonEmpty(window.title) ?? "Untitled"
            )
        }
    }

    func captureWindow(
        windowID: CGWindowID,
        requestPermissionIfMissing: Bool = false
    ) async throws -> CaptureResult {
        try ensureScreenCapturePermission(requestIfMissing: requestPermissionIfMissing)

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        } catch {
            if Self.isPermissionError(error) {
                throw CaptureError.screenRecordingPermissionDenied
            }
            throw CaptureError.captureFailed(error)
        }

        guard let targetWindow = content.windows.first(where: { $0.windowID == windowID }) else {
            throw CaptureError.windowNotFound(windowID)
        }

        let filter = SCContentFilter(desktopIndependentWindow: targetWindow)
        let config = Self.makeStreamConfiguration(
            filter: filter,
            fallbackSize: targetWindow.frame.size,
            fallbackScale: Self.safeBackingScaleFactor()
        )

        do {
            let cgImage = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
            let appName = Self.nonEmpty(targetWindow.owningApplication?.applicationName) ?? "Unknown"
            let windowTitle = Self.nonEmpty(targetWindow.title) ?? "Untitled"
            return CaptureResult(
                image: cgImage,
                appName: appName,
                windowTitle: windowTitle,
                isDisplayFallback: false,
                windowID: targetWindow.windowID
            )
        } catch {
            if Self.isPermissionError(error) {
                throw CaptureError.screenRecordingPermissionDenied
            }
            throw CaptureError.captureFailed(error)
        }
    }

    // MARK: - Helpers

    private func ensureScreenCapturePermission(requestIfMissing: Bool) throws {
        if !CGPreflightScreenCaptureAccess() {
            if requestIfMissing && !hasRequestedPermissionThisSession {
                hasRequestedPermissionThisSession = true
                _ = CGRequestScreenCaptureAccess()
            }
            throw CaptureError.screenRecordingPermissionDenied
        }
    }

    private static func safeBackingScaleFactor() -> CGFloat {
        if NSApp != nil, let scale = NSScreen.main?.backingScaleFactor {
            return scale
        }
        if let mode = CGDisplayCopyDisplayMode(CGMainDisplayID()), mode.width > 0 {
            return max(1.0, CGFloat(mode.pixelWidth) / CGFloat(mode.width))
        }
        return 2.0
    }

    private static func screenContainingCursor() -> NSScreen? {
        guard NSApp != nil else { return nil }
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private static func displayID(for screen: NSScreen?) -> CGDirectDisplayID? {
        guard let screen,
              let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return CGDirectDisplayID(screenNumber.uint32Value)
    }

    private static func findActiveWindow(
        in windows: [SCWindow],
        frontmostPID: pid_t?,
        ownPID: pid_t,
        zOrderMap: [CGWindowID: Int]
    ) -> SCWindow? {
        guard let frontmostPID, frontmostPID != ownPID else {
            return nil
        }

        let candidates = windows.filter { window in
            window.owningApplication?.processID == frontmostPID
                && window.windowLayer == 0
                && window.isOnScreen
                && window.frame.width >= 50
                && window.frame.height >= 50
        }

        guard !candidates.isEmpty else {
            return nil
        }

        return candidates.min { lhs, rhs in
            let lhsRank = zOrderMap[lhs.windowID] ?? Int.max
            let rhsRank = zOrderMap[rhs.windowID] ?? Int.max
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            if lhs.isActive != rhs.isActive {
                return lhs.isActive
            }
            return (lhs.frame.width * lhs.frame.height) > (rhs.frame.width * rhs.frame.height)
        }
    }

    private static func findPrimaryDisplay(in displays: [SCDisplay]) -> SCDisplay? {
        let mainDisplayID = CGMainDisplayID()
        return displays.first { $0.displayID == mainDisplayID } ?? displays.first
    }

    private static func makeStreamConfiguration(
        filter: SCContentFilter,
        fallbackSize: CGSize,
        fallbackScale: CGFloat
    ) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let contentRect = filter.contentRect
        let scale = max(CGFloat(filter.pointPixelScale), fallbackScale)

        let baseWidth = contentRect.width > 0 ? contentRect.width : fallbackSize.width
        let baseHeight = contentRect.height > 0 ? contentRect.height : fallbackSize.height

        config.width = max(1, Int((baseWidth * scale).rounded()))
        config.height = max(1, Int((baseHeight * scale).rounded()))
        config.scalesToFit = true
        config.showsCursor = false
        config.capturesAudio = false
        return config
    }

    private static func frontToBackWindowZOrder() -> [CGWindowID: Int] {
        guard let windowInfoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return [:]
        }

        var order: [CGWindowID: Int] = [:]
        order.reserveCapacity(windowInfoList.count)
        for (index, info) in windowInfoList.enumerated() {
            if let number = info[kCGWindowNumber as String] as? NSNumber {
                order[CGWindowID(number.uint32Value)] = index
            }
        }
        return order
    }

    private static func isPermissionError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == SCStreamErrorDomain {
            if nsError.code == SCStreamError.userDeclined.rawValue {
                return true
            }
        }
        let desc = nsError.localizedDescription.lowercased()
        if desc.contains("permission") || desc.contains("declined") || desc.contains("not permitted") {
            return true
        }
        return !CGPreflightScreenCaptureAccess()
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
