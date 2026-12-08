import SwiftUI
import DesignSystem
import RadioBrowserKit

/// One field finds everything: stations by name or genre, countries and languages in the listener's language, and
/// regions and towns. Results are grouped by kind and update as you type.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    /// False on iPhone, where the tab view owns the search field (iOS 26 search tab).
    var ownsSearchField = true
    @State private var results = UniversalResults()
    @State private var searching = false
    @State private var searchedFor = ""
    @State private var isPresented = false

    private var text: String { model.searchText }

    var body: some View {
        @Bindable var model = model
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                content
            }
            .padding(.horizontal)
            .padding(.bottom, 32)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .skinBackdrop()
        .navigationTitle(Text("Search"))
        .modifier(SearchFieldIfOwned(owns: ownsSearchField, text: $model.searchText, isPresented: $isPresented))
        .task(id: text) { await search() }
        .onAppear { consumeRequest() }
        .onChange(of: model.searchRequest, initial: true) { _, _ in consumeRequest() }
    }

    @ViewBuilder private var content: some View {
        let query = text.trimmingCharacters(in: .whitespaces)
        if query.count < 2 {
            SearchSuggestions(text: Binding(get: { model.searchText }, set: { model.searchText = $0 }))
        } else if searching && searchedFor != query {
            SkeletonRows(count: 5)
        } else if results.isEmpty {
            StateMessage(symbol: "magnifyingglass", title: Text("No results for “\(query)”"),
                         message: Text("Check the spelling, or try a city, a language or a genre."),
                         actionTitle: Text("Clear search")) { model.searchText = "" }
        } else {
            if results.isFromCache { OfflineBanner() }
            if !results.countries.isEmpty {
                group(Text("Countries")) {
                    ForEach(results.countries) { c in
                        facetLink(model.countryName(for: c.code, fallback: c.name), symbol: "globe", count: c.stationCount, route: .country(c))
                    }
                }
            }
            if !results.regions.isEmpty {
                group(Text("Regions and towns")) {
                    ForEach(results.regions) { r in
                        facetLink(r.name, symbol: "mappin.and.ellipse", count: r.stationCount, route: .regionAnywhere(r.name))
                    }
                }
            }
            if !results.languages.isEmpty {
                group(Text("Languages")) {
                    ForEach(results.languages) { l in
                        facetLink(DirectoryNames.languageName(l.name, code: l.code), symbol: "character.bubble", count: l.stationCount, route: .language(l))
                    }
                }
            }
            if !results.genres.isEmpty {
                group(Text("Genres")) {
                    FlowLayout(spacing: 8) {
                        ForEach(results.genres) { g in
                            NavigationLink(value: Route.genre(g.name)) { TagChip(g.name.capitalized) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            if !results.stations.isEmpty {
                group(Text("Stations")) {
                    ForEach(results.stations) { StationRow(station: $0) }
                }
            }
        }
    }

    private func group<Content: View>(_ title: Text, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title)
            content()
        }
    }

    private func facetLink(_ name: String, symbol: String, count: Int, route: Route) -> some View {
        NavigationLink(value: route) {
            RowContainer {
                HStack(spacing: 12) {
                    Image(systemName: symbol).foregroundStyle(theme.accent).frame(width: 28).accessibilityHidden(true)
                    Text(name).font(.body.weight(.medium)).foregroundStyle(theme.primaryText)
                    Spacer()
                    if count > 0 {
                        Text("\(count) stations").font(.subheadline).foregroundStyle(theme.secondaryText)
                    }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(theme.secondaryText)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("search-facet-\(name)")
    }

    private func search() async {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else { results = UniversalResults(); return }
        searching = true
        // Wait for a pause in typing.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        if model.countries.isEmpty { await model.loadFacets() }
        let found = await UniversalSearch.run(query, client: model.client, countries: model.countries, languages: model.languages)
        guard !Task.isCancelled else { return }
        results = found
        searchedFor = query
        searching = false
    }

    private func consumeRequest() {
        guard let request = model.searchRequest else { return }
        model.searchRequest = nil
        if !request.isEmpty { model.searchText = request }
        isPresented = true
    }
}

private struct SearchFieldIfOwned: ViewModifier {
    let owns: Bool
    @Binding var text: String
    @Binding var isPresented: Bool
    func body(content: Content) -> some View {
        if owns {
            content
                .searchable(text: $text, isPresented: $isPresented, prompt: Text("Stations, places, languages, genres"))
                .searchToolbarBehavior(.automatic)
        } else {
            content
        }
    }
}

/// What to search for before typing.
struct SearchSuggestions: View {
    @Binding var text: String
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(Text("Try"))
            FlowLayout(spacing: 8) {
                ForEach([String(localized: "Jazz"), String(localized: "News"), String(localized: "Athens"),
                         String(localized: "Mexico"), String(localized: "Greek"), String(localized: "Classical")], id: \.self) { s in
                    Button { text = s } label: { TagChip(s) }.buttonStyle(.plain)
                        .accessibilityIdentifier("suggestion-\(s)")
                }
            }
            Text("Search by station name, country, region or town, language or genre.")
                .font(.footnote).foregroundStyle(theme.secondaryText)
        }
        .padding(.top, 8)
    }
}
