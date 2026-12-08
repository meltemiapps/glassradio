import Foundation

/// Follows `.pls` and `.m3u` playlist links to the stream inside them. HLS (`.m3u8`) and direct streams pass through.
actor StreamResolver {
    private let session: URLSession
    private var cache: [URL: URL] = [:]

    init(session: URLSession = .shared) {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 10
        self.session = URLSession(configuration: config)
    }

    func resolve(_ url: URL) async -> URL {
        let ext = url.pathExtension.lowercased()
        guard ext == "pls" || ext == "m3u" else { return url }
        if let known = cache[url] { return known }
        var request = URLRequest(url: url)
        request.setValue("GlassRadio/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: request),
              let text = String(data: data.prefix(64 * 1024), encoding: .utf8) ?? String(data: data.prefix(64 * 1024), encoding: .isoLatin1),
              let stream = Self.firstStream(in: text) else { return url }
        cache[url] = stream
        return stream
    }

    /// The first http(s) URL in a PLS (`File1=…`) or M3U (non-comment line) playlist.
    static func firstStream(in text: String) -> URL? {
        for rawLine in text.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("[") { continue }
            if let eq = line.firstIndex(of: "="), line.lowercased().hasPrefix("file") {
                line = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            }
            if let url = URL(string: line), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                return url
            }
        }
        return nil
    }
}
