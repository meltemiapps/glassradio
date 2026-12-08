import Foundation
import SwiftUI
import Persistence
#if os(iOS)
import AlarmKit
#endif

/// Wake to a station. On iPhone and iPad the system alarm (AlarmKit) rings even in Silent mode and offers "Play",
/// which opens Glass Radio and plays the station. On the Mac a notification alarm offers the same.
@MainActor
enum AlarmService {
    #if os(iOS)
    nonisolated struct Metadata: AlarmMetadata {}
    #endif

    /// Schedules (or reschedules) an alarm. Returns false when the listener hasn't allowed alarms.
    static func schedule(_ alarm: WakeAlarm, reminders: ReminderService) async -> Bool {
        #if os(iOS)
        let manager = AlarmManager.shared
        var state = manager.authorizationState
        if state == .notDetermined { state = (try? await manager.requestAuthorization()) ?? .denied }
        guard state == .authorized else {
            // Fall back to a notification alarm.
            guard await reminders.requestPermission() else { return false }
            await reminders.scheduleNotificationAlarm(alarm)
            return true
        }
        try? manager.cancel(id: alarm.alarmID)
        guard alarm.isEnabled else { return true }
        let weekdays: [Locale.Weekday] = alarm.weekdays.compactMap { day in
            [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday][safe: day - 1]
        }
        let schedule = Alarm.Schedule.relative(Alarm.Schedule.Relative(
            time: Alarm.Schedule.Relative.Time(hour: alarm.hour, minute: alarm.minute),
            repeats: weekdays.isEmpty ? .never : .weekly(weekdays)))
        let play = AlarmButton(text: "Play", textColor: .white, systemImageName: "play.fill")
        let stop = AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill")
        let alert = AlarmPresentation.Alert(title: LocalizedStringResource("Wake up to \(alarm.stationName)"),
                                            stopButton: stop, secondaryButton: play, secondaryButtonBehavior: .custom)
        let attributes = AlarmAttributes<Metadata>(presentation: AlarmPresentation(alert: alert), metadata: Metadata(),
                                                   tintColor: Color(red: 0.36, green: 0.78, blue: 0.78))
        let configuration = AlarmManager.AlarmConfiguration<Metadata>.alarm(
            schedule: schedule, attributes: attributes, secondaryIntent: AlarmPlayIntent(stationID: alarm.stationID))
        do {
            _ = try await manager.schedule(id: alarm.alarmID, configuration: configuration)
            return true
        } catch {
            return false
        }
        #else
        guard await reminders.requestPermission() else { return false }
        await reminders.scheduleNotificationAlarm(alarm)
        return true
        #endif
    }

    static func cancel(_ alarm: WakeAlarm, reminders: ReminderService) async {
        #if os(iOS)
        try? AlarmManager.shared.cancel(id: alarm.alarmID)
        #endif
        await reminders.cancelNotificationAlarm(alarm)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
