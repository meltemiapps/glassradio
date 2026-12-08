import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// One station in an imported or exported station list.
public struct PlaylistEntry: Identifiable, Sendable, Equatable, Hashable, Codable {
    public var id: UUID
    public var name: String
    public var streamURL: URL
    public var homepage: URL?
    public var faviconURL: URL?
    /// Radio Browser `stationuuid`, when known.
    public var stationUUID: String?
    /// ISO 3166-1 alpha-2.
    public var countryCode: String?
    public var language: String?
    public var tags: [String]

    public init(id: UUID = UUID(), name: String, streamURL: URL, homepage: URL? = nil, faviconURL: URL? = nil,
                stationUUID: String? = nil, countryCode: String? = nil, language: String? = nil, tags: [String] = []) {
        self.id = id; self.name = name; self.streamURL = streamURL; self.homepage = homepage
        self.faviconURL = faviconURL; self.stationUUID = stationUUID; self.countryCode = countryCode
        self.language = language; self.tags = tags
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, streamURL, homepage, faviconURL, stationUUID, countryCode, language, tags
    }

    /// Lenient: only `name` and `streamURL` are required; a missing `id` gets a new one.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        streamURL = try c.decode(URL.self, forKey: .streamURL)
        homepage = try? c.decodeIfPresent(URL.self, forKey: .homepage)
        faviconURL = try? c.decodeIfPresent(URL.self, forKey: .faviconURL)
        stationUUID = try c.decodeIfPresent(String.self, forKey: .stationUUID)
        countryCode = try c.decodeIfPresent(String.self, forKey: .countryCode)
        language = try c.decodeIfPresent(String.self, forKey: .language)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
    }
}

public enum PlaylistFormat: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case m3u, pls, opml, json

    public var fileExtension: String { rawValue }

    public var mimeType: String {
        switch self {
        case .m3u: "audio/x-mpegurl"
        case .pls: "audio/x-scpls"
        case .opml: "text/x-opml"
        case .json: "application/json"
        }
    }

    /// `m3u` and `m3u8` → `.m3u` (an `m3u8` that is an HLS media playlist is rejected on decode), `pls`,
    /// `opml` and `xml` → `.opml`, `json`. Case and a leading dot are ignored.
    public init?(fileExtension: String) {
        var ext = fileExtension.lowercased()
        if ext.hasPrefix(".") { ext.removeFirst() }
        switch ext {
        case "m3u", "m3u8": self = .m3u
        case "pls": self = .pls
        case "opml", "xml": self = .opml
        case "json": self = .json
        default: return nil
        }
    }
}

public enum PlaylistError: Error, Sendable, Equatable, LocalizedError {
    /// The file is an HLS playlist (one stream's segments or variants), not a list of stations.
    case isMediaPlaylist
    /// The file was read but has no station with a usable URL.
    case noEntries
    case malformed(String)

    public var errorDescription: String? {
        switch self {
        case .isMediaPlaylist: "This is a single stream's HLS playlist, not a list of stations."
        case .noEntries: "The file contains no stations."
        case .malformed(let reason): "The station list could not be read: \(reason)."
        }
    }
}

public enum PlaylistCodec {
    /// Reads a station list. Throws `PlaylistError.isMediaPlaylist` for HLS playlists, `.noEntries` when nothing
    /// usable was found and `.malformed` for unreadable OPML or JSON.
    public static func decode(_ data: Data, format: PlaylistFormat) throws -> [PlaylistEntry] {
        let entries: [PlaylistEntry]
        switch format {
        case .m3u: entries = try M3U.decode(text(data))
        case .pls: entries = PLS.decode(text(data))
        case .opml: entries = try OPMLStations.decode(data)
        case .json: entries = try StationJSON.decode(data)
        }
        guard !entries.isEmpty else { throw PlaylistError.noEntries }
        return entries
    }

