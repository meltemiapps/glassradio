import Foundation
import Testing
@testable import RadioBrowserKit

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

/// Answers requests from a table keyed by host, and records every request.
final class StubTransport: HTTPTransport, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (Int, Data)
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    let handler: Handler
    init(_ handler: @escaping Handler) { self.handler = handler }
    var requests: [URLRequest] { lock.withLock { _requests } }
    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lock.withLock { _requests.append(request) }
        let (status, data) = try handler(request)
        let url = try #require(request.url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
        return (data, response)
    }
}

struct Offline: Error {}

@Suite("Decoding")
struct DecodingTests {
    @Test func decodesStationsAndSkipsBrokenEntries() throws {
        let stations = try RadioBrowserClient.decode([Station].self, fixture("stations"))
        #expect(stations.count == 2)
        let greek = stations[0]
        #expect(greek.name == "Ράδιο Γαλάζιο")
        #expect(greek.streamURL.absoluteString == "http://stream.example.invalid/galazio")
        #expect(greek.tags == ["pop", "greek", "news"])
        #expect(greek.countryCode == "GR")
        #expect(greek.votes == 42)
        #expect(greek.isHTTPS == false)
        #expect(greek.technicalSummary == "MP3 · 128 kbps")
        #expect(greek.latitude == 37.98)
        let mexican = stations[1]
        #expect(mexican.streamURL.absoluteString == "https://onda.example.invalid/live.m3u8")
        #expect(mexican.bitrate == 64)
        #expect(mexican.isHLS)
        #expect(mexican.lastCheckOK == false)
        #expect(mexican.homepage == nil)
        #expect(mexican.technicalSummary == "AAC · 64 kbps · HLS · HTTPS")
    }

    @Test func stationRoundTripsThroughOwnEncoding() throws {
        let stations = try RadioBrowserClient.decode([Station].self, fixture("stations"))
        let data = try JSONEncoder().encode(stations)
        let back = try JSONDecoder().decode([Station].self, from: data)
        #expect(back == stations)
    }

    @Test func facetsDecodeCountryAndLanguageCodes() throws {
        let json = Data(#"[{"name":"Greece","iso_3166_1":"gr","stationcount":900},{"name":"greek","iso_639":"EL","stationcount":"700"},{"name":"jazz","stationcount":5000}]"#.utf8)
        let facets = try JSONDecoder().decode([DirectoryFacet].self, from: json)
        #expect(facets.map(\.code) == ["GR", "el", ""])
        #expect(facets.map(\.stationCount) == [900, 700, 5000])
        #expect(facets[2].id == "jazz")
    }

    @Test func deepLinks() {
        let s = Station(id: "abc", name: "X", streamURL: URL(string: "https://x.invalid/s")!)
        #expect(s.appLink.absoluteString == "glassradio://station/abc")
        #expect(s.webLink.absoluteString == "https://www.radio-browser.info/history/abc")
    }
}

@Suite("Mirrors and cache")
struct MirrorTests {
    func tempCache() -> DirectoryCache {
        DirectoryCache(folder: FileManager.default.temporaryDirectory.appendingPathComponent("rb-\(UUID().uuidString)"))
    }

    @Test func resolvesMirrorsAndFailsOverOnServerError() async throws {
        let servers = try fixture("servers"), stations = try fixture("stations")
        let stub = StubTransport { request in
            switch request.url?.host() {
            case "all.api.radio-browser.info": return (200, servers)
            case "mirror-a.example.invalid": return (503, Data())
            case "mirror-b.example.invalid": return (200, stations)
            default: throw Offline()
            }
        }
        let client = RadioBrowserClient(transport: stub, appVersion: "9.9", cache: tempCache(), shuffle: { $0 })
        let result = try await client.search(StationQuery(name: "radio"))
        #expect(result.value.count == 2)
        #expect(result.isFromCache == false)
        #expect(await client.currentServer == "mirror-b.example.invalid")
        let hosts = stub.requests.compactMap { $0.url?.host() }
        #expect(hosts == ["all.api.radio-browser.info", "mirror-a.example.invalid", "mirror-b.example.invalid"])
        #expect(stub.requests.allSatisfy { $0.value(forHTTPHeaderField: "User-Agent") == "GlassRadio/9.9" })
        // The next request goes straight to the mirror that worked.
        _ = try await client.search(StationQuery(name: "again"))
        #expect(stub.requests.last?.url?.host() == "mirror-b.example.invalid")
    }

