import SwiftUI
import SwiftData
import DesignSystem
import RadioBrowserKit
import Persistence

/// The first screen. Stations straight away: no sign-up, no onboarding, no permission prompt. Popular stations for the
/// device's region (from its region setting, never its location), the listener's own stations one tap away, and
/// every way to browse.
struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query(filter: #Predicate<SavedStation> { $0.isFavourite == true }, sort: \SavedStation.sortIndex) private var favourites: [SavedStation]
    @Query(sort: \RecentPlay.playedAt, order: .reverse) private var recentPlays: [RecentPlay]

    @State private var popular: [Station] = []
    @State private var phase: Phase = .loading
    @State private var fromCache = false
    @State private var topGenres: [DirectoryFacet] = []
    enum Phase { case loading, loaded, failed }

    private var regionCode: String? { model.settings.effectiveRegion }
    private var regionName: String {
        guard let code = regionCode else { return String(localized: "the world") }
        return model.countryName(for: code)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if fromCache || model.isOffline { OfflineBanner() }

                if !favourites.isEmpty {
                    SectionTitle(Text("Your stations"))
                    QuickPlayStrip(stations: favourites.compactMap(\.station), identifier: "quick-favourites")
                }

                let recents = uniqueRecents
                if !recents.isEmpty {
                    SectionTitle(Text("Recently played"), trailing: AnyView(
                        NavigationLink(value: Route.recents) { Text("See all").font(.subheadline.weight(.semibold)) }
                            .accessibilityIdentifier("recents-see-all")))
                    QuickPlayStrip(stations: Array(recents.prefix(10)), identifier: "quick-recents")
                }

                SectionTitle(Text("Popular in \(regionName)"), trailing: regionCode.map { code in AnyView(
                    NavigationLink(value: Route.country(DirectoryFacet(name: model.countries.first { $0.code == code }?.name ?? code, code: code, stationCount: 0))) {
                        Text("See all").font(.subheadline.weight(.semibold))
                    }
                    .accessibilityIdentifier("popular-see-all")) })
                popularList

                SectionTitle(Text("Browse"))
                BrowseGrid()

                if !topGenres.isEmpty {
                    SectionTitle(Text("Genres"))
                    FlowLayout(spacing: 8) {
                        ForEach(topGenres.prefix(16)) { genre in
                            NavigationLink(value: Route.genre(genre.name)) { TagChip(genre.name.capitalized) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 32)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .skinBackdrop()
        .navigationTitle(Text("Discover"))
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .topBarTrailing) {
                Button { model.showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                    .accessibilityIdentifier("open-settings")
            }
            #endif
        }
        .refreshable { await load() }
        .task { if popular.isEmpty { await load() } }
    }

    private var uniqueRecents: [Station] {
        var seen = Set<String>()
        return recentPlays.compactMap(\.station).filter { seen.insert($0.id).inserted }
    }

    @ViewBuilder private var popularList: some View {
        switch phase {
        case .loading: SkeletonRows(count: 5)
        case .failed:
            StateMessage(symbol: "wifi.exclamationmark", title: Text("Couldn't reach the station directory"),
                         message: Text("Check your connection and try again."),
                         actionTitle: Text("Try again")) { Task { await load() } }
        case .loaded:
            LazyVStack(spacing: 10) {
                ForEach(popular.prefix(12)) { StationRow(station: $0) }
            }
        }
    }

    private func load() async {
        if popular.isEmpty { phase = .loading }
        async let tags = try? model.client.tags(limit: 24)
        do {
            var result = try await model.client.popular(countryCode: regionCode, limit: 24)
            if result.value.isEmpty, regionCode != nil {
                result = try await model.client.popular(countryCode: nil, limit: 24)
            }
            popular = result.value
            fromCache = result.isFromCache
            phase = .loaded
        } catch {
            phase = popular.isEmpty ? .failed : .loaded
        }
        topGenres = (await tags)?.value ?? []
    }
}

/// Horizontal tiles: one tap plays.
struct QuickPlayStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let stations: [Station]
    let identifier: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(stations) { station in
                    Button { model.togglePlay(station) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ZStack(alignment: .bottomTrailing) {
                                StationArtwork(name: station.name, url: station.faviconURL, size: 96, cornerRadius: 22)
                                if model.isCurrent(station) {
                                    PlayStateSymbol(model.player.state.symbolKind)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(theme.onAccent)
                                        .frame(width: 28, height: 28)
                                        .background(theme.accent, in: Circle())
                                        .padding(6)
                                }
                            }
                            Text(station.name).font(.footnote.weight(.semibold)).lineLimit(2)
                                .foregroundStyle(theme.primaryText)
                                .frame(width: 96, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.isCurrent(station) && model.player.state.isActive ? Text("Pause \(station.name)") : Text("Play \(station.name)"))
                    .accessibilityIdentifier("\(identifier)-\(station.id)")
                    .contextMenu { StationMenuItems(station: station) }
                }
            }
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
    }
}

/// Ways to browse the directory.
struct BrowseGrid: View {
    @Environment(\.theme) private var theme
    private let items: [(Route, LocalizedStringKey, String, UInt32)] = [
        (.nearMe, "Near Me", "location.fill", 0x0E7C86),
        (.countries, "Countries", "globe.europe.africa.fill", 0x2F6FDB),
        (.languages, "Languages", "character.bubble.fill", 0x6E4BD8),
        (.genres, "Genres", "guitars.fill", 0xB0306A),
        (.alphabet, "A–Z", "character.textbox", 0x8A5A00)
    ]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
            ForEach(items, id: \.2) { route, title, symbol, color in
                NavigationLink(value: route) {
                    RowContainer {
                        HStack(spacing: 10) {
                            IconTile(symbol: symbol, color: Color(hex: color), size: 34)
                            Text(title).font(.headline).foregroundStyle(theme.primaryText).lineLimit(2).minimumScaleFactor(0.85)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("browse-\(symbol)")
            }
        }
    }
}

#Preview("Discover") {
    let model = AppModel(inMemory: true)
    return NavigationStack { DiscoverView() }.environment(model).modelContainer(model.container).skinned(.aegean)
}
