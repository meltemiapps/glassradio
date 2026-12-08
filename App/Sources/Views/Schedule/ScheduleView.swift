import SwiftUI
import SwiftData
import DesignSystem
import Persistence
import FeedKit

/// What's on now across the listener's stations, and the week ahead in their own time, with station time alongside.
struct ScheduleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query(sort: [SortDescriptor(\ScheduledShow.weekday), SortDescriptor(\ScheduledShow.startMinute)]) private var shows: [ScheduledShow]
    @State private var editing: ScheduledShow?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if shows.isEmpty {
                        StateMessage(symbol: "calendar.badge.plus", title: Text("No shows yet"),
                                     message: Text("Open a station's profile and add its shows to see what's on and get reminders."),
                                     actionTitle: Text("Go to Favourites")) { model.section = .favourites }
                    } else {
                        let onNow = shows.filter { $0.slot.isOnAir(at: now) }
                        SectionTitle(Text("On now"))
                        if onNow.isEmpty {
                            Text("Nothing from your stations is on right now.").font(.subheadline).foregroundStyle(theme.secondaryText)
                        }
                        ForEach(onNow) { show in
                            HStack(spacing: 8) {
                                Button { editing = show } label: { ShowRow(show: show, stationName: show.station?.name, now: now) }
                                    .buttonStyle(.plain)
                                if let station = show.station?.station { PlayButton(station: station) }
                            }
                        }
                        ForEach(days(now: now), id: \.date) { day in
                            SectionTitle(Text(day.date, format: .dateTime.weekday(.wide).day().month()))
                            ForEach(day.items, id: \.show.showID) { entry in
                                Button { editing = entry.show } label: { ShowRow(show: entry.show, stationName: entry.show.station?.name, now: now) }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("schedule-\(entry.show.title)")
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 32)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .skinBackdrop()
        .navigationTitle(Text("Schedule"))
        .sheet(item: $editing) { show in
            if let station = show.station?.station { ShowEditor(station: station, show: show) }
        }
    }

    private struct Day { var date: Date; var items: [(start: Date, show: ScheduledShow)] }

    /// The next seven days in the listener's time zone, each with the shows starting that day.
    private func days(now: Date) -> [Day] {
        let week = DateInterval(start: now, duration: 7 * 86_400)
        var entries: [(Date, ScheduledShow)] = []
        for show in shows {
            for occurrence in show.slot.occurrences(in: week) where occurrence.start >= now { entries.append((occurrence.start, show)) }
        }
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.0) }
        return grouped.keys.sorted().map { day in
            Day(date: day, items: (grouped[day] ?? []).sorted { $0.0 < $1.0 }.map { (start: $0.0, show: $0.1) })
        }
    }
}

#Preview("Schedule") {
    let model = AppModel(inMemory: true)
    return NavigationStack { ScheduleView() }.environment(model).modelContainer(model.container).skinned(.aegean)
}
