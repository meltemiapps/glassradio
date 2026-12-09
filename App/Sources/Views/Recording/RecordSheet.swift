import SwiftUI
import DesignSystem
import RadioBrowserKit
import RecordingKit

/// Record a station: from now, or at a time you choose. Shows the minutes left and offers more when they run out.
struct RecordSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    let station: Station

    enum When: Hashable { case now, later }
    @State private var when: When = .now
    @State private var title = ""
    @State private var minutes = 60
    @State private var start = Date().addingTimeInterval(3600)
    @State private var saving = false
    @State private var buying = false

    private static let lengths = [15, 30, 60, 90, 120, 180, 240, 360]

    var body: some View {
        let service = model.recording
        NavigationStack {
            Form {
                Section {
                    PillPicker(selection: $when, options: [(.now, String(localized: "Now")), (.later, String(localized: "Later"))],
                               identifierPrefix: "record-when")
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    if when == .later {
                        DatePicker("Starts", selection: $start, in: Date()...Date().addingTimeInterval(90 * 86_400))
                            .accessibilityIdentifier("record-start")
                    }
                    Picker(selection: $minutes) {
                        ForEach(Self.lengths, id: \.self) { Text(Self.length($0)).tag($0) }
                    } label: {
                        if when == .now { Text("Record for up to") } else { Text("Length") }
                    }
                    .accessibilityIdentifier("record-length")
                    TextField("Name (optional)", text: $title)
                        .accessibilityIdentifier("record-title")
                } header: { Text(station.name) } footer: {
                    if when == .now {
                        Text("Starts within a minute. You can stop it sooner from Recordings.")
                    } else {
                        Text("Times are in your time zone. Recordings are kept for 30 days.")
                    }
                }
                .listRowBackground(theme.rowBackground)

                Section {
                    if let left = service.balance?.remainingMinutes {
                        LabeledContent("Minutes left", value: Self.length(Int(left)))
                    }
                    Button { buying = true } label: { Label("Buy Minutes", systemImage: "cart") }
                        .accessibilityIdentifier("record-buy")
                } footer: {
                    if let problem = service.problem { Text(problem).foregroundStyle(theme.danger) }
                }
                .listRowBackground(theme.rowBackground)
            }
            .formStyle(.grouped)
            .skinBackdrop()
            .navigationTitle(Text("Record"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: {
                        if when == .now { Text("Record") } else { Text("Book") }
                    }
                        .disabled(saving)
                        .accessibilityIdentifier("record-save")
                }
            }
            .task {
                service.problem = nil
                if service.balance == nil { await service.refresh() }
            }
            .sheet(isPresented: $buying) { BuyMinutesView() }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let ok = when == .now
            ? await model.recording.recordNow(station, minutes: minutes, title: name.isEmpty ? nil : name)
            : await model.recording.book(station, start: start, minutes: minutes, title: name.isEmpty ? nil : name)
        if ok {
            model.show(when == .now ? String(localized: "Recording started") : String(localized: "Recording booked"), undo: nil)
            dismiss()
        }
    }

    /// "45 min", "1 hr, 30 min" in the listener's language.
    static func length(_ minutes: Int) -> String {
        Duration.seconds(max(0, minutes) * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

#Preview {
    let model = AppModel.preview()
    return RecordSheet(station: SampleDirectory.stations[0]).environment(model).modelContainer(model.container).skinned(.aegean)
}
