import Foundation

/// One chapter from a Podcasting 2.0 `podcast:chapters` JSON file (`application/json+chapters`).
public struct Chapter: Identifiable, Sendable, Equatable, Hashable, Codable {
    /// Position in the parsed, sorted chapter list. Unique within one file, even when two chapters share a start.
    public var id: Int
    public var start: TimeInterval
    public var end: TimeInterval?
    public var title: String
    public var imageURL: URL?
    public var url: URL?
    /// `toc: false` chapters are silent markers (for example artwork changes) and are hidden from lists.
    public var isInTableOfContents: Bool

    public init(id: Int = 0, start: TimeInterval, end: TimeInterval? = nil, title: String,
                imageURL: URL? = nil, url: URL? = nil, isInTableOfContents: Bool = true) {
        self.id = id; self.start = start; self.end = end; self.title = title
        self.imageURL = imageURL; self.url = url; self.isInTableOfContents = isInTableOfContents
    }
}

public enum ChaptersParser {
    private struct File: Decodable {
        struct Item: Decodable {
            var startTime: Double
            var endTime: Double?
            var title: String?
            var img: String?
            var url: String?
            var toc: Bool?
        }
        var chapters: [Item]
    }

    /// Parses a JSON chapters file. Chapters are returned sorted by start time (stable for equal starts).
    /// Throws `FeedError.malformed` when the data is not a chapters file.
    public static func parse(data: Data) throws -> [Chapter] {
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            throw FeedError.malformed("Not a JSON chapters file")
        }
        let sorted = file.chapters.enumerated()
            .sorted { $0.element.startTime != $1.element.startTime ? $0.element.startTime < $1.element.startTime : $0.offset < $1.offset }
            .map(\.element)
        return sorted.enumerated().map { index, item in
            Chapter(id: index, start: max(0, item.startTime), end: item.endTime,
                    title: (item.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                    imageURL: URLString.url(item.img), url: URLString.url(item.url),
                    isInTableOfContents: item.toc ?? true)
        }
    }
}

public extension Array where Element == Chapter {
    /// Index of the chapter playing at `time`: the latest chapter that has started.
    /// Nil before the first chapter, and nil after a chapter's explicit `end` when the next one has not started yet.
    /// The array must be sorted by start (as `ChaptersParser` returns it). O(log n).
    func index(at time: TimeInterval) -> Int? {
        guard let first, time >= first.start else { return nil }
        var lo = 0, hi = count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if self[mid].start <= time { lo = mid } else { hi = mid - 1 }
        }
        if let end = self[lo].end, end > self[lo].start, time >= end { return nil }
        return lo
    }

    /// Chapters to list, without `toc: false` markers.
    var tableOfContents: [Chapter] { filter(\.isInTableOfContents) }
}

enum URLString {
    /// A URL from feed text: trimmed, percent-encoding stray spaces and the like. Nil for empty or relative strings.
    static func url(_ raw: String?) -> URL? {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        let url = URL(string: s) ?? s.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:))
        guard let url, url.scheme != nil else { return nil }
        return url
    }
}
