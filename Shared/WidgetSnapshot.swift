import Foundation

/// What the widgets show, written by the app into the shared App Group container. Widgets never touch the network
/// or the app's database; they read this file and the station icons the app saved beside it.
nonisolated struct WidgetSnapshot: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var name: String
        var subtitle: String
        /// 0xRRGGBB tile colour for stations without an icon.
        var color: UInt32
    }

    var favourites: [Item] = []
    var nowPlaying: Item?
    var isPlaying = false
    var trackText: String?
    var updated = Date()

    static let fileName = "widget-snapshot.json"

    static var groupID: String {
        (Bundle.main.object(forInfoDictionaryKey: "GlassRadioAppGroup") as? String) ?? "group.com.meltemiapps.glassradio"
    }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    static func iconURL(for stationID: String) -> URL? {
        containerURL?.appendingPathComponent("icon-\(stationID.prefix(64)).png")
    }

    static func load() -> WidgetSnapshot {
        guard let url = containerURL?.appendingPathComponent(fileName), let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return WidgetSnapshot() }
        return snapshot
    }

    func save() {
        guard let url = Self.containerURL?.appendingPathComponent(Self.fileName),
              let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static let sample = WidgetSnapshot(
        favourites: [Item(id: "a", name: "Kyma 98.4", subtitle: "Athens", color: 0x0E7C86),
                     Item(id: "b", name: "Onda Azul", subtitle: "Guadalajara", color: 0x2F6FDB),
                     Item(id: "c", name: "Harbour Jazz", subtitle: "Bristol", color: 0x6E4BD8),
                     Item(id: "d", name: "Ράδιο Μελτέμι", subtitle: "Θεσσαλονίκη", color: 0xB0306A)],
        nowPlaying: Item(id: "a", name: "Kyma 98.4", subtitle: "Athens", color: 0x0E7C86),
        isPlaying: true, trackText: "Nefeli Kyma – Ta Kymata")
}