    /// Writes a station list. `title` goes in the OPML head, the JSON envelope and the M3U `#PLAYLIST` line.
    public static func encode(_ entries: [PlaylistEntry], format: PlaylistFormat, title: String) throws -> Data {
        switch format {
        case .m3u: Data(M3U.encode(entries, title: title).utf8)
        case .pls: Data(PLS.encode(entries).utf8)
        case .opml: Data(OPMLStations.encode(entries, title: title).utf8)
        case .json: try StationJSON.encode(entries, title: title)
        }
    }

    /// Guesses the format from the content (not the file name). An HLS playlist is reported as `.m3u`;
    /// `decode` then rejects it.
    public static func detectFormat(_ data: Data) -> PlaylistFormat? {
        let s = text(data).trimmingCharacters(in: .whitespacesAndNewlines)
        let head = String(s.prefix(512)).lowercased()
        if head.hasPrefix("[playlist]") { return .pls }
        if head.hasPrefix("{") || head.hasPrefix("[") { return .json }
        if head.hasPrefix("#extm3u") || head.hasPrefix("#extinf") { return .m3u }
        if head.hasPrefix("<"), s.range(of: "<opml", options: .caseInsensitive) != nil { return .opml }
        let firstLine = s.split(whereSeparator: \.isNewline).first { !$0.hasPrefix("#") }
        if let firstLine, let url = URL(string: firstLine.trimmingCharacters(in: .whitespaces)),
           let scheme = url.scheme?.lowercased(), M3U.streamSchemes.contains(scheme) {
            return .m3u
        }
        return nil
    }

    /// UTF-8 (BOM removed), else Windows-1252 as older Winamp-era files use.
    static func text(_ data: Data) -> String {
        let s = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
            ?? String(decoding: data, as: UTF8.self)
        return s.replacingOccurrences(of: "\u{FEFF}", with: "")
    }

    static func streamURL(_ raw: String) -> URL? {
        guard let url = URLString.url(raw), let scheme = url.scheme?.lowercased(),
              M3U.streamSchemes.contains(scheme), url.host() != nil else { return nil }
        return url
    }

    static func fallbackName(_ url: URL) -> String { url.host() ?? url.absoluteString }

    static func oneLine(_ s: String) -> String { HTMLText.collapseSpaces(s) }
}

// MARK: - M3U

enum M3U {
    static let streamSchemes: Set<String> = ["http", "https", "icy", "rtsp", "rtmp", "mms", "mmsh"]

    static func decode(_ s: String) throws -> [PlaylistEntry] {
        let lines = s.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        let hlsTags = ["#EXT-X-TARGETDURATION", "#EXT-X-MEDIA-SEQUENCE", "#EXT-X-STREAM-INF", "#EXT-X-PLAYLIST-TYPE"]
        if lines.contains(where: { line in hlsTags.contains { line.uppercased().hasPrefix($0) } }) {
            throw PlaylistError.isMediaPlaylist
        }
        var entries: [PlaylistEntry] = []
        var pending: (name: String, attributes: [String: String])?
        for line in lines where !line.isEmpty {
            if line.uppercased().hasPrefix("#EXTINF:") {
                pending = extinf(String(line.dropFirst(8)))
                continue
            }
            if line.hasPrefix("#") { continue }
            guard let url = PlaylistCodec.streamURL(line) else { pending = nil; continue }
            let a = pending?.attributes ?? [:]
            let name = pending?.name ?? ""
            let tags = (a["group-title"] ?? "").split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            entries.append(PlaylistEntry(
                name: name.isEmpty ? PlaylistCodec.fallbackName(url) : name, streamURL: url,
                faviconURL: URLString.url(a["tvg-logo"]), stationUUID: nonEmpty(a["tvg-id"]),
                countryCode: nonEmpty(a["tvg-country"]), language: nonEmpty(a["tvg-language"]), tags: tags))
            pending = nil
        }
        return entries
    }

    /// `-1 tvg-logo="…" group-title="…",Name`: the name follows the first comma outside quotes.
    static func extinf(_ body: String) -> (name: String, attributes: [String: String]) {
        var inQuotes = false
        var split: String.Index?
        for i in body.indices {
            let c = body[i]
            if c == "\"" { inQuotes.toggle() } else if c == ",", !inQuotes { split = i; break }
        }
        guard let split else { return ("", attributes(body)) }
        let name = body[body.index(after: split)...].trimmingCharacters(in: .whitespaces)
        return (name, attributes(String(body[..<split])))
    }

