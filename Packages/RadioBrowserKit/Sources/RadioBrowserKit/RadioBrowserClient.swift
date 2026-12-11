import Foundation

/// Anything that can perform an HTTP request. `URLSession` in the app; a stub in tests.
public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: HTTPTransport {
    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await data(for: request, delegate: nil)
    }
}

public extension URLSession {
    /// Ephemeral session with no cookies, no credential store and no shared cache, so requests carry nothing
    /// that could identify the device or user.
    static func privacySession(timeout: TimeInterval = 15) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = timeout
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }
}

/// Station search parameters for `/json/stations/search`.
public struct StationQuery: Hashable, Sendable {
    public enum Order: String, Sendable { case clickCount = "clickcount", votes, name, bitrate, random, clickTrend = "clicktrend" }
    public var name: String?
    public var countryCode: String?
    public var state: String?
    public var language: String?
    public var tag: String?
    public var order: Order = .clickCount
    public var limit = 60
    public var offset = 0
    public var hideBroken = true
    public var exactState = true
    public var exactLanguage = true
    public var exactTag = true

    public init(name: String? = nil, countryCode: String? = nil, state: String? = nil, language: String? = nil,
                tag: String? = nil, order: Order = .clickCount, limit: Int = 60, offset: Int = 0) {
        self.name = name; self.countryCode = countryCode; self.state = state; self.language = language
        self.tag = tag; self.order = order; self.limit = limit; self.offset = offset
    }

    var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []
        func add(_ k: String, _ v: String?) {
            if let v, !v.trimmingCharacters(in: .whitespaces).isEmpty { items.append(URLQueryItem(name: k, value: v)) }
        }
        add("name", name)
        add("countrycode", countryCode?.uppercased())
        add("state", state)
        if state != nil { add("stateExact", exactState ? "true" : "false") }
        add("language", language?.lowercased())
        if language != nil { add("languageExact", exactLanguage ? "true" : "false") }
        add("tag", tag?.lowercased())
        if tag != nil { add("tagExact", exactTag ? "true" : "false") }
        add("order", order.rawValue)
        add("reverse", order == .name ? "false" : "true")
        add("hidebroken", hideBroken ? "true" : "false")
        add("limit", String(limit))
        add("offset", String(offset))
        return items
    }
}

/// A value from the directory, and whether it came from the on-device cache because no mirror answered.
public struct Fetched<Value: Sendable>: Sendable {
    public var value: Value
    public var isFromCache: Bool
    public init(value: Value, isFromCache: Bool) { self.value = value; self.isFromCache = isFromCache }
}

public enum RadioBrowserError: Error, Equatable, Sendable {
    /// Every mirror failed and nothing was cached for this request.
    case unreachable
    case http(Int)
    case decoding
}

