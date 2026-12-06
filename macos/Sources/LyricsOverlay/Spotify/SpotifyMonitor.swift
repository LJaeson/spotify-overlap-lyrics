import AppKit
import LyricsCore
import os

enum SpotifyReading: Equatable, Sendable {
    case notRunning
    /// macOS is showing the "allow access to Spotify" prompt.
    case awaitingPermission
    /// The user declined letting us read Spotify.
    case permissionDenied
    case failed(String)
    case playback(PlaybackSnapshot)
}

/// Reads playback state from the Spotify desktop app over AppleScript.
///
/// Spotify broadcasts a distributed notification on play, pause and track change,
/// which triggers an immediate read. A one-second poll catches seeks and corrects
/// drift. Nothing here touches the network.
@MainActor
final class SpotifyMonitor {
    nonisolated static let bundleID = "com.spotify.client"
    private static let log = Logger(subsystem: "com.ljaeson.lyrics-overlay", category: "spotify")

    var onReading: ((SpotifyReading) -> Void)?

    private var pollTask: Task<Void, Never>?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var lastReading: SpotifyReading?

    private enum Permission { case unknown, asking, answered }
    private var permission = Permission.unknown

    // `is running` is checked inside the script too: telling an app that has
    // quit would relaunch it. The timeout stops a hung Spotify from freezing us.
    private lazy var script: NSAppleScript? = {
        let source = """
        if application id "\(Self.bundleID)" is running then
            tell application id "\(Self.bundleID)"
                with timeout of 2 seconds
                    set playerState to player state
                    if playerState is stopped then return {playerState}
                    set t to current track
                    set art to ""
                    try
                        set art to artwork url of t
                    end try
                    return {playerState, player position, id of t, name of t, artist of t, album of t, duration of t, art}
                end timeout
            end tell
        end if
        return {}
        """
        let script = NSAppleScript(source: source)
        var error: NSDictionary?
        guard script?.compileAndReturnError(&error) == true else {
            Self.log.error("Couldn't compile Spotify script: \(String(describing: error), privacy: .public)")
            return nil
        }
        return script
    }()

    func start() {
        let distributed = DistributedNotificationCenter.default()
        let token = distributed.addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        observers.append((distributed, token))

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == SpotifyMonitor.bundleID else { return }
                MainActor.assumeIsolated { self?.poll() }
            }
            observers.append((workspace, token))
        }

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.poll()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
    }

    private func poll() {
        emit(read())
    }

    private func emit(_ reading: SpotifyReading) {
        if case .playback = reading {} else if reading == lastReading { return }
        lastReading = reading
        onReading?(reading)
    }

    private func read() -> SpotifyReading {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty else {
            return .notRunning
        }
        guard let script else { return .failed("Couldn't build the Spotify script.") }

        switch permission {
        case .unknown:
            askForPermission()
            return .awaitingPermission
        case .asking:
            return .awaitingPermission
        case .answered:
            // If the answer was no, the script fails fast with -1743 below, and
            // starts working as soon as the user flips the switch in System Settings.
            break
        }

        let sentAt = Date()
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int ?? 0
            switch code {
            case -1743: // errAEEventNotPermitted: Automation permission denied
                return .permissionDenied
            case -600, -609: // procNotFound / connectionInvalid: Spotify quit mid-call
                return .notRunning
            case -1712: // errAETimeout
                return .failed("Spotify isn't responding.")
            default:
                let message = error[NSAppleScript.errorMessage] as? String ?? "AppleScript error \(code)"
                Self.log.error("Spotify script failed: \(message, privacy: .public) (\(code))")
                return .failed(message)
            }
        }
        // The reply describes a moment somewhere inside the round trip; the midpoint
        // is the best estimate and halves the latency error.
        let capturedAt = sentAt.addingTimeInterval(Date().timeIntervalSince(sentAt) / 2)
        return Self.reading(from: result, at: capturedAt)
    }

    /// Shows the macOS "allow access to Spotify" prompt if it hasn't been answered yet.
    /// Asking up front, off the main thread, avoids running the script while the
    /// prompt is open, which would block the UI until each call timed out.
    private func askForPermission() {
        permission = .asking
        Task.detached {
            let target = NSAppleEventDescriptor(bundleIdentifier: SpotifyMonitor.bundleID)
            let status = AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true)
            await self.permissionAnswered(status)
        }
    }

    private func permissionAnswered(_ status: OSStatus) {
        Self.log.info("Automation permission status: \(status)")
        // -600 (procNotFound): Spotify quit before the question could be asked.
        permission = status == -600 ? .unknown : .answered
        poll()
    }

    static func reading(from list: NSAppleEventDescriptor, at date: Date) -> SpotifyReading {
        guard list.numberOfItems >= 1, let state = list.atIndex(1) else { return .notRunning }
        let playingCode = fourCharCode("kPSP")
        let isPlaying = state.enumCodeValue == playingCode || state.typeCodeValue == playingCode

        guard list.numberOfItems >= 7 else {
            // Stopped: nothing loaded.
            return .playback(PlaybackSnapshot(track: nil, isPlaying: false, positionMs: 0, capturedAt: date))
        }
        let track = Track(
            uri: list.atIndex(3)?.stringValue ?? "",
            title: list.atIndex(4)?.stringValue ?? "",
            artist: list.atIndex(5)?.stringValue ?? "",
            album: list.atIndex(6)?.stringValue ?? "",
            durationMs: Track.durationMs(fromScriptValue: Int(list.atIndex(7)?.int32Value ?? 0)),
            artworkURL: list.numberOfItems >= 8 ? (list.atIndex(8)?.stringValue ?? "") : ""
        )
        let positionMs = (list.atIndex(2)?.doubleValue ?? 0) * 1000
        return .playback(PlaybackSnapshot(track: track, isPlaying: isPlaying, positionMs: positionMs, capturedAt: date))
    }

    private static func fourCharCode(_ code: String) -> OSType {
        code.utf8.reduce(0) { ($0 << 8) | OSType($1) }
    }
}
