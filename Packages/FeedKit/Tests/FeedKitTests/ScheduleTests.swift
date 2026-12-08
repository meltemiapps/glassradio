import Foundation
import Testing
@testable import FeedKit

private func utc(_ s: String) -> Date { Fixture.iso(s) }

private func slot(_ weekday: Int, _ hour: Int, _ minute: Int = 0, minutes: Int = 60, zone: String) -> WeeklySlot {
    WeeklySlot(title: "Test Show", weekday: weekday, startMinute: hour * 60 + minute, durationMinutes: minutes, timeZoneID: zone)
}

@Suite("Weekly slots and DST")
struct WeeklySlotTests {
    // Europe/Athens, Sunday 29 March 2026: 03:00 EET jumps to 04:00 EEST.
    @Test func athensSpringForwardGapMovesToNextValidTime() {
        let s = slot(1, 3, 30, zone: "Europe/Athens")
        let occurrence = s.occurrence(onOrAfter: utc("2026-03-28T12:00:00Z"))
        #expect(occurrence.start == utc("2026-03-29T01:00:00Z")) // 04:00 EEST
        #expect(occurrence.duration == 3600)
        // The week before, 03:30 EET exists.
        #expect(s.occurrence(onOrAfter: utc("2026-03-21T12:00:00Z")).start == utc("2026-03-22T01:30:00Z"))
    }

    @Test func athensOffsetChangesAcrossSpringForward() {
        let s = slot(1, 8, zone: "Europe/Athens")
        let found = s.occurrences(in: DateInterval(start: utc("2026-03-21T00:00:00Z"), end: utc("2026-04-01T00:00:00Z")))
        #expect(found.map(\.start) == [utc("2026-03-22T06:00:00Z"), utc("2026-03-29T05:00:00Z")])
    }

    @Test func durationIsElapsedTimeAcrossTheGap() {
        // 02:00–04:00 by the clock would be one hour on this night; the slot lasts two real hours.
        let s = slot(1, 2, minutes: 120, zone: "Europe/Athens")
        let occurrence = s.occurrence(onOrAfter: utc("2026-03-28T12:00:00Z"))
        #expect(occurrence.start == utc("2026-03-29T00:00:00Z"))
        #expect(occurrence.end == utc("2026-03-29T02:00:00Z")) // 05:00 EEST
    }

    // Europe/Athens, Sunday 25 October 2026: 04:00 EEST falls back to 03:00 EET; 03:00–03:59 happens twice.
    @Test func athensFallBackUsesFirstRepeatedTime() {
        let s = slot(1, 3, 30, zone: "Europe/Athens")
        let occurrence = s.occurrence(onOrAfter: utc("2026-10-24T12:00:00Z"))
        #expect(occurrence.start == utc("2026-10-25T00:30:00Z")) // 03:30 EEST, the first one
        #expect(s.isOnAir(at: utc("2026-10-25T00:45:00Z")))
        // 03:45 the second time round: the show already aired.
        #expect(!s.isOnAir(at: utc("2026-10-25T01:45:00Z")))
        #expect(s.occurrence(onOrAfter: utc("2026-10-25T01:45:00Z")).start == utc("2026-11-01T01:30:00Z"))
    }

    @Test func athensOffsetChangesAcrossFallBack() {
        let s = slot(1, 10, zone: "Europe/Athens")
        let found = s.occurrences(in: DateInterval(start: utc("2026-10-17T00:00:00Z"), end: utc("2026-10-26T00:00:00Z")))
        #expect(found.map(\.start) == [utc("2026-10-18T07:00:00Z"), utc("2026-10-25T08:00:00Z")])
    }

    @Test func mexicoCityHasFixedUTCMinus6() throws {
        let zone = try #require(TimeZone(identifier: "America/Mexico_City"))
        #expect(zone.secondsFromGMT(for: utc("2026-01-15T12:00:00Z")) == -6 * 3600)
        #expect(zone.secondsFromGMT(for: utc("2026-07-15T12:00:00Z")) == -6 * 3600)
        let s = slot(2, 8, zone: "America/Mexico_City")
        #expect(s.occurrence(onOrAfter: utc("2026-01-04T00:00:00Z")).start == utc("2026-01-05T14:00:00Z"))
        #expect(s.occurrence(onOrAfter: utc("2026-04-05T00:00:00Z")).start == utc("2026-04-06T14:00:00Z"))
        #expect(s.occurrence(onOrAfter: utc("2026-07-05T00:00:00Z")).start == utc("2026-07-06T14:00:00Z"))
        #expect(s.occurrence(onOrAfter: utc("2026-11-01T00:00:00Z")).start == utc("2026-11-02T14:00:00Z"))
    }

