import CoreGraphics
import Foundation

/// Stdio JSON-RPC 2.0 MCP (Model Context Protocol) server for SmartCapture.
/// Strictly writes ONLY JSON-RPC responses to stdout; all diagnostic logs go to stderr.
final class MCPServer: @unchecked Sendable {
    private static let serverName = "tokenlens"
    private static let serverVersion = "1.4.0"
    private static let supportedProtocolVersions: Set<String> = [
        "2024-11-05",
        "2025-03-26",
        "2025-06-18"
    ]
    private static let defaultProtocolVersion = "2024-11-05"

    private let outputLock = NSLock()
    private let diffCache = SnapshotDiffCache()

    func run() async {
        logError("TokenLens MCP server v\(Self.serverVersion) started (stdio).")

        while let line = await readNextStdinLine() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                continue
            }
            await handleLine(trimmed)
        }

        logError("TokenLens MCP server stopped (EOF).")
    }

    private func readNextStdinLine() async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let line = Swift.readLine(strippingNewline: true)
                continuation.resume(returning: line)
            }
        }
    }

    private func handleLine(_ line: String) async {
        guard let data = line.data(using: .utf8) else {
            sendJSONRPCError(id: NSNull(), code: -32700, message: "Parse error: invalid UTF-8 input")
            return
        }

        let parsed: Any
        do {
            parsed = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            sendJSONRPCError(id: NSNull(), code: -32700, message: "Parse error: \(error.localizedDescription)")
            return
        }

        guard let message = parsed as? [String: Any] else {
            sendJSONRPCError(id: NSNull(), code: -32600, message: "Invalid Request: expected JSON object")
            return
        }

        let hasID = message.keys.contains("id")
        let idValue: Any = message["id"] ?? NSNull()

        guard let method = message["method"] as? String else {
            if hasID {
                sendJSONRPCError(id: idValue, code: -32600, message: "Invalid Request: missing method")
            }
            return
        }

        let params = message["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            let requestedVersion = params["protocolVersion"] as? String
            let negotiatedVersion: String
            if let requestedVersion, Self.supportedProtocolVersions.contains(requestedVersion) {
                negotiatedVersion = requestedVersion
            } else {
                negotiatedVersion = Self.defaultProtocolVersion
            }

            let result: [String: Any] = [
                "protocolVersion": negotiatedVersion,
                "capabilities": [
                    "tools": [
                        "listChanged": false
                    ]
                ],
                "serverInfo": [
                    "name": Self.serverName,
                    "version": Self.serverVersion
                ]
            ]
            if hasID {
                sendJSONRPCResult(id: idValue, result: result)
            }

        case "notifications/initialized", "notifications/cancelled":
            // JSON-RPC notifications must not receive a response.
            return

        case "ping":
            if hasID {
                sendJSONRPCResult(id: idValue, result: [:])
            }

        case "tools/list":
            if hasID {
                sendJSONRPCResult(id: idValue, result: ["tools": Self.makeToolDefinitions()])
            }

        case "tools/call":
            guard hasID else { return }
            await handleToolCall(id: idValue, params: params)

        default:
            if hasID {
                sendJSONRPCError(id: idValue, code: -32601, message: "Method not found: \(method)")
            }
        }
    }

    // MARK: - Tool Dispatch

    private func handleToolCall(id: Any, params: [String: Any]) async {
        guard let toolName = params["name"] as? String else {
            sendJSONRPCError(id: id, code: -32602, message: "Invalid params: missing tool name")
            return
        }

        let arguments = params["arguments"] as? [String: Any] ?? [:]

        switch toolName {
        case "read_active_window":
            await runReadActiveWindow(id: id, arguments: arguments)

        case "read_full_screen":
            await runReadFullScreen(id: id, arguments: arguments)

        case "list_windows":
            await runListWindows(id: id)

        case "read_window":
            await runReadWindow(id: id, arguments: arguments)

        case "capture_window_image":
            await runCaptureWindowImage(id: id, arguments: arguments)

        default:
            sendJSONRPCError(id: id, code: -32602, message: "Unknown tool: \(toolName)")
        }
    }

    private func runReadActiveWindow(id: Any, arguments: [String: Any]) async {
        let diffRequested = extractBool(from: arguments["diff"]) ?? false
        let includeCoords = extractBool(from: arguments["coords"]) ?? true
        let sectionFilter = extractSectionFilter(from: arguments["section"])
        do {
            let capture = try await MainActor.run {
                ScreenCaptureService()
            }.captureActiveWindowOrPrimaryDisplay(requestPermissionIfMissing: false)

            let header: OCRMetadataHeader = .activeWindow(
                appName: capture.appName,
                windowTitle: capture.windowTitle
            )
            let ocr = try await OCRService.recognizeText(in: capture.image, header: header)
            let filteredSections = OCRService.filterSections(ocr.sections, by: sectionFilter)

            let key: SnapshotKey = capture.windowID.map {
                .window($0, section: sectionFilter)
            } ?? .fullScreen("Main", section: sectionFilter)

            let output = diffCache.formatOutput(
                for: key,
                header: header,
                sections: filteredSections,
                diffRequested: diffRequested,
                includeCoords: includeCoords
            )
            sendToolTextResult(id: id, text: output, isError: false)
        } catch CaptureError.screenRecordingPermissionDenied {
            sendPermissionErrorResult(id: id)
        } catch {
            sendToolTextResult(id: id, text: "Error capturing active window: \(error.localizedDescription)", isError: true)
        }
    }

    private func runReadFullScreen(id: Any, arguments: [String: Any]) async {
        let diffRequested = extractBool(from: arguments["diff"]) ?? false
        let includeCoords = extractBool(from: arguments["coords"]) ?? true
        let sectionFilter = extractSectionFilter(from: arguments["section"])
        do {
            let capture = try await MainActor.run {
                ScreenCaptureService()
            }.captureFullScreenAtCursorOrPrimaryDisplay(
                preferCursorDisplay: false,
                requestPermissionIfMissing: false
            )

            let header: OCRMetadataHeader = .fullScreen(displayName: capture.displayName)
            let ocr = try await OCRService.recognizeText(in: capture.image, header: header)
            let filteredSections = OCRService.filterSections(ocr.sections, by: sectionFilter)

            let output = diffCache.formatOutput(
                for: .fullScreen(capture.displayName, section: sectionFilter),
                header: header,
                sections: filteredSections,
                diffRequested: diffRequested,
                includeCoords: includeCoords
            )
            sendToolTextResult(id: id, text: output, isError: false)
        } catch CaptureError.screenRecordingPermissionDenied {
            sendPermissionErrorResult(id: id)
        } catch {
            sendToolTextResult(id: id, text: "Error capturing full screen: \(error.localizedDescription)", isError: true)
        }
    }

    private func runListWindows(id: Any) async {
        do {
            let windows = try await MainActor.run {
                ScreenCaptureService()
            }.listOpenWindows(requestPermissionIfMissing: false)

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let jsonData = try encoder.encode(windows)
            let jsonText = String(data: jsonData, encoding: .utf8) ?? "[]"
            sendToolTextResult(id: id, text: jsonText, isError: false)
        } catch CaptureError.screenRecordingPermissionDenied {
            sendPermissionErrorResult(id: id)
        } catch {
            sendToolTextResult(id: id, text: "Error listing windows: \(error.localizedDescription)", isError: true)
        }
    }

    private func runReadWindow(id: Any, arguments: [String: Any]) async {
        guard let rawWindowID = extractWindowID(from: arguments["window_id"]), rawWindowID > 0 else {
            sendToolTextResult(
                id: id,
                text: "Invalid parameter: 'window_id' must be a positive integer. Call list_windows first to find valid window IDs.",
                isError: true
            )
            return
        }

        let targetID = CGWindowID(rawWindowID)
        let diffRequested = extractBool(from: arguments["diff"]) ?? false
        let includeCoords = extractBool(from: arguments["coords"]) ?? true
        let sectionFilter = extractSectionFilter(from: arguments["section"])
        do {
            let capture = try await MainActor.run {
                ScreenCaptureService()
            }.captureWindow(windowID: targetID, requestPermissionIfMissing: false)

            let header: OCRMetadataHeader = .activeWindow(
                appName: capture.appName,
                windowTitle: capture.windowTitle
            )
            let ocr = try await OCRService.recognizeText(in: capture.image, header: header)
            let filteredSections = OCRService.filterSections(ocr.sections, by: sectionFilter)

            let output = diffCache.formatOutput(
                for: .window(targetID, section: sectionFilter),
                header: header,
                sections: filteredSections,
                diffRequested: diffRequested,
                includeCoords: includeCoords
            )
            sendToolTextResult(id: id, text: output, isError: false)
        } catch CaptureError.screenRecordingPermissionDenied {
            sendPermissionErrorResult(id: id)
        } catch CaptureError.windowNotFound(let missingID) {
            sendToolTextResult(
                id: id,
                text: "Window not found for window_id=\(missingID). Call list_windows to see currently open windows.",
                isError: true
            )
        } catch {
            sendToolTextResult(id: id, text: "Error capturing window \(targetID): \(error.localizedDescription)", isError: true)
        }
    }

    private func runCaptureWindowImage(id: Any, arguments: [String: Any]) async {
        // Optional window_id (if omitted, captures active window)
        var targetWindowID: CGWindowID?
        if let rawValue = arguments["window_id"], !(rawValue is NSNull) {
            guard let parsed = extractWindowID(from: rawValue), parsed > 0 else {
                sendToolTextResult(
                    id: id,
                    text: "Invalid parameter: 'window_id' must be a positive integer when provided.",
                    isError: true
                )
                return
            }
            targetWindowID = CGWindowID(parsed)
        }

        // Optional region in 0...1000 top-left normalized coordinates
        var cropRegion: NormalizedCropRegion?
        if let regionObj = arguments["region"], !(regionObj is NSNull) {
            guard let dict = regionObj as? [String: Any],
                  let x1 = extractInt(from: dict["x1"]),
                  let y1 = extractInt(from: dict["y1"]),
                  let x2 = extractInt(from: dict["x2"]),
                  let y2 = extractInt(from: dict["y2"]),
                  x1 >= 0, y1 >= 0, x2 <= 1000, y2 <= 1000,
                  x1 < x2, y1 < y2 else {
                sendToolTextResult(
                    id: id,
                    text: "Invalid parameter: 'region' must be an object with integers x1, y1, x2, y2 where 0 <= x1 < x2 <= 1000 and 0 <= y1 < y2 <= 1000.",
                    isError: true
                )
                return
            }
            cropRegion = NormalizedCropRegion(x1: x1, y1: y1, x2: x2, y2: y2)
        }

        // Optional max_dimension (default 1280, clamped 256...2048)
        let maxDimension = extractInt(from: arguments["max_dimension"]) ?? ImageEncodingService.defaultMaxDimension

        do {
            let capture: CaptureResult
            if let targetWindowID {
                capture = try await MainActor.run {
                    ScreenCaptureService()
                }.captureWindow(windowID: targetWindowID, requestPermissionIfMissing: false)
            } else {
                capture = try await MainActor.run {
                    ScreenCaptureService()
                }.captureActiveWindowOrPrimaryDisplay(requestPermissionIfMissing: false)
            }

            let encoded = try await ImageEncodingService.encodeJPEG(
                from: capture.image,
                region: cropRegion,
                maxDimension: maxDimension
            )

            let sizeKB = max(1, (encoded.byteCount + 512) / 1024)
            let regionSummary: String
            if let cropRegion {
                regionSummary = "[\(cropRegion.x1), \(cropRegion.y1), \(cropRegion.x2), \(cropRegion.y2)]"
            } else {
                regionSummary = "full"
            }

            let metadata = "[App: \(OCRService.sanitizeHeader(capture.appName)) | Window: \(OCRService.sanitizeHeader(capture.windowTitle)) | Image: \(encoded.width)x\(encoded.height) JPEG (\(sizeKB) KB) | Region: \(regionSummary)]"
            sendToolImageResult(
                id: id,
                metadataText: metadata,
                base64Data: encoded.base64Data,
                mimeType: encoded.mimeType
            )
        } catch CaptureError.screenRecordingPermissionDenied {
            sendPermissionErrorResult(id: id)
        } catch CaptureError.windowNotFound(let missingID) {
            sendToolTextResult(
                id: id,
                text: "Window not found for window_id=\(missingID). Call list_windows to see currently open windows.",
                isError: true
            )
        } catch {
            sendToolTextResult(id: id, text: "Error capturing window image: \(error.localizedDescription)", isError: true)
        }
    }

    private func extractSectionFilter(from value: Any?) -> String {
        guard let str = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              ["all", "top", "left", "main", "right", "bottom"].contains(str) else {
            return "all"
        }
        return str
    }

    private func extractBool(from value: Any?) -> Bool? {
        if let boolVal = value as? Bool {
            return boolVal
        }
        if let numVal = value as? NSNumber {
            return numVal.boolValue
        }
        if let strVal = value as? String {
            switch strVal.trimmingCharacters(in: .whitespaces).lowercased() {
            case "true", "1", "yes": return true
            case "false", "0", "no": return false
            default: return nil
            }
        }
        return nil
    }

    private func extractInt(from value: Any?) -> Int? {
        if let intVal = value as? Int {
            return intVal
        }
        if let numVal = value as? NSNumber {
            return numVal.intValue
        }
        if let strVal = value as? String {
            return Int(strVal.trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    private func extractWindowID(from value: Any?) -> UInt32? {
        if let intVal = value as? Int, intVal > 0, intVal <= Int(UInt32.max) {
            return UInt32(intVal)
        }
        if let numVal = value as? NSNumber {
            let intVal = numVal.int64Value
            if intVal > 0 && intVal <= Int64(UInt32.max) {
                return UInt32(intVal)
            }
        }
        if let strVal = value as? String, let parsed = UInt32(strVal.trimmingCharacters(in: .whitespaces)) {
            return parsed
        }
        return nil
    }

    // MARK: - Tool Definitions

    private static func makeToolDefinitions() -> [[String: Any]] {
        let diffParamSchema: [String: Any] = [
            "type": "boolean",
            "description": "Optional. When true, returns only lines added (+) or removed (-) since the previous capture of the same window/display (with OCR flicker filtering, preserving numeric changes). Automatically falls back to full output if no prior snapshot exists or >50% changed (default: false)."
        ]
        let coordsParamSchema: [String: Any] = [
            "type": "boolean",
            "description": "Optional. Set to false to omit [x,y] coordinates when only reading text/logs to save ~15-25% more tokens (default: true)."
        ]
        let sectionParamSchema: [String: Any] = [
            "type": "string",
            "enum": ["all", "top", "left", "main", "right", "bottom"],
            "description": "Optional. Filter output to a specific detected layout section (e.g., 'main' to skip sidebars/toolbars and save 30-50% tokens). Default: 'all'."
        ]

        return [
            [
                "name": "read_active_window",
                "description": "Captures the currently active (frontmost) macOS application window and returns local Apple Vision OCR text with normalized top-left [x,y] (0-1000) coordinates. Supports diff=true, coords=false, and section filtering.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "diff": diffParamSchema,
                        "coords": coordsParamSchema,
                        "section": sectionParamSchema
                    ],
                    "additionalProperties": false
                ]
            ],
            [
                "name": "read_full_screen",
                "description": "Captures the entire primary display on macOS and returns local Apple Vision OCR text with normalized top-left [x,y] (0-1000) coordinates. Supports diff=true, coords=false, and section filtering.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "diff": diffParamSchema,
                        "coords": coordsParamSchema,
                        "section": sectionParamSchema
                    ],
                    "additionalProperties": false
                ]
            ],
            [
                "name": "list_windows",
                "description": "Lists currently open normal application windows on macOS (excluding TokenLens and system overlays) with window_id, app_name, and window_title.",
                "inputSchema": [
                    "type": "object",
                    "properties": [:],
                    "additionalProperties": false
                ]
            ],
            [
                "name": "read_window",
                "description": "Captures a specific macOS window identified by its integer window_id (obtained from list_windows) and returns local Apple Vision OCR text with normalized top-left [x,y] (0-1000) coordinates. Supports diff=true, coords=false, and section filtering.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "window_id": [
                            "type": "integer",
                            "description": "The CGWindowID integer of the target window from list_windows."
                        ],
                        "diff": diffParamSchema,
                        "coords": coordsParamSchema,
                        "section": sectionParamSchema
                    ],
                    "required": ["window_id"],
                    "additionalProperties": false
                ]
            ],
            [
                "name": "capture_window_image",
                "description": "On-demand visual inspection tool: captures a macOS window (or a cropped 0-1000 sub-region matching OCR coordinates) as a compact resized JPEG image. Use text OCR tools first and call this only when visual context (charts, images, colors, UI state/glitches) is needed.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "window_id": [
                            "type": "integer",
                            "description": "Optional CGWindowID from list_windows. If omitted, captures the currently active window."
                        ],
                        "region": [
                            "type": "object",
                            "description": "Optional normalized top-left crop rectangle in 0-1000 coordinates (matching OCR coordinates).",
                            "properties": [
                                "x1": ["type": "integer", "minimum": 0, "maximum": 999],
                                "y1": ["type": "integer", "minimum": 0, "maximum": 999],
                                "x2": ["type": "integer", "minimum": 1, "maximum": 1000],
                                "y2": ["type": "integer", "minimum": 1, "maximum": 1000]
                            ],
                            "required": ["x1", "y1", "x2", "y2"],
                            "additionalProperties": false
                        ],
                        "max_dimension": [
                            "type": "integer",
                            "description": "Optional maximum width/height in pixels (default: 1280, range: 256-2048).",
                            "minimum": 256,
                            "maximum": 2048
                        ]
                    ],
                    "additionalProperties": false
                ]
            ]
        ]
    }

    // MARK: - JSON-RPC Output Helpers (stdout ONLY for JSON-RPC, stderr ONLY for logs)

    private func sendPermissionErrorResult(id: Any) {
        let message = "Screen Recording permission is required. Please enable TokenLens (and the MCP host app) in macOS System Settings → Privacy & Security → Screen & System Audio Recording, then try again."
        sendToolTextResult(id: id, text: message, isError: true)
    }

    private func sendToolImageResult(id: Any, metadataText: String, base64Data: String, mimeType: String) {
        let result: [String: Any] = [
            "content": [
                [
                    "type": "text",
                    "text": metadataText
                ],
                [
                    "type": "image",
                    "data": base64Data,
                    "mimeType": mimeType
                ]
            ],
            "isError": false
        ]
        sendJSONRPCResult(id: id, result: result)
    }

    private func sendToolTextResult(id: Any, text: String, isError: Bool) {
        let result: [String: Any] = [
            "content": [
                [
                    "type": "text",
                    "text": text
                ]
            ],
            "isError": isError
        ]
        sendJSONRPCResult(id: id, result: result)
    }

    private func sendJSONRPCResult(id: Any, result: [String: Any]) {
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "result": result
        ]
        writeJSONLine(payload)
    }

    private func sendJSONRPCError(id: Any, code: Int, message: String) {
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "error": [
                "code": code,
                "message": message
            ]
        ]
        writeJSONLine(payload)
    }

    private func writeJSONLine(_ object: [String: Any]) {
        do {
            let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            var lineData = data
            lineData.append(0x0A) // '\n'

            outputLock.lock()
            FileHandle.standardOutput.write(lineData)
            outputLock.unlock()
        } catch {
            logError("Failed to serialize JSON-RPC response: \(error.localizedDescription)")
        }
    }

    private func logError(_ message: String) {
        guard let data = "[TokenLens MCP] \(message)\n".data(using: .utf8) else { return }
        FileHandle.standardError.write(data)
    }
}
