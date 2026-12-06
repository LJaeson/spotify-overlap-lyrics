import Foundation
import Testing
@testable import LyricsCore

private let bohemian = Track(
    uri: "spotify:track:7tFiyTwD0nx5a1eklYtX2J",
    title: "Bohemian Rhapsody - Remastered 2011",
    artist: "Queen",
    album: "A Night At The Opera (2011 Remaster)",
    durationMs: 354_320
)

/// Records requests and answers them from a routing closure.
private final class StubServer: @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    private let route: @Sendable (URL) -> (Int, String)

    init(route: @escaping @Sendable (URL) -> (Int, String)) {
        self.route = route
    }

    var requests: [URLRequest] { lock.withLock { _requests } }

    var fetch: HTTPFetch {
        { [self] request in
            lock.withLock { _requests.append(request) }
            let (status, body) = route(request.url!)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }
    }
}

private func record(synced: String? = "[00:01.00]Is this the real life?", plain: String? = "Is this the real life?",
                    instrumental: Bool = false, duration: Double = 354, album: String = "A Night at the Opera",
                    artist: String = "Queen") -> String {
    func json(_ s: String?) -> String {
        guard let s else { return "null" }
        let data = try! JSONEncoder().encode(s)
        return String(decoding: data, as: UTF8.self)
    }
    return """
    {"id":1,"trackName":"Bohemian Rhapsody","artistName":\(json(artist)),"albumName":\(json(album)),
     "duration":\(duration),"instrumental":\(instrumental),"plainLyrics":\(json(plain)),"syncedLyrics":\(json(synced))}
    """
}

struct TrackMatchingTests {
    @Test(arguments: zip(
        ["Bohemian Rhapsody - Remastered 2011", "Song (feat. Someone)", "Song [Radio Edit]", "Song (Interlude)", "Live Forever", "(Untitled)"],
        ["Bohemian Rhapsody", "Song", "Song", "Song (Interlude)", "Live Forever", "(Untitled)"]
    ))
    func searchTitle(input: String, expected: String) {
        #expect(TrackMatching.searchTitle(input) == expected)
    }

    @Test func artistMatchingIgnoresCaseAccentsAndFeatures() {
        #expect(TrackMatching.artistsMatch("Beyoncé, JAY-Z", "beyonce"))
        #expect(TrackMatching.artistsMatch("Queen", "Queen & David Bowie"))
        #expect(!TrackMatching.artistsMatch("Queen", "Muse"))
    }
}

struct LRCLibProviderTests {
    @Test func exactMatchReturnsSyncedLyrics() async throws {
        let server = StubServer { url in url.path.hasSuffix("/get") ? (200, record()) : (404, "") }
        let provider = LRCLibProvider(fetch: server.fetch, userAgent: "Test/1.0")

        let lyrics = try #require(try await provider.lyrics(for: bohemian))
        #expect(lyrics.kind == .synced)
        #expect(lyrics.lines == [LyricLine(startMs: 1000, text: "Is this the real life?")])

        let request = try #require(server.requests.first)
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(query.contains(URLQueryItem(name: "duration", value: "354")))
        #expect(query.contains(URLQueryItem(name: "track_name", value: bohemian.title)))
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Test/1.0")
        #expect(server.requests.count == 1)
    }

    @Test func fallsBackToSearchWithCleanTitle() async throws {
        let results = "[\(record(synced: nil)), \(record(duration: 400)), \(record(artist: "Muse")), \(record())]"
        let server = StubServer { url in url.path.hasSuffix("/search") ? (200, results) : (404, "") }
        let provider = LRCLibProvider(fetch: server.fetch)

        let lyrics = try #require(try await provider.lyrics(for: bohemian))
        #expect(lyrics.kind == .synced)

        let search = try #require(server.requests.last?.url)
        let query = URLComponents(url: search, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(query.contains(URLQueryItem(name: "track_name", value: "Bohemian Rhapsody")))
    }

    @Test func prefersSyncedSearchResultOverUnsyncedExactMatch() async throws {
        let server = StubServer { url in
            url.path.hasSuffix("/get") ? (200, record(synced: nil)) : (200, "[\(record())]")
        }
        let lyrics = try #require(try await LRCLibProvider(fetch: server.fetch).lyrics(for: bohemian))
        #expect(lyrics.kind == .synced)
    }

    @Test func instrumentalTracks() async throws {
        let server = StubServer { _ in (200, record(synced: nil, plain: nil, instrumental: true)) }
        let lyrics = try #require(try await LRCLibProvider(fetch: server.fetch).lyrics(for: bohemian))
        #expect(lyrics.kind == .instrumental)
    }

    @Test func returnsNilWhenNothingMatches() async throws {
        let server = StubServer { url in url.path.hasSuffix("/search") ? (200, "[]") : (404, "") }
        #expect(try await LRCLibProvider(fetch: server.fetch).lyrics(for: bohemian) == nil)
    }

    @Test func throwsOnServerErrors() async {
        let server = StubServer { _ in (503, "") }
        await #expect(throws: LyricsError.http(status: 503)) {
            try await LRCLibProvider(fetch: server.fetch).lyrics(for: bohemian)
        }
    }

