import SwiftUI
import DesignSystem
import RadioBrowserKit
import Persistence
import FeedKit

/// The listener's own details for a station. Stored on this device (and in their iCloud if they turn sync on).
struct ProfileEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    let station: Station

    @State private var alternateName = ""
    @State private var phone = ""
    @State private var studioPhone = ""
    @State private var email = ""
    @State private var address = ""
    @State private var feedURL = ""
    @State private var scheduleURL = ""
    @State private var socials: [SocialLink] = []
    @State private var newLink = ""
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name in another language or script", text: $alternateName)
                } header: { Text("Name") } footer: { Text("For example a translation, or the name in Latin letters.") }
                Section("Contact") {
                    TextField("Phone", text: $phone).textContentType(.telephoneNumber)
                    TextField("Studio line", text: $studioPhone).textContentType(.telephoneNumber)
                    TextField("Email", text: $email).textContentType(.emailAddress)
                    #if os(iOS)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never)
                    #endif
                    TextField("Address", text: $address, axis: .vertical).textContentType(.fullStreetAddress)
                }
                Section {
                    ForEach(socials) { link in
                        Label(link.url.absoluteString, systemImage: link.platform.symbol).lineLimit(1)
                    }
                    .onDelete { socials.remove(atOffsets: $0) }
                    HStack {
                        TextField("Paste a profile link", text: $newLink)
                            .textContentType(.URL)
                            #if os(iOS)
                            .keyboardType(.URL).textInputAutocapitalization(.never)
                            #endif
                            .onSubmit(addLink)
                            .accessibilityIdentifier("social-link-field")
                        Button("Add", action: addLink).disabled(URL(string: newLink)?.host() == nil)
                    }
                } header: { Text("Social profiles") } footer: {
                    Text("Instagram, X, Facebook, Mastodon, YouTube or TikTok. These open in your browser or the platform's app; nothing is embedded or tracked.")
                }
                Section {
                    TextField("RSS or podcast feed", text: $feedURL).textContentType(.URL)
                    TextField("Schedule (.ics or JSON)", text: $scheduleURL).textContentType(.URL)
                } header: { Text("Feeds") } footer: {
                    Text("Glass Radio reads these directly from the station for posts, shows and the weekly schedule.")
                }
                Section("Notes") {
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...8)
                }
            }
            .formStyle(.grouped)
            .skinBackdrop()
            .navigationTitle(Text("Edit \(station.name)"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.accessibilityIdentifier("profile-save") }
            }
            .onAppear(perform: load)
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 620)
        #endif
    }

    private func addLink() {
        var text = newLink.trimmingCharacters(in: .whitespaces)
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), url.host() != nil else { return }
        socials.append(SocialLink(platform: SocialLink.platform(for: url), url: url))
        newLink = ""
    }

    private func load() {
        guard let r = model.library.saved(station.id) else { return }
        alternateName = r.alternateName; phone = r.phone; studioPhone = r.studioPhone; email = r.email; address = r.address
        feedURL = r.feedURLString; scheduleURL = r.scheduleURLString; socials = r.socialLinks; notes = r.notes
    }

    private func save() {
        if !newLink.isEmpty { addLink() }
        let r = model.library.record(for: station)
        r.alternateName = alternateName.trimmingCharacters(in: .whitespaces)
        r.phone = phone; r.studioPhone = studioPhone; r.email = email.trimmingCharacters(in: .whitespaces); r.address = address
        r.feedURLString = feedURL.trimmingCharacters(in: .whitespaces)
        r.scheduleURLString = scheduleURL.trimmingCharacters(in: .whitespaces)
        r.socialLinks = socials; r.notes = notes
        model.library.commit()
        dismiss()
    }
}

