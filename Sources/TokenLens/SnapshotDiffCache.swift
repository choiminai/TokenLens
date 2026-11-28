import CoreGraphics
import Foundation

enum SnapshotKey: Hashable, Sendable {
    case window(CGWindowID)
    case fullScreen(String)
}

/// In-memory per-window/display OCR snapshot cache for token-saving multi-turn MCP Diff mode.
/// Cleared automatically when the MCP server process terminates.
final class SnapshotDiffCache: @unchecked Sendable {
    private static let maxCachedKeys = 50
    private static let fullFallbackChangeThreshold = 0.5

    private let lock = NSLock()
    private var snapshots: [SnapshotKey: [MergedOCRLine]] = [:]
    private var accessOrder: [SnapshotKey] = []

    /// Updates the cached snapshot for `key` and returns either:
    /// - Full OCR output (when `diffRequested == false`, no prior snapshot exists, or >50% of lines changed), or
    /// - Compact +/- diff output (scroll-safe text comparison with latest [x, y] coordinates).
    func formatOutput(
        for key: SnapshotKey,
        header: OCRMetadataHeader,
        ocr: OCRResult,
        diffRequested: Bool
    ) -> String {
        let currentLines = ocr.sections.flatMap(\.lines)

        let previousLines: [MergedOCRLine]? = lock.withLock {
            let prev = snapshots[key]
            snapshots[key] = currentLines
            touchKeyLocked(key)
            return prev
        }

        guard diffRequested, let previousLines else {
            return ocr.formattedText
        }

        return computeDiffOutput(
            header: header,
            previous: previousLines,
            current: currentLines,
            fullFallback: ocr.formattedText
        )
    }

    private func computeDiffOutput(
        header: OCRMetadataHeader,
        previous: [MergedOCRLine],
        current: [MergedOCRLine],
        fullFallback: String
    ) -> String {
        let prevTexts = previous.map(\.text)
        let currTexts = current.map(\.text)
        let diff = currTexts.difference(from: prevTexts)

        if diff.insertions.isEmpty && diff.removals.isEmpty {
            return makeDiffHeader(from: header.formattedLine, suffix: "Diff: no changes")
        }

        let changedCount = diff.insertions.count + diff.removals.count
        let baseline = max(1, max(previous.count, current.count))
        if Double(changedCount) / Double(baseline) > Self.fullFallbackChangeThreshold {
            return fullFallback
        }

        struct DiffEntry {
            let symbol: String
            let line: MergedOCRLine
            let sortOrder: Int // 0 for removal, 1 for insertion on equal Y
        }

        var entries: [DiffEntry] = []
        entries.reserveCapacity(changedCount)

        for change in diff {
            switch change {
            case let .remove(offset, _, _):
                if offset < previous.count {
                    entries.append(DiffEntry(symbol: "-", line: previous[offset], sortOrder: 0))
                }
            case let .insert(offset, _, _):
                if offset < current.count {
                    entries.append(DiffEntry(symbol: "+", line: current[offset], sortOrder: 1))
                }
            }
        }

        entries.sort { lhs, rhs in
            if lhs.line.y != rhs.line.y {
                return lhs.line.y < rhs.line.y
            }
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.line.x < rhs.line.x
        }

        let summary = "Diff: +\(diff.insertions.count) / -\(diff.removals.count) lines"
        var lines: [String] = [makeDiffHeader(from: header.formattedLine, suffix: summary)]
        lines.reserveCapacity(entries.count + 1)

        for entry in entries {
            let headingPrefix = entry.line.isHeading ? "# " : ""
            lines.append("\(entry.symbol) [\(entry.line.x), \(entry.line.y)] \(headingPrefix)\(entry.line.text)")
        }

        return lines.joined(separator: "\n")
    }

    private func makeDiffHeader(from baseHeader: String, suffix: String) -> String {
        if baseHeader.hasSuffix("]") {
            return String(baseHeader.dropLast()) + " | \(suffix)]"
        }
        return "\(baseHeader) [\(suffix)]"
    }

    private func touchKeyLocked(_ key: SnapshotKey) {
        if let idx = accessOrder.firstIndex(of: key) {
            accessOrder.remove(at: idx)
        }
        accessOrder.append(key)

        while accessOrder.count > Self.maxCachedKeys {
            let evicted = accessOrder.removeFirst()
            snapshots.removeValue(forKey: evicted)
        }
    }
}