    @Test func networkErrorsFailOverToo() async throws {
        let servers = try fixture("servers"), stations = try fixture("stations")
        let stub = StubTransport { request in
            switch request.url?.host() {
            case "all.api.radio-browser.info": return (200, servers)
            case "mirror-b.example.invalid": return (200, stations)
            default: throw URLError(.timedOut)
            }
        }
        let client = RadioBrowserClient(transport: stub, cache: tempCache(), shuffle: { $0 })
        #expect(try await client.popular(countryCode: "GR").value.count == 2)
    }

    @Test func clientErrorsDoNotFailOver() async throws {
        let servers = try fixture("servers")
        let stub = StubTransport { request in
            request.url?.host() == "all.api.radio-browser.info" ? (200, servers) : (404, Data())
        }
        let client = RadioBrowserClient(transport: stub, cache: tempCache(), shuffle: { $0 })
        await #expect(throws: RadioBrowserError.http(404)) { try await client.search(StationQuery(name: "x")) }
        #expect(stub.requests.count == 2)
    }

    @Test func fallsBackToBuiltInMirrorsWhenDiscoveryFails() async throws {
        let stations = try fixture("stations")
        let stub = StubTransport { request in
            request.url?.host() == "all.api.radio-browser.info" ? (500, Data()) : (200, stations)
        }
        let client = RadioBrowserClient(transport: stub, cache: tempCache(), shuffle: { $0 })
        _ = try await client.search(StationQuery(tag: "jazz"))
        #expect(await client.currentServer == RadioBrowserClient.fallbackServers[0])
    }

    @Test func servesLastResultsFromCacheWhenOffline() async throws {
        let servers = try fixture("servers"), stations = try fixture("stations")
        let cache = tempCache()
        let online = StubTransport { request in
            request.url?.host() == "all.api.radio-browser.info" ? (200, servers) : (200, stations)
        }
        _ = try await RadioBrowserClient(transport: online, cache: cache).search(StationQuery(countryCode: "GR"))
        let offline = StubTransport { _ in throw URLError(.notConnectedToInternet) }
        let client = RadioBrowserClient(transport: offline, cache: cache)
        let result = try await client.search(StationQuery(countryCode: "GR"))
        #expect(result.isFromCache)
        #expect(result.value.count == 2)
        await #expect(throws: RadioBrowserError.unreachable) { try await client.search(StationQuery(countryCode: "MX")) }
    }

    @Test func queryItemsUseExactFiltersAndHideBroken() {
        var q = StationQuery(countryCode: "gr", state: "Attica", language: "Greek", tag: "Jazz", order: .votes, limit: 10, offset: 20)
        q.exactTag = false
        let items = Dictionary(uniqueKeysWithValues: q.queryItems.map { ($0.name, $0.value ?? "") })
        #expect(items["countrycode"] == "GR")
        #expect(items["stateExact"] == "true")
        #expect(items["language"] == "greek")
        #expect(items["tag"] == "jazz")
        #expect(items["tagExact"] == "false")
        #expect(items["hidebroken"] == "true")
        #expect(items["order"] == "votes")
        #expect(items["reverse"] == "true")
        #expect(items["offset"] == "20")
        #expect(items["name"] == nil)
    }

    @Test func cacheKeyIgnoresHost() {
        let a = DirectoryCache.key(path: "/json/tags", items: [URLQueryItem(name: "limit", value: "5")])
        let b = DirectoryCache.key(path: "/json/tags", items: [URLQueryItem(name: "limit", value: "6")])
        #expect(a != b)
        #expect(a.hasSuffix(".json"))
    }

    @Test func pathSegmentsAreEscaped() {
        #expect(RadioBrowserClient.pathSegment("Baja California/Sur") == "Baja%20California%2FSur")
        #expect(RadioBrowserClient.pathSegment("Αττική") == "%CE%91%CF%84%CF%84%CE%B9%CE%BA%CE%AE")
    }
}

@Suite("Locale sorting")
struct LocaleSortingTests {
    let names = ["Zeta FM", "Ñandú Radio", "Nube 98", "Ópalo", "Άλφα 98,9", "Βήτα", "alpha", "Écho", "Ωμέγα", "9 Live", "Oasis"]

    @Test func englishUK() {
        let gb = Locale(identifier: "en_GB")
        let sorted = LocaleSorting.sorted(names, by: { $0 }, locale: gb)
        #expect(sorted == ["alpha", "Écho", "Ñandú Radio", "Nube 98", "Oasis", "Ópalo", "Zeta FM", "Άλφα 98,9", "Βήτα", "Ωμέγα", "9 Live"])
        #expect(LocaleSorting.section(for: "Écho", locale: gb) == "E")
        #expect(LocaleSorting.section(for: "Ñandú", locale: gb) == "N")
        #expect(LocaleSorting.alphabet(for: gb).first == "A")
    }

