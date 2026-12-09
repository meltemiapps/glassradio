import SwiftUI
import DesignSystem
import RadioBrowserKit

/// Browse the whole directory by country (then region or town), language or genre.
struct TVBrowseView: View {
    enum Kind: String, CaseIterable, Identifiable { case countries, languages, genres; var id: String { rawValue } }
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var kind: Kind = .countries
    @State private var genres: [DirectoryFacet] = []

    /// Languages offered first: Greek, English and Spanish, then the listener's own.
    private static let pinnedLanguages = ["greek", "english", "spanish"]

    var body: some View {
        TVScreen {
            SegmentRow(selection: $kind, options: [(.countries, String(localized: "Countries")),
                                                   (.languages, String(localized: "Languages")),
                                                   (.genres, String(localized: "Genres"))])
            switch kind {
            case .countries: countries
            case .languages: languages
            case .genres: genreList
            }
        }
        .task(id: kind) {
            if kind == .genres, genres.isEmpty {
                genres = ((try? await model.client.tags(limit: 150))?.value ?? []).filter { $0.stationCount > 0 && $0.name.count > 2 }
            }
            if model.countries.isEmpty { await model.loadFacets() }
        }
    }

    @ViewBuilder private var countries: some View {
        if model.countries.isEmpty {
            loadingOrOffline
        } else {
            if let code = model.settings.effectiveRegion, let home = model.countries.first(where: { $0.code == code }) {
                FacetButton(title: String(localized: "Your region: \(model.countryName(for: code))"), route: .country(home))
                    .focusSection()
            }
            let sorted = LocaleSorting.sections(model.countries, by: { model.countryName(for: $0.code, fallback: $0.name) })
            ForEach(sorted, id: \.letter) { section in
                VStack(alignment: .leading, spacing: 18) {
                    Text(section.letter).font(.title3.weight(.bold)).foregroundStyle(theme.accent).accessibilityAddTraits(.isHeader)
                    FlowLayout(spacing: 24) {
                        ForEach(section.items) { country in
                            FacetButton(title: model.countryName(for: country.code, fallback: country.name),
                                        count: country.stationCount, route: .country(country))
                        }
                    }
                }
                .focusSection()
            }
        }
    }

    @ViewBuilder private var languages: some View {
        if model.languages.isEmpty {
            loadingOrOffline
        } else {
            let pinned = Self.pinnedLanguages.compactMap { name in model.languages.first { $0.name.lowercased() == name } }
            let rest = LocaleSorting.sorted(model.languages.filter { !Self.pinnedLanguages.contains($0.name.lowercased()) },
                                            by: { DirectoryNames.languageName($0.name, code: $0.code) })
            FlowLayout(spacing: 24) {
                ForEach(pinned) { language in
                    FacetButton(title: DirectoryNames.languageName(language.name, code: language.code), count: language.stationCount,
                                route: .language(language))
                }
            }
            .focusSection()
            Text("All languages").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
            FlowLayout(spacing: 24) {
                ForEach(rest) { language in
                    FacetButton(title: DirectoryNames.languageName(language.name, code: language.code), count: language.stationCount,
                                route: .language(language))
                }
            }
            .focusSection()
        }
    }

    @ViewBuilder private var genreList: some View {
        if genres.isEmpty {
            loadingOrOffline
        } else {
            FlowLayout(spacing: 24) {
                ForEach(genres) { genre in
                    FacetButton(title: genre.name.capitalized, count: genre.stationCount, route: .genre(genre.name))
                }
            }
            .focusSection()
        }
    }

    @ViewBuilder private var loadingOrOffline: some View {
        if model.isOffline {
            StateMessage(symbol: "wifi.slash", title: Text("You're offline"), message: Text("Check your connection and try again."),
                         actionTitle: Text("Try again")) { Task { await model.loadFacets() } }
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(60)
        }
    }
}

/// A row of glass capsules acting as a segmented control; the chosen one stays filled.
struct SegmentRow<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    @Environment(\.theme) private var theme

    var body: some View {
        GlassEffectContainer(spacing: 20) {
            HStack(spacing: 20) {
                ForEach(options, id: \.0) { value, title in
                    let on = value == selection
                    Button { selection = value } label: {
                        Text(title).font(.headline)
                            .foregroundStyle(on ? theme.onAccent : theme.primaryText)
                            .padding(.horizontal, 34).padding(.vertical, 16)
                            .background(on ? theme.accent : .clear, in: Capsule())
                    }
                    .buttonStyle(.tvCapsule)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("segment-\(String(describing: value))")
                }
            }
        }
        .focusSection()
    }
}

/// A country: its regions and towns, then its stations.
struct TVCountryView: View {
    let country: DirectoryFacet
    @Environment(AppModel.self) private var model
    @State private var regions: [DirectoryFacet] = []

    var body: some View {
        TVStationListView(title: model.countryName(for: country.code, fallback: country.name),
                          query: StationQuery(countryCode: country.code, order: .clickCount, limit: 150)) {
            if !regions.isEmpty {
                Text("Regions and towns").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
                FlowLayout(spacing: 24) {
                    ForEach(regions.prefix(40)) { region in
                        FacetButton(title: region.name, count: region.stationCount, route: .region(country: country, region: region))
                    }
                }
                .focusSection()
            }
        }
        .task {
            // The directory keys regions by its English country name.
            let name = model.countries.first { $0.code == country.code }?.name ?? country.name
            regions = ((try? await model.client.states(country: name))?.value ?? []).filter { !$0.name.isEmpty && $0.stationCount > 0 }
        }
    }
}

/// Stations from one directory query, most popular first or A to Z in the listener's language.
struct TVStationListView<Header: View>: View {
    enum Order: Hashable { case popular, alphabetical }
    let title: String
    let query: StationQuery
    @ViewBuilder var header: Header
    @Environment(AppModel.self) private var model
    @State private var stations: [Station] = []
    @State private var phase: Phase = .loading
    @State private var order: Order = .popular
    enum Phase { case loading, loaded, failed }

    var body: some View {
        TVScreen {
            Text(title).font(.title2.weight(.bold))
            header
            SegmentRow(selection: $order, options: [(.popular, String(localized: "Popular")), (.alphabetical, String(localized: "A–Z"))])
            switch phase {
            case .loading: TVLoadingShelf()
            case .failed:
                StateMessage(symbol: "antenna.radiowaves.left.and.right.slash", title: Text("Can't reach the station directory"),
                             message: Text("Check your connection and try again."), actionTitle: Text("Try again")) {
                    Task { await load() }
                }
            case .loaded:
                if stations.isEmpty {
                    StateMessage(symbol: "radio", title: Text("No stations here yet"))
                } else {
                    StationGrid(stations: order == .popular ? stations : LocaleSorting.sorted(stations, by: \.name))
                }
            }
        }
        .task { if stations.isEmpty { await load() } }
    }

    private func load() async {
        phase = .loading
        if let result = try? await model.client.search(query) {
            stations = result.value
            phase = .loaded
        } else {
            phase = .failed
        }
    }
}

extension TVStationListView where Header == EmptyView {
    init(title: String, query: StationQuery) {
        self.init(title: title, query: query) { EmptyView() }
    }
}
