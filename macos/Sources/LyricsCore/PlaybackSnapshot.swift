import Foundation

/// What Spotify reported at one moment, plus enough to extrapolate the position
/// between readings. The overlay asks for `position(at:)` every frame instead of
/// waiting for the next poll, which is what keeps line changes on the beat.
public struct PlaybackSnapshot: Equatable, Sendable {
    public var track: Track?
    public var isPlaying: Bool
    /// Playback position in milliseconds at `capturedAt`.
    public var positionMs: Double
    public var capturedAt: Date

    public init(track: Track?, isPlaying: Bool, positionMs: Double, capturedAt: Date) {
        self.track = track
        self.isPlaying = isPlaying
        self.positionMs = positionMs
        self.capturedAt = capturedAt
    }

    public static let idle = PlaybackSnapshot(track: nil, isPlaying: false, positionMs: 0, capturedAt: .distantPast)

    public func position(at date: Date) -> Double {
        guard isPlaying else { return positionMs }
        var position = positionMs + date.timeIntervalSince(capturedAt) * 1000
        if let duration = track?.durationMs, duration > 0 {
            position = min(position, Double(duration))
        }
        return max(0, position)
    }

    /// Folds in a fresh reading. While the same track keeps playing and the reading
    /// agrees with our extrapolation to within `toleranceMs`, the old anchor is kept,
    /// so Apple Event latency jitter doesn't nudge the lyrics back and forth.
    /// Seeks, pauses and track changes exceed the tolerance and replace it.
    public func merging(_ reading: PlaybackSnapshot, toleranceMs: Double = 300) -> PlaybackSnapshot {
        guard isPlaying, reading.isPlaying, reading.track?.uri == track?.uri else { return reading }
        let drift = abs(position(at: reading.capturedAt) - reading.positionMs)
        return drift > toleranceMs ? reading : self
    }
}
