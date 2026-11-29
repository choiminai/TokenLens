import CoreGraphics
import Foundation
import Vision

enum OCRMetadataHeader: Sendable {
    case activeWindow(appName: String, windowTitle: String)
    case fullScreen(displayName: String)

    var formattedLine: String {
        switch self {
        case let .activeWindow(appName, windowTitle):
            let safeApp = OCRService.sanitizeHeader(appName)
            let safeWindow = OCRService.sanitizeHeader(windowTitle)
            return "[App: \(safeApp) | Window: \(safeWindow)]"
        case let .fullScreen(displayName):
            let safeDisplay = OCRService.sanitizeHeader(displayName)
            return "[Display: \(safeDisplay) | Mode: Full Screen]"
        }
    }
}

struct OCRTextBlock: Sendable {
    let text: String
    let confidence: Float
    /// Top-left origin, 0...1000 integer center X coordinate
    let x: Int
    /// Top-left origin, 0...1000 integer center Y coordinate
    let y: Int
    /// Floating-point metrics in 0...1000 top-left space used for layout segmentation & gap calculation
    let leftX: Double
    let rightX: Double
    let topY: Double
    let bottomY: Double
    let centerY: Double
    let height: Double
}

struct MergedOCRLine: Sendable {
    /// Representative [x, y] coordinate taken from the leftmost block on this line
    let x: Int
    let y: Int
    let text: String
    let isHeading: Bool
    /// Normalized 0...1000 metrics used to detect wrapped prose continuation lines
    let leftX: Double
    let topY: Double
    let bottomY: Double
    let averageHeight: Double
}

struct OCRSection: Sendable {
    /// Optional section tag such as "[상단]", "[좌측]", "[본문]", "[우측]", "[하단]".
    /// Nil for single-pane layouts to avoid unnecessary clutter/tokens.
    let tag: String?
    let lines: [MergedOCRLine]
}

struct OCRResult: Sendable {
    let sections: [OCRSection]
    let formattedText: String

    var lineCount: Int {
        sections.reduce(0) { $0 + $1.lines.count }
    }

    var characterCount: Int { formattedText.count }
}

enum OCRService {
    private static let minConfidence: Float = 0.5
    private static let shortNonHangulDigitMinConfidence: Float = 0.8
    private static let sameLineMaxYDiff: Double = 12.0
    private static let sameLineMinVerticalOverlapRatio: Double = 0.5

    // Layout segmentation thresholds (0...1000 normalized coordinate space)
    private static let bodyMinY: Double = 110.0
    private static let bodyMaxY: Double = 900.0
    private static let gutterSearchMinX: Int = 140
    private static let gutterSearchMaxX: Int = 860
    private static let minGutterWidth: Double = 30.0
    private static let minBlocksPerPane: Int = 3
    private static let minLinesPerPane: Int = 2
    private static let maxColumnSplits: Int = 2 // up to 3 vertical panes

    static func recognizeText(
        in image: CGImage,
        header: OCRMetadataHeader,
        includeCoords: Bool = false
    ) async throws -> OCRResult {
        try await Task.detached(priority: .userInitiated) {
            let blocks = try performVisionOCR(on: image)
            let sections = buildLayoutSections(from: blocks)
            let formatted = formatOutput(header: header, sections: sections, includeCoords: includeCoords)
            return OCRResult(sections: sections, formattedText: formatted)
        }.value
    }

    // MARK: - Vision OCR & Noise Filtering

    private static func performVisionOCR(on image: CGImage) throws -> [OCRTextBlock] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["ko-KR", "en-US"]

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        guard let observations = request.results else {
            return []
        }

