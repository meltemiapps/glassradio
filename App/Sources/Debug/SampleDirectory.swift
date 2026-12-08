#if DEBUG
import Foundation
import RadioBrowserKit
import Persistence

/// Debug builds only (`-GRSampleData`): a fictional station directory served from memory, so UI tests and App Store
/// screenshots are deterministic, work offline and show no real brands. Streams play a bundled tone.
nonisolated struct SampleDirectory: HTTPTransport {
    static let streamHost = "stream.sample.invalid"

    struct Entry {
        var name: String, country: String, code: String, state: String, language: String, tags: String, codec: String, bitrate: Int, https: Bool
    }

    static let entries: [Entry] = [
        Entry(name: "Kyma 98.4", country: "Greece", code: "GR", state: "Attica", language: "greek", tags: "pop,greek,news", codec: "AAC", bitrate: 128, https: true),
        Entry(name: "Ράδιο Μελτέμι", country: "Greece", code: "GR", state: "Thessaloniki", language: "greek", tags: "greek,folk,laiko", codec: "MP3", bitrate: 192, https: true),
        Entry(name: "Aegean Jazz Café", country: "Greece", code: "GR", state: "Cyclades", language: "greek,english", tags: "jazz,lounge", codec: "AAC", bitrate: 96, https: true),
        Entry(name: "Λιμάνι FM", country: "Greece", code: "GR", state: "Attica", language: "greek", tags: "rock,greek", codec: "MP3", bitrate: 128, https: false),
        Entry(name: "Ήχος της Κρήτης", country: "Greece", code: "GR", state: "Crete", language: "greek", tags: "folk,traditional", codec: "MP3", bitrate: 128, https: true),
        Entry(name: "Onda Azul", country: "Mexico", code: "MX", state: "Jalisco", language: "spanish", tags: "pop,latin", codec: "AAC", bitrate: 128, https: true),
        Entry(name: "Ñandú Estéreo", country: "Mexico", code: "MX", state: "Ciudad de México", language: "spanish", tags: "rock,alternative", codec: "MP3", bitrate: 160, https: true),
        Entry(name: "La Brisa 101", country: "Mexico", code: "MX", state: "Yucatán", language: "spanish", tags: "news,talk", codec: "AAC", bitrate: 64, https: false),
        Entry(name: "Mariachi del Valle", country: "Mexico", code: "MX", state: "Jalisco", language: "spanish", tags: "mariachi,regional mexican", codec: "MP3", bitrate: 128, https: true),
        Entry(name: "Harbour Jazz", country: "The United Kingdom Of Great Britain And Northern Ireland", code: "GB", state: "Bristol", language: "english", tags: "jazz,soul", codec: "AAC", bitrate: 128, https: true),
        Entry(name: "Northern Lights FM", country: "The United Kingdom Of Great Britain And Northern Ireland", code: "GB", state: "Scotland", language: "english", tags: "indie,rock", codec: "MP3", bitrate: 192, https: true),
        Entry(name: "Thames Talk", country: "The United Kingdom Of Great Britain And Northern Ireland", code: "GB", state: "London", language: "english", tags: "news,talk", codec: "AAC", bitrate: 64, https: true),
        Entry(name: "Cove Classical", country: "The United Kingdom Of Great Britain And Northern Ireland", code: "GB", state: "Cornwall", language: "english", tags: "classical", codec: "AAC", bitrate: 256, https: true),
        Entry(name: "Valley Folk", country: "The United Kingdom Of Great Britain And Northern Ireland", code: "GB", state: "Wales", language: "english,welsh", tags: "folk,acoustic", codec: "MP3", bitrate: 128, https: true),
        Entry(name: "Sonnenwelle", country: "Germany", code: "DE", state: "Bayern", language: "german", tags: "pop,schlager", codec: "MP3", bitrate: 128, https: true),
        Entry(name: "Lumière Douce", country: "France", code: "FR", state: "Bretagne", language: "french", tags: "chanson,jazz", codec: "AAC", bitrate: 128, https: true),
        Entry(name: "Laguna Lo-Fi", country: "Mexico", code: "MX", state: "Baja California", language: "spanish,english", tags: "lofi,chillout", codec: "AAC", bitrate: 96, https: true),
        Entry(name: "Ελιά Κλασική", country: "Greece", code: "GR", state: "Peloponnese", language: "greek", tags: "classical", codec: "AAC", bitrate: 192, https: true)
    ]

    static func id(_ index: Int) -> String { String(format: "5a3b1e00-0000-4000-8000-%012d", index + 1) }

    static func json(_ index: Int) -> [String: Any] {
        let e = entries[index]
        return ["stationuuid": id(index), "name": e.name,
                "url_resolved": "\(e.https ? "https" : "http")://\(streamHost)/\(index)",
                "url": "\(e.https ? "https" : "http")://\(streamHost)/\(index)",
                "homepage": "https://example.com/\(index)", "favicon": "", "tags": e.tags, "country": e.country,
                "countrycode": e.code, "state": e.state, "language": e.language, "languagecodes": "",
                "codec": e.codec, "bitrate": e.bitrate, "hls": 0, "lastcheckok": 1,
                "clickcount": 1000 - index * 37, "votes": 300 - index * 11]
    }

    static var stations: [Station] {
        guard let data = try? JSONSerialization.data(withJSONObject: entries.indices.map(json)),
              let list = try? JSONDecoder().decode([Station].self, from: data) else { return [] }
        return list
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
            throw URLError(.badURL)
        }
        try? await Task.sleep(for: .milliseconds(150)) // long enough to see a loading state, short enough for tests
        let path = url.path()
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func q(_ name: String) -> String? { items.first { $0.name == name }?.value?.lowercased() }
        let all = Self.entries.indices.map { (i: $0, e: Self.entries[$0]) }
        var body: Any = []

        if url.host() == "all.api.radio-browser.info" {
            body = [["name": "sample.glassradio.invalid"]]
        } else if path.hasPrefix("/json/stations/search") {
            let matches = all.filter { pair in
                let e = pair.e
                if let name = q("name"), !LocaleSorting.matches(e.name, query: name) { return false }
                if let cc = q("countrycode"), e.code.lowercased() != cc { return false }
                if let state = q("state"), e.state.lowercased() != state { return false }
                if let lang = q("language"), !e.language.split(separator: ",").contains(where: { $0 == lang }) { return false }
                if let tag = q("tag") {
                    let tags = e.tags.split(separator: ",").map(String.init)
                    if q("tagexact") == "false" { if !tags.contains(where: { $0.contains(tag) }) { return false } }
                    else if !tags.contains(tag) { return false }
                }
                return true
            }
            let offset = Int(q("offset") ?? "0") ?? 0
            body = offset > 0 ? [] : matches.map { Self.json($0.i) }
        } else if path.hasPrefix("/json/stations/byuuid") {
            let ids = (items.first { $0.name == "uuids" }?.value ?? "").split(separator: ",").map(String.init)
            body = all.filter { ids.contains(Self.id($0.i)) }.map { Self.json($0.i) }
        } else if path.hasPrefix("/json/countries") {
            let groups = Dictionary(grouping: Self.entries, by: \.code)
            body = groups.map { ["name": $0.value[0].country, "iso_3166_1": $0.key, "stationcount": $0.value.count * 120] }
        } else if path.hasPrefix("/json/languages") {
            let langs = Self.entries.flatMap { $0.language.split(separator: ",").map(String.init) }
            body = Dictionary(grouping: langs, by: { $0 }).map { ["name": $0.key, "iso_639": "", "stationcount": $0.value.count * 90] }
        } else if path.hasPrefix("/json/states") {
            let parts = path.split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) }
            let filter = parts.count > 2 ? parts[2].lowercased() : ""
            let matches = Self.entries.filter {
                filter.isEmpty || $0.country.lowercased() == filter || LocaleSorting.matches($0.state, query: filter)
            }
            body = Dictionary(grouping: matches, by: \.state).map { ["name": $0.key, "country": $0.value[0].country, "stationcount": $0.value.count * 14] }
        } else if path.hasPrefix("/json/tags") {
            let parts = path.split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) }
            let filter = parts.count > 2 ? parts[2].lowercased() : ""
            let tags = Self.entries.flatMap { $0.tags.split(separator: ",").map(String.init) }.filter { filter.isEmpty || $0.contains(filter) }
            body = Dictionary(grouping: tags, by: { $0 }).map { ["name": $0.key, "stationcount": $0.value.count * 250] }
                .sorted { ($0["stationcount"] as? Int ?? 0) > ($1["stationcount"] as? Int ?? 0) }
        }
        return (try JSONSerialization.data(withJSONObject: body), response)
    }

    /// A few favourites, a category, a show and a person, for screenshots (`-GRSampleLibrary`).
    @MainActor
    static func populateLibrary(_ library: LibraryStore, force: Bool = false) {
        guard force || ProcessInfo.processInfo.arguments.contains("-GRSampleLibrary"), library.favourites().isEmpty else { return }
        let list = stations
        guard list.count > 10 else { return }
        for s in [list[0], list[5], list[9], list[1], list[2]] { library.save(s) }
        let morning = library.createCategory(name: String(localized: "Morning"), symbol: "sunrise.fill", colorHex: 0xC2410C)
        library.add(list[0], to: morning)
        library.add(list[11], to: morning)
        let jazz = library.createCategory(name: String(localized: "Jazz"), symbol: "music.note", colorHex: 0x6E4BD8)
        library.add(list[2], to: jazz)
        library.add(list[9], to: jazz)
        let kyma = library.save(list[0])
        kyma.phone = "+30 210 000 0000"
        kyma.email = "studio@example.com"
        kyma.studioPhone = "+30 210 000 0001"
        kyma.address = "Odos Example 1, Athens"
        kyma.socialLinks = [SocialLink(platform: .instagram, url: URL(string: "https://example.com/kyma-photos")!),
                            SocialLink(platform: .mastodon, url: URL(string: "https://example.com/@kyma")!)]
        let show = ScheduledShow(title: "Πρωινό Κύμα", weekday: 2, startMinute: 7 * 60, durationMinutes: 180, timeZoneID: "Europe/Athens")
        show.host = "Eleni Example"
        show.reminderMinutes = 10
        show.station = kyma
        library.context.insert(show)
        let show2 = ScheduledShow(title: "Harbour Late Jazz", weekday: 6, startMinute: 22 * 60, durationMinutes: 120, timeZoneID: "Europe/London")
        show2.station = library.save(list[9])
        library.context.insert(show2)
        let person = PersonProfile(name: "Eleni Example", role: "host")
        person.email = "eleni@example.com"
        person.station = kyma
        library.context.insert(person)
        for (i, s) in [list[5], list[9], list[0], list[6]].enumerated() {
            library.recordPlay(s, at: Date().addingTimeInterval(Double(-i * 3600)))
        }
        library.commit()
    }
}
#endif
