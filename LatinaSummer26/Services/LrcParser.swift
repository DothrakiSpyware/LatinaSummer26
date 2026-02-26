import Foundation

// MARK: - LRC Parser
// Converts raw LRC text from lrclib.net into [LyricLine] with Spanish text only.
// LRC format lines look like:  [mm:ss.xx] lyric text here
// We also handle [mm:ss.xxx] (three-decimal) and malformed lines gracefully.

struct LrcParser {

    // Returns lines sorted by startMs, empty-text lines discarded.
    static func parse(_ lrcString: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let rawLines = lrcString.components(separatedBy: .newlines)

        for raw in rawLines {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("[") else { continue }

            // A line can have multiple timestamps: [00:12.34][00:45.67] shared lyric
            // Find every [timestamp] group before the text
            var remainder = trimmed
            var timestamps: [Int] = []

            while remainder.hasPrefix("[") {
                guard let closeBracket = remainder.firstIndex(of: "]") else { break }
                let tagContent = String(remainder[remainder.index(after: remainder.startIndex)..<closeBracket])
                remainder = String(remainder[remainder.index(after: closeBracket)...])

                if let ms = parseTimestamp(tagContent) {
                    timestamps.append(ms)
                }
                // non-timestamp tags like [ar:...] will fail parseTimestamp and be skipped
            }

            let text = remainder.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, !timestamps.isEmpty else { continue }

            for ms in timestamps {
                lines.append(LyricLine(startMs: ms, spanish: text))
            }
        }

        return lines.sorted { $0.startMs < $1.startMs }
    }

    // MARK: - Private helpers

    /// Parses "mm:ss.xx" or "mm:ss.xxx" → milliseconds, returns nil for metadata tags.
    private static func parseTimestamp(_ tag: String) -> Int? {
        // Expect format: mm:ss.centiseconds  or  mm:ss.milliseconds
        let parts = tag.split(separator: ":", maxSplits: 1)
        guard parts.count == 2,
              let minutes = Int(parts[0]) else { return nil }

        let secParts = parts[1].split(separator: ".", maxSplits: 1)
        guard secParts.count == 2,
              let seconds = Int(secParts[0]) else { return nil }

        let fracString = String(secParts[1])
        let fracMs: Int
        switch fracString.count {
        case 2:  // centiseconds  → multiply by 10
            fracMs = (Int(fracString) ?? 0) * 10
        case 3:  // milliseconds  → direct
            fracMs = Int(fracString) ?? 0
        default:
            // 1 digit or unexpected: treat as tenths
            fracMs = (Int(fracString) ?? 0) * 100
        }

        return minutes * 60_000 + seconds * 1_000 + fracMs
    }
}
