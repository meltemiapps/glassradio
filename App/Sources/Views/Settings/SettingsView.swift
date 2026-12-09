import SwiftUI
import SwiftData
import DesignSystem
import RadioBrowserKit
import Persistence

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @State private var mirror: String?
    @State private var recordingIntro = false
    @State private var confirmErase = false

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section("Look") {
                PillPicker(selection: $settings.skin, options: [(.aegean, String(localized: "Aegean")), (.light, String(localized: "Light"))],
                           identifierPrefix: "skin")
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                Toggle("Show Latin readings of names", isOn: $settings.showLatinNames)
            }
            .listRowBackground(theme.rowBackground)

            Section {
                Picker("Home region", selection: $settings.homeRegion) {
                    Text("From this device's region").tag("")
                    ForEach(LocaleSorting.sorted(model.countries, by: { model.countryName(for: $0.code, fallback: $0.name) })) { c in
                        Text(model.countryName(for: c.code, fallback: c.name)).tag(c.code)
                    }
                }
                .accessibilityIdentifier("home-region")
            } header: { Text("Discover") } footer: {
                Text("The first screen shows popular stations from this region. It uses your region setting, not your location.")
            }
            .listRowBackground(theme.rowBackground)

            Section {
                Picker("Buffer", selection: $settings.bufferSeconds) {
                    Text("Automatic").tag(0.0)
                    ForEach([5.0, 10.0, 20.0, 30.0], id: \.self) { Text("\(Int($0)) seconds").tag($0) }
                }
                Toggle("Low data mode", isOn: $settings.lowDataMode)
            } header: { Text("Playback") } footer: {
                Text("A longer buffer rides out weak signal. Low data mode asks streams for their lowest quality.")
            }
            .listRowBackground(theme.rowBackground)

            Section {
                NavigationLink { AlarmsView() } label: { Label("Wake to a Station", systemImage: "alarm") }
                    .accessibilityIdentifier("alarms")
                Picker("Default reminder", selection: $settings.reminderLead) {
                    ForEach([0, 5, 10, 15, 30], id: \.self) { m in
                        if m == 0 { Text("When it starts").tag(m) } else { Text("\(m) minutes before").tag(m) }
                    }
                }
            } header: { Text("Alarms and reminders") }
            .listRowBackground(theme.rowBackground)

            Section {
                Toggle("Sync with iCloud", isOn: $settings.cloudSync)
                    .accessibilityIdentifier("icloud-sync")
            } header: { Text("Sync") } footer: {
                Text("Off by default. When on, your favourites, categories and schedules sync through your own private iCloud database. Takes effect the next time you open Glass Radio.")
            }
            .listRowBackground(theme.rowBackground)

            if FeatureFlags.recording {
                Section {
                    if model.recording.isEnabled {
                        NavigationLink { RecordingsView() } label: { Label("Recordings", systemImage: "record.circle") }
                            .accessibilityIdentifier("settings-recordings")
                        Button("Erase Recordings and Turn Off", role: .destructive) { confirmErase = true }
                            .accessibilityIdentifier("settings-recording-erase")
                    } else {
                        Button { recordingIntro = true } label: { Label("Turn On Recording", systemImage: "record.circle") }
                            .accessibilityIdentifier("settings-recording-on")
                    }
                } header: { Text("Recording") } footer: {
                    Text("Optional. Records stations in the cloud with AsBroadcast, paid for with minute packs. Nothing is sent until you turn it on.")
                }
                .listRowBackground(theme.rowBackground)
            }

            Section {
                Toggle("Count plays in Radio Browser", isOn: $settings.countClicks)
                    .accessibilityIdentifier("count-clicks")
                if let mirror { LabeledContent("Directory server", value: mirror) }
                Button("Clear Recently Played") {
                    if let undo = model.library.clearRecents() { model.show(String(localized: "Recently played cleared"), undo: undo) }
                }
            } header: { Text("Station directory") } footer: {
                Text("Off by default. When on, Glass Radio tells the community directory which station you played, so its popular lists stay useful. Nothing else is sent.")
            }
            .listRowBackground(theme.rowBackground)

            Section {
                NavigationLink { PrivacyView() } label: { Label("Privacy", systemImage: "hand.raised") }
                    .accessibilityIdentifier("privacy")
                #if os(iOS)
                Button { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } } label: {
                    Label("Language", systemImage: "globe")
                }
                #endif
                NavigationLink { AboutView() } label: { Label("About Glass Radio", systemImage: "info.circle") }
            }
            .listRowBackground(theme.rowBackground)
        }
        .formStyle(.grouped)
        .skinBackdrop()
        .navigationTitle(Text("Settings"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }.accessibilityIdentifier("settings-done")
            }
        }
        .task { mirror = await model.client.currentServer }
        .sheet(isPresented: $recordingIntro) { RecordingIntroView() }
        .confirmationDialog(Text("Erase your recordings?"), isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Erase and Turn Off", role: .destructive) {
                Task {
                    if await model.recording.eraseAndTurnOff() {
                        model.show(String(localized: "Recordings erased"), undo: nil)
                    } else if let problem = model.recording.problem {
                        model.show(problem, undo: nil)
                    }
                }
            }
        } message: {
            Text("AsBroadcast deletes your recordings, weekly repeats and any minutes you have left. This can't be undone.")
        }
        .onChange(of: model.settings.lowDataMode) { _, new in model.player.lowDataMode = new }
        .onChange(of: model.settings.bufferSeconds) { _, new in model.player.bufferSeconds = new }
    }
}

