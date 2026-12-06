import CryptoKit
import Foundation

/// Memory + disk cache of lyrics, one JSON file per track.
public actor LyricsCache {
    private let directory: URL
    private var memory: [String: Lyrics] = [:]

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Library/Application Support/LyricsOverlay/lyrics-v1`. Bump the suffix if
    /// the stored format changes so old files are simply ignored.
    public static var defaultDirectory: URL {
        URL.applicationSupportDirectory
            .appending(path: "LyricsOverlay", directoryHint: .isDirectory)
            .appending(path: "lyrics-v1", directoryHint: .isDirectory)
    }

    public func lyrics(for key: String) -> Lyrics? {
        if let hit = memory[key] { return hit }
        guard let data = try? Data(contentsOf: fileURL(for: key)),
              let lyrics = try? JSONDecoder().decode(Lyrics.self, from: data) else { return nil }
        memory[key] = lyrics
        return lyrics
    }

    /// Stores in memory, and on disk when `persist` is true. Best effort: a failed
    /// write only means we fetch again next launch.
    public func store(_ lyrics: Lyrics, for key: String, persist: Bool = true) {
        memory[key] = lyrics
        guard persist else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(lyrics).write(to: fileURL(for: key), options: .atomic)
        } catch {
            // Ignored on purpose; see doc comment.
        }
    }

    public func remove(_ key: String) {
        memory[key] = nil
        try? FileManager.default.removeItem(at: fileURL(for: key))
    }

    public func removeAll() {
        memory.removeAll()
        try? FileManager.default.removeItem(at: directory)
    }

    private func fileURL(for key: String) -> URL {
        // Track IDs are already filename-safe; local-file URIs get hashed.
        let isSafe = !key.isEmpty && key.count <= 64 && key.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let name = isSafe ? key : SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name + ".json")
    }
}
