import Foundation

/// Reads a station timetable from an iCalendar (RFC 5545) file.
///
/// Supported: line unfolding; `DTSTART;TZID=Europe/Athens:20260105T080000`, UTC (`…Z`, converted to the wall clock of
/// `defaultTimeZone`), floating times and all-day dates (in `defaultTimeZone`); `DTEND` or `DURATION` (`PT2H30M`);
/// `RRULE:FREQ=WEEKLY;BYDAY=MO,TU` (one slot per day; without `BYDAY`, the start's weekday) and `FREQ=DAILY`
/// (seven slots, or the `BYDAY` days); other events become one slot on their start's weekday. `SUMMARY` is the title,
/// `DESCRIPTION` the summary (with `\n`, `\,`, `\;` and `\\` unescaped), `X-HOST` or `ORGANIZER;CN=` the host.
/// Cancelled events are skipped. An event with neither `DTEND` nor `DURATION` lasts 60 minutes (one day if all-day).
/// `INTERVAL`, `COUNT`, `UNTIL` and `EXDATE` are ignored: a slot is a weekly pattern, not a list of dates.
/// Identical slots are merged; the result is sorted by weekday and start.
public enum ICSScheduleParser {
    public static func parse(data: Data, defaultTimeZone: TimeZone) throws -> [WeeklySlot] {
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\u{FEFF}", with: "")
        let lines = unfold(text)
        guard lines.contains(where: { $0.uppercased().hasPrefix("BEGIN:VCALENDAR") }) else {
            throw ScheduleError.notACalendar
        }
        var slots: [WeeklySlot] = []
        var event: [ContentLine]?
        var nesting: [String] = []
        for raw in lines {
            guard let line = ContentLine(raw) else { continue }
            if line.name == "BEGIN" {
                let component = line.value.uppercased()
                nesting.append(component)
                if component == "VEVENT" { event = [] }
                continue
            }
            if line.name == "END" {
                let component = line.value.uppercased()
                if component == "VEVENT", let lines = event {
                    slots += makeSlots(lines, defaultTimeZone: defaultTimeZone)
                    event = nil
                }
                if nesting.last == component { nesting.removeLast() }
                continue
            }
            // Only the event's own properties: not those of a nested VALARM.
            if nesting.last == "VEVENT" { event?.append(line) }
        }
        return WeeklySlot.deduplicated(slots)
    }

    // MARK: Lines

