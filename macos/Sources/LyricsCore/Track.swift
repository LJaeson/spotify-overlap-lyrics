import Foundation

/// A track as reported by the Spotify desktop app.
public struct Track: Hashable, Sendable, Codable {
    /// Spotify URI, e.g. `spotify:track:4uLU6hMCjMI75M1A2tKUQC`.
    public let uri: String
    public let title: String
    public let artist: String
    public let album: String
    public let durationMs: Int
    /// Album cover URL on Spotify's CDN, or empty when Spotify doesn't provide one.
    public let artworkURL: String

    public init(uri: String, title: String, artist: String, album: String, durationMs: Int, artworkURL: String = "") {
        self.uri = uri
        self.title = title
        self.artist = artist
        self.album = album
        self.durationMs = durationMs
        self.artworkURL = artworkURL
    }

    public var item: SpotifyItem { SpotifyItem(uri: uri) }

    public var durationSeconds: Double { Double(durationMs) / 1000 }

    /// Spotify's AppleScript dictionary says `duration` is in seconds, but the app
    /// actually returns milliseconds. Accept either so a future fix doesn't break us.
    public static func durationMs(fromScriptValue value: Int) -> Int {
        guard value > 0 else { return 0 }
        return value < 20_000 ? value * 1000 : value
    }
}

/// What kind of item a Spotify URI points at.
public enum SpotifyItem: Equatable, Sendable {
    case track(id: String)
    case localFile(uri: String)
    case episode(id: String)
    case ad
    case unknown(String)

    public init(uri: String) {
        let parts = uri.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts[0] == "spotify" else {
            self = .unknown(uri)
            return
        }
        switch parts[1] {
        case "track": self = .track(id: String(parts[2]))
        case "local": self = .localFile(uri: uri)
        case "episode": self = .episode(id: String(parts[2]))
        case "ad": self = .ad
        default: self = .unknown(uri)
        }
    }

    /// Key used to cache lyrics, or nil for items that never have lyrics.
    public var lyricsKey: String? {
        switch self {
        case .track(let id): id
        case .localFile(let uri): uri
        case .episode, .ad, .unknown: nil
        }
    }
}
