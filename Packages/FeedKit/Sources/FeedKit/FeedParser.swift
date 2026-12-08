import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Parses RSS 2.0 (with the `podcast:`, `itunes:`, `content:`, `media:` and `dc:` namespaces), RSS 1.0 and Atom.
///
/// Mastodon's public profile feeds (`https://instance/@user.rss`) have untitled items: their title is the first
/// 80 characters of the plain-text description.
public enum FeedParser {
    /// Throws `FeedError.notAFeed` when the root element is not `rss`, `feed` or `RDF` (HTML pages, OPML,
    /// garbage), and `FeedError.malformed` when a feed breaks off before anything usable was read.
    /// A feed with an XML error after its first items returns what was read.
    public static func parse(data: Data) throws -> Feed {
        let delegate = FeedParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        let ok = parser.parse()
        guard delegate.isFeed else { throw FeedError.notAFeed }
        let feed = delegate.makeFeed()
        if !ok, feed.items.isEmpty, feed.liveItems.isEmpty, feed.title.isEmpty {
            throw FeedError.malformed(parser.parserError?.localizedDescription ?? "invalid XML")
        }
        return feed
    }
}

// MARK: - Delegate

private enum NS {
    case rss, itunes, podcast, atom, content, media, dc, other
}

private struct Frame {
    var name: String
    var ns: NS
    var attributes: [String: String]
    var text = ""
    /// Inside an Atom `type="xhtml"` text construct: child elements are kept as markup in the parent's text.
    var capturesMarkup = false
}

/// Collects one `item`, `entry` or `podcast:liveItem`.
private struct ItemBuilder {
    var isLive = false
    var liveStatus = ""
    var liveStart: Date?
    var liveEnd: Date?
    var title = ""
    var itunesTitle = ""
    var guid = ""
    var link: URL?
    var description = ""
    var contentEncoded = ""
    var itunesSummary = ""
    var atomSummary = ""
    var atomContent = ""
    var published: Date?
    var updated: Date?
    var images: [(rank: Int, url: URL)] = []
    var itunesAuthor = ""
    var author = ""
    var chaptersURL: URL?
    var transcripts: [(url: URL, type: String)] = []
    var persons: [PodcastPerson] = []
    var enclosureURL: URL?
    var enclosureType: String?
    var alternateSource: URL?
    var contentLink: URL?

    var summaryHTML: String {
        if !atomSummary.isEmpty { return atomSummary }
        if !atomContent.isEmpty { return atomContent }
        if !description.isEmpty { return description }
        if !contentEncoded.isEmpty { return contentEncoded }
        return itunesSummary
    }

    var plainSummary: String? {
        let text = HTMLText.plainText(summaryHTML)
        return text.isEmpty ? nil : text
    }

    var resolvedTitle: String {
        let t = !title.isEmpty ? title : itunesTitle
        return t.isEmpty ? HTMLText.headline(summaryHTML) : t
    }

    var bestImage: URL? { images.min { $0.rank < $1.rank }?.url }

    var bestTranscript: (url: URL, type: String)? {
        let order: [TranscriptFormat] = [.vtt, .srt, .json, .html, .plain]
        return transcripts.min { a, b in
            let ra = TranscriptFormat(mimeType: a.type).flatMap { order.firstIndex(of: $0) } ?? order.count
            let rb = TranscriptFormat(mimeType: b.type).flatMap { order.firstIndex(of: $0) } ?? order.count
            return ra < rb
        }
    }

    var resolvedAuthor: String? {
        let a = !itunesAuthor.isEmpty ? itunesAuthor : author
        return a.isEmpty ? nil : a
    }

    func makeItem() -> FeedItem {
        let title = resolvedTitle
        let date = published ?? updated
        let id = !guid.isEmpty ? guid
            : link?.absoluteString ?? enclosureURL?.absoluteString
            ?? "\(title)|\(date.map { String(Int($0.timeIntervalSince1970)) } ?? "")"
        let transcript = bestTranscript
        return FeedItem(id: id, title: title, link: link, summary: plainSummary, published: date, imageURL: bestImage,
                        author: resolvedAuthor, chaptersURL: chaptersURL, transcriptURL: transcript?.url,
                        transcriptType: transcript?.type, persons: persons, enclosureURL: enclosureURL,
                        enclosureType: enclosureType)
    }

