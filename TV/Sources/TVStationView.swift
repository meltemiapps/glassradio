import SwiftUI
import SwiftData
import DesignSystem
import RadioBrowserKit
import Persistence
import FeedKit

/// A station's page: play and save, what it is, and what the listener has kept about it on their other devices
/// (weekly shows, hosts, producers and guests, and how to reach the station). Links can't be opened on Apple TV, so
/// contacts are shown as text to use on another device.
struct TVStationView: View {
    let station: Station
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query private var saved: [SavedStation]
    @State private var episodes: [FeedItem] = []

    init(station: Station) {
        self.station = station
        let id = station.id
        _saved = Query(filter: #Predicate<SavedStation> { $0.stationID == id })
    }

    private var profile: SavedStation? { saved.first }

    var body: some View {
        TVScreen {
            HStack(alignment: .top, spacing: 70) {
                StationArtwork(name: station.name, url: station.faviconURL, size: 400, cornerRadius: 48)
                    .shadow(color: .black.opacity(0.35), radius: 30, y: 18)
                VStack(alignment: .leading, spacing: 20) {
                    Text(station.name).font(.largeTitle.weight(.bold)).lineLimit(2)
                        .accessibilityIdentifier("station-name")
                    let place = model.placeText(station)
                    if !place.isEmpty { Text(place).font(.title3).foregroundStyle(theme.secondaryText) }
                    let languages = station.languages.map { DirectoryNames.languageName($0) }.joined(separator: ", ")
                    if !languages.isEmpty { Label(languages, systemImage: "character.bubble").foregroundStyle(theme.secondaryText) }
                    if !station.technicalSummary.isEmpty {
                        Text(station.technicalSummary).font(.callout).foregroundStyle(theme.secondaryText)
                    }
                    actions.padding(.top, 16)
                    if !station.tags.isEmpty {
                        Text(station.tags.prefix(8).joined(separator: " · ")).font(.callout).foregroundStyle(theme.secondaryText)
                            .lineLimit(2)
                    }
                }
            }

            if !episodes.isEmpty { recordedShows }

            if let profile {
                shows(profile)
                people(profile)
                contact(profile)
            }
        }
        .task(id: profile?.feedURLString) {
            guard let text = profile?.feedURLString, let url = URL(string: text), !text.isEmpty else { return }
            episodes = ((try? await FeedService.feed(url))?.items ?? []).filter { $0.enclosureURL != nil }
        }
    }

    /// Recorded shows from the station's own feed, with chapters, transcripts and credits when the feed has them.
    private var recordedShows: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recorded shows").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 40) {
                    ForEach(episodes.prefix(20)) { item in
                        Button { model.playShow(item, from: station) } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                StationArtwork(name: item.title, url: item.imageURL ?? station.faviconURL, size: 320, cornerRadius: 22)
                                Text(item.title).font(.headline).lineLimit(2).frame(width: 320, alignment: .leading)
                                if let date = item.published {
                                    Text(date, format: .dateTime.day().month().year()).font(.caption).foregroundStyle(theme.secondaryText)
                                }
                            }
                            .padding(20)
                        }
                        .buttonStyle(.tvTile)
                    }
                }
                .padding(.vertical, 30)
            }
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
        }
        .focusSection()
    }

    private var actions: some View {
        let current = model.isCurrent(station) && model.player.state.isActive
        let favourite = model.isFavourite(station)
        return GlassEffectContainer(spacing: 24) {
            HStack(spacing: 24) {
                Button { model.togglePlay(station) } label: {
                    Label(current ? LocalizedStringKey("Pause") : "Play", systemImage: current ? "pause.fill" : "play.fill")
                        .font(.headline).padding(.horizontal, 40).frame(height: 80)
                }
                .buttonStyle(.tvProminent)
                .accessibilityIdentifier("station-play")

                Button { model.toggleFavourite(station) } label: {
                    Label(favourite ? LocalizedStringKey("Saved") : "Save", systemImage: favourite ? "heart.fill" : "heart")
                        .font(.headline).padding(.horizontal, 40).frame(height: 80)
                }
                .buttonStyle(.tvCapsule)
                .accessibilityIdentifier("station-favourite")
            }
        }
        .focusSection()
    }

    @ViewBuilder
    private func shows(_ profile: SavedStation) -> some View {
        let shows = (profile.shows ?? []).sorted { ($0.weekday, $0.startMinute) < ($1.weekday, $1.startMinute) }
        if !shows.isEmpty {
            section(Text("Shows")) {
                ForEach(shows, id: \.showID) { show in
                    let next = show.slot.occurrence(onOrAfter: Date())
                    infoRow {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(show.title).font(.headline)
                            Text(next.start, format: .dateTime.weekday(.wide).hour().minute())
                                .font(.callout).foregroundStyle(theme.secondaryText)
                            if !show.host.isEmpty { Text(show.host).font(.callout).foregroundStyle(theme.secondaryText) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func people(_ profile: SavedStation) -> some View {
        let people = profile.people ?? []
        if !people.isEmpty {
            section(Text("People")) {
                ForEach(people, id: \.personID) { person in
                    infoRow {
                        HStack(spacing: 20) {
                            Monogram(name: person.name, size: 64).clipShape(Circle())
                            VStack(alignment: .leading, spacing: 4) {
                                Text(person.name).font(.headline)
                                Text(person.role.capitalized).font(.callout).foregroundStyle(theme.secondaryText)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func contact(_ profile: SavedStation) -> some View {
        let lines: [(String, String)] = [
            ("phone", profile.phone), ("phone.badge.waveform", profile.studioPhone), ("envelope", profile.email),
            ("mappin.and.ellipse", profile.address), ("globe", profile.homepageString)
        ].filter { !$0.1.isEmpty } + profile.socialLinks.map { ($0.platform.symbol, $0.url.absoluteString) }
        if !lines.isEmpty {
            section(Text("Contact")) {
                ForEach(lines, id: \.1) { symbol, text in
                    infoRow { Label(text, systemImage: symbol).font(.callout).lineLimit(1) }
                }
            }
        }
    }

    private func section<Content: View>(_ title: Text, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            title.font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 480), spacing: 30)], alignment: .leading, spacing: 30) { content() }
        }
        .focusSection()
    }

    /// Read-only rows are focusable so the remote can scroll to them.
    private func infoRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        Button {} label: {
            content().padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.tvTile)
    }
}

extension ScheduledShow {
    var slot: WeeklySlot {
        WeeklySlot(id: showID, title: title, weekday: weekday, startMinute: startMinute, durationMinutes: durationMinutes,
                   timeZoneID: timeZoneID, host: host.isEmpty ? nil : host, summary: summary.isEmpty ? nil : summary)
    }
}
