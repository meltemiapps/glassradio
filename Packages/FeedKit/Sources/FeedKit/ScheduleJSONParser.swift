import Foundation

/// Reads and writes Glass Radio's schedule JSON.
///
/// Format:
/// ```json
/// {
///   "timeZone": "Europe/Athens",
///   "shows": [
///     { "title": "Morning Tide", "days": ["mon", "tue"], "start": "08:00", "end": "10:00",
///       "host": "A. Host", "summary": "News and music." }
///   ]
/// }
/// ```
/// - `timeZone`: IANA identifier for the station's wall clock. Required.
/// - `shows[].days`: three-letter English day names (`sun` … `sat`; full names and any case accepted), or the
///   shorthands `daily`, `weekdays` (mon–fri) and `weekends` (sat, sun).
/// - `start`, `end`: `HH:mm`, 24-hour wall clock. `end` earlier than `start` crosses midnight (`"22:00"`–`"01:00"`
///   is three hours, starting on the listed day); `end` equal to `start` means 24 hours; `"24:00"` is accepted as an end.
/// - `title` is required; `host` and `summary` are optional.
/// - `shows[].timeZone` (optional) overrides the top-level zone for one show. `export` writes it only for slots
///   whose zone differs from the most common one.
///
/// Durations longer than 24 hours cannot be expressed and are written modulo 24 hours.
public enum ScheduleJSONParser {
    private struct File: Codable {
        var timeZone: String
        var shows: [Show]
    }

    private struct Show: Codable {
        var title: String
        var days: [String]
        var start: String
        var end: String
        var host: String?
        var summary: String?
        var timeZone: String?
    }

    public static func parse(data: Data) throws -> [WeeklySlot] {
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            throw ScheduleError.malformed("expected {\"timeZone\": …, \"shows\": […]}")
        }
        guard TimeZone(identifier: file.timeZone) != nil else { throw ScheduleError.unknownTimeZone(file.timeZone) }
        var slots: [WeeklySlot] = []
        for show in file.shows {
            let zone = show.timeZone ?? file.timeZone
            guard TimeZone(identifier: zone) != nil else { throw ScheduleError.unknownTimeZone(zone) }
            let start = try minutes(show.start, allowing24: false)
            let end = try minutes(show.end, allowing24: true)
            var duration = end - start
            if duration <= 0 { duration += 1440 }
            let days = try show.days.flatMap(weekdays)
            let host = show.host?.trimmingCharacters(in: .whitespacesAndNewlines)
            let summary = show.summary?.trimmingCharacters(in: .whitespacesAndNewlines)
            for day in days {
                slots.append(WeeklySlot(title: show.title, weekday: day, startMinute: start, durationMinutes: duration,
                                        timeZoneID: zone, host: host?.isEmpty == false ? host : nil,
                                        summary: summary?.isEmpty == false ? summary : nil))
            }
        }
        return WeeklySlot.deduplicated(slots)
    }

    /// Writes slots as schedule JSON. Slots that differ only in weekday are grouped into one show.
    /// The output is pretty-printed with sorted keys, so it diffs well.
    public static func export(_ slots: [WeeklySlot]) throws -> Data {
        let zoneCounts = Dictionary(slots.map { ($0.timeZoneID, 1) }, uniquingKeysWith: +)
        let mainZone = zoneCounts.max { a, b in a.value != b.value ? a.value < b.value : a.key > b.key }?.key
            ?? TimeZone.current.identifier

        struct GroupKey: Hashable {
            var title: String, start: Int, duration: Int, zone: String, host: String?, summary: String?
        }
        var order: [GroupKey] = []
        var days: [GroupKey: [Int]] = [:]
        for slot in slots {
            let key = GroupKey(title: slot.title, start: slot.startMinute, duration: slot.durationMinutes,
                               zone: slot.timeZoneID, host: slot.host, summary: slot.summary)
            if days[key] == nil { order.append(key) }
            days[key, default: []].append(slot.weekday)
        }
        // Monday first, as printed timetables usually are.
        let dayOrder = [2, 3, 4, 5, 6, 7, 1]
        let shows = order.map { key in
            let list = Set(days[key] ?? []).sorted { (dayOrder.firstIndex(of: $0) ?? 0) < (dayOrder.firstIndex(of: $1) ?? 0) }
            return Show(title: key.title, days: list.map { dayNames[(($0 - 1) % 7 + 7) % 7] },
                        start: clock(key.start), end: clock(key.start + key.duration),
                        host: key.host, summary: key.summary, timeZone: key.zone == mainZone ? nil : key.zone)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(File(timeZone: mainZone, shows: shows))
    }

    private static let dayNames = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

    private static func weekdays(_ raw: String) throws -> [Int] {
        let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        switch s {
        case "daily", "everyday", "all": return Array(1...7)
        case "weekdays": return [2, 3, 4, 5, 6]
        case "weekends", "weekend": return [7, 1]
        default:
            guard s.count >= 3, let i = dayNames.firstIndex(of: String(s.prefix(3))) else { throw ScheduleError.unknownDay(raw) }
            let full = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"][i]
            guard s.count == 3 || full.hasPrefix(s) else { throw ScheduleError.unknownDay(raw) }
            return [i + 1]
        }
    }

    private static func minutes(_ raw: String, allowing24: Bool) throws -> Int {
        let parts = raw.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2, parts[1].count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0...59).contains(m) else { throw ScheduleError.invalidTime(raw) }
        if allowing24, h == 24, m == 0 { return 1440 }
        guard (0...23).contains(h) else { throw ScheduleError.invalidTime(raw) }
        return h * 60 + m
    }

    private static func clock(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
}