    func makeLiveItem() -> LiveItem {
        let stream = enclosureURL ?? alternateSource ?? contentLink
        let title = resolvedTitle
        let id = !guid.isEmpty ? guid
            : "\(stream?.absoluteString ?? title)|\(liveStart.map { String(Int($0.timeIntervalSince1970)) } ?? "")"
        let transcript = bestTranscript
        return LiveItem(id: id, status: LiveItem.Status(rawValue: liveStatus.lowercased()) ?? .pending,
                        start: liveStart, end: liveEnd, title: title, summary: plainSummary, streamURL: stream,
                        chaptersURL: chaptersURL, transcriptURL: transcript?.url, transcriptType: transcript?.type,
                        persons: persons, link: link ?? contentLink)
    }
}

private final class FeedParserDelegate: NSObject, XMLParserDelegate {
    private(set) var isFeed = false
    private var sawRoot = false
    private var stack: [Frame] = []
    private let dates = DateParser()

    private var title = ""
    private var link: URL?
    private var channelDescription = ""
    private var itunesSummary = ""
    private var images: [(rank: Int, url: URL)] = []
    private var language = ""
    private var persons: [PodcastPerson] = []
    private var items: [FeedItem] = []
    private var liveItems: [LiveItem] = []
    private var item: ItemBuilder?
    /// A `podcast:liveItem` can sit beside items; an item never nests inside it.
    private var live: ItemBuilder?

    func makeFeed() -> Feed {
        let summary = HTMLText.plainText(channelDescription.isEmpty ? itunesSummary : channelDescription)
        return Feed(title: title, link: link, summary: summary.isEmpty ? nil : summary,
                    imageURL: images.min { $0.rank < $1.rank }?.url, language: language.isEmpty ? nil : language,
                    persons: persons, items: items, liveItems: liveItems)
    }

    private func ns(_ uri: String?) -> NS {
        guard let uri = uri?.lowercased(), !uri.isEmpty else { return .rss }
        if uri.contains("itunes.com/dtds/podcast") { return .itunes }
        // Tolerate the incorrect namespace URIs still seen in the wild.
        if uri.contains("podcastindex.org/namespace") || uri.contains("podcast-namespace") { return .podcast }
        if uri.contains("www.w3.org/2005/atom") || uri.contains("purl.org/atom/ns") { return .atom }
        if uri.contains("purl.org/rss/1.0/modules/content") { return .content }
        if uri.contains("search.yahoo.com/mrss") { return .media }
        if uri.contains("purl.org/dc/elements") { return .dc }
        if uri.hasPrefix("http://purl.org/rss/1.0") || uri.contains("backend.userland.com/rss") { return .rss }
        return .other
    }

    // MARK: XMLParserDelegate

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        let space = ns(namespaceURI)
        if !sawRoot {
            sawRoot = true
            isFeed = ["rss", "feed", "rdf"].contains(elementName.lowercased())
            if !isFeed { parser.abortParsing(); return }
            if elementName == "feed" { language = a["xml:lang"] ?? a["lang"] ?? "" }
        }
        var frame = Frame(name: elementName, ns: space, attributes: a)
        if let parent = stack.last, parent.capturesMarkup {
            frame.capturesMarkup = true
        } else if space == .atom, ["title", "subtitle", "summary", "content"].contains(elementName),
                  a["type"]?.lowercased() == "xhtml" {
            frame.capturesMarkup = true
        }
        let isDescendantMarkup = stack.last?.capturesMarkup == true
        stack.append(frame)
        guard !isDescendantMarkup else { return }

