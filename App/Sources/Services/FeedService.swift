import Foundation
import FeedKit
import RadioBrowserKit
import Persistence

/// Fetches a station's own public feeds directly from the station (RSS, Atom, Mastodon, .ics, schedule JSON) with the
/// same private session as the directory. No third-party services in between.
nonisolated enum FeedService {
    private static let session = URLSession.privacySession(timeout: 15)

    static func data(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("GlassRadio/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw URLError(.badServerResponse) }
        return data
    }

    static func feed(_ url: URL) async throws -> Feed { try FeedParser.parse(data: try await data(url)) }

    /// Recent posts from the station's feed and its Mastodon profile, newest first.
    static func recentPosts(feedURL: URL?, socialLinks: [SocialLink]) async -> [FeedItem] {
        var urls: [URL] = []
        if let feedURL { urls.append(feedURL) }
        urls += socialLinks.compactMap(\.mastodonFeedURL)
        var items: [FeedItem] = []
        await withTaskGroup(of: [FeedItem].self) { group in
            for url in urls.prefix(3) { group.addTask { (try? await feed(url).items) ?? [] } }
            for await batch in group { items += batch }
        }
        return items.sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
    }

    /// A weekly schedule from a calendar (.ics), schedule JSON, or a Podcasting 2.0 feed's live items.
    static func schedule(from url: URL, defaultTimeZone: TimeZone) async throws -> [WeeklySlot] {
        let data = try await data(url)
        let head = String(decoding: data.prefix(512), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if head.hasPrefix("BEGIN:VCALENDAR") { return try ICSScheduleParser.parse(data: data, defaultTimeZone: defaultTimeZone) }
        if head.hasPrefix("{") { return try ScheduleJSONParser.parse(data: data) }
        let feed = try FeedParser.parse(data: data)
        return LiveItemSchedule.slots(from: feed.liveItems, timeZone: defaultTimeZone)
    }
}

/// The usual time zone for a country, for schedules typed in by the listener. Countries with several zones get their
/// most populous one; the listener can change it.
nonisolated enum CountryTimeZone {
    static let primary: [String: String] = [
        "GR": "Europe/Athens", "CY": "Asia/Nicosia", "MX": "America/Mexico_City", "GB": "Europe/London", "IE": "Europe/Dublin",
        "ES": "Europe/Madrid", "FR": "Europe/Paris", "DE": "Europe/Berlin", "IT": "Europe/Rome", "PT": "Europe/Lisbon",
        "NL": "Europe/Amsterdam", "BE": "Europe/Brussels", "AT": "Europe/Vienna", "CH": "Europe/Zurich", "SE": "Europe/Stockholm",
        "NO": "Europe/Oslo", "DK": "Europe/Copenhagen", "FI": "Europe/Helsinki", "PL": "Europe/Warsaw", "CZ": "Europe/Prague",
        "HU": "Europe/Budapest", "RO": "Europe/Bucharest", "BG": "Europe/Sofia", "TR": "Europe/Istanbul", "RU": "Europe/Moscow",
        "UA": "Europe/Kyiv", "US": "America/New_York", "CA": "America/Toronto", "BR": "America/Sao_Paulo", "AR": "America/Argentina/Buenos_Aires",
        "CO": "America/Bogota", "CL": "America/Santiago", "PE": "America/Lima", "AU": "Australia/Sydney", "NZ": "Pacific/Auckland",
        "JP": "Asia/Tokyo", "CN": "Asia/Shanghai", "IN": "Asia/Kolkata", "ZA": "Africa/Johannesburg", "EG": "Africa/Cairo"
    ]

    static func zone(for countryCode: String) -> TimeZone {
        primary[countryCode.uppercased()].flatMap(TimeZone.init(identifier:)) ?? .current
    }
}
