import SwiftUI
import DesignSystem
import RecordingKit

/// The listener's cloud recordings: on now, coming up, recorded (play), and weekly repeats.
struct RecordingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var buying = false
    @State private var confirmDelete: Recording?

    var body: some View {
        let service = model.recording
        let now = Date()
        let active = service.recordings.filter(\.isActive).sorted { $0.start < $1.start }
        let done = service.recordings.filter { !$0.isActive }
        List {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Minutes left").font(.caption).foregroundStyle(theme.secondaryText)
                        Text(RecordSheet.length(Int(service.balance?.remainingMinutes ?? 0)))
                            .font(.title3.weight(.semibold).monospacedDigit())
                    }
                    Spacer()
                    Button { buying = true } label: { Label("Buy Minutes", systemImage: "cart") }
                        .glassButton()
                        .accessibilityIdentifier("recordings-buy")
                }
                if let problem = service.problem {
                    Text(problem).font(.footnote).foregroundStyle(theme.danger)
                }
            }
            .listRowBackground(theme.rowBackground)

            if !active.isEmpty {
                Section("On now and coming up") {
                    ForEach(active) { item in
                        RecordingRow(item: item, now: now)
                            .swipeActions { actions(for: item) }
                            .contextMenu { actions(for: item) }
                    }
                }
                .listRowBackground(theme.rowBackground)
            }

            Section("Recorded") {
                if done.isEmpty && !service.isLoading {
                    Text("Nothing recorded yet. Open a station and tap Record.").foregroundStyle(theme.secondaryText)
                }
                ForEach(done) { item in
                    // Not disabled when unplayable: a disabled row can't be swiped to delete.
                    Button { if item.status == .ready || item.status == .partial { model.playRecording(item) } } label: {
                        RecordingRow(item: item, now: now)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(item.status == .ready || item.status == .partial ? Text("Plays the recording") : Text(verbatim: ""))
                        .swipeActions { actions(for: item) }
                        .contextMenu { actions(for: item) }
                }
            }
            .listRowBackground(theme.rowBackground)

            if !service.repeats.isEmpty {
                Section {
                    ForEach(service.repeats) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title ?? item.station.name ?? "").font(.headline)
                            Text(repeatSummary(item)).font(.subheadline).foregroundStyle(theme.secondaryText)
                        }
                        .swipeActions {
                            Button(role: .destructive) { Task { await service.deleteRepeat(item) } } label: {
                                Label("Stop Repeating", systemImage: "repeat")
                            }
                        }
                    }
                } header: { Text("Every week") } footer: {
                    Text("Each week's recording appears above a week ahead. Stopping a repeat keeps what's already recorded.")
                }
                .listRowBackground(theme.rowBackground)
            }
        }
        .scrollContentBackground(.hidden)
        .skinBackdrop()
        .navigationTitle(Text("Recordings"))
        .overlay { if service.isLoading && service.recordings.isEmpty { ProgressView() } }
        .refreshable { await service.refresh() }
        .task { await service.refresh() }
        .sheet(isPresented: $buying) { BuyMinutesView() }
        .confirmationDialog(Text("Delete this recording?"), isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                            presenting: confirmDelete) { item in
            Button("Delete", role: .destructive) { Task { await service.delete(item) } }
        } message: { item in
            if item.isActive { Text("It won't be recorded. Minutes already used still count.") } else {
                Text("The recording and its audio are removed.")
            }
        }
    }

    @ViewBuilder
    private func actions(for item: Recording) -> some View {
        if item.status == .recording {
            Button { Task { await model.recording.stop(item) } } label: { Label("Stop", systemImage: "stop.fill") }
                .tint(theme.accent)
        }
        Button(role: .destructive) { confirmDelete = item } label: { Label("Delete", systemImage: "trash") }
    }

    private func repeatSummary(_ item: RecordingRepeat) -> String {
        let symbols = Calendar.current.shortWeekdaySymbols // Sunday first
        let order = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        let days = item.days.compactMap { order.firstIndex(of: $0).map { symbols[$0] } }.formatted(.list(type: .and, width: .short))
        let zone = TimeZone(identifier: item.timeZone)?.localizedName(for: .shortGeneric, locale: .current) ?? item.timeZone
        return "\(days) · \(item.startTime) (\(zone)) · \(RecordSheet.length(item.durationMinutes))"
    }
}

/// One recording: name, station, when, and where it's at.
struct RecordingRow: View {
    @Environment(\.theme) private var theme
    let item: Recording
    let now: Date

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title2).foregroundStyle(item.status == .recording ? theme.live : theme.accent)
                .frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title ?? item.station.name ?? "").font(.headline).foregroundStyle(theme.primaryText).lineLimit(2)
                if item.title != nil, let station = item.station.name {
                    Text(station).font(.subheadline).foregroundStyle(theme.secondaryText).lineLimit(1)
                }
                Text(item.start, format: .dateTime.weekday().day().month().hour().minute())
                    .font(.caption).foregroundStyle(theme.secondaryText)
                Text(statusText).font(.caption.weight(.semibold)).foregroundStyle(statusColour)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch item.status {
        case .recording: "record.circle.fill"
        case .scheduled: "calendar.badge.clock"
        case .ready, .partial: "play.circle.fill"
        case .processing: "hourglass"
        default: "exclamationmark.circle"
        }
    }

    private var statusText: String {
        let length = RecordSheet.length((item.recordedSeconds ?? 0) / 60)
        switch item.status {
        case .scheduled: return String(localized: "Booked · \(RecordSheet.length(Int(item.end.timeIntervalSince(item.start)) / 60))")
        case .recording:
            return item.stoppedBecause == "out_of_minutes"
                ? String(localized: "Recording · stops early: out of minutes") : String(localized: "Recording now")
        case .processing: return String(localized: "Finishing…")
        case .ready: return length
        case .partial: return String(localized: "\(length) · some of the stream was missing")
        case .failed: return String(localized: "Not recorded: the station's stream wasn't available")
        case .skipped: return String(localized: "Not recorded: no minutes left")
        case .unknown: return ""
        }
    }

    private var statusColour: Color {
        switch item.status {
        case .failed, .skipped: theme.danger
        case .recording: theme.live
        default: theme.secondaryText
        }
    }
}

#Preview {
    let model = AppModel.preview()
    return NavigationStack { RecordingsView() }.environment(model).modelContainer(model.container).skinned(.aegean)
}