struct PersonEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let station: Station
    let person: PersonProfile?

    @State private var name = ""
    @State private var role = PersonRole.host.rawValue
    @State private var photo = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var links = ""
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).textContentType(.name).accessibilityIdentifier("person-name")
                    Picker("Role", selection: $role) {
                        ForEach(PersonRole.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                    }
                }
                Section("Contact") {
                    TextField("Email", text: $email).textContentType(.emailAddress)
                    TextField("Phone", text: $phone).textContentType(.telephoneNumber)
                    TextField("Photo link", text: $photo).textContentType(.URL)
                    TextField("Links, one per line", text: $links, axis: .vertical).lineLimit(2...6)
                }
                Section("Notes") { TextField("Notes", text: $notes, axis: .vertical) }
                if let person {
                    Section {
                        Button("Delete", role: .destructive) {
                            if let undo = model.library.delete(person) { model.show(String(localized: "Person deleted"), undo: undo) }
                            dismiss()
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .skinBackdrop()
            .navigationTitle(person == nil ? Text("Add Person") : Text("Edit Person"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("person-save")
                }
            }
            .onAppear {
                guard let p = person else { return }
                name = p.name; role = p.role; photo = p.photoURLString; email = p.email; phone = p.phone; links = p.linksText; notes = p.notes
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }

    private func save() {
        let p = person ?? PersonProfile(name: name)
        p.name = name.trimmingCharacters(in: .whitespaces); p.role = role; p.photoURLString = photo; p.email = email
        p.phone = phone; p.linksText = links; p.notes = notes
        if person == nil {
            p.station = model.library.record(for: station)
            model.library.context.insert(p)
        }
        model.library.commit()
        dismiss()
    }
}

/// Add or edit a weekly show, with an optional reminder and calendar entry.
struct ShowEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    let station: Station
    let show: ScheduledShow?

    @State private var title = ""
    @State private var host = ""
    @State private var weekday = 2
    @State private var start = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var duration = 60
    @State private var zoneID = TimeZone.current.identifier
    @State private var reminder = -1
    @State private var calendarMessage: String?

    private var stationZone: TimeZone { TimeZone(identifier: zoneID) ?? .current }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Show name", text: $title).accessibilityIdentifier("show-title")
                    TextField("Host", text: $host)
                }
                Section {
                    Picker("Day", selection: $weekday) {
                        ForEach(1...7, id: \.self) { d in Text(Calendar.current.weekdaySymbols[d - 1].capitalized).tag(d) }
                    }
                    DatePicker("Starts", selection: $start, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, stationZone)
                    Picker("Length", selection: $duration) {
                        ForEach([15, 30, 45, 60, 90, 120, 180, 240], id: \.self) { m in
                            Text(Duration.seconds(m * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))).tag(m)
                        }
                    }
                    Picker("Station time zone", selection: $zoneID) {
                        ForEach(zoneChoices, id: \.self) { id in Text(zoneLabel(id)).tag(id) }
                    }
                } header: { Text("When (station time)") } footer: {
                    if stationZone.identifier != TimeZone.current.identifier { Text(myTimeText) }
                }
                Section {
                    Picker("Reminder", selection: $reminder) {
                        Text("None").tag(-1)
                        Text("When it starts").tag(0)
                        ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) minutes before").tag($0) }
                    }
                    .accessibilityIdentifier("show-reminder")
                    Button { Task { await addToCalendar() } } label: { Label("Add to Calendar", systemImage: "calendar.badge.plus") }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                    if let calendarMessage { Text(calendarMessage).font(.footnote).foregroundStyle(theme.secondaryText) }
                } footer: { Text("Reminders come with a Play now button. Calendar access is write-only: Glass Radio can't read your calendar.") }
                if let show {
                    Section {
                        Button("Delete Show", role: .destructive) {
                            if let undo = model.library.delete(show) { model.show(String(localized: "Show deleted"), undo: undo) }
                            Task { await model.reminders.reschedule(shows: model.library.allShows()) }
                            dismiss()
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .skinBackdrop()
            .navigationTitle(show == nil ? Text("Add Show") : Text("Edit Show"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("show-save")
                }
            }
            .onAppear(perform: load)
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 600)
        #endif
    }

    private var zoneChoices: [String] {
        var ids = [CountryTimeZone.zone(for: station.countryCode).identifier, TimeZone.current.identifier, zoneID]
        ids += TimeZone.knownTimeZoneIdentifiers
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }

    private func zoneLabel(_ id: String) -> String {
        let city = id.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? id
        let zone = TimeZone(identifier: id)
        return "\(city) (\(zone?.localizedName(for: .shortGeneric, locale: .current) ?? id))"
    }

    private var startMinute: Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = stationZone
        let c = cal.dateComponents([.hour, .minute], from: start)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private var slot: WeeklySlot {
        WeeklySlot(title: title, weekday: weekday, startMinute: startMinute, durationMinutes: duration, timeZoneID: zoneID)
    }

    private var myTimeText: String {
        let next = slot.occurrence(onOrAfter: Date())
        let mine = next.start.formatted(.dateTime.weekday(.wide).hour().minute())
        return String(localized: "Your time: \(mine)")
    }

    private func load() {
        zoneID = CountryTimeZone.zone(for: station.countryCode).identifier
        reminder = -1
        guard let s = show else { return }
        title = s.title; host = s.host; weekday = s.weekday; duration = s.durationMinutes; zoneID = s.timeZoneID; reminder = s.reminderMinutes
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: s.timeZoneID) ?? .current
        start = cal.date(bySettingHour: s.startMinute / 60, minute: s.startMinute % 60, second: 0, of: Date()) ?? start
    }

    private func save() async {
        let target = show ?? ScheduledShow(title: title, weekday: weekday, startMinute: startMinute, durationMinutes: duration, timeZoneID: zoneID)
        target.title = title.trimmingCharacters(in: .whitespaces); target.host = host; target.weekday = weekday
        target.startMinute = startMinute; target.durationMinutes = duration; target.timeZoneID = zoneID
        target.reminderMinutes = reminder
        target.isFromFeed = false
        if show == nil {
            target.station = model.library.record(for: station)
            model.library.context.insert(target)
        }
        model.library.commit()
        if reminder >= 0 {
            let allowed = await model.reminders.requestPermission()
            if allowed { model.saveFeedback += 1 } else {
                model.show(String(localized: "Turn on notifications for Glass Radio in Settings to get reminders"), undo: nil)
            }
        }
        await model.reminders.reschedule(shows: model.library.allShows())
        dismiss()
    }

    private func addToCalendar() async {
        let result = await CalendarService.add(slot: slot, stationName: station.name, url: station.appLink)
        calendarMessage = result ? String(localized: "Added to your calendar.") : String(localized: "Calendar access is off. You can allow it in Settings.")
    }
}