    @Test func london() {
        // Sunday 29 March 2026: 01:00 GMT jumps to 02:00 BST.
        let gap = slot(1, 1, 30, zone: "Europe/London")
        #expect(gap.occurrence(onOrAfter: utc("2026-03-28T12:00:00Z")).start == utc("2026-03-29T01:00:00Z"))
        let morning = slot(1, 8, zone: "Europe/London")
        #expect(morning.occurrence(onOrAfter: utc("2026-03-21T12:00:00Z")).start == utc("2026-03-22T08:00:00Z"))
        #expect(morning.occurrence(onOrAfter: utc("2026-03-28T12:00:00Z")).start == utc("2026-03-29T07:00:00Z"))
        // Sunday 25 October 2026: 02:00 BST falls back to 01:00 GMT.
        #expect(gap.occurrence(onOrAfter: utc("2026-10-24T12:00:00Z")).start == utc("2026-10-25T00:30:00Z"))
        #expect(morning.occurrence(onOrAfter: utc("2026-10-24T12:00:00Z")).start == utc("2026-10-25T08:00:00Z"))
    }

    @Test func slotCrossingMidnight() {
        // Friday 23:00 for three hours, Athens (EET, UTC+2 in January).
        let s = slot(6, 23, minutes: 180, zone: "Europe/Athens")
        let saturdayEarly = utc("2026-01-09T23:30:00Z") // Saturday 01:30 local
        #expect(s.isOnAir(at: saturdayEarly))
        let current = s.occurrence(onOrAfter: saturdayEarly)
        #expect(current.start == utc("2026-01-09T21:00:00Z"))
        #expect(current.end == utc("2026-01-10T00:00:00Z"))
        #expect(!s.isOnAir(at: utc("2026-01-10T00:00:00Z"))) // end is exclusive
        #expect(s.occurrence(onOrAfter: utc("2026-01-10T00:00:00Z")).start == utc("2026-01-16T21:00:00Z"))
        let wall = WeeklySlot.localWallClock(for: saturdayEarly, in: s.timeZone)
        #expect(wall.weekday == 7 && wall.minute == 90)
    }

    @Test func isOnAirBoundaries() {
        let s = slot(2, 8, minutes: 120, zone: "Europe/Athens") // Monday 08:00–10:00 EET = 06:00–08:00Z
        #expect(!s.isOnAir(at: utc("2026-01-05T05:59:59Z")))
        #expect(s.isOnAir(at: utc("2026-01-05T06:00:00Z")))
        #expect(s.isOnAir(at: utc("2026-01-05T07:59:59Z")))
        #expect(!s.isOnAir(at: utc("2026-01-05T08:00:00Z")))
        #expect(!s.isOnAir(at: utc("2026-01-06T07:00:00Z")))
        #expect(s.occurrence(onOrAfter: utc("2026-01-05T07:00:00Z")).start == utc("2026-01-05T06:00:00Z"))
    }

    @Test func occurrencesIncludeOneAlreadyRunning() {
        let s = slot(6, 23, minutes: 180, zone: "Europe/Athens")
        let window = DateInterval(start: utc("2026-01-09T23:00:00Z"), end: utc("2026-01-24T00:00:00Z"))
        #expect(s.occurrences(in: window).map(\.start) == [
            utc("2026-01-09T21:00:00Z"), utc("2026-01-16T21:00:00Z"), utc("2026-01-23T21:00:00Z"),
        ])
    }

    @Test func codable() throws {
        let s = WeeklySlot(title: "Πρωινό", weekday: 2, startMinute: 480, durationMinutes: 120,
                           timeZoneID: "Europe/Athens", host: "Ρένα", summary: nil)
        #expect(try JSONDecoder().decode(WeeklySlot.self, from: JSONEncoder().encode(s)) == s)
    }
}

