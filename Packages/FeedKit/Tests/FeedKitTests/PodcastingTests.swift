import Foundation
import Testing
@testable import FeedKit

enum Fixture {
    static func data(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"),
                               "Missing fixture \(name)")
        return try Data(contentsOf: url)
    }

    static func iso(_ s: String) -> Date {
        (try? Date(s, strategy: .iso8601)) ?? .distantPast
    }
}

@Suite("Chapters")
struct ChapterTests {
    @Test func sortsByStartAndKeepsMetadata() throws {
        let chapters = try ChaptersParser.parse(data: Fixture.data("chapters.json"))
        #expect(chapters.map(\.title) == ["Opening", "Artwork change", "Weather & Sea", "Interview"])
        #expect(chapters.map(\.start) == [0, 120.5, 300, 600])
        #expect(chapters.map(\.id) == [0, 1, 2, 3])
        #expect(chapters[1].isInTableOfContents == false)
        #expect(chapters[2].imageURL == URL(string: "https://radio.example.com/sea.jpg"))
        #expect(chapters[3].url == URL(string: "https://guest.example.org"))
        #expect(chapters[3].end == 700)
        #expect(chapters.tableOfContents.map(\.title) == ["Opening", "Weather & Sea", "Interview"])
    }

    @Test func indexAtTime() throws {
        let chapters = try ChaptersParser.parse(data: Fixture.data("chapters.json"))
        #expect(chapters.index(at: 0) == 0)
        #expect(chapters.index(at: 120) == 0)
        #expect(chapters.index(at: 120.5) == 1)
        #expect(chapters.index(at: 299.9) == 1)
        #expect(chapters.index(at: 450) == 2)
        #expect(chapters.index(at: 650) == 3)
        #expect(chapters.index(at: 700) == nil) // after the last chapter's explicit end
        #expect([Chapter]().index(at: 10) == nil)
        let late = [Chapter(start: 5, title: "Late")]
        #expect(late.index(at: 4) == nil)
        #expect(late.index(at: 5000) == 0)
    }

    @Test func rejectsGarbage() {
        #expect(throws: FeedError.self) { try ChaptersParser.parse(data: Data("nope".utf8)) }
    }
}

@Suite("Transcripts")
struct TranscriptTests {
    @Test func mimeTypes() {
        #expect(TranscriptFormat(mimeType: "text/vtt") == .vtt)
        #expect(TranscriptFormat(mimeType: "application/x-subrip") == .srt)
        #expect(TranscriptFormat(mimeType: "application/srt; charset=utf-8") == .srt)
        #expect(TranscriptFormat(mimeType: "APPLICATION/JSON") == .json)
        #expect(TranscriptFormat(mimeType: "text/html") == .html)
        #expect(TranscriptFormat(mimeType: "text/plain") == .plain)
        #expect(TranscriptFormat(mimeType: "audio/mpeg") == nil)
    }

    @Test func srt() throws {
        let t = try TranscriptParser.parse(data: Fixture.data("transcript.srt"), format: .srt)
        #expect(t.isTimed)
        #expect(t.cues.count == 3)
        #expect(t.cues[0].speaker == "Ada")
        #expect(t.cues[0].text == "Good evening, harbour.")
        #expect(t.cues[1].speaker == nil)
        #expect(t.cues[1].text == "Tonight we talk about fog signals & lights.")
        #expect(t.cues[1].start == 2.5 && t.cues[1].end == 5)
        #expect(t.cues[2].speaker == "Bram")
        #expect(t.cueIndex(at: 0) == 0)
        #expect(t.cueIndex(at: 2.49) == 0)
        #expect(t.cueIndex(at: 2.5) == 1)
        #expect(t.cueIndex(at: 100) == 2)
    }

    @Test func vttWithVoiceTags() throws {
        let t = try TranscriptParser.parse(data: Fixture.data("transcript.vtt"), format: .vtt)
        #expect(t.cues.count == 3)
        #expect(t.cues[0].speaker == "Ada Quillfeather")
        #expect(t.cues[0].text == "Welcome to the show.")
        #expect(t.cues[0].end == 3)
        #expect(t.cues[1].speaker == "Corin Vale")
        #expect(t.cues[1].text == "Thanks for having me!")
        #expect(t.cues[2].speaker == nil)
        #expect(t.cues[2].start == 6.5)
        #expect(t.cueIndex(at: 4) == 1)
    }

    @Test func json() throws {
        let t = try TranscriptParser.parse(data: Fixture.data("transcript.json"), format: .json)
        #expect(t.isTimed)
        #expect(t.cues.map(\.text) == ["Hello there.", "Hi Ada.", "Lovely night."])
        #expect(t.cues.map(\.speaker) == ["Ada", "Corin", "Corin"])
        #expect(t.cues[0].end == 1.0)
        #expect(Set(t.cues.map(\.id)).count == 3)
    }

    @Test func htmlAndPlainAreUntimed() throws {
        let html = Data("<p>Ada: Hello &amp; welcome.</p><p>Second line</p>".utf8)
        let t = try TranscriptParser.parse(data: html, format: .html)
        #expect(!t.isTimed)
        #expect(t.cues.map(\.text) == ["Hello & welcome.", "Second line"])
        #expect(t.cues[0].speaker == "Ada")
        #expect(t.cueIndex(at: 1) == nil)

        let plain = try TranscriptParser.parse(data: Data("one\ntwo\n\nthree".utf8), format: .plain)
        #expect(plain.cues.map(\.text) == ["one", "two", "three"])
    }

    @Test func badJSONThrows() {
        #expect(throws: FeedError.self) { try TranscriptParser.parse(data: Data("{}".utf8), format: .json) }
    }
}

@Suite("HTML text")
struct HTMLTextTests {
    @Test func stripsTagsAndKeepsParagraphs() {
        let html = "<p>Hello <b>world</b> &amp; friends&nbsp;&#8212;&#x263A;</p>\n<p>Line one<br/>line two</p><script>alert(1)</script><!-- c -->"
        #expect(HTMLText.plainText(html) == "Hello world & friends \u{2014}\u{263A}\n\nLine one\nline two")
    }

    @Test func listsAndEscapedMarkup() {
        #expect(HTMLText.plainText("<ul><li>One</li><li>Two</li></ul>") == "One\n\nTwo")
        #expect(HTMLText.plainText("<p>&lt;b&gt; is a tag</p>") == "<b> is a tag")
        #expect(HTMLText.plainText("Plain text\nnext line\n\nNew paragraph") == "Plain text\nnext line\n\nNew paragraph")
        #expect(HTMLText.plainText("caf&eacute; &unknown; a < b") == "café &unknown; a < b")
    }
}
