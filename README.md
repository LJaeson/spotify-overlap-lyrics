# Spotify Lyrics Overlay

Always-on-top synced lyrics for whatever the Spotify desktop app is playing, on macOS.

| Folder | What's there |
| --- | --- |
| [`macos/`](macos/) | The current app: a Swift/SwiftUI menu bar app. Reads playback from the Spotify app and lyrics from [LRCLIB](https://lrclib.net), with no proxy, certificates or Spotify login. See [macos/README.md](macos/README.md) to build and run it. |
| [`archive/electron-app/`](archive/electron-app/) | The original Electron version, which intercepted Spotify's traffic through a local proxy. Kept for reference; no longer maintained. |

## License

MIT, see [LICENSE](LICENSE).