    /// RFC 5545 3.1: a line starting with a space or tab continues the previous one.
    static func unfold(_ text: String) -> [String] {
        let normalised = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var out: [String] = []
        for line in normalised.components(separatedBy: "\n") {
            if let first = line.first, first == " " || first == "\t", !out.isEmpty {
                out[out.count - 1] += line.dropFirst()
            } else {
                out.append(line)
            }
        }
        return out.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    struct ContentLine {
        var name: String
        var params: [String: String]
        var value: String

        init?(_ line: String) {
            // The value starts at the first colon outside a quoted parameter value.
            var inQuotes = false
            var colon: String.Index?
            for i in line.indices {
                let c = line[i]
                if c == "\"" { inQuotes.toggle() } else if c == ":", !inQuotes { colon = i; break }
            }
            guard let colon else { return nil }
            let head = line[..<colon]
            value = String(line[line.index(after: colon)...])
            var parts: [String] = []
            var current = ""
            inQuotes = false
            for c in head {
                if c == "\"" { inQuotes.toggle(); current.append(c) } else if c == ";", !inQuotes {
                    parts.append(current); current = ""
                } else { current.append(c) }
            }
            parts.append(current)
            name = parts[0].uppercased()
            var params: [String: String] = [:]
            for p in parts.dropFirst() {
                guard let eq = p.firstIndex(of: "=") else { continue }
                let key = p[..<eq].uppercased()
                var v = String(p[p.index(after: eq)...])
                if v.hasPrefix("\""), v.hasSuffix("\""), v.count >= 2 { v = String(v.dropFirst().dropLast()) }
                params[key] = v
            }
            self.params = params
        }
    }

    // MARK: Events

    private struct Moment {
        var date: Date
        var zone: TimeZone
        var isAllDay: Bool
        var isUTCSource = false
    }

    private static func makeSlots(_ lines: [ContentLine], defaultTimeZone: TimeZone) -> [WeeklySlot] {
        func first(_ name: String) -> ContentLine? { lines.first { $0.name == name } }
        if first("STATUS")?.value.uppercased() == "CANCELLED" { return [] }
        guard let dtstart = first("DTSTART"), let start = moment(dtstart, defaultTimeZone: defaultTimeZone) else { return [] }

        var minutes = start.isAllDay ? 1440 : 60
        if let dtend = first("DTEND"), let end = moment(dtend, defaultTimeZone: start.zone) {
            minutes = Int((end.date.timeIntervalSince(start.date) / 60).rounded())
        } else if let duration = first("DURATION"), let seconds = isoDuration(duration.value) {
            minutes = Int((seconds / 60).rounded())
        }
        guard minutes > 0 else { return [] }

        let wall = WeeklySlot.localWallClock(for: start.date, in: start.zone)
        let title = unescape(first("SUMMARY")?.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = first("DESCRIPTION").map { unescape($0.value).trimmingCharacters(in: .whitespacesAndNewlines) }
        let host = first("X-HOST").map { unescape($0.value).trimmingCharacters(in: .whitespaces) }
            ?? first("ORGANIZER")?.params["CN"]?.trimmingCharacters(in: .whitespaces)

        var weekdays = [wall.weekday]
        if let rrule = first("RRULE") {
            let rule = Dictionary(rrule.value.split(separator: ";").compactMap { part -> (String, String)? in
                let kv = part.split(separator: "=", maxSplits: 1)
                return kv.count == 2 ? (kv[0].uppercased(), kv[1].uppercased()) : nil
            }, uniquingKeysWith: { a, _ in a })
            let byDay = (rule["BYDAY"] ?? "").split(separator: ",").compactMap { weekday(fromICS: String($0)) }
            // BYDAY is relative to DTSTART's own zone. If converting a UTC start moved it to another day, shift the days.
            let shift = dayShift(start: start, wallWeekday: wall.weekday)
            let shifted = byDay.map { (($0 - 1 + shift) % 7 + 7) % 7 + 1 }
            switch rule["FREQ"] {
            case "WEEKLY": if !shifted.isEmpty { weekdays = shifted }
            case "DAILY": weekdays = shifted.isEmpty ? Array(1...7) : shifted
            default: break
            }
        }
        return weekdays.map {
            WeeklySlot(title: title, weekday: $0, startMinute: wall.minute, durationMinutes: minutes,
                       timeZoneID: start.zone.identifier, host: host?.isEmpty == false ? host : nil,
                       summary: summary?.isEmpty == false ? summary : nil)
        }
    }

    /// Days between the start's weekday in UTC (where a `…Z` BYDAY is anchored) and on the local wall clock.
    private static func dayShift(start: Moment, wallWeekday: Int) -> Int {
        guard start.isUTCSource else { return 0 }
        let utcWeekday = WeeklySlot.localWallClock(for: start.date, in: .gmt).weekday
        var d = wallWeekday - utcWeekday
        if d > 3 { d -= 7 }
        if d < -3 { d += 7 }
        return d
    }

    private static func moment(_ line: ContentLine, defaultTimeZone: TimeZone) -> Moment? {
        let raw = line.value.trimmingCharacters(in: .whitespaces)
        let isUTC = raw.hasSuffix("Z") || raw.hasSuffix("z")
        let digits = raw.filter(\.isNumber)
        let isAllDay = line.params["VALUE"]?.uppercased() == "DATE" || !raw.contains("T")
        var zone = defaultTimeZone
        if !isUTC, let tzid = line.params["TZID"] {
            zone = timeZone(tzid) ?? defaultTimeZone
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = isUTC ? .gmt : zone
        guard digits.count >= 8, let year = Int(digits.prefix(4)), let month = Int(digits.dropFirst(4).prefix(2)),
              let day = Int(digits.dropFirst(6).prefix(2)) else { return nil }
        var c = DateComponents(year: year, month: month, day: day, hour: 0, minute: 0, second: 0)
        if !isAllDay, digits.count >= 12 {
            c.hour = Int(digits.dropFirst(8).prefix(2))
            c.minute = Int(digits.dropFirst(10).prefix(2))
            c.second = Int(digits.dropFirst(12).prefix(2)) ?? 0
        }
        guard let date = cal.date(from: c) else { return nil }
        return Moment(date: date, zone: zone, isAllDay: isAllDay, isUTCSource: isUTC)
    }

    /// IANA identifiers, also when prefixed the way some exporters do ("/mozilla.org/20050126_1/Europe/Athens").
    private static func timeZone(_ tzid: String) -> TimeZone? {
        if let z = TimeZone(identifier: tzid) { return z }
        let parts = tzid.split(separator: "/")
        for n in [3, 2, 1] where parts.count >= n {
            if let z = TimeZone(identifier: parts.suffix(n).joined(separator: "/")) { return z }
        }
        return nil
    }

    /// RFC 5545 duration: `[+-]P[nW][nD][T[nH][nM][nS]]`.
    static func isoDuration(_ raw: String) -> TimeInterval? {
        var s = Substring(raw.trimmingCharacters(in: .whitespaces).uppercased())
        var sign: Double = 1
        if s.first == "-" { sign = -1; s = s.dropFirst() } else if s.first == "+" { s = s.dropFirst() }
        guard s.first == "P" else { return nil }
        s = s.dropFirst()
        var total: Double = 0
        var number = ""
        var inTime = false
        var sawUnit = false
        for c in s {
            if c.isNumber { number.append(c); continue }
            if c == "T" { inTime = true; continue }
            guard let n = Double(number) else { return nil }
            number = ""
            sawUnit = true
            switch (c, inTime) {
            case ("W", false): total += n * 604_800
            case ("D", false): total += n * 86_400
            case ("H", true): total += n * 3_600
            case ("M", true): total += n * 60
            case ("S", true): total += n
            default: return nil
            }
        }
        guard sawUnit, number.isEmpty else { return nil }
        return sign * total
    }

    /// RFC 5545 TEXT unescaping: `\n` / `\N` newline, `\,` `\;` `\\`.
    static func unescape(_ s: String) -> String {
        var out = ""
        var escaping = false
        for c in s {
            if escaping {
                switch c {
                case "n", "N": out.append("\n")
                default: out.append(c)
                }
                escaping = false
            } else if c == "\\" {
                escaping = true
            } else {
                out.append(c)
            }
        }
        if escaping { out.append("\\") }
        return out
    }

    private static func weekday(fromICS raw: String) -> Int? {
        let code = raw.trimmingCharacters(in: .whitespaces).filter(\.isLetter).uppercased()
        return ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7][code]
    }
}

