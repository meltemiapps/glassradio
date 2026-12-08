import Foundation

public enum FeedError: Error, Sendable, Equatable, LocalizedError {
    /// The data is not RSS or Atom: an HTML page, another XML document, or garbage.
    case notAFeed
    /// The data looked like the expected format but could not be read.
    case malformed(String)

    public var errorDescription: String? {
        switch self {
        case .notAFeed: "The data is not an RSS or Atom feed."
        case .malformed(let reason): "The data could not be read: \(reason)."
        }
    }
}

/// A `podcast:person`.
public struct PodcastPerson: Identifiable, Sendable, Equatable, Hashable, Codable {
    /// Derived from name and role, so the same person in two roles appears twice.
    public var id: String { "\(name.lowercased())|\(role)" }
    public var name: String
    /// Lowercased Podcasting 2.0 taxonomy role. Default "host".
    public var role: String
    /// Lowercased taxonomy group. Default "cast".
    public var group: String
    public var imageURL: URL?
    public var href: URL?

    public init(name: String, role: String = "host", group: String = "cast", imageURL: URL? = nil, href: URL? = nil) {
        self.name = name
        self.role = role.lowercased()
        self.group = group.lowercased()
        self.imageURL = imageURL
        self.href = href
    }
}

/// A `podcast:liveItem`: a scheduled, live or finished live stream.
public struct LiveItem: Identifiable, Sendable, Equatable, Hashable, Codable {
    public enum Status: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
        case pending, live, ended
    }

    /// The `guid`, or derived from the stream URL and start when there is none.
    public var id: String
    public var status: Status
    public var start: Date?
    public var end: Date?
    public var title: String
    /// Plain text.
    public var summary: String?
    /// The `enclosure` URL, else the first `podcast:alternateEnclosure` source, else `podcast:contentLink`.
    public var streamURL: URL?
    public var chaptersURL: URL?
    public var transcriptURL: URL?
    public var transcriptType: String?
    public var persons: [PodcastPerson]
    public var link: URL?

    public init(id: String, status: Status, start: Date? = nil, end: Date? = nil, title: String, summary: String? = nil,
                streamURL: URL? = nil, chaptersURL: URL? = nil, transcriptURL: URL? = nil, transcriptType: String? = nil,
                persons: [PodcastPerson] = [], link: URL? = nil) {
        self.id = id; self.status = status; self.start = start; self.end = end; self.title = title
        self.summary = summary; self.streamURL = streamURL; self.chaptersURL = chaptersURL
        self.transcriptURL = transcriptURL; self.transcriptType = transcriptType; self.persons = persons; self.link = link
    }
}

/// An RSS `item` or Atom `entry`.
public struct FeedItem: Identifiable, Sendable, Equatable, Hashable, Codable {
    /// `guid` / Atom `id`, else the link, else the enclosure URL, else derived from title and date.
    public var id: String
    /// The title, or for untitled posts (Mastodon) the first 80 characters of the plain-text summary.
    public var title: String
    public var link: URL?
    /// Plain text (tags stripped, entities decoded, paragraphs separated by "\n\n").
    /// RSS: `description`, else `content:encoded`, else `itunes:summary`. Atom: `summary`, else `content`.
    public var summary: String?
    public var published: Date?
    /// `itunes:image`, else `media:thumbnail`, else an image `media:content`, else an image enclosure.
    /// Nil when the item has none (fall back to `Feed.imageURL`).
    public var imageURL: URL?
    public var author: String?
    public var chaptersURL: URL?
    /// The preferred `podcast:transcript`: VTT, then SRT, JSON, HTML, plain text.
    public var transcriptURL: URL?
    public var transcriptType: String?
    public var persons: [PodcastPerson]
    public var enclosureURL: URL?
    public var enclosureType: String?

    public init(id: String, title: String, link: URL? = nil, summary: String? = nil, published: Date? = nil,
                imageURL: URL? = nil, author: String? = nil, chaptersURL: URL? = nil, transcriptURL: URL? = nil,
                transcriptType: String? = nil, persons: [PodcastPerson] = [], enclosureURL: URL? = nil,
                enclosureType: String? = nil) {
        self.id = id; self.title = title; self.link = link; self.summary = summary; self.published = published
        self.imageURL = imageURL; self.author = author; self.chaptersURL = chaptersURL
        self.transcriptURL = transcriptURL; self.transcriptType = transcriptType; self.persons = persons
        self.enclosureURL = enclosureURL; self.enclosureType = enclosureType
    }
}

/// A parsed RSS 2.0, RSS 1.0 or Atom feed. Items keep document order.
public struct Feed: Sendable, Equatable, Hashable, Codable {
    public var title: String
    public var link: URL?
    /// Plain text.
    public var summary: String?
    public var imageURL: URL?
    public var language: String?
    /// Channel-level `podcast:person` entries.
    public var persons: [PodcastPerson]
    public var items: [FeedItem]
    public var liveItems: [LiveItem]

    public init(title: String, link: URL? = nil, summary: String? = nil, imageURL: URL? = nil, language: String? = nil,
                persons: [PodcastPerson] = [], items: [FeedItem] = [], liveItems: [LiveItem] = []) {
        self.title = title; self.link = link; self.summary = summary; self.imageURL = imageURL
        self.language = language; self.persons = persons; self.items = items; self.liveItems = liveItems
    }
}