    @Test func encodesPlusSigns() async throws {
        let server = StubServer { _ in (404, "") }
        let track = Track(uri: "spotify:track:x", title: "1+1", artist: "Beyoncé", album: "4", durationMs: 273_000)
        _ = try await LRCLibProvider(fetch: server.fetch).lyrics(for: track)
        #expect(server.requests.first?.url?.absoluteString.contains("1%2B1") == true)
    }
}

/// Provider stub with a call counter.
private final class FakeProvider: LyricsProvider, @unchecked Sendable {
    let name = "Fake"
    private let lock = NSLock()
    private var _calls = 0
    private let result: @Sendable () throws -> Lyrics?

    init(_ result: @escaping @Sendable () throws -> Lyrics?) {
        self.result = result
    }

    var calls: Int { lock.withLock { _calls } }

    func lyrics(for track: Track) async throws -> Lyrics? {
        lock.withLock { _calls += 1 }
        return try result()
    }
}

struct LyricsServiceTests {
    let synced = Lyrics(kind: .synced, lines: [LyricLine(startMs: 0, text: "hi")], source: "Fake")
    let unsynced = Lyrics(kind: .unsynced, lines: [LyricLine(startMs: 0, text: "hi")], source: "Fake")

    private func makeCache() -> (LyricsCache, URL) {
        let dir = FileManager.default.temporaryDirectory.appending(path: "lyrics-tests-\(UUID().uuidString)")
        return (LyricsCache(directory: dir), dir)
    }

    @Test func cachesResultsOnDisk() async throws {
        let (cache, dir) = makeCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        let synced = synced
        let provider = FakeProvider { synced }
        let service = LyricsService(providers: [provider], cache: cache)

        #expect(try await service.lyrics(for: bohemian) == synced)
        #expect(try await service.lyrics(for: bohemian) == synced)
        #expect(provider.calls == 1)

        // A fresh cache instance (next launch) reads it back from disk.
        let reloaded = LyricsCache(directory: dir)
        #expect(await reloaded.lyrics(for: "7tFiyTwD0nx5a1eklYtX2J") == synced)
    }

    @Test func prefersSyncedFromLaterProviderOverUnsynced() async throws {
        let (cache, dir) = makeCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (synced, unsynced) = (synced, unsynced)
        let service = LyricsService(providers: [FakeProvider { unsynced }, FakeProvider { synced }], cache: cache)
        #expect(try await service.lyrics(for: bohemian) == synced)
    }

    @Test func unsyncedFallbackIsNotPersisted() async throws {
        let (cache, dir) = makeCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        let unsynced = unsynced
        let service = LyricsService(providers: [FakeProvider { unsynced }], cache: cache)
        #expect(try await service.lyrics(for: bohemian) == unsynced)
        #expect(await LyricsCache(directory: dir).lyrics(for: "7tFiyTwD0nx5a1eklYtX2J") == nil)
    }

    @Test func remembersMissesUntilInvalidated() async throws {
        let (cache, dir) = makeCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        let provider = FakeProvider { nil }
        let service = LyricsService(providers: [provider], cache: cache)

        #expect(try await service.lyrics(for: bohemian) == nil)
        #expect(try await service.lyrics(for: bohemian) == nil)
        #expect(provider.calls == 1)

        await service.invalidate(bohemian)
        _ = try await service.lyrics(for: bohemian)
        #expect(provider.calls == 2)
    }

    @Test func throwsWhenEveryProviderFails() async {
        let (cache, dir) = makeCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        let service = LyricsService(providers: [FakeProvider { throw URLError(.notConnectedToInternet) }], cache: cache)
        await #expect(throws: URLError.self) { try await service.lyrics(for: bohemian) }
    }

    @Test func skipsItemsThatCannotHaveLyrics() async throws {
        let (cache, dir) = makeCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        let provider = FakeProvider { nil }
        let service = LyricsService(providers: [provider], cache: cache)
        let ad = Track(uri: "spotify:ad:1", title: "Ad", artist: "", album: "", durationMs: 30_000)
        #expect(try await service.lyrics(for: ad) == nil)
        #expect(provider.calls == 0)
    }
}
