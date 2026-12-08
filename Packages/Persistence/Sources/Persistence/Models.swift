import Foundation
import SwiftData
import RadioBrowserKit

// CloudKit rules for SwiftData: every attribute has a default, every relationship is optional, no unique
// constraints. Sync is off unless the listener turns it on.

/// A station the listener saved (favourite) or edited. Holds a snapshot of the directory entry so it plays offline
/// from the directory, plus the listener's own profile edits.
@Model
public final class SavedStation {
    public var stationID: String = ""
    public var name: String = ""
    /// Optional transliterated or translated name the listener added (or the automatic Latin reading).
    public var alternateName: String = ""
    public var streamURLString: String = ""
    public var homepageString: String = ""
    public var faviconString: String = ""
    public var country: String = ""
    public var countryCode: String = ""
    public var state: String = ""
    public var languagesText: String = ""
    public var tagsText: String = ""
    public var codec: String = ""
    public var bitrate: Int = 0
    public var isHLS: Bool = false
    public var isFavourite: Bool = true
    public var savedAt: Date = Date()
    public var sortIndex: Double = 0

    // Profile (the listener's own edits; links out only).
    public var phone: String = ""
    public var email: String = ""
    public var studioPhone: String = ""
    public var address: String = ""
    public var socialLinksData: Data?
    public var feedURLString: String = ""
    public var scheduleURLString: String = ""
    public var notes: String = ""

    @Relationship(deleteRule: .cascade, inverse: \CategoryMembership.station) public var memberships: [CategoryMembership]? = []
    @Relationship(deleteRule: .cascade, inverse: \PersonProfile.station) public var people: [PersonProfile]? = []
    @Relationship(deleteRule: .cascade, inverse: \ScheduledShow.station) public var shows: [ScheduledShow]? = []

    public init(station: Station, sortIndex: Double = 0) {
        stationID = station.id
        self.sortIndex = sortIndex
        update(from: station)
    }

    /// Refreshes the directory fields, keeping the listener's edits.
    public func update(from station: Station) {
        name = station.name
        streamURLString = station.streamURL.absoluteString
        homepageString = station.homepage?.absoluteString ?? ""
        faviconString = station.faviconURL?.absoluteString ?? ""
        country = station.country
        countryCode = station.countryCode
        state = station.state
        languagesText = station.languages.joined(separator: ",")
        tagsText = station.tags.joined(separator: ",")
        codec = station.codec
        bitrate = station.bitrate
        isHLS = station.isHLS
    }

    /// The directory entry this snapshot came from.
    public var station: Station? {
        guard let url = URL(string: streamURLString) else { return nil }
        return Station(id: stationID, name: name, streamURL: url, homepage: URL(string: homepageString),
                       faviconURL: URL(string: faviconString), tags: Self.split(tagsText), country: country,
                       countryCode: countryCode, state: state, languages: Self.split(languagesText), codec: codec,
                       bitrate: bitrate, isHLS: isHLS)
    }

    public var socialLinks: [SocialLink] {
        get { socialLinksData.flatMap { try? JSONDecoder().decode([SocialLink].self, from: $0) } ?? [] }
        set { socialLinksData = try? JSONEncoder().encode(newValue) }
    }

    public var categories: [StationCategory] { (memberships ?? []).compactMap(\.category) }

    static func split(_ s: String) -> [String] { s.split(separator: ",").map(String.init).filter { !$0.isEmpty } }
}

/// A link out to one of the station's social profiles. Opened in the browser or the platform's app; never embedded.
public struct SocialLink: Codable, Hashable, Sendable, Identifiable {
    public enum Platform: String, Codable, CaseIterable, Sendable {
        case instagram, x, facebook, mastodon, youtube, tiktok, website, other
        public var symbol: String {
            switch self {
            case .instagram: "camera"
            case .x: "xmark"
            case .facebook: "f.cursive"
            case .mastodon: "bubble.left.and.text.bubble.right"
            case .youtube: "play.rectangle"
            case .tiktok: "music.note"
            case .website: "globe"
            case .other: "link"
            }
        }
    }
    public var id: String { platform.rawValue + url.absoluteString }
    public var platform: Platform
    public var url: URL
    public init(platform: Platform, url: URL) { self.platform = platform; self.url = url }

    /// Guesses the platform from a pasted link.
    public static func platform(for url: URL) -> Platform {
        let host = (url.host() ?? "").lowercased()
        if host.hasSuffix("instagram.com") { return .instagram }
        if host == "x.com" || host.hasSuffix(".x.com") || host.hasSuffix("twitter.com") { return .x }
        if host.hasSuffix("facebook.com") || host.hasSuffix("fb.com") { return .facebook }
        if host.hasSuffix("youtube.com") || host == "youtu.be" { return .youtube }
        if host.hasSuffix("tiktok.com") { return .tiktok }
        if url.path().hasPrefix("/@") { return .mastodon }
        return .website
    }

    /// The public RSS feed of a Mastodon profile (`https://instance/@name` → `https://instance/@name.rss`).
    public var mastodonFeedURL: URL? {
        guard platform == .mastodon, var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        c.path = c.path.hasSuffix(".rss") ? c.path : c.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) .withLeadingSlash + ".rss"
        c.query = nil
        return c.url
    }
}

private extension String {
    var withLeadingSlash: String { hasPrefix("/") ? self : "/" + self }
}

