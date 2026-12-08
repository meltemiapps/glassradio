import Foundation

/// A show that airs every week at the same wall-clock time in the station's time zone.
///
/// Occurrences are computed with a Gregorian calendar in `timeZoneID`, so daylight-saving changes are honoured:
/// a start that falls in a spring-forward gap moves to the first valid time after the gap (`.nextTime`), and a start
/// in an autumn overlap uses the first of the two repeated times. The duration is elapsed time:
/// `end = start + durationMinutes * 60`, whatever the clocks do in between.
public struct WeeklySlot: Identifiable, Sendable, Equatable, Hashable, Codable {
    public var id: UUID
    public var title: String
    /// 1 = Sunday … 7 = Saturday (Gregorian).
    public var weekday: Int
    /// Wall-clock minutes after midnight in the station's zone, `0..<1440`.
    public var startMinute: Int
    public var durationMinutes: Int
    /// An IANA identifier such as "Europe/Athens". An unknown identifier is treated as UTC.
    public var timeZoneID: String
    public var host: String?
    public var summary: String?

    public init(id: UUID = UUID(), title: String, weekday: Int, startMinute: Int, durationMinutes: Int,
                timeZoneID: String, host: String? = nil, summary: String? = nil) {
        self.id = id
        self.title = title
        self.weekday = weekday
        self.startMinute = startMinute
        self.durationMinutes = durationMinutes
        self.timeZoneID = timeZoneID
        self.host = host
        self.summary = summary
    }

    public var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .gmt }

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal
    }

    private var duration: TimeInterval { TimeInterval(max(0, durationMinutes) * 60) }
    private var normalisedWeekday: Int { ((weekday - 1) % 7 + 7) % 7 + 1 }
    private var normalisedMinute: Int { ((startMinute % 1440) + 1440) % 1440 }

    /// The next airing whose end is after `date`. A show on air at `date` returns its current interval.
    public func occurrence(onOrAfter date: Date) -> DateInterval {
        let cal = calendar
        let today = cal.startOfDay(for: date)
        // Look back far enough to catch a show that started days ago and is still on air.
        let daysBack = Int((duration / 86_400).rounded(.up)) + 1
        for offset in -daysBack...8 {
            guard let start = start(onDayAt: offset, from: today, calendar: cal) else { continue }
            if start.addingTimeInterval(duration) > date || (duration == 0 && start >= date) {
                return DateInterval(start: start, duration: duration)
            }
        }
        return DateInterval(start: date, duration: duration)
    }

    /// Whether the show is airing at `date` (start inclusive, end exclusive).
    public func isOnAir(at date: Date) -> Bool {
        let occurrence = occurrence(onOrAfter: date)
        return occurrence.start <= date && date < occurrence.end
    }

    /// Every airing that overlaps `interval`, in order.
    public func occurrences(in interval: DateInterval) -> [DateInterval] {
        let cal = calendar
        let first = cal.startOfDay(for: interval.start)
        let daysBack = Int((duration / 86_400).rounded(.up)) + 1
        let days = Int((interval.duration / 86_400).rounded(.up)) + 2
        var result: [DateInterval] = []
        for offset in -daysBack...days {
            guard let start = start(onDayAt: offset, from: first, calendar: cal) else { continue }
            let end = start.addingTimeInterval(duration)
            let overlaps = duration == 0
                ? (start >= interval.start && start < interval.end)
                : (start < interval.end && end > interval.start)
            if overlaps, result.last?.start != start {
                result.append(DateInterval(start: start, end: end))
            }
        }
        return result
    }

    /// The weekday (1 = Sunday) and minute after midnight of `date` on the wall clock of `zone`.
    public static func localWallClock(for date: Date, in zone: TimeZone) -> (weekday: Int, minute: Int) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = cal.dateComponents([.weekday, .hour, .minute], from: date)
        return (c.weekday ?? 1, (c.hour ?? 0) * 60 + (c.minute ?? 0))
    }

    /// The start on the local day `offset` days after `day`, if that day is this slot's weekday.
    private func start(onDayAt offset: Int, from day: Date, calendar cal: Calendar) -> Date? {
        guard let shifted = cal.date(byAdding: .day, value: offset, to: day) else { return nil }
        let dayStart = cal.startOfDay(for: shifted)
        guard cal.component(.weekday, from: dayStart) == normalisedWeekday else { return nil }
        let match = DateComponents(hour: normalisedMinute / 60, minute: normalisedMinute % 60)
        guard let start = cal.nextDate(after: dayStart.addingTimeInterval(-1), matching: match,
                                       matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward),
              cal.isDate(start, inSameDayAs: dayStart) else { return nil }
        return start
    }
}

extension WeeklySlot {
    /// The slot without its id, for de-duplication.
    struct Key: Hashable {
        var title: String, weekday: Int, startMinute: Int, durationMinutes: Int, timeZoneID: String
        var host: String?, summary: String?
    }

    var key: Key {
        Key(title: title, weekday: weekday, startMinute: startMinute, durationMinutes: durationMinutes,
            timeZoneID: timeZoneID, host: host, summary: summary)
    }

    /// Removes slots identical apart from their id, keeping the first, then sorts by weekday, start and title.
    static func deduplicated(_ slots: [WeeklySlot]) -> [WeeklySlot] {
        var seen = Set<Key>()
        return slots.filter { seen.insert($0.key).inserted }
            .sorted { ($0.weekday, $0.startMinute, $0.title) < ($1.weekday, $1.startMinute, $1.title) }
    }
}

/// Errors from the schedule parsers.
public enum ScheduleError: Error, Sendable, Equatable, LocalizedError {
    case notACalendar
    case malformed(String)
    case unknownTimeZone(String)
    case invalidTime(String)
    case unknownDay(String)

    public var errorDescription: String? {
        switch self {
        case .notACalendar: "The data is not an iCalendar file."
        case .malformed(let reason): "The schedule could not be read: \(reason)."
        case .unknownTimeZone(let id): "Unknown time zone \"\(id)\"."
        case .invalidTime(let s): "Invalid time \"\(s)\"; expected HH:mm."
        case .unknownDay(let s): "Unknown day \"\(s)\"."
        }
    }
}

/// Turns `podcast:liveItem`s into schedule slots.
public enum LiveItemSchedule {
    /// Each pending or live item with a start and a later end becomes one slot on the weekday of its start,
    /// on the wall clock of `timeZone`, titled with the item title and hosted by its first `host` person.
    ///
    /// This is an approximation: live items are one-off events, and a slot repeats every week. Use it to show
    /// what a station has announced, not as a recurring timetable. Identical slots are merged.
    public static func slots(from items: [LiveItem], timeZone: TimeZone) -> [WeeklySlot] {
        let slots = items.compactMap { item -> WeeklySlot? in
            guard item.status != .ended, let start = item.start, let end = item.end, end > start else { return nil }
            let wall = WeeklySlot.localWallClock(for: start, in: timeZone)
            let minutes = Int((end.timeIntervalSince(start) / 60).rounded())
            let host = item.persons.first { $0.role == "host" }?.name
            return WeeklySlot(title: item.title, weekday: wall.weekday, startMinute: wall.minute,
                              durationMinutes: max(1, minutes), timeZoneID: timeZone.identifier,
                              host: host, summary: item.summary)
        }
        return WeeklySlot.deduplicated(slots)
    }
}
