import AppKit
import Foundation

if CommandLine.arguments.contains("--mcp") {
    // Pure headless stdio MCP server mode:
    // Initialize CoreGraphics WindowServer connection (avoids CGS_REQUIRE_INIT in ScreenCaptureKit)
    // WITHOUT calling NSApplication.shared so LaunchServices never treats --mcp as a GUI instance.
    _ = CGMainDisplayID()
    _ = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)

    let server = MCPServer()
    Task {
        await server.run()
        exit(0)
    }
    dispatchMain()
} else {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