    private static func attributes(_ s: String) -> [String: String] {
        var out: [String: String] = [:]
        let pattern = #"([A-Za-z0-9_-]+)="([^"]*)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return out }
        let ns = s as NSString
        for m in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges == 3 {
            out[ns.substring(with: m.range(at: 1)).lowercased()] = ns.substring(with: m.range(at: 2))
        }
        return out
    }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        return s
    }

    static func encode(_ entries: [PlaylistEntry], title: String) -> String {
        func attr(_ key: String, _ value: String?) -> String {
            guard let value, !value.isEmpty else { return "" }
            // Attribute values cannot escape a double quote.
            return " \(key)=\"\(PlaylistCodec.oneLine(value).replacingOccurrences(of: "\"", with: "'"))\""
        }
        var out = "#EXTM3U\n"
        if !title.isEmpty { out += "#PLAYLIST:\(PlaylistCodec.oneLine(title))\n" }
        for e in entries {
            out += "#EXTINF:-1" + attr("tvg-id", e.stationUUID) + attr("tvg-logo", e.faviconURL?.absoluteString)
                + attr("tvg-country", e.countryCode) + attr("tvg-language", e.language)
                + attr("group-title", e.tags.joined(separator: ";"))
                + ",\(PlaylistCodec.oneLine(e.name))\n"
            out += e.streamURL.absoluteString + "\n"
        }
        return out
    }
}

// MARK: - PLS

enum PLS {
    static func decode(_ s: String) -> [PlaylistEntry] {
        var files: [Int: String] = [:]
        var titles: [Int: String] = [:]
        for raw in s.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if key.hasPrefix("file"), let n = Int(key.dropFirst(4)) { files[n] = value }
            if key.hasPrefix("title"), let n = Int(key.dropFirst(5)) { titles[n] = value }
        }
        return files.keys.sorted().compactMap { n in
            guard let raw = files[n], let url = PlaylistCodec.streamURL(raw) else { return nil }
            let title = titles[n] ?? ""
            return PlaylistEntry(name: title.isEmpty ? PlaylistCodec.fallbackName(url) : title, streamURL: url)
        }
    }

    static func encode(_ entries: [PlaylistEntry]) -> String {
        var out = "[playlist]\n"
        for (i, e) in entries.enumerated() {
            let n = i + 1
            out += "File\(n)=\(e.streamURL.absoluteString)\nTitle\(n)=\(PlaylistCodec.oneLine(e.name))\nLength\(n)=-1\n"
        }
        out += "NumberOfEntries=\(entries.count)\nVersion=2\n"
        return out
    }
}

// MARK: - OPML