struct PrivacyView: View {
    @Environment(\.theme) private var theme
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label("No data collected", systemImage: "checkmark.shield.fill").font(.title2.weight(.bold)).foregroundStyle(theme.accent)
                Text("Glass Radio has no accounts, no analytics, no advertising, no crash reporting and no tracking. Unless you turn on Recording, nothing about you is collected by us or anyone else.")
                privacyItem("Your library", "Favourites, categories, schedules, people and notes stay on this device. If you turn on iCloud sync, they go to your own private iCloud database, which only you can read.")
                privacyItem("The station directory", "Searches and browsing go to the community Radio Browser directory with a generic “GlassRadio” identifier, no cookies and no device identifiers.")
                privacyItem("Stations", "Audio, feeds and schedules come straight from each station's own servers, like opening a web page.")
                privacyItem("Location", "Near Me asks once, only when you tap it, for an approximate location. It is matched to a town on this device; only the town, region and country names are used to search.")
                privacyItem("Calendar and alarms", "Calendar access is write-only: Glass Radio can add shows but never read your calendar.")
                privacyItem("Recording (optional)", "Off unless you turn it on. Then AsBroadcast, which records for Glass Radio, receives an anonymous App Store code for your download (no name or email), the stations and times you record, and your purchases of minutes. Recordings are deleted after 30 days; Settings › Erase Recordings deletes everything at once.")
                Text("Glass Radio is free, open-source software under the GNU GPL, version 3 or later.").font(.footnote).foregroundStyle(theme.secondaryText)
            }
            .padding()
            .frame(maxWidth: 700, alignment: .leading)
        }
        .skinBackdrop()
        .navigationTitle(Text("Privacy"))
    }

    private func privacyItem(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(text).foregroundStyle(theme.secondaryText)
        }
    }
}

struct AboutView: View {
    @Environment(\.theme) private var theme
    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }
    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: version)
                LabeledContent("Licence", value: "GPL-3.0")
                if let url = URL(string: "https://meltemiapps.co.uk/glassradio") { Link("Website", destination: url) }
                if let url = URL(string: "mailto:support@meltemiapps.co.uk") { Link("Support", destination: url) }
            }
            .listRowBackground(theme.rowBackground)
            Section("Credits") {
                Text("Station directory: Radio Browser, a free community project (radio-browser.info).")
                Text("Town names for Near Me: GeoNames (geonames.org), CC BY 4.0.")
            }
            .font(.footnote)
            .listRowBackground(theme.rowBackground)
            Section {
                Text("© 2026 Meltemi Apps").font(.footnote).foregroundStyle(theme.secondaryText)
            }
            .listRowBackground(Color.clear)
        }
        .formStyle(.grouped)
        .skinBackdrop()
        .navigationTitle(Text("About"))
    }
}

