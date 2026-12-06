import AppKit
import LyricsCore
import Observation
import os

/// App state: what Spotify is playing, the lyrics for it, and what the overlay should show.
@MainActor @Observable
final class AppModel {
    enum SpotifyState: Equatable {
        case notRunning
        case running
        case awaitingPermission
        case permissionDenied
        case failed(String)
    }

    enum LyricsState: Equatable {
        case idle
        case loading
        case ready(Lyrics)
        case notFound
        case failed(String)
    }

    private(set) var spotifyState: SpotifyState = .notRunning
    private(set) var playback: PlaybackSnapshot = .idle
    private(set) var lyricsState: LyricsState = .idle
    /// Dominant colour of the current song's artwork. Only fetched while the
    /// background colour mode is "Match song"; kept until the next one arrives so
    /// the card can crossfade.
    private(set) var artworkColor: ColorRGB?
    var overlayVisible = true

    @ObservationIgnored let preferences: Preferences
    @ObservationIgnored var showSettings: () -> Void = {}

    @ObservationIgnored private let monitor = SpotifyMonitor()
    @ObservationIgnored private let service = LyricsService(
        providers: [LRCLibProvider()],
        cache: LyricsCache(directory: LyricsCache.defaultDirectory)
    )
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private let artworkColors = ArtworkColorService()
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    /// The newest cover URL Spotify has reported. Tracked separately from
    /// `playback`, which keeps its old snapshot while the position agrees, so a
    /// cover URL that arrives a moment after the track change isn't missed.
    @ObservationIgnored private var artworkURL = ""
    @ObservationIgnored private let log = Logger(subsystem: "com.ljaeson.lyrics-overlay", category: "model")

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    func start() {
        monitor.onReading = { [weak self] reading in self?.handle(reading) }
        monitor.start()
        observeBackgroundColorMode()
    }

