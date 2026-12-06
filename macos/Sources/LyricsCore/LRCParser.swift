import Foundation

/// Parses LRC lyrics: `[mm:ss.xx]text` lines, with optional metadata tags such as
/// `[ar:Artist]` and `[offset:+250]`, repeated timestamps (`[00:10.00][00:42.00]Chorus`)
/// and enhanced-LRC word timestamps (`<00:10.50>word`), which are dropped.
public enum LRCParser {
    public static func parse(_ text: String) -> [LyricLine] {
        var offsetMs = 0
        var timed: [(order: Int, startMs: Int, text: String)] = []

        for rawLine in text.components(separatedBy: .newlines) {
            var rest = Substring(rawLine.trimmingCharacters(in: .whitespaces))
            var stamps: [Int] = []

            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let ms = timestamp(tag) {
                    stamps.append(ms)
                } else if let value = metadataValue(tag, key: "offset"), let offset = Int(value) {
                    offsetMs = offset
                }
                rest = rest[rest.index(after: close)...]
            }

            guard !stamps.isEmpty else { continue }
            let lyric = stripWordTimestamps(rest)
            for stamp in stamps {
                timed.append((timed.count, stamp, lyric))
            }
        }

        // Per the LRC convention, a positive offset makes lyrics appear sooner.
        return timed
            .sorted { ($0.startMs, $0.order) < ($1.startMs, $1.order) }
            .map { LyricLine(startMs: max(0, $0.startMs - offsetMs), text: $0.text) }
    }

    /// Parses `mm:ss`, `mm:ss.x`, `mm:ss.xx`, `mm:ss.xxx` or `mm:ss:xx` into milliseconds.
    static func timestamp(_ tag: Substring) -> Int? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              isDigits(parts[0]), let minutes = Int(parts[0]) else { return nil }

        var secondsPart = parts[1]
        var fraction: Substring = ""
        if parts.count == 3 {
            fraction = parts[2]
        } else if let dot = secondsPart.firstIndex(of: ".") {
            fraction = secondsPart[secondsPart.index(after: dot)...]
            secondsPart = secondsPart[..<dot]
        }
        guard isDigits(secondsPart), let seconds = Int(secondsPart) else { return nil }

        var fractionMs = 0
        if !fraction.isEmpty {
            guard isDigits(fraction) else { return nil }
            fractionMs = Int(((Double("0." + fraction) ?? 0) * 1000).rounded())
        }
        return (minutes * 60 + seconds) * 1000 + fractionMs
    }

    private static func isDigits(_ s: Substring) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func metadataValue(_ tag: Substring, key: String) -> String? {
        let prefix = key + ":"
        guard tag.lowercased().hasPrefix(prefix) else { return nil }
        return tag.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
    }

    /// Removes enhanced-LRC `<mm:ss.xx>` word timings and tidies the spacing left behind.
    private static func stripWordTimestamps(_ text: Substring) -> String {
        var result = ""
        var rest = text
        while let open = rest.firstIndex(of: "<") {
            result += rest[..<open]
            guard let close = rest[open...].firstIndex(of: ">") else { break }
            let inner = rest[rest.index(after: open)..<close]
            if timestamp(inner) == nil {
                result += rest[open...close]
            }
            rest = rest[rest.index(after: close)...]
        }
        result += rest
        return result
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
    }
}
