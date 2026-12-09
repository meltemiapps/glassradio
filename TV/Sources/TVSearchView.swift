import SwiftUI
import DesignSystem
import RadioBrowserKit

/// One search for everything: station names, countries, regions and towns, languages and genres. Works with the
/// on-screen keyboard, dictation on the Siri Remote, and the iPhone keyboard.
struct TVSearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var results = UniversalResults()
    @State private var searching = false

    var body: some View {
        @Bindable var model = model
        TVScreen {
            if model.searchText.trimmingCharacters(in: .whitespaces).count < 2 {
                StateMessage(symbol: "magnifyingglass", title: Text("Find a station"),
                             message: Text("Search by station name, country, region, town, language or genre."))
                    .padding(.top, 40)
            } else if searching && results.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(60)
            } else if results.isEmpty {
                StateMessage(symbol: "magnifyingglass", title: Text("No results for “\(model.searchText)”"),
                             message: Text("Try another spelling, or a town or country name."))
            } else {
                if !results.stations.isEmpty {
                    StationShelf(title: Text("Stations"), stations: results.stations)
                }
                facets(Text("Countries"), results.countries.map { c in
                    (c.id, model.countryName(for: c.code, fallback: c.name), c.stationCount, TVRoute.country(c)) })
                facets(Text("Regions and towns"), results.regions.compactMap { r in
                    (r.id, r.name, r.stationCount, TVRoute.anyCountryRegion(r)) })
                facets(Text("Languages"), results.languages.map { l in
                    (l.id, DirectoryNames.languageName(l.name, code: l.code), l.stationCount, TVRoute.language(l)) })
                facets(Text("Genres"), results.genres.map { g in (g.id, g.name.capitalized, g.stationCount, TVRoute.genre(g.name)) })
            }
        }
        .searchable(text: $model.searchText, prompt: Text("Stations, places, languages"))
        .task(id: model.searchText) {
            let q = model.searchText
            guard q.trimmingCharacters(in: .whitespaces).count >= 2 else { results = UniversalResults(); return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            searching = true
            let found = await UniversalSearch.run(q, client: model.client, countries: model.countries, languages: model.languages)
            guard !Task.isCancelled else { return }
            results = found
            searching = false
        }
        .onAppear {
            if let request = model.searchRequest { model.searchText = request; model.searchRequest = nil }
        }
    }

    @ViewBuilder
    private func facets(_ title: Text, _ items: [(String, String, Int, TVRoute)]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                title.font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
                FlowLayout(spacing: 24) {
                    ForEach(items, id: \.0) { _, name, count, route in FacetButton(title: name, count: count, route: route) }
                }
            }
            .focusSection()
        }
    }
}

extension TVRoute {
    /// A region or town found by search, in any country: its stations, by region name.
    static func anyCountryRegion(_ region: DirectoryFacet) -> TVRoute {
        .region(country: DirectoryFacet(name: "", code: "", stationCount: 0), region: region)
    }
}
