import SwiftUI
import DesignSystem
import RadioBrowserKit

/// A filterable, alphabetically indexed list of directory facets (countries, languages, genres, regions).
struct FacetList: View {
    @Environment(\.theme) private var theme
    let title: String
    let facets: [DirectoryFacet]
    let isLoading: Bool
    let failed: Bool
    let displayName: (DirectoryFacet) -> String
    let route: (DirectoryFacet) -> Route
    var retry: () -> Void
    var leading: ((DirectoryFacet) -> AnyView)?
    @State private var filter = ""

    var body: some View {
        let shown = facets.filter { filter.isEmpty || LocaleSorting.matches(displayName($0), query: filter) || LocaleSorting.matches($0.name, query: filter) }
        let sections = LocaleSorting.sections(shown, by: displayName)
        List {
            if isLoading && facets.isEmpty {
                SkeletonRows(count: 8).listRowBackground(Color.clear).listRowSeparator(.hidden)
            } else if failed && facets.isEmpty {
                StateMessage(symbol: "wifi.exclamationmark", title: Text("Couldn't reach the station directory"),
                             message: Text("Check your connection and try again."), actionTitle: Text("Try again"), action: retry)
                    .listRowBackground(Color.clear)
            } else if shown.isEmpty {
                StateMessage(symbol: "magnifyingglass", title: Text("No matches"), message: Text("Try a shorter or different spelling."))
                    .listRowBackground(Color.clear)
            }
            ForEach(sections, id: \.letter) { section in
                Section {
                    ForEach(section.items) { facet in
                        NavigationLink(value: route(facet)) {
                            HStack(spacing: 12) {
                                if let leading { leading(facet) }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(displayName(facet)).font(.body.weight(.medium))
                                    if displayName(facet).caseInsensitiveCompare(facet.name) != .orderedSame, !facet.name.isEmpty {
                                        Text(facet.name).font(.caption).foregroundStyle(theme.secondaryText)
                                    }
                                }
                                Spacer()
                                if facet.stationCount > 0 {
                                    Text(facet.stationCount, format: .number).font(.subheadline.monospacedDigit()).foregroundStyle(theme.secondaryText)
                                        .accessibilityLabel(Text("\(facet.stationCount) stations"))
                                }
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("facet-\(facet.name)")
                    }
                } header: {
                    Text(section.letter)
                }
                #if os(iOS)
                .sectionIndexLabel(section.letter)
                #endif
                .listRowBackground(theme.rowBackground)
            }
        }
        #if os(iOS)
        .listSectionIndexVisibility(.visible)
        #endif
        .skinBackdrop()
        .searchable(text: $filter, prompt: Text("Filter"))
        .navigationTitle(title)
    }
}

struct CountriesView: View {
    @Environment(AppModel.self) private var model
    @State private var loading = false
    @State private var failed = false

    var body: some View {
        FacetList(title: String(localized: "Countries"), facets: model.countries, isLoading: loading, failed: failed,
                  displayName: { model.countryName(for: $0.code, fallback: $0.name) },
                  route: { .country($0) }, retry: { Task { await load() } },
                  leading: { facet in AnyView(Text(flag(facet.code)).font(.title2).accessibilityHidden(true)) })
            .task { if model.countries.isEmpty { await load() } }
    }

    private func load() async {
        loading = true
        await model.loadFacets()
        failed = model.countries.isEmpty
        loading = false
    }

    private func flag(_ code: String) -> String {
        guard code.count == 2 else { return "🏳️" }
        return code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map { String($0) }.joined()
    }
}

/// A country's regions and towns, with all its stations at the top.
struct RegionsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let country: DirectoryFacet
    @State private var regions: [DirectoryFacet] = []
    @State private var loading = true
    @State private var failed = false

    private var countryName: String { model.countryName(for: country.code, fallback: country.name) }

