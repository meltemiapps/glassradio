import Foundation
import Testing
@testable import FeedKit

@Suite("Feed parser")
struct FeedParserTests {
    @Test func podcastRSSChannel() throws {
        let feed = try FeedParser.parse(data: Fixture.data("podcast.rss"))
        #expect(feed.title == "Harbour Lights Radio")
        #expect(feed.link == URL(string: "https://radio.example.com/"))
        #expect(feed.summary == "Late-night music & talk from a fictional harbour.\n\nSecond paragraph.")
        #expect(feed.imageURL == URL(string: "https://radio.example.com/cover.jpg"))
        #expect(feed.language == "en-gb")
        #expect(feed.persons.count == 2)
        #expect(feed.persons[0] == PodcastPerson(name: "Ada Quillfeather", role: "host", group: "cast",
                                                 imageURL: URL(string: "https://radio.example.com/ada.jpg"),
                                                 href: URL(string: "https://radio.example.com/ada")))
        #expect(feed.persons[1].role == "editor")
        #expect(feed.persons[1].group == "writing")
        #expect(feed.persons[1].id == "bram tollins|editor")
    }

    @Test func podcastRSSItems() throws {
        let feed = try FeedParser.parse(data: Fixture.data("podcast.rss"))
        #expect(feed.items.count == 2)
        let ep2 = feed.items[0]
        #expect(ep2.id == "ep-2")
        #expect(ep2.title == "Episode 2: The Lighthouse Keeper")
        #expect(ep2.link == URL(string: "https://radio.example.com/ep2"))
        #expect(ep2.summary == "Short teaser & more.")
        #expect(ep2.published == Fixture.iso("2026-01-05T08:00:00Z"))
        #expect(ep2.imageURL == URL(string: "https://radio.example.com/ep2.jpg"))
        #expect(ep2.author == "Ada Quillfeather")
        #expect(ep2.chaptersURL == URL(string: "https://radio.example.com/ep2-chapters.json"))
        #expect(ep2.transcriptURL == URL(string: "https://radio.example.com/ep2.vtt"))
        #expect(ep2.transcriptType == "text/vtt")
        #expect(ep2.enclosureURL == URL(string: "https://cdn.example.com/ep2.mp3"))
        #expect(ep2.persons.map(\.name) == ["Corin Vale", "Ada Quillfeather"])
        #expect(ep2.persons[0].role == "guest")
        #expect(ep2.persons[1].role == "host")
        #expect(ep2.persons[1].group == "cast")

        let ep1 = feed.items[1]
        #expect(ep1.id == "https://radio.example.com/ep1") // no guid: falls back to the link
        #expect(ep1.published == Fixture.iso("2026-01-01T18:30:00Z"))
        #expect(ep1.author == "Bram Tollins")
        #expect(ep1.imageURL == URL(string: "https://radio.example.com/ep1.png"))
        #expect(ep1.transcriptType == "application/srt")
        #expect(ep1.summary == nil)
    }

    @Test func liveItems() throws {
        let feed = try FeedParser.parse(data: Fixture.data("podcast.rss"))
        #expect(feed.liveItems.count == 3)
        let live = feed.liveItems[0]
        #expect(live.id == "live-2026-03-29")
        #expect(live.status == .live)
        #expect(live.start == Fixture.iso("2026-03-29T17:00:00Z"))
        #expect(live.end == Fixture.iso("2026-03-29T19:00:00Z"))
        #expect(live.title == "Sunday Night Live")
        #expect(live.summary == "Live from the pier.")
        #expect(live.streamURL == URL(string: "https://stream.example.com/live.mp3"))
        #expect(live.link == URL(string: "https://radio.example.com/live"))
        #expect(live.chaptersURL == URL(string: "https://radio.example.com/live-chapters.json"))
        #expect(live.persons.map(\.name) == ["Ada Quillfeather"])

        let pending = feed.liveItems[1]
        #expect(pending.status == .pending)
        #expect(pending.streamURL == URL(string: "https://stream.example.com/next.aac"))
        #expect(!pending.id.isEmpty)
        #expect(feed.liveItems[2].status == .ended)
        // Live items are not items.
        #expect(!feed.items.contains { $0.title.contains("Live") })
    }

    @Test func atom() throws {
        let feed = try FeedParser.parse(data: Fixture.data("atom.xml"))
        #expect(feed.title == "Νέα του Σταθμού Κυματάκι")
        #expect(feed.link == URL(string: "https://kymataki.example.org/"))
        #expect(feed.summary == "Station news & schedule changes")
        #expect(feed.imageURL == URL(string: "https://kymataki.example.org/logo.png"))
        #expect(feed.language == "el")
        #expect(feed.items.count == 2)

        let first = feed.items[0]
        #expect(first.id == "tag:kymataki.example.org,2026:news-2")
        #expect(first.title == "New evening show")
        #expect(first.link == URL(string: "https://kymataki.example.org/news/evening"))
        #expect(first.published == Fixture.iso("2026-02-10T07:30:00Z"))
        #expect(first.summary == "Starts Monday.\n\nEvery weekday.")
        #expect(first.author == "Ρένα Ανεμώνη")
        #expect(first.enclosureURL == URL(string: "https://kymataki.example.org/promo.mp3"))

        let second = feed.items[1]
        #expect(second.link == URL(string: "https://kymataki.example.org/news/frequency"))
        #expect(second.published == Fixture.iso("2026-01-20T12:00:00Z").addingTimeInterval(0.25))
        #expect(second.summary == "We move to 101.7.\n\nRetune your radio.")
    }

    @Test func mastodon() throws {
        let feed = try FeedParser.parse(data: Fixture.data("mastodon.rss"))
        #expect(feed.title == "Onda Brisa")
        #expect(feed.imageURL == URL(string: "https://files.social.example.net/accounts/avatars/ondabrisa.png"))
        #expect(feed.items.count == 2)
        let post = feed.items[0]
        let summary = try #require(post.summary)
        #expect(summary.hasPrefix("¡Esta noche a las 22:00 en directo con @luna! Música, charla y llamadas de oyentes & mucho más"))
        #expect(summary.hasSuffix("\n\n#radio"))
        #expect(post.title.count == 80)
        #expect(summary.replacingOccurrences(of: "\n", with: " ").hasPrefix(post.title))
        #expect(post.id == "https://social.example.net/@ondabrisa/113900000000000001")
        #expect(post.imageURL == URL(string: "https://files.social.example.net/media/studio.jpg"))
        #expect(post.published == Fixture.iso("2026-02-03T21:15:04Z"))
        #expect(feed.items[1].title == "Buenos días")
    }

    @Test(arguments: [
        "<html><body>hi</body></html>",
        "<!DOCTYPE html><html><head><title>x</title></head><body><p>x</body></html>",
        "This is not XML at all",
        "",
        "{\"json\": true}",
        "<?xml version=\"1.0\"?><opml version=\"2.0\"><body/></opml>",
    ])
    func rejectsNonFeeds(_ input: String) {
        #expect(throws: FeedError.notAFeed) { try FeedParser.parse(data: Data(input.utf8)) }
    }

    @Test func rejectsHTMLFixture() throws {
        let data = try Fixture.data("not-a-feed.html")
        #expect(throws: FeedError.notAFeed) { try FeedParser.parse(data: data) }
    }

    @Test(arguments: [
        ("Mon, 05 Jan 2026 08:00:00 +0000", "2026-01-05T08:00:00Z"),
        ("Mon, 5 Jan 2026 08:00:00 GMT", "2026-01-05T08:00:00Z"),
        ("5 Jan 2026 10:00:00 +0200", "2026-01-05T08:00:00Z"),
        ("Mon, 05 Jan 2026 03:00:00 EST", "2026-01-05T08:00:00Z"),
        ("Mon, 05 Jan 2026 08:00 UT", "2026-01-05T08:00:00Z"),
        ("Lun, 05 Jan 2026 08:00:00 +0000", "2026-01-05T08:00:00Z"),
        ("Mon, 05 Jan 26 08:00:00 +0000", "2026-01-05T08:00:00Z"),
        ("2026-01-05T08:00:00Z", "2026-01-05T08:00:00Z"),
        ("2026-01-05T10:00:00+02:00", "2026-01-05T08:00:00Z"),
        ("2026-01-05T10:00:00+0200", "2026-01-05T08:00:00Z"),
        ("2026-01-05T08:00:00", "2026-01-05T08:00:00Z"),
        ("2026-01-05", "2026-01-05T00:00:00Z"),
    ])
    func dates(_ raw: String, _ expected: String) {
        #expect(DateParser().date(raw) == Fixture.iso(expected))
    }

    @Test func malformedAfterRootStillReturnsItems() throws {
        let xml = """
        <rss version="2.0"><channel><title>Broken Fictional</title>
        <item><title>Kept</title><guid>a</guid></item>
        <item><title>Broken &nbsp; entity</title></item>
        """
        let feed = try FeedParser.parse(data: Data(xml.utf8))
        #expect(feed.title == "Broken Fictional")
        #expect(feed.items.first?.title == "Kept")
    }

    @Test func codableRoundTrip() throws {
        let feed = try FeedParser.parse(data: Fixture.data("podcast.rss"))
        let data = try JSONEncoder().encode(feed)
        #expect(try JSONDecoder().decode(Feed.self, from: data) == feed)
    }
}
