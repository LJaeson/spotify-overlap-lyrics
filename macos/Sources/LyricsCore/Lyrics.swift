import Foundation

public struct LyricLine: Hashable, Sendable, Codable {
    public let startMs: Int
    /// Empty for instrumental breaks.
    public let text: String

    public init(startMs: Int, text: String) {
        self.startMs = startMs
        self.text = text
    }
}

public struct Lyrics: Hashable, Sendable, Codable {
    public enum Kind: String, Sendable, Codable {
        /// Every line has a start time.
        case synced
        /// Text only; `startMs` is 0 for every line.
        case unsynced
        /// The track has no vocals.
        case instrumental
    }

    public let kind: Kind
    public let lines: [LyricLine]
    /// Name of the provider these came from, e.g. "LRCLIB".
    public let source: String

    public init(kind: Kind, lines: [LyricLine], source: String) {
        self.kind = kind
        self.lines = lines
        self.source = source
    }

    /// Index of the line being sung at `positionMs`, or nil before the first line
    /// (and always nil for lyrics that aren't synced).
    public func lineIndex(at positionMs: Double) -> Int? {
        guard kind == .synced, !lines.isEmpty else { return nil }
        // Binary search for the first line that starts after `positionMs`.
        var low = 0
        var high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if Double(lines[mid].startMs) <= positionMs {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low == 0 ? nil : low - 1
    }
}