    var body: some View {
        List {
            Section {
                NavigationLink(value: Route.region(countryCode: country.code, name: "")) {
                    Label("All stations in \(countryName)", systemImage: "dot.radiowaves.left.and.right").frame(minHeight: 44)
                }
                .accessibilityIdentifier("country-all")
            }
            .listRowBackground(theme.rowBackground)
            Section("Regions and towns") {
                if loading { ProgressView().frame(maxWidth: .infinity, minHeight: 44) }
                if failed {
                    Button("Try again") { Task { await load() } }
                }
                ForEach(LocaleSorting.sorted(regions, by: \.name)) { region in
                    NavigationLink(value: Route.region(countryCode: country.code, name: region.name)) {
                        HStack {
                            Text(region.name)
                            Spacer()
                            Text(region.stationCount, format: .number).foregroundStyle(theme.secondaryText).monospacedDigit()
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
            .listRowBackground(theme.rowBackground)
        }
        .skinBackdrop()
        .navigationTitle(countryName)
        .task { await load() }
    }

    private func load() async {
        loading = true
        failed = false
        let name = country.name.isEmpty || country.name == country.code
            ? (model.countries.first { $0.code == country.code }?.name ?? country.code) : country.name
        if let result = try? await model.client.states(country: name) {
            regions = result.value.filter { !$0.name.isEmpty && $0.stationCount > 0 }
        } else {
            failed = true
        }
        loading = false
    }
}

struct LanguagesView: View {
    @Environment(AppModel.self) private var model
    @State private var loading = false
    @State private var failed = false

    var body: some View {
        FacetList(title: String(localized: "Languages"), facets: model.languages, isLoading: loading, failed: failed,
                  displayName: { DirectoryNames.languageName($0.name, code: $0.code) },
                  route: { .language($0) }, retry: { Task { await load() } })
            .task { if model.languages.isEmpty { await load() } }
    }

    private func load() async {
        loading = true
        await model.loadFacets()
        failed = model.languages.isEmpty
        loading = false
    }
}

struct GenresView: View {
    @Environment(AppModel.self) private var model
    @State private var tags: [DirectoryFacet] = []
    @State private var loading = true
    @State private var failed = false

    var body: some View {
        FacetList(title: String(localized: "Genres"), facets: tags, isLoading: loading, failed: failed,
                  displayName: { $0.name.capitalized }, route: { .genre($0.name) }, retry: { Task { await load() } })
            .task { if tags.isEmpty { await load() } }
    }

    private func load() async {
        loading = true
        if let result = try? await model.client.tags(limit: 400) {
            tags = result.value.filter { $0.stationCount >= 5 && $0.name.count <= 32 }
            failed = false
        } else {
            failed = true
        }
        loading = false
    }
}

/// Stations A–Z (Α–Ω in Greek, with Ñ in Spanish), for the home region or worldwide.
struct AlphabetView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var stations: [Station] = []
    @State private var scope: Scope = .region
    @State private var loading = true
    @State private var failed = false
    enum Scope: Hashable { case region, world }

    var body: some View {
        let sections = LocaleSorting.sections(stations, by: \.name)
        List {
            Section {
                PillPicker(selection: $scope, options: [(.region, model.settings.effectiveRegion.map { model.countryName(for: $0) } ?? String(localized: "My region")),
                                                       (.world, String(localized: "Worldwide"))], identifierPrefix: "az-scope")
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            if loading { SkeletonRows(count: 6).listRowBackground(Color.clear).listRowSeparator(.hidden) }
            if failed {
                StateMessage(symbol: "wifi.exclamationmark", title: Text("Couldn't reach the station directory"),
                             actionTitle: Text("Try again")) { Task { await load() } }
                    .listRowBackground(Color.clear)
            }
            ForEach(sections, id: \.letter) { section in
                Section {
                    ForEach(section.items) { station in
                        StationRow(station: station)
                            .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                } header: { Text(section.letter).font(.headline) }
                #if os(iOS)
                .sectionIndexLabel(section.letter)
                #endif
            }
        }
        #if os(iOS)
        .listSectionIndexVisibility(.visible)
        #endif
        .listStyle(.plain)
        .skinBackdrop()
        .navigationTitle(Text("A–Z"))
        .task(id: scope) { await load() }
    }

    private func load() async {
        loading = true
        failed = false
        var q = StationQuery(countryCode: scope == .region ? model.settings.effectiveRegion : nil, order: .clickCount, limit: 300)
        q.hideBroken = true
        if let result = try? await model.client.search(q) { stations = result.value } else { failed = true }
        loading = false
    }
}

/// Recently played, with Clear (and Undo).
struct RecentsView: View {
    @Environment(AppModel.self) private var model
    @State private var stations: [Station] = []

    var body: some View {
        StaticStationList(title: String(localized: "Recently played"), stations: stations)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(role: .destructive) {
                        if let undo = model.library.clearRecents() {
                            stations = []
                            model.show(String(localized: "Recently played cleared"), undo: undo)
                        }
                    } label: { Label("Clear", systemImage: "trash") }
                    .disabled(stations.isEmpty)
                    .accessibilityIdentifier("clear-recents")
                }
            }
            .onAppear { stations = model.library.recents(limit: 50) }
            .onChange(of: model.toast) { _, _ in stations = model.library.recents(limit: 50) }
    }
}
