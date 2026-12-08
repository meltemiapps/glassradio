import Foundation

/// What one search box finds, grouped by kind. Stations come from the directory; countries and languages are matched on
/// device against the cached lists in the listener's language (and in English); regions and genres come from the
/// directory's own name filters. In the directory, the region field often holds a town or city, so "Regions and towns"
/// is one group.
public struct UniversalResults: Sendable, Equatable {
    public var stations: [Station] = []
    public var countries: [DirectoryFacet] = []
    public var regions: [DirectoryFacet] = []
    public var languages: [DirectoryFacet] = []
    public var genres: [DirectoryFacet] = []
    public var isFromCache = false

    public init() {}
    public var isEmpty: Bool { stations.isEmpty && countries.isEmpty && regions.isEmpty && languages.isEmpty && genres.isEmpty }
}

public enum UniversalSearch {
    /// Countries whose localised or English name matches, biggest first.
    public static func countries(_ all: [DirectoryFacet], matching query: String, locale: Locale = .current, limit: Int = 6) -> [DirectoryFacet] {
        all.filter { facet in
            LocaleSorting.matches(facet.name, query: query)
                || LocaleSorting.matches(DirectoryNames.countryName(code: facet.code, fallback: facet.name, locale: locale), query: query)
                || facet.code.caseInsensitiveCompare(query.trimmingCharacters(in: .whitespaces)) == .orderedSame
        }
        .sorted { $0.stationCount > $1.stationCount }
        .prefix(limit).map { $0 }
    }

    public static func languages(_ all: [DirectoryFacet], matching query: String, locale: Locale = .current, limit: Int = 6) -> [DirectoryFacet] {
        all.filter { facet in
            LocaleSorting.matches(facet.name, query: query)
                || LocaleSorting.matches(DirectoryNames.languageName(facet.name, code: facet.code, locale: locale), query: query)
        }
        .sorted { $0.stationCount > $1.stationCount }
        .prefix(limit).map { $0 }
    }

    /// Runs the whole search. Remote parts run in parallel; a failing part leaves its group empty rather than failing
    /// the search.
    public static func run(_ query: String, client: RadioBrowserClient, countries allCountries: [DirectoryFacet],
                           languages allLanguages: [DirectoryFacet], locale: Locale = .current) async -> UniversalResults {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var results = UniversalResults()
        guard q.count >= 2 else { return results }
        results.countries = countries(allCountries, matching: q, locale: locale)
        results.languages = languages(allLanguages, matching: q, locale: locale)

        async let stations = try? client.search(StationQuery(name: q, order: .clickCount, limit: 40))
        async let byTag = try? client.search({ var s = StationQuery(tag: q, order: .clickCount, limit: 20); s.exactTag = false; return s }())
        async let regions = try? client.states(matching: q)
        async let genres = try? client.tags(matching: q.lowercased(), limit: 8)

        let (s, t, r, g) = await (stations, byTag, regions, genres)
        var seen = Set<String>()
        results.stations = ((s?.value ?? []) + (t?.value ?? [])).filter { seen.insert($0.id).inserted }
        // Many entries share a region name across countries; merge by name.
        var regionCounts: [String: Int] = [:]
        for facet in r?.value ?? [] where !facet.name.isEmpty { regionCounts[facet.name, default: 0] += facet.stationCount }
        results.regions = regionCounts.map { DirectoryFacet(name: $0.key, stationCount: $0.value) }
            .sorted { $0.stationCount > $1.stationCount }.prefix(6).map { $0 }
        results.genres = (g?.value ?? []).filter { $0.stationCount > 0 }.prefix(8).map { $0 }
        results.isFromCache = [s?.isFromCache, t?.isFromCache].contains(true)
        return results
    }
}
