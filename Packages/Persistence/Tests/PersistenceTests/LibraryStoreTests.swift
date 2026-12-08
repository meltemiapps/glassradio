import Foundation
import SwiftData
import Testing
import RadioBrowserKit
@testable import Persistence

@MainActor
@Suite("Library store")
struct LibraryStoreTests {
    let container: ModelContainer
    let store: LibraryStore

    init() throws {
        container = try GlassRadioSchema.makeContainer(inMemory: true)
        store = LibraryStore(context: container.mainContext)
    }

    static func station(_ n: Int, country: String = "GR", language: String = "greek", tags: [String] = ["pop"]) -> Station {
        Station(id: "id-\(n)", name: "Station \(n)", streamURL: URL(string: "https://s\(n).example.invalid/live")!,
                tags: tags, country: country == "GR" ? "Greece" : "Mexico", countryCode: country, state: "Attica",
                languages: [language], codec: "AAC", bitrate: 128)
    }

    @Test func saveToggleAndOrder() {
        store.save(Self.station(1)); store.save(Self.station(2)); store.save(Self.station(3))
        #expect(store.favourites().map(\.stationID) == ["id-1", "id-2", "id-3"])
        store.moveFavourites(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        #expect(store.favourites().map(\.stationID) == ["id-3", "id-1", "id-2"])
        let result = store.toggleFavourite(Self.station(1))
        #expect(result.isFavourite == false)
        #expect(store.favourites().map(\.stationID) == ["id-3", "id-2"])
        #expect(store.toggleFavourite(Self.station(1)).isFavourite)
        #expect(store.favourites().last?.stationID == "id-1")
        #expect(store.favourites().first?.station?.technicalSummary == "AAC · 128 kbps · HTTPS")
    }

    @Test func stationsCanBeInSeveralCategoriesAndUnsaveUndoRestoresThem() throws {
        let morning = store.createCategory(name: "  Morning ", symbol: "sunrise", colorHex: 0x2F6FDB)
        let jazz = store.createCategory(name: "Jazz", symbol: "music.note", colorHex: 0x6E4BD8)
        #expect(morning.name == "Morning")
        store.add(Self.station(1), to: morning)
        store.add(Self.station(1), to: jazz)
        store.add(Self.station(1), to: jazz) // no duplicate
        store.add(Self.station(2), to: jazz)
        #expect(jazz.stations.map(\.stationID) == ["id-1", "id-2"])
        #expect(store.saved("id-1")?.categories.count == 2)
        store.moveStations(in: jazz, fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(jazz.stations.map(\.stationID) == ["id-2", "id-1"])

        let undo = try #require(store.unsave("id-1"))
        #expect(jazz.stations.map(\.stationID) == ["id-2"])
        #expect(morning.stations.isEmpty)
        store.undo(undo)
        #expect(store.isFavourite("id-1"))
        #expect(Set(store.saved("id-1")?.categories.map(\.name) ?? []) == ["Morning", "Jazz"])
        store.remove("id-2", from: jazz)
        #expect(store.isInCategory("id-2", jazz) == false)
        #expect(store.isFavourite("id-2"))
    }

    @Test func deleteCategoryUndo() {
        let c = store.createCategory(name: "Late", symbol: "moon", colorHex: 0x4A5C68)
        store.add(Self.station(5), to: c)
        let undo = store.delete(c)
        #expect(store.categories().isEmpty)
        #expect(store.isFavourite("id-5"))
        store.undo(undo)
        #expect(store.categories().first?.name == "Late")
        #expect(store.categories().first?.stations.map(\.stationID) == ["id-5"])
    }

    @Test func smartGroups() {
        store.save(Self.station(1, country: "GR", language: "greek", tags: ["jazz", "news"]))
        store.save(Self.station(2, country: "GR", language: "greek", tags: ["jazz"]))
        store.save(Self.station(3, country: "MX", language: "spanish", tags: ["news"]))
        let groups = store.smartGroups(locale: Locale(identifier: "es_MX"))
        #expect(groups.contains { $0.kind == .country && $0.key == "GR" && $0.title == "Grecia" && $0.stations.count == 2 })
        #expect(groups.contains { $0.kind == .language && $0.key == "greek" })
        #expect(groups.contains { $0.kind == .genre && $0.key == "jazz" })
        #expect(groups.contains { $0.kind == .genre && $0.key == "news" })
        #expect(!groups.contains { $0.kind == .country && $0.key == "MX" })
        #expect(groups.first?.kind == .country)
    }

    @Test func recentsDedupeLimitClearAndUndo() throws {
        let now = Date()
        for i in 0..<55 { store.recordPlay(Self.station(i), at: now.addingTimeInterval(Double(i))) }
        store.recordPlay(Self.station(3), at: now.addingTimeInterval(100))
        let recents = store.recents(limit: 100)
        #expect(recents.count == 50)
        #expect(recents.first?.id == "id-3")
        #expect(recents.filter { $0.id == "id-3" }.count == 1)
        let undo = try #require(store.clearRecents())
        #expect(store.recents().isEmpty)
        store.undo(undo)
        #expect(store.recents(limit: 100).count == 50)
        #expect(store.recents().first?.id == "id-3")
    }

    @Test func profileEditsSurviveUnsaveAndShowsUndo() throws {
        let record = store.save(Self.station(9))
        record.phone = "+30 210 000 0000"
        record.socialLinks = [SocialLink(platform: .mastodon, url: URL(string: "https://social.example.invalid/@kyma")!)]
        let show = ScheduledShow(title: "Breakfast", weekday: 2, startMinute: 420, durationMinutes: 120, timeZoneID: "Europe/Athens")
        show.station = record
        store.context.insert(show)
        store.commit()
        store.unsave("id-9")
        #expect(store.saved("id-9")?.phone == "+30 210 000 0000")
        #expect(store.saved("id-9")?.socialLinks.first?.mastodonFeedURL?.absoluteString == "https://social.example.invalid/@kyma.rss")
        let undo = try #require(store.delete(show))
        #expect(store.allShows().isEmpty)
        store.undo(undo)
        #expect(store.allShows().first?.title == "Breakfast")
    }

    @Test func socialPlatformDetection() {
        #expect(SocialLink.platform(for: URL(string: "https://www.instagram.com/kyma")!) == .instagram)
        #expect(SocialLink.platform(for: URL(string: "https://x.com/kyma")!) == .x)
        #expect(SocialLink.platform(for: URL(string: "https://m.youtube.com/@kyma")!) == .youtube)
        #expect(SocialLink.platform(for: URL(string: "https://mastodon.example.invalid/@kyma")!) == .mastodon)
        #expect(SocialLink.platform(for: URL(string: "https://kyma.example.invalid")!) == .website)
    }

    @Test func alarmsAndImport() {
        let alarm = WakeAlarm(hour: 6, minute: 45, weekdayMask: 0b0111110, stationID: "id-1", stationName: "Station 1")
        store.context.insert(alarm); store.commit()
        #expect(store.alarms().first?.weekdays == [2, 3, 4, 5, 6])
        let undo = store.delete(alarm)
        store.undo(undo)
        #expect(store.alarms().count == 1)
        store.save(Self.station(1))
        let added = store.importStations([Self.station(1), Self.station(2), Self.station(3)])
        #expect(added == 2)
        #expect(store.favourites().count == 3)
    }
}
