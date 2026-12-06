# Spotify Lyrics Overlay (macOS, Swift)

A menu bar app that floats synced lyrics for whatever the Spotify desktop app is playing.
No proxy, no certificates, no Spotify login.

- **Playback** comes from the Spotify app itself over AppleScript, plus the
  `com.spotify.client.PlaybackStateChanged` notification Spotify broadcasts. macOS asks once
  for permission to read Spotify.
- **Lyrics** come from [LRCLIB](https://lrclib.net) and are cached in
  `~/Library/Application Support/LyricsOverlay/lyrics-v1/`.
- The overlay works out the current line every frame from a playback clock, so lines change
  on time between polls.

Requires macOS 14 or later. Only sees Spotify playing on this Mac (not on your phone or a speaker).

## Build and run

Needs Swift 6 (the Xcode Command Line Tools are enough; full Xcode isn't required).

```bash
scripts/build-app.sh          # builds and signs build/LyricsOverlay.app
open build/LyricsOverlay.app
scripts/test.sh               # runs the test suite
```

`swift run` also works for quick iteration, but macOS then attributes the Spotify permission
to your terminal instead of the app.

Builds are signed ad hoc unless you set `SIGN_IDENTITY`, for example
`SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh`. With ad-hoc signing macOS may
ask for the Spotify permission again after a rebuild.

Logs go to the unified log:

```bash
/usr/bin/log stream --info --predicate 'subsystem == "com.ljaeson.lyrics-overlay"'
```

## Layout

| Path | What's there |
| --- | --- |
| `Sources/LyricsCore/` | No UI code: track and lyrics models, LRC parser, playback clock, LRCLIB provider, cache, `LyricsService` |
| `Sources/LyricsOverlay/Spotify/` | `SpotifyMonitor`: AppleScript bridge, notifications, permission prompt |
| `Sources/LyricsOverlay/Overlay/` | The floating `NSPanel` and its SwiftUI content |
| `Sources/LyricsOverlay/MenuBar/`, `Settings/` | Menu bar menu and settings window |
| `Sources/LyricsOverlay/AppModel.swift` | Ties playback to lyrics and decides what the overlay shows |
| `Tests/LyricsCoreTests/` | Swift Testing suite for everything in `LyricsCore` |

To add another lyrics source, conform to `LyricsProvider` and add it to the `providers` list in
`AppModel`. `LyricsService` tries them in order and prefers synced lyrics.