/// Client for the community Radio Browser API.
///
/// Mirrors are resolved from `https://all.api.radio-browser.info/json/servers`, tried in random order, and the next
/// one is used whenever a request fails. Every successful answer is cached on device, so the last results still show
/// when the network is down. Requests carry only a generic `GlassRadio/<version>` User-Agent.
public actor RadioBrowserClient {
    public static let discoveryURL = URL(string: "https://all.api.radio-browser.info/json/servers")
    /// Known mirrors, tried after the published list: that list sometimes names a single server, and when that one
    /// is down every search fails although other mirrors are up.
    public static let fallbackServers = ["de1.api.radio-browser.info", "de2.api.radio-browser.info",
                                         "fi1.api.radio-browser.info", "nl1.api.radio-browser.info",
                                         "at1.api.radio-browser.info"]

    private let transport: any HTTPTransport
    private let userAgent: String
    private let cache: DirectoryCache?
    private var servers: [String] = []
    private var current = 0
    private let shuffle: @Sendable ([String]) -> [String]

    public init(transport: any HTTPTransport = URLSession.privacySession(), appVersion: String = "1.0.0",
                cache: DirectoryCache? = DirectoryCache.standard(),
                shuffle: @escaping @Sendable ([String]) -> [String] = { $0.shuffled() }) {
        self.transport = transport
        self.userAgent = "GlassRadio/\(appVersion)"
        self.cache = cache
        self.shuffle = shuffle
    }

    /// The mirror currently in use (for Settings › About), after the first request.
    public var currentServer: String? { servers.isEmpty ? nil : servers[current % servers.count] }

    // MARK: Public API

    public func search(_ query: StationQuery) async throws -> Fetched<[Station]> {
        try await get("/json/stations/search", query.queryItems)
    }

    /// Most-listened stations in a country, for the friendly first screen.
    public func popular(countryCode: String?, limit: Int = 40) async throws -> Fetched<[Station]> {
        var q = StationQuery(countryCode: countryCode, order: .clickCount, limit: limit)
        q.hideBroken = true
        return try await search(q)
    }

    public func stations(uuids: [String]) async throws -> Fetched<[Station]> {
        guard !uuids.isEmpty else { return Fetched(value: [], isFromCache: false) }
        return try await get("/json/stations/byuuid", [URLQueryItem(name: "uuids", value: uuids.joined(separator: ","))])
    }

    public func countries() async throws -> Fetched<[DirectoryFacet]> {
        try await get("/json/countries", [URLQueryItem(name: "hidebroken", value: "true")])
    }

    /// Regions (states, provinces) of a country, by the directory's English country name.
    public func states(country: String) async throws -> Fetched<[DirectoryFacet]> {
        let path = "/json/states/\(Self.pathSegment(country))/"
        return try await get(path, [URLQueryItem(name: "hidebroken", value: "true"),
                                    URLQueryItem(name: "order", value: "stationcount"),
                                    URLQueryItem(name: "reverse", value: "true")])
    }

    /// Regions whose name contains `text`, in any country.
    public func states(matching text: String, limit: Int = 12) async throws -> Fetched<[DirectoryFacet]> {
        try await get("/json/states/\(Self.pathSegment(text))", [URLQueryItem(name: "hidebroken", value: "true"),
                                                                 URLQueryItem(name: "order", value: "stationcount"),
                                                                 URLQueryItem(name: "reverse", value: "true"),
                                                                 URLQueryItem(name: "limit", value: String(limit))])
    }

    public func languages() async throws -> Fetched<[DirectoryFacet]> {
        try await get("/json/languages", [URLQueryItem(name: "hidebroken", value: "true"),
                                          URLQueryItem(name: "order", value: "stationcount"),
                                          URLQueryItem(name: "reverse", value: "true")])
    }

    /// Genres and other tags, most used first.
    public func tags(matching text: String? = nil, limit: Int = 200) async throws -> Fetched<[DirectoryFacet]> {
        let path = text.map { "/json/tags/\(Self.pathSegment($0))" } ?? "/json/tags"
        return try await get(path, [URLQueryItem(name: "hidebroken", value: "true"),
                                    URLQueryItem(name: "order", value: "stationcount"),
                                    URLQueryItem(name: "reverse", value: "true"),
                                    URLQueryItem(name: "limit", value: String(limit))])
    }

    /// Tells the directory that a station was played. Only called when the listener has opted in.
    public func registerClick(stationID: String) async {
        _ = try? await raw("/json/url/\(Self.pathSegment(stationID))", [], cacheable: false)
    }

    // MARK: Transport, failover and cache

    private func get<T: Decodable & Sendable>(_ path: String, _ items: [URLQueryItem]) async throws -> Fetched<T> {
        let (data, fromCache) = try await raw(path, items, cacheable: true)
        do {
            return Fetched(value: try Self.decode(T.self, data), isFromCache: fromCache)
        } catch {
            throw RadioBrowserError.decoding
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        // Station lists: skip individual entries that fail to decode (no usable stream URL) instead of failing all.
        if T.self == [Station].self {
            let lossy = try JSONDecoder().decode([LossyStation].self, from: data)
            if let stations = lossy.compactMap(\.station) as? T { return stations }
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func raw(_ path: String, _ items: [URLQueryItem], cacheable: Bool) async throws -> (Data, Bool) {
        let key = DirectoryCache.key(path: path, items: items)
        if servers.isEmpty { await resolveServers() }
        var lastError: any Error = RadioBrowserError.unreachable
        for attempt in 0..<max(1, servers.count) {
            let host = servers[(current + attempt) % servers.count]
            var components = URLComponents()
            components.scheme = "https"
            components.host = host
            components.percentEncodedPath = path
            components.queryItems = items.isEmpty ? nil : items
            guard let url = components.url else { throw RadioBrowserError.unreachable }
            var request = URLRequest(url: url)
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.httpShouldHandleCookies = false
            do {
                let (data, response) = try await transport.data(for: request)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    lastError = RadioBrowserError.http(http.statusCode)
                    // A 4xx is our request's fault and the same on every mirror; only 5xx moves on.
                    if http.statusCode < 500 { throw lastError }
                    continue
                }
                current = (current + attempt) % servers.count
                if cacheable { await cache?.store(data, for: key) }
                return (data, false)
            } catch let error as RadioBrowserError {
                throw error
            } catch {
                lastError = error
                continue
            }
        }
        if cacheable, let cached = await cache?.load(key) { return (cached, true) }
        throw (lastError as? RadioBrowserError) ?? .unreachable
    }

    private func resolveServers() async {
        var names: [String] = []
        if let url = Self.discoveryURL {
            var request = URLRequest(url: url)
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            if let (data, response) = try? await transport.data(for: request),
               (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
               let list = try? JSONDecoder().decode([DirectoryServer].self, from: data) {
                var seen = Set<String>()
                names = list.map(\.name).filter { $0.contains(".") && seen.insert($0).inserted }
            }
        }
        var seen = Set(names)
        servers = shuffle(names) + shuffle(Self.fallbackServers.filter { seen.insert($0).inserted })
        current = 0
    }

    static func pathSegment(_ s: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}

/// Decodes a station or nothing, so one bad entry doesn't discard a whole list.
private struct LossyStation: Decodable {
    var station: Station?
    init(from decoder: any Decoder) throws { station = try? Station(from: decoder) }
}

/// On-device cache of directory answers, in the app's Caches folder. Nothing here leaves the device.
public actor DirectoryCache {
    private let folder: URL

    public init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    public static func standard() -> DirectoryCache? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        return DirectoryCache(folder: caches.appendingPathComponent("RadioBrowser", isDirectory: true))
    }

    public func store(_ data: Data, for key: String) {
        try? data.write(to: folder.appendingPathComponent(key), options: .atomic)
    }

    public func load(_ key: String) -> Data? {
        try? Data(contentsOf: folder.appendingPathComponent(key))
    }

    public func clear() {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Stable file name for a request (FNV-1a of path and query), independent of the mirror host.
    static func key(path: String, items: [URLQueryItem]) -> String {
        let text = path + "?" + items.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16) + ".json"
    }
}
