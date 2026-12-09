import Foundation

/// A station from the Radio Browser directory, cleaned up for the app: split tags and languages, the resolved stream
/// URL, and typed flags. Decodes the API's JSON directly (`/json/stations/...`).
public struct Station: Identifiable, Hashable, Codable, Sendable {
    /// Radio Browser's `stationuuid`, stable across edits.
    public var id: String
    public var name: String
    /// The stream to play: `url_resolved` when present (playlists already followed), otherwise `url`.
    public var streamURL: URL
    public var homepage: URL?
    public var faviconURL: URL?
    public var tags: [String]
    public var country: String
    /// ISO 3166-1 alpha-2, upper case. Empty when unknown.
    public var countryCode: String
    /// Region, state or province (free text in the directory).
    public var state: String
    /// Language names as the directory lists them, lower case ("greek", "spanish").
    public var languages: [String]
    /// ISO 639 codes when the directory has them ("el", "es").
    public var languageCodes: [String]
    public var codec: String
    /// kbit/s, 0 when unknown.
    public var bitrate: Int
    public var isHLS: Bool
    /// The directory's last automatic check reached the stream.
    public var lastCheckOK: Bool
    public var clickCount: Int
    public var votes: Int
    public var latitude: Double?
    public var longitude: Double?

    public init(id: String, name: String, streamURL: URL, homepage: URL? = nil, faviconURL: URL? = nil, tags: [String] = [],
                country: String = "", countryCode: String = "", state: String = "", languages: [String] = [],
                languageCodes: [String] = [], codec: String = "", bitrate: Int = 0, isHLS: Bool = false,
                lastCheckOK: Bool = true, clickCount: Int = 0, votes: Int = 0, latitude: Double? = nil, longitude: Double? = nil) {
        self.id = id; self.name = name; self.streamURL = streamURL; self.homepage = homepage; self.faviconURL = faviconURL
        self.tags = tags; self.country = country; self.countryCode = countryCode; self.state = state
        self.languages = languages; self.languageCodes = languageCodes; self.codec = codec; self.bitrate = bitrate
        self.isHLS = isHLS; self.lastCheckOK = lastCheckOK; self.clickCount = clickCount; self.votes = votes
        self.latitude = latitude; self.longitude = longitude
    }

    /// The stream is encrypted in transit.
    public var isHTTPS: Bool { streamURL.scheme?.lowercased() == "https" }

    /// Short technical line, e.g. "AAC · 128 kbps · HTTPS". Codec names are not translated.
    public var technicalSummary: String {
        var parts: [String] = []
        if !codec.isEmpty, codec.uppercased() != "UNKNOWN" { parts.append(codec.uppercased()) }
        if bitrate > 0 { parts.append("\(bitrate) kbps") }
        if isHLS { parts.append("HLS") }
        if isHTTPS { parts.append("HTTPS") }
        return parts.joined(separator: " · ")
    }

    /// A deep link that opens this station in Glass Radio.
    public var appLink: URL {
        URL(string: "glassradio://station/\(id)") ?? URL(fileURLWithPath: "/")
    }

    /// The station's page on the Radio Browser website, used as the web fallback when sharing.
    public var webLink: URL {
        URL(string: "https://www.radio-browser.info/history/\(id)") ?? URL(fileURLWithPath: "/")
    }

    // MARK: Decoding the directory's JSON

    private enum Keys: String, CodingKey {
        case stationuuid, name, url, url_resolved, homepage, favicon, tags, country, countrycode, state, language,
             languagecodes, codec, bitrate, hls, lastcheckok, clickcount, votes, geo_lat, geo_long
        // The app's own encoding (cache and import/export) uses the same keys, so one decoder reads both.
    }