        var blocks: [OCRTextBlock] = []
        blocks.reserveCapacity(observations.count)

        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }

            let cleanedText = candidate.string
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard !cleanedText.isEmpty else { continue }
            guard !isNoise(text: cleanedText, confidence: candidate.confidence) else { continue }

            // Vision boundingBox uses bottom-left origin in [0.0, 1.0].
            // Convert to top-left origin in [0, 1000] integer coordinates (Y-axis inverted).
            let box = observation.boundingBox
            let centerXFloat = box.midX * 1000.0
            let centerYFloat = (1.0 - box.midY) * 1000.0
            let leftXFloat = box.minX * 1000.0
            let rightXFloat = box.maxX * 1000.0
            let topYFloat = (1.0 - box.maxY) * 1000.0
            let bottomYFloat = (1.0 - box.minY) * 1000.0
            let heightFloat = box.height * 1000.0

            let x = clampToThousand(Int(centerXFloat.rounded()))
            let y = clampToThousand(Int(centerYFloat.rounded()))

            blocks.append(
                OCRTextBlock(
                    text: cleanedText,
                    confidence: candidate.confidence,
                    x: x,
                    y: y,
                    leftX: leftXFloat,
                    rightX: rightXFloat,
                    topY: topYFloat,
                    bottomY: bottomYFloat,
                    centerY: centerYFloat,
                    height: heightFloat
                )
            )
        }

        return blocks
    }

    /// Filters out low-confidence results and likely UI icon misrecognitions while preserving
    /// short meaningful labels containing Hangul or digits (e.g., button labels, page numbers).
    private static func isNoise(text: String, confidence: Float) -> Bool {
        if confidence < minConfidence {
            return true
        }

        guard text.count <= 2 else {
            return false
        }

        let hasHangul = containsHangul(text)
        let hasDigit = containsDigit(text)
        let hasLetter = containsLetter(text)

        // Exclude 1~2 char pure symbols/special characters
        if !hasHangul && !hasDigit && !hasLetter {
            return true
        }

        // Exclude 1~2 char non-Hangul, non-digit text with confidence < 0.8 (e.g., '.', 'Q', 'L', '+')
        if !hasHangul && !hasDigit && confidence < shortNonHangulDigitMinConfidence {
            return true
        }

        return false
    }

    private static func containsHangul(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0xAC00...0xD7A3, // Hangul Syllables
                 0x1100...0x11FF, // Hangul Jamo
                 0x3130...0x318F, // Hangul Compatibility Jamo
                 0xA960...0xA97F, // Hangul Jamo Extended-A
                 0xD7B0...0xD7FF: // Hangul Jamo Extended-B
                return true
            default:
                return false
            }
        }
    }

    private static func containsDigit(_ text: String) -> Bool {
        text.unicodeScalars.contains { CharacterSet.decimalDigits.contains($0) }
    }

    private static func containsLetter(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.properties.isAlphabetic }
    }

    // MARK: - 2D Layout Segmentation (XY-Cut + Table Protection)

    private struct VerticalGutter {
        let startX: Double
        let endX: Double
        var centerX: Double { (startX + endX) * 0.5 }
        var width: Double { endX - startX }
    }

    private static func buildLayoutSections(from blocks: [OCRTextBlock]) -> [OCRSection] {
        guard !blocks.isEmpty else { return [] }

        let medianHeight = computeMedianHeight(of: blocks)

        let bodyCandidates = blocks.filter { $0.centerY >= bodyMinY && $0.centerY <= bodyMaxY }
        let searchPool = bodyCandidates.count >= (minBlocksPerPane * 2) ? bodyCandidates : blocks
        let rawGutters = findVerticalGutters(in: searchPool)
        let acceptedSplits = selectNonTableSplits(from: rawGutters, in: searchPool)

        guard !acceptedSplits.isEmpty else {
            let lines = groupAndMergeLines(blocks, medianHeight: medianHeight)
            return lines.isEmpty ? [] : [OCRSection(tag: nil, lines: lines)]
        }

        let topCrossingBlocks = blocks.filter { block in
            block.centerY < bodyMinY && crossesAnySplit(block, splits: acceptedSplits)
        }
        let topCutY = topCrossingBlocks.map(\.bottomY).max().map { $0 + 4.0 }

        let bottomCrossingBlocks = blocks.filter { block in
            block.centerY > bodyMaxY && crossesAnySplit(block, splits: acceptedSplits)
        }
        let bottomCutY = bottomCrossingBlocks.map(\.topY).min().map { $0 - 4.0 }

        var topBlocks: [OCRTextBlock] = []
        var bottomBlocks: [OCRTextBlock] = []
        var paneBuckets: [[OCRTextBlock]] = Array(repeating: [], count: acceptedSplits.count + 1)

        for block in blocks {
            if let topCutY, block.centerY <= topCutY {
                topBlocks.append(block)
                continue
            }
            if let bottomCutY, block.centerY >= bottomCutY {
                bottomBlocks.append(block)
                continue
            }

            let centerX = Double(block.x)
            var bucketIndex = acceptedSplits.count
            for (index, splitX) in acceptedSplits.enumerated() {
                if centerX < splitX {
                    bucketIndex = index
                    break
                }
            }
            paneBuckets[bucketIndex].append(block)
        }

        let nonEmptyPanes = paneBuckets.filter { !$0.isEmpty }
        if nonEmptyPanes.count <= 1 {
            let lines = groupAndMergeLines(blocks, medianHeight: medianHeight)
            return lines.isEmpty ? [] : [OCRSection(tag: nil, lines: lines)]
        }

        var sections: [OCRSection] = []

        if !topBlocks.isEmpty {
            let topLines = groupAndMergeLines(topBlocks, medianHeight: medianHeight)
            if !topLines.isEmpty {
                sections.append(OCRSection(tag: "[Top]", lines: topLines))
            }
        }

        let paneTags = assignPaneTags(for: nonEmptyPanes)
        for (paneBlocks, tag) in zip(nonEmptyPanes, paneTags) {
            let paneLines = groupAndMergeLines(paneBlocks, medianHeight: medianHeight)
            if !paneLines.isEmpty {
                sections.append(OCRSection(tag: tag, lines: paneLines))
            }
        }

        if !bottomBlocks.isEmpty {
            let bottomLines = groupAndMergeLines(bottomBlocks, medianHeight: medianHeight)
            if !bottomLines.isEmpty {
                sections.append(OCRSection(tag: "[Bottom]", lines: bottomLines))
            }
        }

        return sections
    }

    private static func findVerticalGutters(in blocks: [OCRTextBlock]) -> [VerticalGutter] {
        guard blocks.count >= (minBlocksPerPane * 2) else { return [] }

        var occupied = [Bool](repeating: false, count: 1001)
        for block in blocks {
            let start = max(0, min(1000, Int(floor(block.leftX))))
            let end = max(0, min(1000, Int(ceil(block.rightX))))
            guard start <= end else { continue }
            for x in start...end {
                occupied[x] = true
            }
        }

        var gutters: [VerticalGutter] = []
        var runStart: Int?

        for x in gutterSearchMinX...gutterSearchMaxX {
            if !occupied[x] {
                if runStart == nil {
                    runStart = x
                }
            } else if let start = runStart {
                let width = Double(x - start)
                if width >= minGutterWidth {
                    gutters.append(VerticalGutter(startX: Double(start), endX: Double(x)))
                }
                runStart = nil
            }
        }

        if let start = runStart {
            let width = Double(gutterSearchMaxX - start + 1)
            if width >= minGutterWidth {
                gutters.append(VerticalGutter(startX: Double(start), endX: Double(gutterSearchMaxX)))
            }
        }

        return gutters.sorted { $0.width > $1.width }
    }

    private static func selectNonTableSplits(
        from candidateGutters: [VerticalGutter],
        in blocks: [OCRTextBlock]
    ) -> [Double] {
        guard !candidateGutters.isEmpty else { return [] }

        var chosenSplits: [Double] = []

        for gutter in candidateGutters {
            guard chosenSplits.count < maxColumnSplits else { break }

            let splitX = gutter.centerX
            if chosenSplits.contains(where: { abs($0 - splitX) < 120.0 }) {
                continue
            }

            let lowerBound = chosenSplits.filter { $0 < splitX }.max() ?? 0.0
            let upperBound = chosenSplits.filter { $0 > splitX }.min() ?? 1000.0

            let regionBlocks = blocks.filter {
                let cx = Double($0.x)
                return cx >= lowerBound && cx <= upperBound
            }

            let leftBlocks = regionBlocks.filter { Double($0.x) < splitX }
            let rightBlocks = regionBlocks.filter { Double($0.x) >= splitX }

            guard leftBlocks.count >= minBlocksPerPane,
                  rightBlocks.count >= minBlocksPerPane else {
                continue
            }

            let leftLines = groupIntoVisualLines(leftBlocks)
            let rightLines = groupIntoVisualLines(rightBlocks)

            guard leftLines.count >= minLinesPerPane,
                  rightLines.count >= minLinesPerPane else {
                continue
            }

            if looksLikeTableOrKeyValue(leftLines: leftLines, rightLines: rightLines) {
                continue
            }

            chosenSplits.append(splitX)
        }

        return chosenSplits.sorted()
    }

    private static func looksLikeTableOrKeyValue(
        leftLines: [VisualLine],
        rightLines: [VisualLine]
    ) -> Bool {
        let minCount = min(leftLines.count, rightLines.count)
        let maxCount = max(leftLines.count, rightLines.count)
        guard minCount >= 2 else { return false }

        let countSimilarity = Double(minCount) / Double(maxCount)
        guard countSimilarity >= 0.7 else { return false }

        var alignedCount = 0
        for left in leftLines {
            let hasRowMatch = rightLines.contains { right in
                abs(left.averageY - right.averageY) <= sameLineMaxYDiff
            }
            if hasRowMatch {
                alignedCount += 1
            }
        }

        let alignmentRatio = Double(alignedCount) / Double(leftLines.count)
        guard alignmentRatio >= 0.75 else { return false }

        let leftAvgChars = averageCharacterLength(of: leftLines)
        let rightAvgChars = averageCharacterLength(of: rightLines)
        if leftAvgChars >= 28.0 && rightAvgChars >= 28.0 {
            return false
        }

        return true
    }

    private static func averageCharacterLength(of lines: [VisualLine]) -> Double {
        guard !lines.isEmpty else { return 0 }
        let total = lines.reduce(0) { sum, line in
            sum + line.items.reduce(0) { $0 + $1.text.count }
        }
        return Double(total) / Double(lines.count)
    }

    private static func crossesAnySplit(_ block: OCRTextBlock, splits: [Double]) -> Bool {
        splits.contains { splitX in
            block.leftX < splitX && block.rightX > splitX
        }
    }

    private static func assignPaneTags(for panes: [[OCRTextBlock]]) -> [String] {
        switch panes.count {
        case 2:
            let leftMaxX = panes[0].map(\.rightX).max() ?? 0
            let rightMinX = panes[1].map(\.leftX).min() ?? 1000
            if leftMaxX <= 400.0 {
                return ["[Left]", "[Main]"]
            } else if rightMinX >= 600.0 {
                return ["[Main]", "[Right]"]
            } else {
                return ["[Left]", "[Right]"]
            }

        case 3:
            return ["[Left]", "[Main]", "[Right]"]

        default:
            return panes.indices.map { index in
                if index == 0 { return "[Left]" }
                if index == panes.count - 1 { return "[Right]" }
                return "[Main]"
            }
        }
    }

    // MARK: - Line Grouping, Sorting, and Merging

    private struct VisualLine {
        var items: [OCRTextBlock]
        var sumY: Double
        var sumTopY: Double
        var sumBottomY: Double
        var sumHeight: Double

        var averageY: Double { sumY / Double(items.count) }
        var averageTopY: Double { sumTopY / Double(items.count) }
        var averageBottomY: Double { sumBottomY / Double(items.count) }
        var averageHeight: Double { sumHeight / Double(items.count) }

        mutating func append(_ block: OCRTextBlock) {
            items.append(block)
            sumY += block.centerY
            sumTopY += block.topY
            sumBottomY += block.bottomY
            sumHeight += block.height
        }

        func belongsToSameLine(_ block: OCRTextBlock) -> Bool {
            if abs(block.centerY - averageY) <= OCRService.sameLineMaxYDiff {
                return true
            }

            let overlapTop = max(block.topY, averageTopY)
            let overlapBottom = min(block.bottomY, averageBottomY)
            let overlap = overlapBottom - overlapTop
            let minHeight = min(block.height, averageHeight)

            if minHeight > 0, overlap >= minHeight * OCRService.sameLineMinVerticalOverlapRatio {
                return true
            }

            return false
        }
    }

    private static func groupIntoVisualLines(_ blocks: [OCRTextBlock]) -> [VisualLine] {
        guard !blocks.isEmpty else { return [] }

        let ySorted = blocks.sorted { lhs, rhs in
            if lhs.y != rhs.y {
                return lhs.y < rhs.y
            }
            if lhs.centerY != rhs.centerY {
                return lhs.centerY < rhs.centerY
            }
            return lhs.leftX < rhs.leftX
        }

        var lines: [VisualLine] = []

        for block in ySorted {
            if let matchIndex = lines.indices.reversed().first(where: { lines[$0].belongsToSameLine(block) }) {
                lines[matchIndex].append(block)
            } else {
                lines.append(
                    VisualLine(
                        items: [block],
                        sumY: block.centerY,
                        sumTopY: block.topY,
                        sumBottomY: block.bottomY,
                        sumHeight: block.height
                    )
                )
            }
        }

        lines.sort { $0.averageY < $1.averageY }
        return lines
    }

    private static func groupAndMergeLines(
        _ blocks: [OCRTextBlock],
        medianHeight: Double
    ) -> [MergedOCRLine] {
        let lines = groupIntoVisualLines(blocks)

        return lines.compactMap { line in
            let sortedRow = line.items.sorted { lhs, rhs in
                if lhs.leftX != rhs.leftX {
                    return lhs.leftX < rhs.leftX
                }
                if lhs.x != rhs.x {
                    return lhs.x < rhs.x
                }
                return lhs.y < rhs.y
            }

            guard let leftmost = sortedRow.first else { return nil }
            let mergedText = mergeRowText(sortedRow)
            let isHeading = detectHeading(
                line: line,
                mergedText: mergedText,
                medianHeight: medianHeight
            )
            return MergedOCRLine(
                x: leftmost.x,
                y: leftmost.y,
                text: mergedText,
                isHeading: isHeading,
                leftX: leftmost.leftX,
                topY: line.averageTopY,
                bottomY: line.averageBottomY,
                averageHeight: line.averageHeight
            )
        }
    }

    private static func detectHeading(
        line: VisualLine,
        mergedText: String,
        medianHeight: Double
    ) -> Bool {
        guard medianHeight > 0 else { return false }
        guard !mergedText.contains(" | "), mergedText.count >= 2, mergedText.count <= 80 else {
            return false
        }
        return line.averageHeight >= max(16.0, medianHeight * 1.45)
    }

    private static func computeMedianHeight(of blocks: [OCRTextBlock]) -> Double {
        let heights = blocks.map(\.height).filter { $0 > 0 }.sorted()
        guard !heights.isEmpty else { return 0 }
        let mid = heights.count / 2
        if heights.count % 2 == 0 {
            return (heights[mid - 1] + heights[mid]) * 0.5
        }
        return heights[mid]
    }

    private static func mergeRowText(_ sortedRow: [OCRTextBlock]) -> String {
        guard let first = sortedRow.first else { return "" }
        var combined = first.text
        var previous = first

        for current in sortedRow.dropFirst() {
            let horizontalGap = current.leftX - previous.rightX
            let avgHeight = (previous.height + current.height) * 0.5
            let wideGapThreshold = max(35.0, min(80.0, avgHeight * 2.2))

            if horizontalGap >= wideGapThreshold {
                combined += " | "
            } else {
                combined += " "
            }
            combined += current.text
            previous = current
        }

        return combined
    }

    // MARK: - Formatting

    static func filterSections(_ sections: [OCRSection], by sectionFilter: String?) -> [OCRSection] {
        guard let raw = sectionFilter?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty,
              raw != "all" else {
            return sections
        }

        let targetTag: String?
        switch raw {
        case "top": targetTag = "[Top]"
        case "left": targetTag = "[Left]"
        case "main": targetTag = "[Main]"
        case "right": targetTag = "[Right]"
        case "bottom": targetTag = "[Bottom]"
        default: return sections
        }

        guard let targetTag else { return sections }
        let matched = sections.filter { $0.tag == targetTag }
        if !matched.isEmpty {
            return matched
        }

        // For single-pane windows (tag == nil), treat the entire content as "main".
        if raw == "main" {
            let untagged = sections.filter { $0.tag == nil }
            if !untagged.isEmpty {
                return untagged
            }
        }
        return []
    }

    static func formatOutput(
        header: OCRMetadataHeader,
        sections: [OCRSection],
        includeCoords: Bool = false
    ) -> String {
        var outputLines: [String] = [header.formattedLine]

        for (index, section) in sections.enumerated() {
            if let tag = section.tag {
                if index > 0 {
                    outputLines.append("")
                }
                outputLines.append(tag)
            }

            let allowParagraphElision = (section.tag == nil || section.tag == "[Main]")
            var previousLine: MergedOCRLine?

            for line in section.lines {
                let prefix = line.isHeading ? "# " : ""
                let shouldOmitCoord = !includeCoords
                    || (allowParagraphElision
                        && (previousLine.map { isParagraphContinuation(curr: line, prev: $0) } ?? false))

                if shouldOmitCoord {
                    outputLines.append("\(prefix)\(line.text)")
                } else {
                    outputLines.append("[\(line.x),\(line.y)] \(prefix)\(line.text)")
                }
                previousLine = line
            }
        }

        return outputLines.joined(separator: "\n")
    }

    /// Returns true when `curr` is a wrapped continuation of a prose paragraph started by `prev`.
    /// Preserves coordinates on headings, tables, short UI labels/buttons, and new paragraphs.
    private static func isParagraphContinuation(curr: MergedOCRLine, prev: MergedOCRLine) -> Bool {
        guard !prev.isHeading, !curr.isHeading else { return false }
        guard !prev.text.contains(" | "), !curr.text.contains(" | ") else { return false }
        guard prev.text.count >= 18 else { return false }
        guard abs(curr.leftX - prev.leftX) <= 15.0 else { return false }

        let avgHeight = max(1.0, (prev.averageHeight + curr.averageHeight) * 0.5)
        let verticalGap = curr.topY - prev.bottomY
        return verticalGap >= -avgHeight * 0.5 && verticalGap <= max(14.0, avgHeight * 1.4)
    }

    static func sanitizeHeader(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func clampToThousand(_ value: Int) -> Int {
        min(1000, max(0, value))
    }
}
