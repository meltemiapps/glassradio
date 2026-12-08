import SwiftUI
import SwiftData
import DesignSystem
import RadioBrowserKit
import Persistence
import StreamKit

/// One station: artwork, name (with a Latin reading when the name is in another script), place and stream details,
/// a play button (one tap) and the heart. Tapping the row opens the station's profile.
struct StationRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let station: Station
    var showsFavourite = true

    var body: some View {
        RowContainer {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                NavigationLink(value: Route.station(station)) {
                    HStack(spacing: 12) {
                        StationArtwork(name: station.name, url: station.faviconURL, size: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(station.name).font(.headline).foregroundStyle(theme.primaryText)
                                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                            if model.settings.showLatinNames, let latin = Transliteration.latin(station.name) {
                                Text(latin).font(.caption).foregroundStyle(theme.secondaryText).lineLimit(1)
                            }
                            Text(subtitle).font(.subheadline).foregroundStyle(theme.secondaryText)
                                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(Text("Opens the station's profile"))
                .accessibilityIdentifier("station-row-\(station.id)")

                HStack(spacing: 4) {
                    if model.isCurrent(station) { LevelMeter(isPlaying: model.player.state == .playing, bars: 3) }
                    PlayButton(station: station)
                    if showsFavourite { FavouriteButton(station: station) }
                }
            }
        }
        .contextMenu { StationMenuItems(station: station) }
        #if os(iOS)
        .hoverEffect(.lift)
        #endif
    }

    private var subtitle: String {
        let place = [station.state, model.countryName(for: station.countryCode, fallback: station.country)]
            .filter { !$0.isEmpty }.joined(separator: ", ")
        return [place, station.technicalSummary].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Plays a station, or pauses it when it is the one playing.
struct PlayButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let station: Station

    var body: some View {
        let current = model.isCurrent(station)
        let kind: PlayStateSymbol.Kind = current ? model.player.state.symbolKind : .play
        Button { model.togglePlay(station) } label: {
            PlayStateSymbol(kind)
                .font(.title3)
                .foregroundStyle(theme.onAccent)
                .frame(width: 44, height: 44)
                .background(theme.accent, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(current && model.player.state.isActive ? Text("Pause \(station.name)") : Text("Play \(station.name)"))
        .accessibilityIdentifier("play-\(station.id)")
    }
}

/// The same actions in context menus everywhere.
struct StationMenuItems: View {
    @Environment(AppModel.self) private var model
    let station: Station

    var body: some View {
        Button { model.togglePlay(station) } label: { Label("Play", systemImage: "play.fill") }
        Button { model.toggleFavourite(station) } label: {
            model.isFavourite(station)
                ? Label("Remove from Favourites", systemImage: "heart.slash")
                : Label("Save to Favourites", systemImage: "heart")
        }
        ShareLink(item: StationShare.url(for: station), subject: Text(station.name), message: Text(StationShare.message(for: station))) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    }
}

/// Adds the station to one or more categories, or makes a new one.
struct AddToCategoryButton: View {
    let station: Station
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: "folder.badge.plus").font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Add to category"))
        .accessibilityIdentifier("add-to-category")
        .sheet(isPresented: $showing) { AddToCategorySheet(station: station) }
    }
}

struct AddToCategorySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @Query(sort: \StationCategory.sortIndex) private var categories: [StationCategory]
    let station: Station
    @State private var creating = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(categories) { category in
                        let inIt = model.library.isInCategory(station.id, category)
                        Button {
                            if inIt { model.library.remove(station.id, from: category) } else { model.library.add(station, to: category) }
                            model.saveFeedback += 1
                        } label: {
                            HStack(spacing: 12) {
                                IconTile(symbol: category.symbol, color: Color(hex: UInt32(category.colorHex)))
                                Text(category.name).foregroundStyle(theme.primaryText)
                                Spacer()
                                if inIt { Image(systemName: "checkmark").foregroundStyle(theme.accent).fontWeight(.semibold) }
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(inIt ? .isSelected : [])
                        .accessibilityIdentifier("category-choice-\(category.name)")
                    }
                } footer: {
                    if categories.isEmpty { Text("Categories group stations your way, for example Morning or Jazz.") }
                }
                .listRowBackground(theme.rowBackground)
                Section {
                    Button { creating = true } label: { Label("New Category", systemImage: "plus") }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("new-category")
                }
                .listRowBackground(theme.rowBackground)
            }
            .skinBackdrop()
            .navigationTitle(Text("Add to Category"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("category-done") }
            }
            .sheet(isPresented: $creating) {
                CategoryEditor(category: nil) { category in
                    model.library.add(station, to: category)
                }
            }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }
}

