import Foundation

/// Helpers for matching Spotify's metadata against lyrics databases, which often
/// store plainer titles and a single artist.
public enum TrackMatching {
    private static let decorationKeywords = [
        "feat", "ft.", "with ", "remaster", "version", "edit", "live", "mix", "mono", "stereo", "deluxe", "bonus",
    ]

    /// Strips decorations Spotify adds to titles: "Song - Remastered 2011",
    /// "Song (feat. X)", "Song [Radio Edit]". Plain parentheticals like
    /// "(Interlude)" are kept because they're usually part of the real title.
    public static func searchTitle(_ title: String) -> String {
        var result = title
        if let dash = result.range(of: " - ") {
            result = String(result[..<dash.lowerBound])
        }
        result = removeBrackets(from: result) { inner in
            let lowered = inner.lowercased()
            return decorationKeywords.contains { lowered.contains($0) }
        }
        let trimmed = result.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? title : trimmed
    }

    /// "Artist A, Artist B" → "Artist A".
    public static func primaryArtist(_ artist: String) -> String {
        artist.components(separatedBy: ", ").first ?? artist
    }

    /// Case- and accent-insensitive comparison key.
    public static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }

    public static func artistsMatch(_ spotifyArtist: String, _ candidate: String) -> Bool {
        let a = fold(primaryArtist(spotifyArtist))
        let b = fold(candidate)
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a.contains(b) || b.contains(a)
    }

    private static func removeBrackets(from text: String, where shouldRemove: (Substring) -> Bool) -> String {
        var result = ""
        var rest = Substring(text)
        while let open = rest.firstIndex(where: { $0 == "(" || $0 == "[" }) {
            let closer: Character = rest[open] == "(" ? ")" : "]"
            guard let close = rest[open...].firstIndex(of: closer) else { break }
            result += rest[..<open]
            let inner = rest[rest.index(after: open)..<close]
            if !shouldRemove(inner) {
                result += rest[open...close]
            }
            rest = rest[rest.index(after: close)...]
        }
        result += rest
        return result.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }
}
