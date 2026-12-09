import SwiftUI
import SwiftData
import DesignSystem
import RadioBrowserKit
import Persistence
import FeedKit

/// A station's profile: play or preview, save, categories, share; contact details and social profiles as links out;
/// recent posts from its public feeds; hosts and guests; weekly schedule; recorded shows.
struct StationDetailView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    let station: Station

    @Query private var records: [SavedStation]
    @State private var editingProfile = false
    @State private var editingPerson: PersonProfile?
    @State private var addingPerson = false
    @State private var editingShow: ScheduledShow?
    @State private var addingShow = false
    @State private var posts: [FeedItem] = []
    @State private var episodes: [FeedItem] = []
    @State private var liveItems: [LiveItem] = []
    @State private var loadingPosts = false
    @State private var importingSchedule = false
    @State private var recordingIntro = false
    @State private var recording = false
    /// Open the Record sheet once the intro has closed (two sheets can't be on their way at once).
    @State private var recordAfterIntro = false

    init(station: Station) {
        self.station = station
        let id = station.id
        _records = Query(filter: #Predicate<SavedStation> { $0.stationID == id })
    }

    private var record: SavedStation? { records.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                actions
                details
                contactSection
                peopleSection
                scheduleSection
                if !liveItems.isEmpty || !episodes.isEmpty { showsSection }
                postsSection
                footer
            }
            .padding(.horizontal)
            .padding(.bottom, 40)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .skinBackdrop(tint: placeholderColor(for: station.name))
        .navigationTitle(station.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: StationShare.url(for: station), subject: Text(station.name), message: Text(StationShare.message(for: station))) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("share-station")
            }
        }
        .userActivity(HandoffActivity.type) { activity in
            activity.title = station.name
            activity.userInfo = ["stationID": station.id]
            activity.isEligibleForHandoff = true
            activity.webpageURL = station.webLink
        }
        .sheet(isPresented: $editingProfile) { ProfileEditor(station: station) }
        .sheet(isPresented: $addingPerson) { PersonEditor(station: station, person: nil) }
        .sheet(item: $editingPerson) { PersonEditor(station: station, person: $0) }
        .sheet(isPresented: $addingShow) { ShowEditor(station: station, show: nil) }
        .sheet(item: $editingShow) { ShowEditor(station: station, show: $0) }
        .sheet(isPresented: $recordingIntro, onDismiss: {
            if recordAfterIntro && model.recording.isEnabled { recording = true }
            recordAfterIntro = false
        }) { RecordingIntroView { recordAfterIntro = true } }
        .sheet(isPresented: $recording) { RecordSheet(station: station) }
        .task(id: record?.feedURLString) { await loadFeeds() }
    }

    // MARK: Header and actions

    private var header: some View {
        // At accessibility text sizes the artwork goes above the text so names and badges get the full width.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        return layout {
            StationArtwork(name: station.name, url: station.faviconURL, size: 112, cornerRadius: 26)
                .shadow(color: placeholderColor(for: station.name).opacity(0.4), radius: 24, y: 10)
            VStack(alignment: .leading, spacing: 4) {
                Text(station.name).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                if let alt = record?.alternateName, !alt.isEmpty {
                    Text(alt).font(.subheadline).foregroundStyle(theme.secondaryText)
                } else if model.settings.showLatinNames, let latin = Transliteration.latin(station.name) {
                    Text(latin).font(.subheadline).foregroundStyle(theme.secondaryText)
                }
                let place = [station.state, model.countryName(for: station.countryCode, fallback: station.country)].filter { !$0.isEmpty }
                if !place.isEmpty {
                    Label(place.joined(separator: ", "), systemImage: "mappin").font(.subheadline).foregroundStyle(theme.secondaryText)
                }
                FlowLayout(spacing: 6) {
                    if !station.codec.isEmpty, station.codec.uppercased() != "UNKNOWN" { TagChip(station.codec.uppercased()) }
                    if station.bitrate > 0 { TagChip("\(station.bitrate) kbps") }
                    if station.isHTTPS {
                        Label("HTTPS", systemImage: "lock.fill").font(.footnote.weight(.semibold)).foregroundStyle(theme.secondaryText)
                            .fixedSize()
                            .accessibilityLabel(Text("Secure stream"))
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.top, 8)
    }

    private var actions: some View {
        let saved = model.isFavourite(station)
        let current = model.isCurrent(station)
        // Wraps onto a second line on narrow screens and at large text sizes, keeping Play and Save side by side.
        return FlowLayout(spacing: 10) { actionButtons(saved: saved, current: current) }
    }

    @ViewBuilder
    private func actionButtons(saved: Bool, current: Bool) -> some View {
        Button { model.togglePlay(station) } label: {
            Label {
                if current && model.player.state.isActive { Text("Pause") } else if saved { Text("Play") } else { Text("Preview") }
            } icon: {
                PlayStateSymbol(current ? model.player.state.symbolKind : .play)
            }
        }
        .prominentButton()
        .accessibilityIdentifier("detail-play")
        Button { model.toggleFavourite(station) } label: {
            Label(saved ? "Saved" : "Save", systemImage: saved ? "heart.fill" : "heart")
        }
        .glassButton()
        .accessibilityIdentifier("detail-save")
        AddToCategoryLabelButton(station: station)
        if model.recording.canRecord(station) {
            Button { startRecording() } label: { Label("Record", systemImage: "record.circle") }
                .glassButton()
                .accessibilityIdentifier("detail-record")
        }
    }

    /// Record: explain it first if the listener hasn't turned recording on.
    private func startRecording() {
        if model.recording.isEnabled { recording = true } else { recordingIntro = true }
    }

    /// Record a show from the schedule every week (turning recording on first if needed).
    private func recordEveryWeek(_ show: ScheduledShow) {
        guard model.recording.isEnabled else { recordingIntro = true; return }
        Task {
            if await model.recording.recordEveryWeek(station, title: show.title, weekday: show.weekday, startMinute: show.startMinute,
                                                     durationMinutes: show.durationMinutes, timeZone: show.timeZoneID) {
                model.show(String(localized: "\(show.title) will be recorded every week"), undo: nil)
            } else if let problem = model.recording.problem {
                model.show(problem, undo: nil)
            }
        }
    }

    @ViewBuilder private var details: some View {
        if !station.tags.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(station.tags.prefix(12), id: \.self) { tag in
                    NavigationLink(value: Route.genre(tag)) { TagChip(tag) }.buttonStyle(.plain)
                }
            }
        }
        if !station.languages.isEmpty {
            Label(station.languages.map { DirectoryNames.languageName($0) }.joined(separator: ", "), systemImage: "character.bubble")
                .font(.subheadline).foregroundStyle(theme.secondaryText)
        }
    }

    // MARK: Contact

    private var contactSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(Text("Contact and links"), trailing: AnyView(
                Button { editingProfile = true } label: { Text("Edit") }.accessibilityIdentifier("edit-profile")))
            let rows = contactRows
            if rows.isEmpty {
                Text("Add the station's phone, email, studio line, address and social profiles. They stay on your device.")
                    .font(.footnote).foregroundStyle(theme.secondaryText)
            }
            ForEach(rows, id: \.url) { row in
                Button { openURL(row.url) } label: {
                    RowContainer {
                        HStack(spacing: 12) {
                            Image(systemName: row.symbol).foregroundStyle(theme.accent).frame(width: 26).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(row.title).font(.caption).foregroundStyle(theme.secondaryText)
                                Text(row.value).font(.body).foregroundStyle(theme.primaryText).lineLimit(2)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.footnote).foregroundStyle(theme.secondaryText).accessibilityHidden(true)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("\(row.title): \(row.value)"))
                .accessibilityHint(Text("Opens outside Glass Radio"))
            }
        }
    }

    private struct ContactRow { var symbol: String; var title: String; var value: String; var url: URL }

    private var contactRows: [ContactRow] {
        var rows: [ContactRow] = []
        if let home = station.homepage {
            rows.append(ContactRow(symbol: "globe", title: String(localized: "Website"), value: home.host() ?? home.absoluteString, url: home))
        }
        guard let r = record else { return rows }
        if !r.phone.isEmpty, let url = URL(string: "tel:\(r.phone.filter { $0.isNumber || $0 == "+" })") {
            rows.append(ContactRow(symbol: "phone", title: String(localized: "Phone"), value: r.phone, url: url))
        }
        if !r.studioPhone.isEmpty, let url = URL(string: "tel:\(r.studioPhone.filter { $0.isNumber || $0 == "+" })") {
            rows.append(ContactRow(symbol: "mic", title: String(localized: "Studio line"), value: r.studioPhone, url: url))
        }
        if !r.email.isEmpty, let url = URL(string: "mailto:\(r.email)") {
            rows.append(ContactRow(symbol: "envelope", title: String(localized: "Email"), value: r.email, url: url))
        }
        if !r.address.isEmpty, var c = URLComponents(string: "https://maps.apple.com/") {
            c.queryItems = [URLQueryItem(name: "q", value: r.address)]
            if let url = c.url { rows.append(ContactRow(symbol: "map", title: String(localized: "Address"), value: r.address, url: url)) }
        }
        for link in r.socialLinks {
            rows.append(ContactRow(symbol: link.platform.symbol, title: link.platform.displayName, value: link.url.host().map { $0 + link.url.path() } ?? link.url.absoluteString, url: link.url))
        }
        return rows
    }

    // MARK: People

    private var peopleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(Text("Hosts and guests"), trailing: AnyView(
                Button { addingPerson = true } label: { Label("Add", systemImage: "plus") }.accessibilityIdentifier("add-person")))
            let people = (record?.people ?? []).sorted { $0.name < $1.name }
            if people.isEmpty && feedPeople.isEmpty {
                Text("Add the station's presenters, producers and guests.").font(.footnote).foregroundStyle(theme.secondaryText)
            }
            ForEach(people) { person in
                Button { editingPerson = person } label: {
                    RowContainer {
                        PersonRow(name: person.name, role: person.role, photo: URL(string: person.photoURLString))
                    }
                }
                .buttonStyle(.plain)
            }
            ForEach(feedPeople) { person in
                RowContainer {
                    PersonRow(name: person.name, role: person.role, photo: person.imageURL, link: person.href)
                }
            }
        }
    }

    private var feedPeople: [PodcastPerson] {
        var seen = Set<String>()
        let mine = Set((record?.people ?? []).map { $0.name.lowercased() })
        return (liveItems.flatMap(\.persons) + episodes.prefix(3).flatMap(\.persons))
            .filter { !mine.contains($0.name.lowercased()) && seen.insert($0.id).inserted }
    }

    // MARK: Schedule

    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(Text("Schedule"), trailing: AnyView(
                HStack(spacing: 14) {
                    if let url = URL(string: record?.scheduleURLString ?? ""), url.scheme?.hasPrefix("http") == true {
                        Button { Task { await importSchedule(url) } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                            .labelStyle(.iconOnly)
                            .disabled(importingSchedule)
                    }
                    Button { addingShow = true } label: { Label("Add show", systemImage: "plus") }
                        .accessibilityIdentifier("add-show")
                }))
            let shows = (record?.shows ?? []).sorted { ($0.weekday, $0.startMinute) < ($1.weekday, $1.startMinute) }
            if shows.isEmpty {
                Text("Add shows to see what's on and get a reminder before they start.").font(.footnote).foregroundStyle(theme.secondaryText)
            }
            ForEach(shows) { show in
                Button { editingShow = show } label: { ShowRow(show: show, stationName: nil) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("show-\(show.title)")
                    .contextMenu {
                        if model.recording.canRecord(station) {
                            Button { recordEveryWeek(show) } label: { Label("Record Every Week", systemImage: "record.circle") }
                        }
                    }
            }
        }
    }

    // MARK: Shows (Podcasting 2.0)

    private var showsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(Text("Shows"))
            ForEach(liveItems) { item in
                RowContainer {
                    HStack(spacing: 12) {
                        if item.status == .live { LiveBadge("LIVE") } else {
                            Image(systemName: "calendar.badge.clock").foregroundStyle(theme.accent).accessibilityHidden(true)
                        }
                        VStack(alignment: .leading) {
                            Text(item.title).font(.headline)
                            if let start = item.start {
                                Text(start, format: .dateTime.weekday().day().month().hour().minute()).font(.subheadline).foregroundStyle(theme.secondaryText)
                            }
                        }
                    }
                }
            }
            ForEach(episodes.prefix(8)) { item in
                Button { model.playShow(item, from: station) } label: {
                    RowContainer {
                        HStack(spacing: 12) {
                            Image(systemName: model.player.station?.id == item.id ? "speaker.wave.2.fill" : "play.circle.fill")
                                .font(.title2).foregroundStyle(theme.accent).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.headline).foregroundStyle(theme.primaryText).lineLimit(2)
                                HStack(spacing: 8) {
                                    if let date = item.published { Text(date, format: .dateTime.day().month().year()) }
                                    if item.chaptersURL != nil { Label("Chapters", systemImage: "list.bullet") }
                                    if item.transcriptURL != nil { Label("Transcript", systemImage: "text.quote") }
                                }
                                .font(.caption).foregroundStyle(theme.secondaryText)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(item.enclosureURL == nil)
            }
        }
    }

    // MARK: Posts

    @ViewBuilder private var postsSection: some View {
        if loadingPosts || !posts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(Text("Recent posts"))
                if loadingPosts && posts.isEmpty { SkeletonRows(count: 2) }
                ForEach(posts.prefix(6)) { post in
                    Button { if let link = post.link { openURL(link) } } label: {
                        RowContainer {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(post.title).font(.subheadline.weight(.semibold)).foregroundStyle(theme.primaryText).lineLimit(3)
                                if let date = post.published {
                                    Text(date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(theme.secondaryText)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(post.link == nil)
                }
                Text("Fetched directly from the station's public feeds.").font(.caption2).foregroundStyle(theme.secondaryText)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let url = URL(string: "https://www.radio-browser.info/history/\(station.id)") {
                Link(destination: url) { Label("Suggest an edit on Radio Browser", systemImage: "square.and.pencil") }
                    .font(.subheadline)
            }
            Text("Station details come from the community Radio Browser directory.").font(.caption).foregroundStyle(theme.secondaryText)
        }
        .padding(.top, 8)
    }

    // MARK: Loading

    private func loadFeeds() async {
        guard let record else { return }
        let feedURL = URL(string: record.feedURLString).flatMap { $0.scheme?.hasPrefix("http") == true ? $0 : nil }
        let socials = record.socialLinks
        guard feedURL != nil || socials.contains(where: { $0.mastodonFeedURL != nil }) else { return }
        loadingPosts = true
        if let feedURL, let feed = try? await FeedService.feed(feedURL) {
            liveItems = feed.liveItems.filter { $0.status != .ended }
            episodes = feed.items.filter { $0.enclosureURL != nil }
            posts = feed.items.filter { $0.enclosureURL == nil }
        }
        let social = await FeedService.recentPosts(feedURL: nil, socialLinks: socials)
        posts = (posts + social).sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
        loadingPosts = false
    }

    private func importSchedule(_ url: URL) async {
        importingSchedule = true
        defer { importingSchedule = false }
        do {
            let slots = try await FeedService.schedule(from: url, defaultTimeZone: CountryTimeZone.zone(for: station.countryCode))
            let record = model.library.record(for: station)
            for show in record.shows ?? [] where show.isFromFeed { model.library.context.delete(show) }
            for slot in slots {
                let show = ScheduledShow(title: slot.title, weekday: slot.weekday, startMinute: slot.startMinute,
                                         durationMinutes: slot.durationMinutes, timeZoneID: slot.timeZoneID)
                show.host = slot.host ?? ""
                show.summary = slot.summary ?? ""
                show.isFromFeed = true
                show.station = record
                model.library.context.insert(show)
            }
            model.library.commit()
            model.show(String(localized: "Schedule updated: \(slots.count) shows"), undo: nil)
        } catch {
            model.show(String(localized: "Couldn't read that schedule"), undo: nil)
        }
    }
}

extension SocialLink.Platform {
    var displayName: String {
        switch self {
        case .instagram: "Instagram"
        case .x: "X"
        case .facebook: "Facebook"
        case .mastodon: "Mastodon"
        case .youtube: "YouTube"
        case .tiktok: "TikTok"
        case .website: String(localized: "Website")
        case .other: String(localized: "Link")
        }
    }
}

/// Role names in the listener's language.
enum PersonRole: String, CaseIterable {
    case host, producer, guest, newsreader, dj, other
    var label: String {
        switch self {
        case .host: String(localized: "Host")
        case .producer: String(localized: "Producer")
        case .guest: String(localized: "Guest")
        case .newsreader: String(localized: "Newsreader")
        case .dj: String(localized: "DJ")
        case .other: String(localized: "Other")
        }
    }
    static func label(for raw: String) -> String { PersonRole(rawValue: raw.lowercased())?.label ?? raw.capitalized }
}

struct PersonRow: View {
    @Environment(\.theme) private var theme
    let name: String
    let role: String
    let photo: URL?
    var link: URL?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(placeholderColor(for: name))
                Text(String(name.prefix(1))).font(.headline).foregroundStyle(.white)
                if let photo {
                    AsyncImage(url: photo) { phase in
                        if case .success(let image) = phase { image.resizable().scaledToFill() }
                    }
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(Circle())
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.headline).foregroundStyle(theme.primaryText)
                Text(PersonRole.label(for: role)).font(.subheadline).foregroundStyle(theme.secondaryText)
            }
            Spacer(minLength: 0)
            if let link {
                Link(destination: link) { Image(systemName: "arrow.up.right.square").frame(width: 44, height: 44) }
                    .accessibilityLabel(Text("Open \(name)'s page"))
            }
        }
    }
}

/// "Add to category" as a labelled glass button.
struct AddToCategoryLabelButton: View {
    let station: Station
    @State private var showing = false
    var body: some View {
        Button { showing = true } label: { Label("Add to Category", systemImage: "folder.badge.plus") }
            .glassButton()
            .accessibilityIdentifier("detail-add-to-category")
            .sheet(isPresented: $showing) { AddToCategorySheet(station: station) }
    }
}

#Preview("Station") {
    let model = AppModel(inMemory: true)
    return NavigationStack {
        StationDetailView(station: Station(id: "x", name: "Kyma 98.4", streamURL: URL(string: "https://example.com/s")!,
                                           homepage: URL(string: "https://example.com"), tags: ["pop", "news"], country: "Greece",
                                           countryCode: "GR", state: "Attica", languages: ["greek"], codec: "AAC", bitrate: 128))
    }
    .environment(model).modelContainer(model.container).skinned(.aegean)
}