/// Loads stations for a directory query: skeleton while loading, one-action states for empty and error, more on scroll.
struct StationListView: View {
    @Environment(AppModel.self) private var model
    let title: String
    let query: StationQuery

    @State private var stations: [Station] = []
    @State private var phase: Phase = .loading
    @State private var canLoadMore = true
    @State private var fromCache = false

    enum Phase { case loading, loaded, failed }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if fromCache { OfflineBanner() }
                switch phase {
                case .loading:
                    SkeletonRows()
                case .failed:
                    StateMessage(symbol: "wifi.exclamationmark", title: Text("Couldn't reach the station directory"),
                                 message: Text("Check your connection and try again."),
                                 actionTitle: Text("Try again")) { Task { await load(reset: true) } }
                case .loaded where stations.isEmpty:
                    StateMessage(symbol: "radio", title: Text("No stations here yet"),
                                 message: Text("Try a nearby place, another language or a broader genre."))
                case .loaded:
                    ForEach(stations) { StationRow(station: $0) }
                    if canLoadMore {
                        ProgressView().frame(height: 44).task { await load(reset: false) }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .skinBackdrop()
        .navigationTitle(title)
        .refreshable { await load(reset: true) }
        .task { if stations.isEmpty { await load(reset: true) } }
    }

    private func load(reset: Bool) async {
        var q = query
        q.offset = reset ? 0 : stations.count
        if reset && stations.isEmpty { phase = .loading }
        do {
            let result = try await model.client.search(q)
            let new = result.value.filter { s in !stations.contains { $0.id == s.id } || reset }
            stations = reset ? result.value : stations + new
            canLoadMore = result.value.count >= q.limit && !result.isFromCache
            fromCache = result.isFromCache
            phase = .loaded
        } catch {
            if stations.isEmpty { phase = .failed } else { canLoadMore = false }
        }
    }
}

/// A list of stations already at hand (smart groups, recents).
struct StaticStationList: View {
    let title: String
    let stations: [Station]
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if stations.isEmpty {
                    StateMessage(symbol: "radio", title: Text("No stations"))
                }
                ForEach(stations) { StationRow(station: $0) }
            }
            .padding(.horizontal).padding(.bottom, 24)
            .frame(maxWidth: 900).frame(maxWidth: .infinity)
        }
        .skinBackdrop()
        .navigationTitle(title)
    }
}

struct OfflineBanner: View {
    @Environment(\.theme) private var theme
    var body: some View {
        Label("Offline: showing the last stations found", systemImage: "wifi.slash")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(theme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }
}

/// Links and texts for sharing. Links open the station in Glass Radio; the web fallback is the station's Radio
/// Browser page, so people without the app still find it.
enum StationShare {
    static func url(for station: Station) -> URL { station.webLink }

    static func message(for station: Station) -> String {
        String(localized: "Listen to \(station.name) in Glass Radio: \(station.appLink.absoluteString)")
    }

    static func songMessage(_ track: TrackInfo, station: Station) -> String {
        String(localized: "Now playing on \(station.name): \(track.displayText)")
    }
}

/// Share the station, or the song playing on it.
struct ShareMenu: View {
    let station: Station
    let track: TrackInfo?

    var body: some View {
        Menu {
            ShareLink(item: StationShare.url(for: station), subject: Text(station.name), message: Text(StationShare.message(for: station))) {
                Label("Share Station", systemImage: "dot.radiowaves.left.and.right")
            }
            if let track {
                ShareLink(item: StationShare.songMessage(track, station: station)) {
                    Label("Share Song", systemImage: "music.note")
                }
            }
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .accessibilityIdentifier("share-menu")
    }
}

#Preview("Station row") {
    let model = AppModel(inMemory: true)
    return NavigationStack {
        ScrollView {
            StationRow(station: Station(id: "x", name: "Ράδιο Μελτέμι", streamURL: URL(string: "https://example.com/s")!,
                                        country: "Greece", countryCode: "GR", state: "Thessaloniki", codec: "AAC", bitrate: 128))
                .padding()
        }
        .skinBackdrop()
    }
    .environment(model).modelContainer(model.container).skinned(.aegean)
}
