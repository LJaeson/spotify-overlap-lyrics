import Foundation

/// Lyrics from LRCLIB (https://lrclib.net): free, no API key, community-maintained.
/// Tries an exact lookup first, then falls back to a search with a cleaned-up title.
public struct LRCLibProvider: LyricsProvider {
    public let name = "LRCLIB"

    private let fetch: HTTPFetch
    private let baseURL: URL
    private let userAgent: String

    /// LRCLIB asks clients to identify themselves in the User-Agent. You can append
    /// your project's homepage, e.g. "LyricsOverlay/0.2.0 (+https://github.com/you/repo)".
    public init(
        fetch: @escaping HTTPFetch = HTTP.live,
        baseURL: URL = URL(string: "https://lrclib.net/api")!,
        userAgent: String = "LyricsOverlay/0.2.0"
    ) {
        self.fetch = fetch
        self.baseURL = baseURL
        self.userAgent = userAgent
    }

    struct Record: Decodable, Sendable {
        let id: Int
        let trackName: String
        let artistName: String
        let albumName: String?
        let duration: Double?
        let instrumental: Bool
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    public func lyrics(for track: Track) async throws -> Lyrics? {
        let exact = try await exactMatch(for: track).flatMap(Self.convert)
        if let exact, exact.kind != .unsynced { return exact }

        // The exact entry is missing or text-only: look for a synced copy under
        // a cleaner title before settling.
        let searched = try await searchMatch(for: track).flatMap(Self.convert)
        if let searched, searched.kind != .unsynced { return searched }
        return exact ?? searched
    }

    // MARK: - Requests

    private func exactMatch(for track: Track) async throws -> Record? {
        let url = makeURL(path: "get", query: [
            "track_name": track.title,
            "artist_name": TrackMatching.primaryArtist(track.artist),
            "album_name": track.album,
            "duration": String(Int(track.durationSeconds.rounded())),
        ])
        let (data, response) = try await fetch(makeRequest(url))
        if response.statusCode == 404 { return nil }
        guard (200..<300).contains(response.statusCode) else { throw LyricsError.http(status: response.statusCode) }
        return try JSONDecoder().decode(Record.self, from: data)
    }

    private func searchMatch(for track: Track) async throws -> Record? {
        let url = makeURL(path: "search", query: [
            "track_name": TrackMatching.searchTitle(track.title),
            "artist_name": TrackMatching.primaryArtist(track.artist),
        ])
        let (data, response) = try await fetch(makeRequest(url))
        if response.statusCode == 404 { return nil }
        guard (200..<300).contains(response.statusCode) else { throw LyricsError.http(status: response.statusCode) }
        let records = try JSONDecoder().decode([Record].self, from: data)
        return Self.bestMatch(records, for: track)
    }

    private func makeURL(path: String, query: [String: String]) -> URL {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents leaves "+" alone, but servers read it as a space ("1+1" → "1 1").
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    private func makeRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    // MARK: - Matching

    /// Picks the search result most likely to be this recording: same artist,
    /// duration within a few seconds, preferring synced lyrics.
    static func bestMatch(_ records: [Record], for track: Track, maxDurationDelta: Double = 5) -> Record? {
        let scored = records.compactMap { record -> (Record, Double)? in
            guard TrackMatching.artistsMatch(track.artist, record.artistName) else { return nil }
            var score = 0.0
            if let duration = record.duration, track.durationMs > 0 {
                let delta = abs(duration - track.durationSeconds)
                guard delta <= maxDurationDelta else { return nil }
                score -= delta * 5
            }
            if record.syncedLyrics?.isEmpty == false {
                score += 100
            } else if record.instrumental {
                score += 90
            } else if record.plainLyrics?.isEmpty != false {
                return nil
            }
            if let album = record.albumName, TrackMatching.fold(album) == TrackMatching.fold(track.album) {
                score += 10
            }
            return (record, score)
        }
        return scored.max { $0.1 < $1.1 }?.0
    }

    static func convert(_ record: Record) -> Lyrics? {
        if record.instrumental {
            return Lyrics(kind: .instrumental, lines: [], source: "LRCLIB")
        }
        if let synced = record.syncedLyrics {
            let lines = LRCParser.parse(synced)
            if !lines.isEmpty { return Lyrics(kind: .synced, lines: lines, source: "LRCLIB") }
        }
        if let plain = record.plainLyrics, !plain.isEmpty {
            let lines = plain.components(separatedBy: .newlines).map { LyricLine(startMs: 0, text: $0) }
            return Lyrics(kind: .unsynced, lines: lines, source: "LRCLIB")
        }
        return nil
    }
}
