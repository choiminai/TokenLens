import CoreGraphics
import Foundation

enum SnapshotKey: Hashable, Sendable {
    case window(CGWindowID, section: String)
    case fullScreen(String, section: String)
}

/// In-memory per-window/display OCR snapshot cache for token-saving multi-turn MCP Diff mode.
/// Includes OCR flicker suppression (ignoring 1-2 char/whitespace jitter while strictly preserving digit changes).
final class SnapshotDiffCache: @unchecked Sendable {
    private static let maxCachedKeys = 50
    private static let fullFallbackChangeThreshold = 0.5
    private static let flickerMaxYDiff = 15
    private static let flickerMaxEditDistance = 2
    private static let flickerMinSimilarity = 0.85

    private let lock = NSLock()
    private var snapshots: [SnapshotKey: [MergedOCRLine]] = [:]
    private var accessOrder: [SnapshotKey] = []

    /// Updates the cached snapshot for `key` and returns either:
    /// - Full OCR output (when `diffRequested == false`, no prior snapshot exists, or >50% of lines changed), or
    /// - Compact +/- diff output (scroll-safe + OCR flicker-filtered).
    func formatOutput(
        for key: SnapshotKey,
        header: OCRMetadataHeader,
        sections: [OCRSection],
        diffRequested: Bool,
        includeCoords: Bool
    ) -> String {
        let currentLines = sections.flatMap(\.lines)
        let fullFormatted = OCRService.formatOutput(
            header: header,
            sections: sections,
            includeCoords: includeCoords
        )

        let previousLines: [MergedOCRLine]? = lock.withLock {
            let prev = snapshots[key]
            snapshots[key] = currentLines
            touchKeyLocked(key)
            return prev
        }

        guard diffRequested, let previousLines else {
            return fullFormatted
        }

        return computeDiffOutput(
            header: header,
            previous: previousLines,
            current: currentLines,
            fullFallback: fullFormatted,
            includeCoords: includeCoords
        )
    }