/// A show in a schedule: title, station, station time and the listener's time side by side, reminder bell.
struct ShowRow: View {
    @Environment(\.theme) private var theme
    let show: ScheduledShow
    let stationName: String?
    var now: Date = Date()

    var body: some View {
        let slot = show.slot
        let next = slot.occurrence(onOrAfter: now)
        let onAir = slot.isOnAir(at: now)
        let stationZone = TimeZone(identifier: show.timeZoneID) ?? .current
        RowContainer {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if onAir { LiveBadge("ON NOW") }
                        Text(show.title).font(.headline).foregroundStyle(theme.primaryText)
                    }
                    if let stationName { Text(stationName).font(.subheadline).foregroundStyle(theme.secondaryText) }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { times(next, stationZone) }
                        VStack(alignment: .leading, spacing: 2) { times(next, stationZone) }
                    }
                    .font(.footnote)
                    .foregroundStyle(theme.secondaryText)
                }
                Spacer(minLength: 0)
                if show.hasReminder {
                    Image(systemName: "bell.fill").foregroundStyle(theme.accent)
                        .accessibilityLabel(Text("Reminder on"))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func times(_ next: DateInterval, _ stationZone: TimeZone) -> some View {
        let sameZone = stationZone.secondsFromGMT(for: next.start) == TimeZone.current.secondsFromGMT(for: next.start)
        Label {
            let time = next.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: stationZone))
            let zone = sameZone ? "" : (stationZone.localizedName(for: .shortGeneric, locale: .current) ?? "")
            Text(verbatim: zone.isEmpty ? time : "\(time) \(zone)")
        } icon: { Image(systemName: "antenna.radiowaves.left.and.right") }
        .accessibilityLabel(Text("Station time \(next.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: stationZone)))"))
        if !sameZone {
            Label {
                Text(next.start.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
            } icon: { Image(systemName: "person.crop.circle") }
            .accessibilityLabel(Text("Your time \(next.start.formatted(.dateTime.weekday(.wide).hour().minute()))"))
        } else {
            Text(next.start.formatted(.dateTime.weekday(.abbreviated)))
        }
    }
}