/// Wake to a station.
struct AlarmsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query(sort: [SortDescriptor(\WakeAlarm.hour), SortDescriptor(\WakeAlarm.minute)]) private var alarms: [WakeAlarm]
    @Query(filter: #Predicate<SavedStation> { $0.isFavourite == true }, sort: \SavedStation.sortIndex) private var favourites: [SavedStation]
    @State private var adding = false

    var body: some View {
        List {
            if alarms.isEmpty {
                StateMessage(symbol: "alarm", title: Text("No alarms"),
                             message: Text("Wake up to one of your favourite stations."),
                             actionTitle: favourites.isEmpty ? nil : Text("Add Alarm")) { adding = true }
                    .listRowBackground(Color.clear)
            }
            ForEach(alarms) { alarm in
                HStack {
                    VStack(alignment: .leading) {
                        Text(String(format: "%02d:%02d", alarm.hour, alarm.minute)).font(.title.weight(.semibold).monospacedDigit())
                        Text("\(alarm.stationName) · \(dayText(alarm))").font(.subheadline).foregroundStyle(theme.secondaryText)
                    }
                    Spacer()
                    Toggle("On", isOn: Binding(get: { alarm.isEnabled }, set: { on in
                        alarm.isEnabled = on
                        model.library.commit()
                        Task { _ = await AlarmService.schedule(alarm, reminders: model.reminders) }
                    }))
                    .labelsHidden()
                    .accessibilityLabel(Text("Alarm at \(alarm.hour):\(String(format: "%02d", alarm.minute))"))
                }
                .listRowBackground(theme.rowBackground)
                .swipeActions {
                    Button(role: .destructive) {
                        Task { await AlarmService.cancel(alarm, reminders: model.reminders) }
                        let undo = model.library.delete(alarm)
                        model.show(String(localized: "Alarm deleted"), undo: undo)
                    } label: { Label("Delete", systemImage: "trash") }
                }
            }
            if favourites.isEmpty {
                Text("Save a station first; alarms play one of your favourites.").font(.footnote).foregroundStyle(theme.secondaryText)
                    .listRowBackground(Color.clear)
            }
        }
        .skinBackdrop()
        .navigationTitle(Text("Wake to a Station"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Label("Add Alarm", systemImage: "plus") }.disabled(favourites.isEmpty)
            }
        }
        .sheet(isPresented: $adding) { AlarmEditor(favourites: favourites.compactMap(\.station)) }
    }

    private func dayText(_ alarm: WakeAlarm) -> String {
        if alarm.weekdays.isEmpty { return String(localized: "Once") }
        if alarm.weekdays == [2, 3, 4, 5, 6] { return String(localized: "Weekdays") }
        if alarm.weekdays.count == 7 { return String(localized: "Every day") }
        return alarm.weekdays.map { Calendar.current.shortWeekdaySymbols[$0 - 1] }.joined(separator: " ")
    }
}

struct AlarmEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let favourites: [Station]
    @State private var time = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var stationID = ""
    @State private var days: Set<Int> = [2, 3, 4, 5, 6]
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                Picker("Station", selection: $stationID) {
                    ForEach(favourites) { Text($0.name).tag($0.id) }
                }
                Section("Repeat") {
                    ForEach(1...7, id: \.self) { d in
                        Toggle(Calendar.current.weekdaySymbols[d - 1].capitalized, isOn: Binding(
                            get: { days.contains(d) }, set: { if $0 { days.insert(d) } else { days.remove(d) } }))
                    }
                }
                if let message { Text(message).foregroundStyle(.secondary) }
            }
            .formStyle(.grouped)
            .navigationTitle(Text("New Alarm"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(stationID.isEmpty) }
            }
            .onAppear { if stationID.isEmpty { stationID = favourites.first?.id ?? "" } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    private func save() async {
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        let name = favourites.first { $0.id == stationID }?.name ?? ""
        let mask = days.reduce(0) { $0 | (1 << ($1 - 1)) }
        let alarm = WakeAlarm(hour: c.hour ?? 7, minute: c.minute ?? 0, weekdayMask: mask, stationID: stationID, stationName: name)
        model.library.context.insert(alarm)
        model.library.commit()
        if await AlarmService.schedule(alarm, reminders: model.reminders) {
            model.saveFeedback += 1
            dismiss()
        } else {
            message = String(localized: "Allow alarms or notifications for Glass Radio in Settings so the alarm can ring.")
        }
    }
}

#Preview("Settings") {
    let model = AppModel(inMemory: true)
    return NavigationStack { SettingsView() }.environment(model).modelContainer(model.container).skinned(.aegean)
}