@Suite("ICS schedules")
struct ICSTests {
    private func parsed(_ zone: String = "Europe/Athens") throws -> [WeeklySlot] {
        try ICSScheduleParser.parse(data: Fixture.data("schedule.ics"), defaultTimeZone: #require(TimeZone(identifier: zone)))
    }

    @Test func weeklyByDayWithTZIDFoldingAndEscapes() throws {
        let morning = try parsed().filter { $0.title == "Morning Tide" }
        #expect(morning.map(\.weekday) == [2, 3, 4, 5, 6])
        for s in morning {
            #expect(s.startMinute == 480)
            #expect(s.durationMinutes == 120)
            #expect(s.timeZoneID == "Europe/Athens")
            #expect(s.host == "Quillfeather, Ada")
            #expect(s.summary == "News, weather; and music.\nCall in on the studio line. This description is folded across lines, as long ones are.")
        }
    }

    @Test func utcStartConvertsToDefaultZoneAndShiftsByDay() throws {
        let owl = try #require(try parsed().first { $0.title == "Night Owl" })
        // Friday 22:00Z is Saturday 00:00 in Athens: BYDAY=FR moves with it.
        #expect(owl.weekday == 7)
        #expect(owl.startMinute == 0)
        #expect(owl.durationMinutes == 150)
        #expect(owl.timeZoneID == "Europe/Athens")
        #expect(owl.host == "Corin Vale")
        #expect(owl.isOnAir(at: utc("2026-01-09T23:00:00Z")))

        let london = try #require(try parsed("Europe/London").first { $0.title == "Night Owl" })
        #expect(london.weekday == 6)
        #expect(london.startMinute == 22 * 60)
        #expect(london.timeZoneID == "Europe/London")
    }

    @Test func floatingDailyCancelledAndDedupe() throws {
        let slots = try parsed()
        let jazz = slots.filter { $0.title == "Floating Jazz" }
        #expect(jazz.count == 1) // the copy with DTEND instead of DURATION is identical
        #expect(jazz.first?.weekday == 1)
        #expect(jazz.first?.startMinute == 18 * 60)
        #expect(jazz.first?.timeZoneID == "Europe/Athens")
        #expect(jazz.first?.summary == nil)

        let news = slots.filter { $0.title == "Daily News" }
        #expect(news.map(\.weekday) == [1, 2, 3, 4, 5, 6, 7])
        #expect(news.allSatisfy { $0.startMinute == 720 && $0.durationMinutes == 15 })

        #expect(!slots.contains { $0.title == "Cancelled Show" })
        #expect(slots.count == 14)
        #expect(Set(slots.map(\.id)).count == 14)
        // Floating times follow the default zone given.
        let london = try parsed("Europe/London").first { $0.title == "Floating Jazz" }
        #expect(london?.timeZoneID == "Europe/London")
    }

    @Test func helpers() {
        #expect(ICSScheduleParser.isoDuration("PT2H30M") == 9000)
        #expect(ICSScheduleParser.isoDuration("P1D") == 86_400)
        #expect(ICSScheduleParser.isoDuration("P1W") == 604_800)
        #expect(ICSScheduleParser.isoDuration("-PT15M") == -900)
        #expect(ICSScheduleParser.isoDuration("PT1H0M5S") == 3605)
        #expect(ICSScheduleParser.isoDuration("2H") == nil)
        #expect(ICSScheduleParser.unescape(#"a\,b\;c\nd\\e"#) == "a,b;c\nd\\e")
        #expect(ICSScheduleParser.unfold("A:1\r\n  two\r\n\tthree\r\nB:2") == ["A:1 twothree", "B:2"])
    }

    @Test func rejectsNonCalendar() {
        #expect(throws: ScheduleError.notACalendar) {
            try ICSScheduleParser.parse(data: Data("<html></html>".utf8), defaultTimeZone: .gmt)
        }
    }
}