    /// Fetches the artwork colour as soon as "Match song" is turned on, wherever
    /// it's turned on from.
    private func observeBackgroundColorMode() {
        withObservationTracking {
            _ = preferences.backgroundColorMode
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.updateArtworkColor()
                self?.observeBackgroundColorMode()
            }
        }
    }

    private func updateArtworkColor() {
        artworkTask?.cancel()
        let artworkURL = artworkURL
        guard preferences.backgroundColorMode == .artwork, !artworkURL.isEmpty else { return }
        artworkTask = Task { [artworkColors, log] in
            do {
                let color = try await artworkColors.dominantColor(forArtworkURL: artworkURL)
                guard !Task.isCancelled, let color else { return }
                log.info("Artwork colour: #\(color.hex, privacy: .public)")
                artworkColor = color
            } catch {
                log.error("Artwork colour failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Actions

    func nudgeTiming(byMs delta: Int) {
        preferences.timingOffsetMs += delta
    }

    func reloadLyrics() {
        guard let track = playback.track else { return }
        Task {
            await service.invalidate(track)
            loadLyrics(for: track)
        }
    }

    func clearCache() {
        Task {
            await service.clearCache()
            loadLyrics(for: playback.track)
        }
    }

    // MARK: - Spotify updates

    private func handle(_ reading: SpotifyReading) {
        switch reading {
        case .notRunning:
            setSpotifyState(.notRunning)
            update(playback: .idle)
        case .awaitingPermission:
            setSpotifyState(.awaitingPermission)
        case .permissionDenied:
            setSpotifyState(.permissionDenied)
        case .failed(let message):
            setSpotifyState(.failed(message))
        case .playback(let snapshot):
            setSpotifyState(.running)
            update(playback: snapshot)
        }
    }

    private func setSpotifyState(_ state: SpotifyState) {
        guard state != spotifyState else { return }
        log.info("Spotify state: \(String(describing: state), privacy: .public)")
        spotifyState = state
    }

    private func update(playback reading: PlaybackSnapshot) {
        let trackChanged = reading.track?.uri != playback.track?.uri
        let merged = playback.merging(reading)
        if merged != playback { playback = merged }
        if trackChanged { loadLyrics(for: reading.track) }
        if let url = reading.track?.artworkURL, !url.isEmpty, url != artworkURL {
            artworkURL = url
            updateArtworkColor()
        }
    }

    private func loadLyrics(for track: Track?) {
        lyricsTask?.cancel()
        guard let track, track.item.lyricsKey != nil else {
            lyricsState = .idle
            return
        }
        log.info("Now playing: \(track.title, privacy: .public) — \(track.artist, privacy: .public)")
        lyricsState = .loading
        lyricsTask = Task { [service, log] in
            do {
                let lyrics = try await service.lyrics(for: track)
                guard !Task.isCancelled else { return }
                if let lyrics {
                    log.info("Lyrics: \(lyrics.kind.rawValue, privacy: .public), \(lyrics.lines.count) lines from \(lyrics.source, privacy: .public)")
                    lyricsState = .ready(lyrics)
                } else {
                    log.info("No lyrics found")
                    lyricsState = .notFound
                }
            } catch {
                guard !Task.isCancelled else { return }
                log.error("Lyrics lookup failed: \(error.localizedDescription, privacy: .public)")
                lyricsState = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: - What the overlay shows

    var isPlaying: Bool { spotifyState == .running && playback.isPlaying }

    func overlayContent(at date: Date) -> OverlayContent {
        switch spotifyState {
        case .notRunning:
            return .status("Open Spotify to see lyrics")
        case .awaitingPermission:
            return .status("Allow access to Spotify", detail: "macOS is asking in a separate window")
        case .permissionDenied:
            return .status("Allow Spotify access in System Settings › Privacy & Security › Automation")
        case .failed:
            return .status("Can't read Spotify right now")
        case .running:
            break
        }

        guard let track = playback.track else { return .status("Play something in Spotify") }
        switch track.item {
        case .ad: return .status("♪")
        case .episode: return .status(track.title)
        default: break
        }

        switch lyricsState {
        case .idle, .loading:
            return .status(track.title, detail: track.artist)
        case .notFound:
            return .status("No lyrics found", detail: "\(track.title) · \(track.artist)")
        case .failed:
            return .status("Couldn't load lyrics", detail: "Check your connection")
        case .ready(let lyrics):
            switch lyrics.kind {
            case .instrumental:
                return .status("♪ Instrumental")
            case .unsynced:
                return .status("These lyrics aren't synced", detail: "\(track.title) · \(track.artist)")
            case .synced:
                let position = playback.position(at: date) + Double(preferences.timingOffsetMs)
                return OverlayContent.lyrics(lyrics, at: position, trackURI: track.uri)
            }
        }
    }
}

/// One frame of overlay text.
struct OverlayContent: Equatable {
    struct Line: Equatable {
        /// Stable per lyric line, so when the next line becomes the current one
        /// it keeps its identity and can animate into place.
        var id: String
        var text: String
    }

    var current: Line
    var next: Line?
    /// True for status messages, which are styled quieter than lyrics.
    var isStatus: Bool

    static func status(_ text: String, detail: String? = nil) -> OverlayContent {
        OverlayContent(
            current: Line(id: "status:\(text)", text: text),
            next: detail.map { Line(id: "status:\(text):\($0)", text: $0) },
            isStatus: true
        )
    }

    static func lyrics(_ lyrics: Lyrics, at positionMs: Double, trackURI: String) -> OverlayContent {
        let index = lyrics.lineIndex(at: positionMs)
        let currentText = index.map { lyrics.lines[$0].text } ?? ""
        let nextIndex = (index ?? -1) + 1
        let nextText = lyrics.lines.indices.contains(nextIndex) ? lyrics.lines[nextIndex].text : ""
        return OverlayContent(
            current: Line(id: "\(trackURI)#\(index ?? -1)", text: currentText.isEmpty ? "♪" : currentText),
            next: nextText.isEmpty ? nil : Line(id: "\(trackURI)#\(nextIndex)", text: nextText),
            isStatus: false
        )
    }
}
