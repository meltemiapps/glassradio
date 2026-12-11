import AppIntents
import Foundation
import RadioBrowserKit

/// Lets intents reach the running app's model.
@MainActor
enum AppModelProvider {
    static weak var model: AppModel?
}

/// A saved station, for Siri, Shortcuts and Spotlight.
struct StationEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Station")
    static let defaultQuery = StationEntityQuery()

    var id: String
    var name: String
    var place: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: place.isEmpty ? nil : "\(place)")
    }
}

struct StationEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [StationEntity] {
        all().filter { LocaleSorting.matches($0.name, query: string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [StationEntity] { all() }

    @MainActor
    private func all() -> [StationEntity] {
        guard let model = AppModelProvider.model else { return [] }
        return model.library.favourites().map { StationEntity(id: $0.stationID, name: $0.name, place: $0.state) }
    }
}

/// "Play Kyma 98.4 in Glass Radio".
struct PlayStationIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Station"
    static let description = IntentDescription("Plays one of your saved stations.")

    @Parameter(title: "Station") var station: StationEntity

    init() {}
    init(station: StationEntity) { self.station = station }

    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$station)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let model = AppModelProvider.model, let s = await model.station(id: station.id) else {
            throw IntentError.stationNotFound
        }
        model.play(s)
        return .result()
    }
}

struct PausePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Pause Radio"
    static let description = IntentDescription("Pauses the station that is playing.")
    @MainActor
    func perform() async throws -> some IntentResult {
        AppModelProvider.model?.player.pause()
        return .result()
    }
}

struct ResumePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Resume Radio"
    static let description = IntentDescription("Plays the last station again.")
    @MainActor
    func perform() async throws -> some IntentResult {
        AppModelProvider.model?.player.resume()
        return .result()
    }
}

#if os(iOS)
/// The alarm's "Play" button: opens Glass Radio and plays the alarm's station.
struct AlarmPlayIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Play Alarm Station"
    static let openAppWhenRun = true
    static let isDiscoverable = false

    @Parameter(title: "Station ID") var stationID: String

    init() {}
    init(stationID: String) { self.stationID = stationID }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModelProvider.model?.handle(.play(stationID))
        return .result()
    }
}
#endif

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case stationNotFound
    var localizedStringResource: LocalizedStringResource { "That station isn't in your favourites." }
}

struct GlassRadioShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayStationIntent(), phrases: [
            "Play \(\.$station) in \(.applicationName)",
            "Play \(\.$station) on \(.applicationName)",
            "Listen to \(\.$station) in \(.applicationName)",
            "Listen to \(\.$station) on \(.applicationName)",
            "Put on \(\.$station) in \(.applicationName)"
        ], shortTitle: "Play Station", systemImageName: "dot.radiowaves.left.and.right")
        AppShortcut(intent: PausePlaybackIntent(), phrases: ["Pause \(.applicationName)"],
                    shortTitle: "Pause", systemImageName: "pause.fill")
        AppShortcut(intent: ResumePlaybackIntent(), phrases: ["Resume \(.applicationName)"],
                    shortTitle: "Resume", systemImageName: "play.fill")
    }
}