    public enum DecodingProblem: Error { case noStreamURL }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(String.self, forKey: .stationuuid)
        name = (try c.decodeIfPresent(String.self, forKey: .name) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = c.lenientURL(.url_resolved)
        let raw = c.lenientURL(.url)
        guard let stream = resolved ?? raw else { throw DecodingProblem.noStreamURL }
        streamURL = stream
        homepage = c.lenientURL(.homepage)
        faviconURL = c.lenientURL(.favicon)
        tags = Self.split(c.lenientString(.tags))
        country = c.lenientString(.country)
        countryCode = c.lenientString(.countrycode).uppercased()
        state = c.lenientString(.state).trimmingCharacters(in: .whitespaces)
        languages = Self.split(c.lenientString(.language))
        languageCodes = Self.split(c.lenientString(.languagecodes))
        codec = c.lenientString(.codec)
        bitrate = c.lenientInt(.bitrate)
        isHLS = c.lenientInt(.hls) != 0
        lastCheckOK = (try? c.decodeIfPresent(Int.self, forKey: .lastcheckok)).flatMap { $0 }.map { $0 != 0 } ?? true
        clickCount = c.lenientInt(.clickcount)
        votes = c.lenientInt(.votes)
        latitude = c.lenientDouble(.geo_lat)
        longitude = c.lenientDouble(.geo_long)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(id, forKey: .stationuuid)
        try c.encode(name, forKey: .name)
        try c.encode(streamURL.absoluteString, forKey: .url_resolved)
        try c.encode(streamURL.absoluteString, forKey: .url)
        try c.encode(homepage?.absoluteString ?? "", forKey: .homepage)
        try c.encode(faviconURL?.absoluteString ?? "", forKey: .favicon)
        try c.encode(tags.joined(separator: ","), forKey: .tags)
        try c.encode(country, forKey: .country)
        try c.encode(countryCode, forKey: .countrycode)
        try c.encode(state, forKey: .state)
        try c.encode(languages.joined(separator: ","), forKey: .language)
        try c.encode(languageCodes.joined(separator: ","), forKey: .languagecodes)
        try c.encode(codec, forKey: .codec)
        try c.encode(bitrate, forKey: .bitrate)
        try c.encode(isHLS ? 1 : 0, forKey: .hls)
        try c.encode(lastCheckOK ? 1 : 0, forKey: .lastcheckok)
        try c.encode(clickCount, forKey: .clickcount)
        try c.encode(votes, forKey: .votes)
        try c.encodeIfPresent(latitude, forKey: .geo_lat)
        try c.encodeIfPresent(longitude, forKey: .geo_long)
    }

    static func split(_ s: String) -> [String] {
        var seen = Set<String>()
        return s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

extension KeyedDecodingContainer {
    func lenientString(_ key: Key) -> String {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return String(i) }
        return ""
    }

    func lenientInt(_ key: Key) -> Int {
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return i }
        if let s = try? decodeIfPresent(String.self, forKey: key), let i = Int(s) { return i }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return Int(d) }
        return 0
    }

    func lenientDouble(_ key: Key) -> Double? {
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return d }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return Double(s) }
        return nil
    }

    func lenientURL(_ key: Key) -> URL? {
        let s = lenientString(key).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, let url = URL(string: s), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host() != nil else { return nil }
        return url
    }
}

/// A country, region or language entry with its station count, as listed by the directory.
public struct DirectoryFacet: Identifiable, Hashable, Codable, Sendable {
    public var id: String { code.isEmpty ? name : code }
    public var name: String
    /// ISO code for countries ("GR") and languages ("el"); empty for regions and tags.
    public var code: String
    public var stationCount: Int
    public init(name: String, code: String = "", stationCount: Int) {
        self.name = name; self.code = code; self.stationCount = stationCount
    }

    private enum Keys: String, CodingKey { case name, iso_3166_1, iso_639, stationcount, code }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        name = c.lenientString(.name).trimmingCharacters(in: .whitespacesAndNewlines)
        let iso = c.lenientString(.iso_3166_1)
        let lang = c.lenientString(.iso_639)
        let own = c.lenientString(.code)
        code = !iso.isEmpty ? iso.uppercased() : (!lang.isEmpty ? lang.lowercased() : own)
        stationCount = c.lenientInt(.stationcount)
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(name, forKey: .name)
        try c.encode(code, forKey: .code)
        try c.encode(stationCount, forKey: .stationcount)
    }
}

/// A Radio Browser API server, from `/json/servers`.
public struct DirectoryServer: Hashable, Codable, Sendable {
    public var name: String
    public init(name: String) { self.name = name }
}

public extension DirectoryFacet {
    /// The directory's language list, tidied: entries that differ only by case, spacing or punctuation ("Greek.",
    /// "greek") become one, with their station counts added; tags that are web addresses are dropped. The merged entry
    /// keeps the name and code of its largest member, so queries still use a name the directory knows.
    static func mergedLanguages(_ facets: [DirectoryFacet]) -> [DirectoryFacet] {
        func key(_ name: String) -> String {
            String(name.lowercased().unicodeScalars.filter { CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0) })
        }
        var groups: [String: [DirectoryFacet]] = [:]
        var order: [String] = []
        for facet in facets {
            let lower = facet.name.lowercased()
            guard !lower.contains("http"), !lower.contains("://") else { continue }
            let k = key(facet.name)
            guard !k.isEmpty else { continue }
            if groups[k] == nil { order.append(k) }
            groups[k, default: []].append(facet)
        }
        return order.compactMap { k -> DirectoryFacet? in
            guard let members = groups[k], let largest = members.max(by: { $0.stationCount < $1.stationCount }) else { return nil }
            let code = largest.code.isEmpty ? (members.first { !$0.code.isEmpty }?.code ?? "") : largest.code
            return DirectoryFacet(name: largest.name, code: code, stationCount: members.reduce(0) { $0 + $1.stationCount })
        }
        .sorted { $0.stationCount > $1.stationCount }
    }
}
