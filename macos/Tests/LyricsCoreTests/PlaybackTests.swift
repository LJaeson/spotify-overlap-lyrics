import Foundation
import Testing
@testable import LyricsCore

struct PlaybackSnapshotTests {
    let start = Date(timeIntervalSinceReferenceDate: 1_000)
    let track = Track(uri: "spotify:track:abc", title: "Song", artist: "Artist", album: "Album", durationMs: 200_000)

    @Test func extrapolatesWhilePlaying() {
        let snapshot = PlaybackSnapshot(track: track, isPlaying: true, positionMs: 1000, capturedAt: start)
        #expect(snapshot.position(at: start.addingTimeInterval(2)) == 3000)
    }

    @Test func holdsWhilePaused() {
        let snapshot = PlaybackSnapshot(track: track, isPlaying: false, positionMs: 1000, capturedAt: start)
        #expect(snapshot.position(at: start.addingTimeInterval(60)) == 1000)
    }

    @Test func clampsToTrackDuration() {
        let snapshot = PlaybackSnapshot(track: track, isPlaying: true, positionMs: 199_000, capturedAt: start)
        #expect(snapshot.position(at: start.addingTimeInterval(10)) == 200_000)
    }

    @Test func keepsAnchorForSmallDrift() {
        let current = PlaybackSnapshot(track: track, isPlaying: true, positionMs: 1000, capturedAt: start)
        let reading = PlaybackSnapshot(track: track, isPlaying: true, positionMs: 2120, capturedAt: start.addingTimeInterval(1))
        #expect(current.merging(reading) == current)
    }

    @Test func takesReadingAfterSeek() {
        let current = PlaybackSnapshot(track: track, isPlaying: true, positionMs: 1000, capturedAt: start)
        let reading = PlaybackSnapshot(track: track, isPlaying: true, positionMs: 60_000, capturedAt: start.addingTimeInterval(1))
        #expect(current.merging(reading) == reading)
    }

    @Test func takesReadingOnPauseOrTrackChange() {
        let current = PlaybackSnapshot(track: track, isPlaying: true, positionMs: 1000, capturedAt: start)
        let paused = PlaybackSnapshot(track: track, isPlaying: false, positionMs: 2000, capturedAt: start.addingTimeInterval(1))
        #expect(current.merging(paused) == paused)

        let other = Track(uri: "spotify:track:xyz", title: "Other", artist: "Artist", album: "Album", durationMs: 100_000)
        let next = PlaybackSnapshot(track: other, isPlaying: true, positionMs: 2000, capturedAt: start.addingTimeInterval(1))
        #expect(current.merging(next) == next)
    }
}

struct SpotifyItemTests {
    @Test func parsesURIs() {
        #expect(SpotifyItem(uri: "spotify:track:4uLU6hMCjMI75M1A2tKUQC") == .track(id: "4uLU6hMCjMI75M1A2tKUQC"))
        #expect(SpotifyItem(uri: "spotify:episode:123") == .episode(id: "123"))
        #expect(SpotifyItem(uri: "spotify:ad:000000012c5bfae9") == .ad)
        #expect(SpotifyItem(uri: "spotify:local:Artist:Album:Title:215") == .localFile(uri: "spotify:local:Artist:Album:Title:215"))
        #expect(SpotifyItem(uri: "garbage") == .unknown("garbage"))
    }

    @Test func onlyTracksAndLocalFilesHaveLyricsKeys() {
        #expect(SpotifyItem(uri: "spotify:track:abc").lyricsKey == "abc")
        #expect(SpotifyItem(uri: "spotify:local:a:b:c:1").lyricsKey == "spotify:local:a:b:c:1")
        #expect(SpotifyItem(uri: "spotify:ad:1").lyricsKey == nil)
        #expect(SpotifyItem(uri: "spotify:episode:1").lyricsKey == nil)
    }

    @Test func durationAcceptsSecondsOrMilliseconds() {
        #expect(Track.durationMs(fromScriptValue: 215_000) == 215_000)
        #expect(Track.durationMs(fromScriptValue: 215) == 215_000)
        #expect(Track.durationMs(fromScriptValue: 0) == 0)
    }
}
