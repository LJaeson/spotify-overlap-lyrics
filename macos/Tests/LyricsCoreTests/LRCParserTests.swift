import Testing
@testable import LyricsCore

struct LRCParserTests {
    @Test func parsesLinesAndSkipsMetadata() {
        let lines = LRCParser.parse("""
        [ar:Queen]
        [ti:Bohemian Rhapsody]
        [00:00.05] Is this the real life?
        [00:06.51] Caught in a landslide
        """)
        #expect(lines == [
            LyricLine(startMs: 50, text: "Is this the real life?"),
            LyricLine(startMs: 6510, text: "Caught in a landslide"),
        ])
    }

    @Test func expandsRepeatedTimestampsInOrder() {
        let lines = LRCParser.parse("""
        [00:10.00][00:30.00]Chorus
        [00:20.00]Verse
        """)
        #expect(lines.map(\.startMs) == [10_000, 20_000, 30_000])
        #expect(lines.map(\.text) == ["Chorus", "Verse", "Chorus"])
    }

    @Test(arguments: [("+500", 1500), ("-500", 2500), ("0", 2000)])
    func appliesOffsetTag(offset: String, expected: Int) {
        let lines = LRCParser.parse("[offset:\(offset)]\n[00:02.00]Line")
        #expect(lines.first?.startMs == expected)
    }

    @Test func offsetNeverGoesNegative() {
        #expect(LRCParser.parse("[offset:1000]\n[00:00.50]Line").first?.startMs == 0)
    }

    @Test(arguments: zip(
        ["00:12", "01:02.5", "01:02.50", "01:02.505", "01:02:50", "ar:Queen", "1:2.x", ""],
        [12_000, 62_500, 62_500, 62_505, 62_500, nil, nil, nil] as [Int?]
    ))
    func timestamps(tag: String, expected: Int?) {
        #expect(LRCParser.timestamp(Substring(tag)) == expected)
    }

    @Test func stripsWordTimestamps() {
        let lines = LRCParser.parse("[00:01.00]<00:01.00>Hello <00:01.50>world <b>bold</b>")
        #expect(lines.first?.text == "Hello world <b>bold</b>")
    }

    @Test func keepsEmptyLinesAsBreaks() {
        let lines = LRCParser.parse("[00:01.00]Sing\n[00:05.00]\n[00:09.00]Again")
        #expect(lines.map(\.text) == ["Sing", "", "Again"])
    }

    @Test func handlesWindowsLineEndings() {
        let lines = LRCParser.parse("[00:01.00]One\r\n[00:02.00]Two\r\n")
        #expect(lines.map(\.text) == ["One", "Two"])
    }
}

struct LyricsTests {
    let lyrics = Lyrics(kind: .synced, lines: [
        LyricLine(startMs: 1000, text: "a"),
        LyricLine(startMs: 2000, text: "b"),
        LyricLine(startMs: 3000, text: "c"),
    ], source: "test")

    @Test(arguments: zip([0.0, 999, 1000, 1999, 2500, 3000, 99_999], [nil, nil, 0, 0, 1, 2, 2] as [Int?]))
    func lineIndex(position: Double, expected: Int?) {
        #expect(lyrics.lineIndex(at: position) == expected)
    }

    @Test func unsyncedLyricsHaveNoCurrentLine() {
        let plain = Lyrics(kind: .unsynced, lines: [LyricLine(startMs: 0, text: "a")], source: "test")
        #expect(plain.lineIndex(at: 5000) == nil)
    }
}
