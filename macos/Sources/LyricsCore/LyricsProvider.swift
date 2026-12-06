import Foundation

/// A source of lyrics. Add more (e.g. for songs LRCLIB doesn't have) by conforming
/// to this and listing them in `LyricsService`.
public protocol LyricsProvider: Sendable {
    var name: String { get }
    /// Returns nil when this provider has no lyrics for the track.
    /// Throws for network or server failures, so callers can tell "missing" from "offline".
    func lyrics(for track: Track) async throws -> Lyrics?
}

/// Injected HTTP transport, so providers can be tested without the network.
public typealias HTTPFetch = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

public enum HTTP {
    public static let live: HTTPFetch = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

public enum LyricsError: Error, Equatable, LocalizedError {
    case http(status: Int)

    public var errorDescription: String? {
        switch self {
        case .http(let status): "The lyrics server returned HTTP \(status)."
        }
    }
}