enum OPMLStations {
    private final class Delegate: NSObject, XMLParserDelegate {
        var entries: [PlaylistEntry] = []
        var sawOPML = false
        /// Names of enclosing outlines without a URL (folders); nil entries for outlines that were stations.
        private var folders: [String?] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes a: [String: String] = [:]) {
            let name = elementName.lowercased()
            if name == "opml" { sawOPML = true }
            guard name == "outline" else { return }
            let attrs = Dictionary(a.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
            let text = (attrs["text"].flatMap { $0.isEmpty ? nil : $0 } ?? attrs["title"] ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let raw = attrs["url"] ?? attrs["xmlurl"], let url = PlaylistCodec.streamURL(raw) else {
                folders.append(text.isEmpty ? nil : text)
                return
            }
            folders.append(nil)
            let tags = (attrs["category"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let folderTags = folders.dropLast().compactMap { $0 }
            entries.append(PlaylistEntry(
                name: text.isEmpty ? PlaylistCodec.fallbackName(url) : PlaylistCodec.oneLine(text), streamURL: url,
                homepage: URLString.url(attrs["htmlurl"]), faviconURL: URLString.url(attrs["image"] ?? attrs["icon"]),
                stationUUID: attrs["stationuuid"].flatMap { $0.isEmpty ? nil : $0 },
                tags: tags.isEmpty ? folderTags : tags))
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            if elementName.lowercased() == "outline", !folders.isEmpty { folders.removeLast() }
        }
    }

    static func decode(_ data: Data) throws -> [PlaylistEntry] {
        let d = Delegate()
        let p = XMLParser(data: data)
        p.shouldResolveExternalEntities = false
        p.delegate = d
        let ok = p.parse()
        guard d.sawOPML else { throw PlaylistError.malformed("not an OPML document") }
        if !ok, d.entries.isEmpty {
            throw PlaylistError.malformed(p.parserError?.localizedDescription ?? "invalid XML")
        }
        return d.entries
    }

    static func encode(_ entries: [PlaylistEntry], title: String) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <head>
            <title>\(escape(title))</title>
          </head>
          <body>

        """
        for e in entries {
            var line = "    <outline text=\"\(escape(e.name))\" type=\"audio\" url=\"\(escape(e.streamURL.absoluteString))\""
            if let h = e.homepage { line += " htmlUrl=\"\(escape(h.absoluteString))\"" }
            if let f = e.faviconURL { line += " image=\"\(escape(f.absoluteString))\"" }
            if !e.tags.isEmpty { line += " category=\"\(escape(e.tags.joined(separator: ",")))\"" }
            if let id = e.stationUUID { line += " stationuuid=\"\(escape(id))\"" }
            xml += line + "/>\n"
        }
        xml += "  </body>\n</opml>\n"
        return xml
    }

    /// XML attribute and text escaping. Newlines and tabs become references so attributes keep them.
    static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for scalar in s.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            case "\n": out += "&#10;"
            case "\r": out += "&#13;"
            case "\t": out += "&#9;"
            default:
                // Other C0 controls are not allowed in XML 1.0 at all.
                if scalar.value < 0x20 { continue }
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}

// MARK: - JSON

enum StationJSON {
    static let formatName = "glassradio-stations"

    private struct Envelope: Codable {
        var format: String
        var version: Int
        var title: String
        var stations: [PlaylistEntry]
    }

    private struct LenientEnvelope: Decodable {
        var format: String?
        var stations: [PlaylistEntry]
    }

    static func encode(_ entries: [PlaylistEntry], title: String) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Envelope(format: formatName, version: 1, title: title, stations: entries))
    }

    /// Glass Radio's envelope, a bare array of `PlaylistEntry`, or a bare array of Radio Browser station objects.
    static func decode(_ data: Data) throws -> [PlaylistEntry] {
        if let envelope = try? JSONDecoder().decode(LenientEnvelope.self, from: data) {
            return envelope.stations
        }
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            throw PlaylistError.malformed("expected a \"\(formatName)\" object or an array of stations")
        }
        return array.compactMap { element -> PlaylistEntry? in
            guard let object = element as? [String: Any] else { return nil }
            if object["streamURL"] != nil,
               let json = try? JSONSerialization.data(withJSONObject: object),
               let entry = try? JSONDecoder().decode(PlaylistEntry.self, from: json) {
                return entry
            }
            return radioBrowser(object)
        }
    }

    private static func radioBrowser(_ o: [String: Any]) -> PlaylistEntry? {
        func string(_ key: String) -> String? {
            guard let s = (o[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
            return s
        }
        guard let url = string("url_resolved").flatMap(PlaylistCodec.streamURL) ?? string("url").flatMap(PlaylistCodec.streamURL)
        else { return nil }
        let tags: [String]
        if let list = o["tags"] as? [String] {
            tags = list
        } else {
            tags = (string("tags") ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        let name = string("name").map(PlaylistCodec.oneLine) ?? PlaylistCodec.fallbackName(url)
        return PlaylistEntry(name: name, streamURL: url, homepage: URLString.url(string("homepage")),
                             faviconURL: URLString.url(string("favicon")), stationUUID: string("stationuuid"),
                             countryCode: string("countrycode")?.uppercased(), language: string("language"),
                             tags: tags.filter { !$0.isEmpty })
    }
}
