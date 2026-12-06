import Foundation

/// Finds lyrics for a track: cache first, then each provider in order.
public actor LyricsService {
    private let providers: [any LyricsProvider]
    private let cache: LyricsCache
    /// Tracks no provider had this session, so replaying them doesn't re-query.
    private var misses: Set<String> = []

    public init(providers: [any LyricsProvider], cache: LyricsCache) {
        self.providers = providers
        self.cache = cache
    }

    /// Returns the first synced or instrumental result, falling back to unsynced text.
    /// Returns nil when no provider has lyrics (or the item can't have any, like an ad).
    /// Throws only when every provider failed, which usually means we're offline.
    public func lyrics(for track: Track) async throws -> Lyrics? {
        guard let key = track.item.lyricsKey else { return nil }
        if let cached = await cache.lyrics(for: key) { return cached }
        if misses.contains(key) { return nil }

        var unsyncedFallback: Lyrics?
        var firstError: Error?
        var anyProviderAnswered = false

        for provider in providers {
            do {
                let result = try await provider.lyrics(for: track)
                anyProviderAnswered = true
                guard let result else { continue }
                if result.kind == .unsynced {
                    unsyncedFallback = unsyncedFallback ?? result
                    continue
                }
                await cache.store(result, for: key)
                return result
            } catch {
                firstError = firstError ?? error
            }
        }

        if let unsyncedFallback {
            // Memory only: someone may add synced lyrics later, so check again next launch.
            await cache.store(unsyncedFallback, for: key, persist: false)
            return unsyncedFallback
        }
        if !anyProviderAnswered, let firstError { throw firstError }
        misses.insert(key)
        return nil
    }

    /// Forgets anything stored for this track so the next lookup goes to the providers.
    public func invalidate(_ track: Track) async {
        guard let key = track.item.lyricsKey else { return }
        misses.remove(key)
        await cache.remove(key)
    }

    public func clearCache() async {
        misses.removeAll()
        await cache.removeAll()
    }
}