    @Test func greek() {
        let el = Locale(identifier: "el_GR")
        let sorted = LocaleSorting.sorted(names, by: { $0 }, locale: el)
        #expect(Array(sorted.prefix(3)) == ["Άλφα 98,9", "Βήτα", "Ωμέγα"])
        #expect(sorted.last == "9 Live")
        #expect(LocaleSorting.section(for: "Άλφα", locale: el) == "Α")
        #expect(LocaleSorting.section(for: "ςxx", locale: el) == "Σ")
        #expect(LocaleSorting.alphabet(for: el).first == "Α")
        #expect(LocaleSorting.alphabet(for: el).contains("Ñ") == false)
    }

    @Test func mexicanSpanishFilesÑSeparately() {
        let mx = Locale(identifier: "es_MX")
        let sorted = LocaleSorting.sorted(names, by: { $0 }, locale: mx)
        let n = sorted.firstIndex(of: "Nube 98"), ñ = sorted.firstIndex(of: "Ñandú Radio"), o = sorted.firstIndex(of: "Oasis")
        #expect(n! < ñ!)
        #expect(ñ! < o!)
        #expect(LocaleSorting.section(for: "ñandú", locale: mx) == "Ñ")
        #expect(LocaleSorting.section(for: "Ópalo", locale: mx) == "O")
        let alphabet = LocaleSorting.alphabet(for: mx)
        #expect(alphabet[alphabet.firstIndex(of: "N")! + 1] == "Ñ")
        let sections = LocaleSorting.sections(names, by: { $0 }, locale: mx).map(\.letter)
        #expect(sections.last == "#")
        #expect(sections.contains("Ñ"))
    }

    @Test func accentBlindMatchingAndTransliteration() {
        #expect(LocaleSorting.matches("Αθήνα 9.84", query: "αθηνα"))
        #expect(LocaleSorting.matches("Αθήνα 9.84", query: "athena"))
        #expect(LocaleSorting.matches("Ciudad de México", query: "mexico"))
        #expect(LocaleSorting.matches("Radio", query: "") )
        #expect(LocaleSorting.matches("Radio", query: "jazz") == false)
        #expect(Transliteration.latin("Ράδιο Γαλάζιο") == "Radio Galazio")
        #expect(Transliteration.latin("Radio Ñandú") == nil)
    }

    @Test func localisedCountryAndLanguageNames() {
        #expect(DirectoryNames.countryName(code: "GR", fallback: "Greece", locale: Locale(identifier: "es_MX")) == "Grecia")
        #expect(DirectoryNames.countryName(code: "", fallback: "Unknown", locale: Locale(identifier: "en_GB")) == "Unknown")
        #expect(DirectoryNames.languageName("greek", locale: Locale(identifier: "el_GR")) == "Ελληνικά")
        #expect(DirectoryNames.languageName("klingon", locale: Locale(identifier: "en_GB")) == "Klingon")
        #expect(DirectoryNames.directoryLanguage(for: "es") == "spanish")
    }

    @Test func languageListMergesVariantsAndDropsLinks() {
        let raw = [DirectoryFacet(name: "greek", code: "el", stationCount: 300),
                   DirectoryFacet(name: "Greek.", stationCount: 4),
                   DirectoryFacet(name: "GREEK", stationCount: 1),
                   DirectoryFacet(name: "english", code: "en", stationCount: 9000),
                   DirectoryFacet(name: "https://example.com/radio", stationCount: 2),
                   DirectoryFacet(name: "www.station.gr http", stationCount: 1),
                   DirectoryFacet(name: "...", stationCount: 3)]
        let merged = DirectoryFacet.mergedLanguages(raw)
        #expect(merged.map(\.name) == ["english", "greek"])
        let greek = try? #require(merged.first { $0.name == "greek" })
        #expect(greek?.stationCount == 305)
        #expect(greek?.code == "el")
        #expect(!merged.contains { $0.name.contains("http") })
    }

    @Test func universalSearchMatchesLocalisedCountryNames() {
        let countries = [DirectoryFacet(name: "Greece", code: "GR", stationCount: 900),
                         DirectoryFacet(name: "Germany", code: "DE", stationCount: 5000),
                         DirectoryFacet(name: "Mexico", code: "MX", stationCount: 1200)]
        #expect(UniversalSearch.countries(countries, matching: "Ελλάδα", locale: Locale(identifier: "el_GR")).map(\.code) == ["GR"])
        #expect(UniversalSearch.countries(countries, matching: "méxico", locale: Locale(identifier: "es_MX")).map(\.code) == ["MX"])
        #expect(UniversalSearch.countries(countries, matching: "g", locale: Locale(identifier: "en_GB")).first?.code == "DE")
    }
}
