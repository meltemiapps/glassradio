import SwiftUI
import SwiftData
import DesignSystem
import RadioBrowserKit
import Persistence

/// The first screen: what's playing, the listener's own stations, and shelves of popular stations to start with.
struct TVDiscoverView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query(filter: #Predicate<SavedStation> { $0.isFavourite == true }, sort: \SavedStation.sortIndex) private var favourites: [SavedStation]
    @Query(sort: \RecentPlay.playedAt, order: .reverse) private var recentPlays: [RecentPlay]

    @State private var popular: [Station] = []
    @State private var trending: [Station] = []
    @State private var inLanguage: [Station] = []
    @State private var genres: [DirectoryFacet] = []
    @State private var loading = true
    @State private var fromCache = false
    @State private var failed = false
    @State private var usingWorldwide = false

    private var regionCode: String? { model.settings.effectiveRegion }
    private var regionName: String {
        guard let code = regionCode, !usingWorldwide else { return String(localized: "the world") }
        return model.countryName(for: code)
    }
    /// The listener's language as the directory names it, when it isn't English (English is everywhere already).
    private var directoryLanguage: (name: String, display: String)? {
        guard let code = Locale.current.language.languageCode?.identifier, code != "en",
              let name = DirectoryNames.directoryLanguage(for: code) else { return nil }
        return (name, DirectoryNames.languageName(name, code: code))
    }

    var body: some View {
        TVScreen {
            if fromCache || model.isOffline { TVOfflineBanner() }

            if model.player.station != nil { NowPlayingHero() }

            if !favourites.isEmpty {
                StationShelf(title: Text("Your stations"), stations: favourites.compactMap(\.station))
            }

            let recents = uniqueRecents
            if !recents.isEmpty {
                StationShelf(title: Text("Recently played"), stations: Array(recents.prefix(12)), seeAll: .recents)
            }

            if loading && popular.isEmpty {
                Text("Popular in \(regionName)").font(.title3.weight(.bold))
                TVLoadingShelf()
            } else if !popular.isEmpty {
                StationShelf(title: Text("Popular in \(regionName)"), stations: popular,
                             seeAll: usingWorldwide ? nil : regionCode.map { code in .country(DirectoryFacet(name: model.countries.first { $0.code == code }?.name ?? code, code: code, stationCount: 0)) })
            } else if failed {
                StateMessage(symbol: "antenna.radiowaves.left.and.right.slash", title: Text("Can't reach the station directory"),
                             message: Text("Check your connection and try again."), actionTitle: Text("Try again")) {
                    Task { await load() }
                }
            }

            if let language = directoryLanguage, !inLanguage.isEmpty {
                StationShelf(title: Text("In \(language.display)"), stations: inLanguage,
                             seeAll: .language(DirectoryFacet(name: language.name, stationCount: 0)))
            }

            if !trending.isEmpty {
                StationShelf(title: Text("Trending worldwide"), stations: trending)
            }

            if !genres.isEmpty {
                Text("Genres").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
                FlowLayout(spacing: 28) {
                    ForEach(genres.prefix(18)) { genre in
                        FacetButton(title: genre.name.capitalized, route: .genre(genre.name))
                    }
                }
                .focusSection()
            }
        }
        .task { if popular.isEmpty { await load() } }
    }

    private var uniqueRecents: [Station] {
        var seen = Set<String>()
        return recentPlays.compactMap(\.station).filter { seen.insert($0.id).inserted }
    }

    private func load() async {
        loading = true
        let client = model.client
        let region = regionCode
        let language = directoryLanguage?.name
        async let p = try? client.popular(countryCode: region, limit: 24)
        async let t = try? client.search(StationQuery(order: .clickTrend, limit: 24))
        async let g = try? client.tags(limit: 40)
        async let l: Fetched<[Station]>? = language == nil ? nil : (try? client.search(StationQuery(language: language, order: .clickCount, limit: 24)))
        let (pop, trend, tags, lang) = await (p, t, g, l)
        var popularResult = pop
        // Nothing listed for this region: show the world's most popular instead of an empty shelf.
        if let found = pop, found.value.isEmpty, region != nil {
            popularResult = try? await client.popular(countryCode: nil, limit: 24)
            usingWorldwide = true
        }
        popular = popularResult?.value ?? []
        failed = popularResult == nil
        trending = (trend?.value ?? []).filter { s in !popular.contains { $0.id == s.id } }
        inLanguage = lang?.value ?? []
        genres = (tags?.value ?? []).filter { $0.stationCount > 0 && $0.name.count > 2 }
        fromCache = popularResult?.isFromCache ?? false
        loading = false
    }
}

/// A wide glass card for the station that's playing, with its controls.
struct NowPlayingHero: View {
    @Environment(AppModel.self) private var model
    @Environment(TVRouter.self) private var router
    @Environment(\.theme) private var theme

    var body: some View {
        if let station = model.player.station {
            HStack(spacing: 40) {
                StationArtwork(name: station.name, url: station.artworkURL, size: 200, cornerRadius: 28)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        if model.player.state == .playing {
                            LiveBadge("LIVE")
                        } else {
                            Text(model.player.state.statusText).font(.callout).foregroundStyle(theme.secondaryText)
                        }
                    }
                    Text(station.name).font(.title2.weight(.bold)).lineLimit(1)
                    if let track = model.player.track {
                        Text(track.displayText).font(.headline).foregroundStyle(theme.secondaryText).lineLimit(2)
                    } else if let subtitle = station.subtitle {
                        Text(subtitle).font(.headline).foregroundStyle(theme.secondaryText).lineLimit(1)
                    }
                }
                Spacer(minLength: 20)
                GlassEffectContainer(spacing: 24) {
                    HStack(spacing: 24) {
                        Button { model.player.togglePlayPause() } label: {
                            Image(systemName: model.player.state.isActive ? "pause.fill" : "play.fill")
                                .font(.title2).frame(width: 96, height: 96)
                        }
                        .buttonStyle(.tvCircle)
                        .accessibilityLabel(model.player.state.isActive ? Text("Pause") : Text("Play"))
                        .accessibilityIdentifier("hero-play")

                        Button { model.showNowPlaying = true } label: {
                            Label("Now Playing", systemImage: "rectangle.expand.vertical")
                                .font(.headline).padding(.horizontal, 32).frame(height: 96)
                        }
                        .buttonStyle(.tvProminent)
                        .accessibilityIdentifier("hero-open")
                    }
                }
            }
            .padding(36)
            .background(theme.rowBackground, in: RoundedRectangle(cornerRadius: 40, style: .continuous))
            .focusSection()
        }
    }
}

/// Every station played recently.
struct TVRecentsView: View {
    @Query(sort: \RecentPlay.playedAt, order: .reverse) private var recentPlays: [RecentPlay]

    var body: some View {
        TVScreen {
            Text("Recently played").font(.title2.weight(.bold))
            StationGrid(stations: unique)
        }
    }

    private var unique: [Station] {
        var seen = Set<String>()
        return recentPlays.compactMap(\.station).filter { seen.insert($0.id).inserted }
    }
}