    private func computeDiffOutput(
        header: OCRMetadataHeader,
        previous: [MergedOCRLine],
        current: [MergedOCRLine],
        fullFallback: String,
        includeCoords: Bool
    ) -> String {
        let prevKeys = previous.map { Self.normalizeForComparison($0.text) }
        let currKeys = current.map { Self.normalizeForComparison($0.text) }
        let diff = currKeys.difference(from: prevKeys)

        if diff.insertions.isEmpty && diff.removals.isEmpty {
            return makeDiffHeader(from: header.formattedLine, suffix: "Diff: no changes")
        }

        var removedLines: [MergedOCRLine] = []
        var insertedLines: [MergedOCRLine] = []

        for change in diff {
            switch change {
            case let .remove(offset, _, _):
                if offset < previous.count {
                    removedLines.append(previous[offset])
                }
            case let .insert(offset, _, _):
                if offset < current.count {
                    insertedLines.append(current[offset])
                }
            }
        }

        // Suppress minor 1-2 char OCR flicker at the same vertical position (never ignoring digit changes).
        let (filteredRemoved, filteredInserted) = filterOCRFlicker(
            removed: removedLines,
            inserted: insertedLines
        )

        if filteredRemoved.isEmpty && filteredInserted.isEmpty {
            return makeDiffHeader(from: header.formattedLine, suffix: "Diff: no changes")
        }

        let changedCount = filteredRemoved.count + filteredInserted.count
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
        for line in filteredRemoved {
            entries.append(DiffEntry(symbol: "-", line: line, sortOrder: 0))
        }
        for line in filteredInserted {
            entries.append(DiffEntry(symbol: "+", line: line, sortOrder: 1))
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

        let summary = "Diff: +\(filteredInserted.count) / -\(filteredRemoved.count) lines"
        var lines: [String] = [makeDiffHeader(from: header.formattedLine, suffix: summary)]
        lines.reserveCapacity(entries.count + 1)

        for entry in entries {
            let headingPrefix = entry.line.isHeading ? "# " : ""
            if includeCoords {
                lines.append("\(entry.symbol) [\(entry.line.x),\(entry.line.y)] \(headingPrefix)\(entry.line.text)")
            } else {
                lines.append("\(entry.symbol) \(headingPrefix)\(entry.line.text)")
            }
        }

        return lines.joined(separator: "\n")
    }

    private func filterOCRFlicker(
        removed: [MergedOCRLine],
        inserted: [MergedOCRLine]
    ) -> (removed: [MergedOCRLine], inserted: [MergedOCRLine]) {
        guard !removed.isEmpty, !inserted.isEmpty else {
            return (removed, inserted)
        }

        var matchedRemovedIndices = Set<Int>()
        var matchedInsertedIndices = Set<Int>()

        for (rIdx, rLine) in removed.enumerated() {
            let rNorm = Self.normalizeForComparison(rLine.text)
            guard rNorm.count >= 4 else { continue }
            let rDigits = Self.extractDigits(rLine.text)

            var bestMatchIdx: Int?
            var bestDistance = Int.max

            for (iIdx, iLine) in inserted.enumerated() where !matchedInsertedIndices.contains(iIdx) {
                guard abs(rLine.y - iLine.y) <= Self.flickerMaxYDiff else { continue }
                // Strictly preserve any numeric change (e.g., 100 -> 101, error counts, timestamps)
                guard rDigits == Self.extractDigits(iLine.text) else { continue }

                let iNorm = Self.normalizeForComparison(iLine.text)
                let maxLen = max(rNorm.count, iNorm.count)
                guard maxLen >= 4, abs(rNorm.count - iNorm.count) <= Self.flickerMaxEditDistance else {
                    continue
                }

                let dist = Self.levenshteinDistance(rNorm, iNorm, maxThreshold: Self.flickerMaxEditDistance)
                guard dist <= Self.flickerMaxEditDistance else { continue }

                let similarity = 1.0 - (Double(dist) / Double(maxLen))
                if similarity >= Self.flickerMinSimilarity && dist < bestDistance {
                    bestDistance = dist
                    bestMatchIdx = iIdx
                }
            }

            if let matchIdx = bestMatchIdx {
                matchedRemovedIndices.insert(rIdx)
                matchedInsertedIndices.insert(matchIdx)
            }
        }

        let remainingRemoved = removed.enumerated().compactMap { matchedRemovedIndices.contains($0.offset) ? nil : $0.element }
        let remainingInserted = inserted.enumerated().compactMap { matchedInsertedIndices.contains($0.offset) ? nil : $0.element }
        return (remainingRemoved, remainingInserted)
    }

    /// Normalizes whitespace so trivial OCR spacing jitter (e.g. "(1, 668" vs "( 1,668") is ignored.
    private static func normalizeForComparison(_ text: String) -> String {
        text.unicodeScalars
            .filter { !CharacterSet.whitespacesAndNewlines.contains($0) }
            .map(String.init)
            .joined()
    }

    private static func extractDigits(_ text: String) -> String {
        String(text.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) })
    }

    private static func levenshteinDistance(_ a: String, _ b: String, maxThreshold: Int) -> Int {
        let aChars = Array(a)
        let bChars = Array(b)
        let n = aChars.count
        let m = bChars.count

        if abs(n - m) > maxThreshold { return maxThreshold + 1 }
        if n == 0 { return m }
        if m == 0 { return n }

        var prev = Array(0...m)
        var curr = Array(repeating: 0, count: m + 1)

        for i in 1...n {
            curr[0] = i
            var rowMin = curr[0]
            for j in 1...m {
                let cost = (aChars[i - 1] == bChars[j - 1]) ? 0 : 1
                curr[j] = min(
                    prev[j] + 1,
                    curr[j - 1] + 1,
                    prev[j - 1] + cost
                )
                if curr[j] < rowMin {
                    rowMin = curr[j]
                }
            }
            if rowMin > maxThreshold {
                return maxThreshold + 1
            }
            swap(&prev, &curr)
        }

        return prev[m]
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
