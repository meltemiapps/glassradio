import Foundation
import UserNotifications
import FeedKit
import Persistence

/// Pure maths for show reminders, so it can be tested without notifications.
nonisolated enum ReminderPlanner {
    /// The next `count` reminder times for a weekly show: `minutesBefore` before each start, all in the future.
    /// Start times come from the show's own time zone (so they follow the station's daylight-saving changes, not
    /// the listener's).
    static func fireDates(for slot: WeeklySlot, minutesBefore: Int, from now: Date, count: Int = 4) -> [Date] {
        var dates: [Date] = []
        var cursor = now
        var guardCounter = 0
        while dates.count < count, guardCounter < count * 3 {
            guardCounter += 1
            let occurrence = slot.occurrence(onOrAfter: cursor)
            let fire = occurrence.start.addingTimeInterval(-Double(minutesBefore) * 60)
            if fire > now { dates.append(fire) }
            // Move past this start so the next loop finds the following week.
            cursor = occurrence.start.addingTimeInterval(max(60, occurrence.duration))
        }
        return dates
    }
}

extension ScheduledShow {
    var slot: WeeklySlot {
        WeeklySlot(id: showID, title: title, weekday: weekday, startMinute: startMinute, durationMinutes: durationMinutes,
                   timeZoneID: timeZoneID, host: host.isEmpty ? nil : host, summary: summary.isEmpty ? nil : summary)
    }
}

/// Local notifications before shows, with a "Play now" action. Notifications are scheduled four weeks ahead as
/// one-off triggers (a repeating local trigger would drift when the station's and the listener's daylight-saving
/// dates differ), and topped up every launch.
@MainActor
final class ReminderService: NSObject, UNUserNotificationCenterDelegate {
    static let category = "SHOW_REMINDER"
    static let playAction = "PLAY_NOW"
    static let alarmCategory = "WAKE_ALARM"

    var onPlayRequest: ((String) -> Void)?
    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
        let play = UNNotificationAction(identifier: Self.playAction, title: String(localized: "Play now"), options: [.foreground])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [play], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.alarmCategory, actions: [play], intentIdentifiers: [])
        ])
    }

    /// Asks for permission the first time a reminder is set. Returns whether reminders can be shown.
    func requestPermission() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default: return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        }
    }

    func reschedule(shows: [ScheduledShow], now: Date = Date()) async {
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("show-") }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        for show in shows where show.hasReminder {
            guard let station = show.station else { continue }
            let dates = ReminderPlanner.fireDates(for: show.slot, minutesBefore: show.reminderMinutes, from: now)
            for (n, date) in dates.enumerated() {
                let content = UNMutableNotificationContent()
                content.title = show.title
                content.body = show.reminderMinutes == 0
                    ? String(localized: "Starting now on \(station.name)")
                    : String(localized: "Starts in \(show.reminderMinutes) min on \(station.name)")
                content.sound = .default
                content.categoryIdentifier = Self.category
                content.userInfo = ["stationID": station.stationID]
                content.threadIdentifier = station.stationID
                let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                let request = UNNotificationRequest(identifier: "show-\(show.showID.uuidString)-\(n)", content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
                try? await center.add(request)
            }
        }
    }

    /// Schedules a notification alarm (macOS, and iOS when AlarmKit isn't allowed).
    func scheduleNotificationAlarm(_ alarm: WakeAlarm) async {
        await cancelNotificationAlarm(alarm)
        guard alarm.isEnabled else { return }
        let days = alarm.weekdays.isEmpty ? [nil] : alarm.weekdays.map { Optional($0) }
        for (n, day) in days.enumerated() {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Good morning")
            content.body = String(localized: "Tap to play \(alarm.stationName)")
            content.sound = .defaultCritical
            content.categoryIdentifier = Self.alarmCategory
            content.userInfo = ["stationID": alarm.stationID]
            var components = DateComponents(hour: alarm.hour, minute: alarm.minute)
            components.weekday = day
            let request = UNNotificationRequest(identifier: "alarm-\(alarm.alarmID.uuidString)-\(n)", content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: day != nil))
            try? await center.add(request)
        }
    }

    func cancelNotificationAlarm(_ alarm: WakeAlarm) async {
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("alarm-\(alarm.alarmID.uuidString)") }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    // MARK: Delegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let stationID = response.notification.request.content.userInfo["stationID"] as? String
        let action = response.actionIdentifier
        guard let stationID else { return }
        await MainActor.run {
            // "Play now", or a tap on the reminder or alarm itself, plays the station.
            if action == Self.playAction || action == UNNotificationDefaultActionIdentifier {
                onPlayRequest?(stationID)
            }
        }
    }
}
