// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LyricsOverlay",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "LyricsOverlay", targets: ["LyricsOverlay"]),
    ],
    targets: [
        // Pure logic: models, LRC parsing, lyrics providers, caching, playback clock.
        .target(name: "LyricsCore"),
        // The menu bar app: Spotify bridge, floating overlay, settings.
        .executableTarget(name: "LyricsOverlay", dependencies: ["LyricsCore"]),
        .testTarget(name: "LyricsCoreTests", dependencies: ["LyricsCore"]),
    ]
)