        if space == .podcast, elementName == "liveItem" {
            var b = ItemBuilder()
            b.isLive = true
            b.liveStatus = a["status"] ?? ""
            b.liveStart = a["start"].flatMap(dates.date)
            b.liveEnd = a["end"].flatMap(dates.date)
            live = b
            return
        }
        if (space == .rss && elementName == "item") || (space == .atom && elementName == "entry") {
            item = ItemBuilder()
            return
        }
        if live != nil {
            startItemElement(&live, space: space, name: elementName, a: a)
        } else if item != nil {
            startItemElement(&item, space: space, name: elementName, a: a)
        } else {
            startChannelElement(space: space, name: elementName, a: a)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard !stack.isEmpty else { return }
        stack[stack.count - 1].text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard !stack.isEmpty else { return }
        stack[stack.count - 1].text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard let frame = stack.popLast() else { return }
        if let parent = stack.last, parent.capturesMarkup {
            // Rebuild the XHTML child as markup so HTMLText can keep its paragraphs.
            stack[stack.count - 1].text += "<\(frame.name)>\(frame.text)</\(frame.name)>"
            return
        }
        let value = frame.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = stack.last?.name ?? ""

        if frame.ns == .podcast, frame.name == "liveItem" {
            if let live { liveItems.append(live.makeLiveItem()) }
            live = nil
            return
        }
        if (frame.ns == .rss && frame.name == "item") || (frame.ns == .atom && frame.name == "entry") {
            if let item { items.append(item.makeItem()) }
            item = nil
            return
        }
        if live != nil {
            endItemElement(&live, frame: frame, value: value, parent: parent)
        } else if item != nil {
            endItemElement(&item, frame: frame, value: value, parent: parent)
        } else {
            endChannelElement(frame: frame, value: value, parent: parent)
        }
    }

    // MARK: Items

    private func startItemElement(_ b: inout ItemBuilder?, space: NS, name: String, a: [String: String]) {
        switch (space, name) {
        case (.rss, "enclosure"):
            guard let u = URLString.url(a["url"]) else { break }
            let type = a["type"]?.lowercased()
            if type?.hasPrefix("image/") == true {
                b?.images.append((4, u))
            } else if b?.enclosureURL == nil {
                b?.enclosureURL = u
                b?.enclosureType = a["type"]
            }
        case (.atom, "link"):
            guard let href = URLString.url(a["href"]) else { break }
            switch (a["rel"] ?? "alternate").lowercased() {
            case "alternate": if b?.link == nil { b?.link = href }
            case "enclosure":
                if b?.enclosureURL == nil { b?.enclosureURL = href; b?.enclosureType = a["type"] }
            default: break
            }
        case (.itunes, "image"):
            if let u = URLString.url(a["href"]) { b?.images.append((0, u)) }
        case (.media, "thumbnail"):
            if let u = URLString.url(a["url"]) { b?.images.append((1, u)) }
        case (.media, "content"):
            let isImage = a["medium"]?.lowercased() == "image" || a["type"]?.lowercased().hasPrefix("image/") == true
            if isImage, let u = URLString.url(a["url"]) { b?.images.append((2, u)) }
        case (.podcast, "chapters"):
            if b?.chaptersURL == nil { b?.chaptersURL = URLString.url(a["url"]) }
        case (.podcast, "transcript"):
            if let u = URLString.url(a["url"]) { b?.transcripts.append((u, a["type"] ?? "")) }
        case (.podcast, "source"):
            if b?.alternateSource == nil { b?.alternateSource = URLString.url(a["uri"]) }
        case (.podcast, "contentLink"):
            if b?.contentLink == nil { b?.contentLink = URLString.url(a["href"]) }
        default:
            break
        }
    }