/// A category the listener made ("Morning", "Greek jazz"), with an SF Symbol and a colour.
@Model
public final class StationCategory {
    public var categoryID: UUID = UUID()
    public var name: String = ""
    public var symbol: String = "folder"
    public var colorHex: Int = 0x0E7C86
    public var sortIndex: Double = 0
    public var createdAt: Date = Date()
    @Relationship(deleteRule: .cascade, inverse: \CategoryMembership.category) public var memberships: [CategoryMembership]? = []

    public init(name: String, symbol: String = "folder", colorHex: Int = 0x0E7C86, sortIndex: Double = 0) {
        self.name = name; self.symbol = symbol; self.colorHex = colorHex; self.sortIndex = sortIndex
    }

    /// Stations in the category's own order.
    public var stations: [SavedStation] {
        (memberships ?? []).sorted { $0.sortIndex < $1.sortIndex }.compactMap(\.station)
    }
}

/// Links a station to a category, with its position there. A station can be in several categories.
@Model
public final class CategoryMembership {
    public var sortIndex: Double = 0
    public var station: SavedStation?
    public var category: StationCategory?
    public init(station: SavedStation, category: StationCategory, sortIndex: Double) {
        self.station = station; self.category = category; self.sortIndex = sortIndex
    }
}

/// One play, for Recently played.
@Model
public final class RecentPlay {
    public var stationID: String = ""
    public var playedAt: Date = Date()
    public var snapshot: Data?
    public init(station: Station, playedAt: Date = Date()) {
        stationID = station.id
        self.playedAt = playedAt
        snapshot = try? JSONEncoder().encode(station)
    }
    public var station: Station? { snapshot.flatMap { try? JSONDecoder().decode(Station.self, from: $0) } }
}

/// A host, producer or guest of a station, entered by the listener or found in the station's feed.
@Model
public final class PersonProfile {
    public var personID: UUID = UUID()
    public var name: String = ""
    /// host, producer, guest, newsreader, dj, other (free text; localised for display when known).
    public var role: String = "host"
    public var photoURLString: String = ""
    public var email: String = ""
    public var phone: String = ""
    public var linksText: String = ""
    public var notes: String = ""
    public var station: SavedStation?

    public init(name: String, role: String = "host") { self.name = name; self.role = role }

    public var links: [URL] {
        get { linksText.split(separator: "\n").compactMap { URL(string: String($0)) } }
        set { linksText = newValue.map(\.absoluteString).joined(separator: "\n") }
    }
}

/// A weekly show on a station: from the station's published schedule or entered by the listener.
@Model
public final class ScheduledShow {
    public var showID: UUID = UUID()
    public var title: String = ""
    /// 1 = Sunday … 7 = Saturday (Gregorian), in the station's time zone.
    public var weekday: Int = 2
    /// Minutes after midnight, station time.
    public var startMinute: Int = 480
    public var durationMinutes: Int = 60
    public var timeZoneID: String = TimeZone.current.identifier
    public var host: String = ""
    public var summary: String = ""
    /// Minutes before the show to remind; -1 for no reminder.
    public var reminderMinutes: Int = -1
    public var addedToCalendar: Bool = false
    /// Came from the station's own feed or calendar (replaced on refresh), rather than typed in.
    public var isFromFeed: Bool = false
    public var station: SavedStation?

    public init(title: String, weekday: Int, startMinute: Int, durationMinutes: Int, timeZoneID: String) {
        self.title = title; self.weekday = weekday; self.startMinute = startMinute
        self.durationMinutes = durationMinutes; self.timeZoneID = timeZoneID
    }

    public var hasReminder: Bool { reminderMinutes >= 0 }
}

/// Wake to a station: an alarm at a time on chosen weekdays.
@Model
public final class WakeAlarm {
    public var alarmID: UUID = UUID()
    public var hour: Int = 7
    public var minute: Int = 0
    /// Bit 0 = Sunday … bit 6 = Saturday. 0 means once.
    public var weekdayMask: Int = 0b0111110
    public var stationID: String = ""
    public var stationName: String = ""
    public var isEnabled: Bool = true

    public init(hour: Int, minute: Int, weekdayMask: Int, stationID: String, stationName: String) {
        self.hour = hour; self.minute = minute; self.weekdayMask = weekdayMask
        self.stationID = stationID; self.stationName = stationName
    }

    /// Gregorian weekdays (1 = Sunday) the alarm repeats on.
    public var weekdays: [Int] { (0..<7).filter { weekdayMask & (1 << $0) != 0 }.map { $0 + 1 } }
}

public enum GlassRadioSchema {
    public static let models: [any PersistentModel.Type] = [SavedStation.self, StationCategory.self, CategoryMembership.self,
                                                            RecentPlay.self, PersonProfile.self, ScheduledShow.self, WakeAlarm.self]
    public static let cloudContainerID = "iCloud.com.meltemiapps.glassradio"

    /// The app's store. With `cloudSync`, the same store mirrors to the listener's private iCloud database.
    /// Falls back to a local store if the CloudKit configuration can't be opened (for example, no iCloud account).
    public static func makeContainer(inMemory: Bool = false, cloudSync: Bool = false) throws -> ModelContainer {
        let schema = Schema(models)
        if inMemory {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        }
        if cloudSync, let container = try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .private(cloudContainerID))) {
            return container
        }
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .none))
    }
}