/// Chapters, transcript and credits for a recorded show (Podcasting 2.0), shown in Now Playing.
struct ShowExtrasView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let station: Station
    @State private var tab: Tab = .chapters
    enum Tab: Hashable { case chapters, transcript, credits }

    var body: some View {
        if let show = model.currentShow, model.player.station?.id == show.item.id {
            VStack(alignment: .leading, spacing: 10) {
                if show.item.title != station.name { SectionTitle(Text(show.item.title)) }
                if model.player.duration > 0 {
                    ProgressView(value: min(model.player.position, model.player.duration), total: model.player.duration)
                        .accessibilityLabel(Text("Position"))
                        .accessibilityValue(Text("\(Int(model.player.position / 60)) of \(Int(model.player.duration / 60)) minutes"))
                }
                PillPicker(selection: $tab, options: tabs(show), identifierPrefix: "extras")
                switch tab {
                case .chapters: chapters(show)
                case .transcript: transcript(show)
                case .credits: credits(show)
                }
            }
        }
    }

    private func tabs(_ show: ShowContext) -> [(Tab, String)] {
        var t: [(Tab, String)] = []
        if !show.chapters.isEmpty { t.append((.chapters, String(localized: "Chapters"))) }
        if show.transcript != nil { t.append((.transcript, String(localized: "Transcript"))) }
        t.append((.credits, String(localized: "Credits")))
        return t
    }

    @ViewBuilder private func chapters(_ show: ShowContext) -> some View {
        let toc = show.chapters.tableOfContents
        let current = show.chapters.index(at: model.player.position)
        ForEach(toc) { chapter in
            Button { model.player.seek(to: chapter.start) } label: {
                RowContainer(cards: false) {
                    HStack {
                        Text(Duration.seconds(chapter.start).formatted(.time(pattern: chapter.start >= 3600 ? .hourMinuteSecond : .minuteSecond)))
                            .font(.footnote.monospacedDigit()).foregroundStyle(theme.secondaryText)
                        Text(chapter.title).font(.body.weight(show.chapters.firstIndex(of: chapter) == current ? .bold : .regular))
                            .foregroundStyle(show.chapters.firstIndex(of: chapter) == current ? theme.accent : theme.primaryText)
                        Spacer()
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Jumps to this chapter"))
        }
    }

    @ViewBuilder private func transcript(_ show: ShowContext) -> some View {
        if let transcript = show.transcript {
            let current = transcript.cueIndex(at: model.player.position)
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(transcript.cues.prefix(400)) { cue in
                    Button { if transcript.isTimed { model.player.seek(to: cue.start) } } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            if let speaker = cue.speaker { Text(speaker).font(.caption.weight(.semibold)).foregroundStyle(theme.secondaryText) }
                            Text(cue.text).font(.body).foregroundStyle(cue.id == current ? theme.accent : theme.primaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private func credits(_ show: ShowContext) -> some View {
        let people = show.item.persons
        if people.isEmpty {
            Text("This show doesn't list its people.").font(.footnote).foregroundStyle(theme.secondaryText)
        }
        ForEach(people) { p in PersonRow(name: p.name, role: p.role, photo: p.imageURL, link: p.href) }
    }
}
