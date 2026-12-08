import Foundation
import Testing
import FeedKit
import RadioBrowserKit
@testable import GlassRadio

@Suite("Deep links")
struct DeepLinkTests {
    @Test(arguments: [DeepLink.station("abc-123"), .play("9f1e"), .search("Κύμα 98"), .nowPlaying])
    func roundTrip(_ link: DeepLink) {
        #expect(DeepLink(url: link.url) == link)
    }

    @Test func rejectsOtherSchemesAndEmptyIDs() {
        #expect(DeepLink(url: URL(string: "https://example.com/station/1")!) == nil)
        #expect(DeepLink(url: URL(string: "glassradio://station/")!) == nil)
        #expect(DeepLink(url: URL(string: "glassradio://unknown/1")!) == nil)
    }

    @Test func stationShareLinkOpensStation() {
        let s = Station(id: "uuid-1", name: "Test", streamURL: URL(string: "https://example.com/s")!)
        #expect(DeepLink(url: s.appLink) == .station("uuid-1"))
    }
}

@Suite("Reminders")
struct ReminderPlannerTests {
    /// Monday 08:00 in Athens, one hour long.
    let slot = WeeklySlot(title: "Morning", weekday: 2, startMinute: 8 * 60, durationMinutes: 60, timeZoneID: "Europe/Athens")

    @Test func fourFutureRemindersOneWeekApart() throws {
        let now = Date(timeIntervalSince1970: 1_767_225_600) // 1 Jan 2026, outside daylight-saving changes
        let dates = ReminderPlanner.fireDates(for: slot, minutesBefore: 10, from: now)
        #expect(dates.count == 4)
        #expect(dates.allSatisfy { $0 > now })
        for (a, b) in zip(dates, dates.dropFirst()) { #expect(b.timeIntervalSince(a) == 7 * 86_400) }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "Europe/Athens"))
        let c = cal.dateComponents([.weekday, .hour, .minute], from: try #require(dates.first))
        #expect(c.weekday == 2 && c.hour == 7 && c.minute == 50)
    }

    @Test func followsStationDaylightSaving() throws {
        // 23 Mar 2026: the clocks change on Sunday 29 March in Athens; the show stays at 08:00 station time.
        let now = Date(timeIntervalSince1970: 1_774_224_000)
        let dates = ReminderPlanner.fireDates(for: slot, minutesBefore: 0, from: now, count: 3)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "Europe/Athens"))
        #expect(dates.map { cal.component(.hour, from: $0) } == [8, 8, 8])
    }

    @Test func skipsAReminderThatIsAlreadyPast() {
        // Monday 07:55 Athens = 05:55 UTC on 5 Jan 2026: the 10-minute reminder for today has passed.
        let now = Date(timeIntervalSince1970: 1_767_592_500)
        let dates = ReminderPlanner.fireDates(for: slot, minutesBefore: 10, from: now, count: 1)
        #expect(dates.count == 1)
        #expect(dates[0].timeIntervalSince(now) > 6 * 86_400)
    }
}

@Suite("Playlists")
struct PlaylistTests {
    let stations = [
        Station(id: "6c1f0f9a-0000-4000-8000-000000000001", name: "Κύμα 98.4", streamURL: URL(string: "https://stream.example/kyma.mp3")!,
                homepage: URL(string: "https://kyma.example"), tags: ["news", "greek"], countryCode: "GR", languages: ["greek"]),
        Station(id: "6c1f0f9a-0000-4000-8000-000000000002", name: "Radio Ñandú & Co", streamURL: URL(string: "https://stream.example/n.aac")!)
    ]

    @Test(arguments: PlaylistFormat.allCases)
    func roundTripKeepsNamesAndStreams(_ format: PlaylistFormat) throws {
        let data = try PlaylistCodec.encode(stations.map(StationPlaylist.entry), format: format, title: "Test")
        let back = try StationPlaylist.decode(data, fileExtension: format.fileExtension)
        #expect(back.map(\.name) == stations.map(\.name))
        #expect(back.map(\.streamURL) == stations.map(\.streamURL))
    }

    @Test func richFormatsKeepDirectoryIDs() throws {
        for format in [PlaylistFormat.json, .opml] {
            let data = try PlaylistCodec.encode(stations.map(StationPlaylist.entry), format: format, title: "Test")
            #expect(try StationPlaylist.decode(data, fileExtension: format.fileExtension).map(\.id) == stations.map(\.id))
        }
    }

    @Test func importedStationsWithoutIDsGetStableIDs() {
        let e = PlaylistEntry(name: "X", streamURL: URL(string: "http://a.example/s")!)
        #expect(StationPlaylist.station(e).id == StationPlaylist.station(e).id)
        #expect(StationPlaylist.station(e).id.hasPrefix("import-"))
    }
}

@Suite("Near Me")
struct GazetteerTests {
    @Test func bundledListLoadsAndFindsAthens() throws {
        let places = Gazetteer.load(from: Bundle.main.url(forResource: "cities", withExtension: "tsv"))
        #expect(places.count > 20_000)
        let near = try #require(Gazetteer.nearest(to: 37.98, 23.73, in: places))
        #expect(near.countryCode == "GR")
        #expect(near.region == "Attica")
    }

    @Test func distanceIsRoughlyRight() {
        // Athens to Thessaloniki is about 300 km.
        let d = Gazetteer.distance(37.98, 23.73, 40.64, 22.94)
        #expect((290...310).contains(d))
    }
}

@Suite("Transcripts")
struct TranscriptFormatTests {
    @Test func formatFromExtension() {
        #expect(AppModel.transcriptFormat(for: URL(string: "https://e.x/t.srt")!) == .srt)
        #expect(AppModel.transcriptFormat(for: URL(string: "https://e.x/t.VTT")!) == .vtt)
        #expect(AppModel.transcriptFormat(for: URL(string: "https://e.x/t")!) == .plain)
    }
}