@Suite("Schedule JSON")
struct ScheduleJSONTests {
    @Test func parse() throws {
        let slots = try ScheduleJSONParser.parse(data: Fixture.data("schedule.json"))
        #expect(slots.count == 9)
        let morning = slots.filter { $0.title == "Πρωινό Κύμα" }
        #expect(morning.map(\.weekday) == [2, 3, 4, 5, 6])
        #expect(morning.first?.durationMinutes == 120)
        #expect(morning.first?.host == "Ρένα Ανεμώνη")
        #expect(morning.first?.summary == "Ειδήσεις, καιρός & μουσική.")
        let owl = try #require(slots.first { $0.title == "Night Owl" })
        #expect(owl.weekday == 7 && owl.startMinute == 23 * 60 && owl.durationMinutes == 180)
        #expect(slots.filter { $0.title == "Weekend Brunch" }.map(\.weekday) == [1, 7])
        #expect(slots.first { $0.title == "Mexico Relay" }?.timeZoneID == "America/Mexico_City")
    }

    @Test func roundTrip() throws {
        let slots = try ScheduleJSONParser.parse(data: Fixture.data("schedule.json"))
        let exported = try ScheduleJSONParser.export(slots)
        let again = try ScheduleJSONParser.parse(data: exported)
        #expect(Set(again.map(\.key)) == Set(slots.map(\.key)))
        #expect(again.count == slots.count)
        let text = String(decoding: exported, as: UTF8.self)
        #expect(text.contains("\"timeZone\" : \"Europe/Athens\""))
        #expect(text.contains("\"days\" : [\n        \"mon\",\n        \"tue\""))
        #expect(text.contains("\"end\" : \"02:00\""))
    }

    @Test func icsToJSONRoundTrip() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Athens"))
        let slots = try ICSScheduleParser.parse(data: Fixture.data("schedule.ics"), defaultTimeZone: zone)
        let again = try ScheduleJSONParser.parse(data: ScheduleJSONParser.export(slots))
        #expect(Set(again.map(\.key)) == Set(slots.map(\.key)))
    }

    @Test func fullDayAndErrors() throws {
        let day = Data(#"{"timeZone":"UTC","shows":[{"title":"Loop","days":["daily"],"start":"06:00","end":"06:00"}]}"#.utf8)
        let slots = try ScheduleJSONParser.parse(data: day)
        #expect(slots.count == 7 && slots.allSatisfy { $0.durationMinutes == 1440 })
        #expect(try ScheduleJSONParser.parse(data: ScheduleJSONParser.export(slots)).map(\.key) == slots.map(\.key))

        #expect(throws: ScheduleError.unknownTimeZone("Mars/Base")) {
            try ScheduleJSONParser.parse(data: Data(#"{"timeZone":"Mars/Base","shows":[]}"#.utf8))
        }
        #expect(throws: ScheduleError.invalidTime("8am")) {
            try ScheduleJSONParser.parse(data: Data(#"{"timeZone":"UTC","shows":[{"title":"x","days":["mon"],"start":"8am","end":"09:00"}]}"#.utf8))
        }
        #expect(throws: ScheduleError.unknownDay("funday")) {
            try ScheduleJSONParser.parse(data: Data(#"{"timeZone":"UTC","shows":[{"title":"x","days":["funday"],"start":"08:00","end":"09:00"}]}"#.utf8))
        }
        #expect(throws: ScheduleError.self) { try ScheduleJSONParser.parse(data: Data("[]".utf8)) }
    }
}

@Suite("Live item schedule")
struct LiveItemScheduleTests {
    @Test func pendingAndLiveBecomeSlots() throws {
        let feed = try FeedParser.parse(data: Fixture.data("podcast.rss"))
        let zone = try #require(TimeZone(identifier: "Europe/Athens"))
        let slots = LiveItemSchedule.slots(from: feed.liveItems, timeZone: zone)
        #expect(slots.count == 2) // the ended one is left out
        let live = try #require(slots.first { $0.title == "Sunday Night Live" })
        #expect(live.weekday == 1 && live.startMinute == 20 * 60 && live.durationMinutes == 120)
        #expect(live.host == "Ada Quillfeather")
        #expect(live.timeZoneID == "Europe/Athens")
        let next = try #require(slots.first { $0.title == "Next Week Live" })
        #expect(next.durationMinutes == 90 && next.host == "Bram Tollins")
    }
}