    private func endItemElement(_ b: inout ItemBuilder?, frame: Frame, value v: String, parent: String) {
        let isItemChild = ["item", "entry", "liveItem"].contains(parent)
        switch (frame.ns, frame.name) {
        case (.rss, "title") where isItemChild:
            b?.title = HTMLText.collapseSpaces(v)
        case (.atom, "title") where isItemChild:
            b?.title = atomText(frame, v)
        case (.itunes, "title"):
            b?.itunesTitle = HTMLText.collapseSpaces(v)
        case (.rss, "guid"), (.atom, "id"):
            b?.guid = v
        case (.rss, "link") where isItemChild:
            if let u = URLString.url(v) { b?.link = u }
        case (.rss, "pubDate"), (.atom, "published"), (.atom, "issued"), (.dc, "date"):
            if b?.published == nil { b?.published = dates.date(v) }
        case (.atom, "updated"), (.atom, "modified"):
            b?.updated = dates.date(v)
        case (.rss, "description") where isItemChild:
            b?.description = v
        case (.content, "encoded"):
            b?.contentEncoded = v
        case (.itunes, "summary"):
            b?.itunesSummary = v
        case (.atom, "summary"):
            b?.atomSummary = frame.attributes["type"]?.lowercased() == "text" ? escape(v) : v
        case (.atom, "content") where frame.attributes["src"] == nil:
            b?.atomContent = frame.attributes["type"]?.lowercased() == "text" ? escape(v) : v
        case (.itunes, "author"):
            b?.itunesAuthor = v
        case (.rss, "author"):
            if b?.author.isEmpty == true { b?.author = Self.rssAuthor(v) }
        case (.dc, "creator"):
            if b?.author.isEmpty == true { b?.author = v }
        case (.atom, "name") where parent == "author":
            if b?.author.isEmpty == true { b?.author = v }
        case (.podcast, "person"):
            if let p = person(v, frame.attributes) { b?.persons.append(p) }
        default:
            break
        }
    }

    // MARK: Channel

    private func startChannelElement(space: NS, name: String, a: [String: String]) {
        switch (space, name) {
        case (.itunes, "image"):
            if let u = URLString.url(a["href"]) { images.append((0, u)) }
        case (.media, "thumbnail"):
            if let u = URLString.url(a["url"]) { images.append((3, u)) }
        case (.atom, "link"):
            if (a["rel"] ?? "alternate").lowercased() == "alternate", link == nil {
                link = URLString.url(a["href"])
            }
        default:
            break
        }
    }

    private func endChannelElement(frame: Frame, value v: String, parent: String) {
        switch (frame.ns, frame.name) {
        case (.rss, "title") where parent == "channel":
            title = HTMLText.collapseSpaces(v)
        case (.atom, "title") where parent == "feed":
            title = atomText(frame, v)
        case (.rss, "link") where parent == "channel":
            if let u = URLString.url(v) { link = u }
        case (.rss, "description") where parent == "channel":
            channelDescription = v
        case (.atom, "subtitle") where parent == "feed":
            channelDescription = frame.attributes["type"]?.lowercased() == "text" || frame.attributes["type"] == nil ? escape(v) : v
        case (.itunes, "summary"):
            itunesSummary = v
        case (.rss, "url") where parent == "image":
            if let u = URLString.url(v) { images.append((1, u)) }
        case (.atom, "logo"):
            if let u = URLString.url(v) { images.append((2, u)) }
        case (.atom, "icon"):
            if let u = URLString.url(v) { images.append((4, u)) }
        case (.rss, "language"), (.dc, "language"):
            if !v.isEmpty { language = v }
        case (.podcast, "person"):
            if let p = person(v, frame.attributes) { persons.append(p) }
        default:
            break
        }
    }

    // MARK: Helpers

    private func person(_ name: String, _ a: [String: String]) -> PodcastPerson? {
        let name = HTMLText.collapseSpaces(name)
        guard !name.isEmpty else { return nil }
        return PodcastPerson(name: name, role: a["role"] ?? "host", group: a["group"] ?? "cast",
                             imageURL: URLString.url(a["img"]), href: URLString.url(a["href"]))
    }

    /// Atom text constructs: `type="html"` and `"xhtml"` hold markup, `"text"` (the default) is literal.
    private func atomText(_ frame: Frame, _ v: String) -> String {
        switch frame.attributes["type"]?.lowercased() {
        case "html", "xhtml": HTMLText.collapseSpaces(HTMLText.plainText(v))
        default: HTMLText.collapseSpaces(v)
        }
    }

    /// Literal text going through `HTMLText.plainText` must not lose a "<" that is not a tag.
    private func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// RSS `author` is "email (Name)" or "Name <email>" or just an address; prefer the name.
    static func rssAuthor(_ raw: String) -> String {
        if let open = raw.firstIndex(of: "("), let close = raw.lastIndex(of: ")"), open < close {
            let name = raw[raw.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { return name }
        }
        if let lt = raw.firstIndex(of: "<"), lt > raw.startIndex {
            let name = raw[..<lt].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { return name }
        }
        return raw
    }
}
