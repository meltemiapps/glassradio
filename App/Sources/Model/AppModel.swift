import Foundation
import Observation
import SwiftData
import SwiftUI
import RadioBrowserKit
import StreamKit
import Persistence
import DesignSystem

/// A short message at the bottom of the screen, optionally with Undo.
struct Toast: Identifiable, Equatable {
    let id = UUID()
    var message: String
    var undo: LibraryUndo?
}

enum AppSection: String, Hashable, CaseIterable, Identifiable {
    case discover, search, favourites, schedule
    var id: String { rawValue }
}

/// The app's shared state: directory, player, library and navigation requests.
@Observable
final class AppModel {
    let settings: AppSettings
    let client: RadioBrowserClient
    let player: RadioPlayer
    let container: ModelContainer
    let library: LibraryStore
    #if !os(tvOS)
    let reminders: ReminderService
    /// On-device live captions of the station playing (off until the listener turns them on).
    let captions = LiveCaptions()
    #endif
    let isSampleMode: Bool

    // Directory lists, loaded once and cached on device by the client.
    var countries: [DirectoryFacet] = []
    var languages: [DirectoryFacet] = []
    var isOffline = false

    // UI state
    var toast: Toast?
    var section: AppSection = .discover
    var showNowPlaying = false
    var showSettings = false
    /// A station to open (deep link, Handoff, notification, Spotlight). The visible navigation stack consumes it.
    var stationToOpen: Station?
    var searchRequest: String?
    /// Bumped on save / unsave and play, for sensory feedback.
    var saveFeedback = 0
    var playFeedback = 0
    /// The recorded show playing, if any, with chapters and transcript.
    var currentShow: ShowContext?
    /// The search field's text (shared so the iPhone tab bar's search field and the Search screen agree).
    var searchText = ""

    #if os(iOS)
    private var liveActivity: LiveActivityController?
    #endif

    init(inMemory: Bool = false, sampleData: Bool = false) {
        let arguments = ProcessInfo.processInfo.arguments
        #if DEBUG
        let sample = sampleData || arguments.contains("-GRSampleData")
        if arguments.contains("-GRResetState") {
            UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        }
        #else
        let sample = false
        #endif
        isSampleMode = sample
        settings = AppSettings()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        #if DEBUG
        if sample {
            client = RadioBrowserClient(transport: SampleDirectory(), appVersion: version, cache: nil, shuffle: { $0 })
        } else {
            client = RadioBrowserClient(appVersion: version)
        }
        #else
        client = RadioBrowserClient(appVersion: version)
        #endif

        let memoryOnly = inMemory || sample
        if let made = try? GlassRadioSchema.makeContainer(inMemory: memoryOnly, cloudSync: settings.cloudSync && !memoryOnly) {
            container = made
        } else if let fallback = try? GlassRadioSchema.makeContainer(inMemory: true) {
            container = fallback
        } else {
            fatalError("SwiftData could not create even an in-memory store")
        }
        library = LibraryStore(context: container.mainContext)
        #if !os(tvOS)
        reminders = ReminderService()
        #endif

        player = RadioPlayer()
        player.bufferSeconds = settings.bufferSeconds
        player.lowDataMode = settings.lowDataMode
        player.artworkLoader = { station in await ArtworkCache.shared.data(for: station.artworkURL) }
        #if DEBUG
        if sample || arguments.contains("-GRMuted") { player.isMuted = true }
        if sample, let tone = Bundle.main.url(forResource: "sample-tone", withExtension: "m4a") {
            player.streamURLOverride = { url in url.host() == SampleDirectory.streamHost ? tone : url }
            SampleDirectory.populateLibrary(library)
        }
        #endif
        player.onNext = { [weak self] in self?.stepFavourite(by: 1) }
        player.onPrevious = { [weak self] in self?.stepFavourite(by: -1) }
        player.onChange = { [weak self] in self?.playerChanged() }
        library.onChange = { [weak self] in self?.libraryChanged() }
        #if os(iOS)
        liveActivity = LiveActivityController()
        if !isSampleMode { WatchBridge.shared.start(model: self) }
        #endif
        #if !os(tvOS)
        reminders.onPlayRequest = { [weak self] id in self?.handle(.play(id)) }
        AppModelProvider.model = self
        WidgetBridge.update(model: self)
        #endif
        #if DEBUG
        applyLaunchScene(UserDefaults.standard.string(forKey: "GRScene"))
        #endif
    }

    #if DEBUG
    /// For #Preview: the offline sample directory and a ready-made library, in memory.
    static func preview(playing: Bool = false) -> AppModel {
        let model = AppModel(inMemory: true, sampleData: true)
        SampleDirectory.populateLibrary(model.library, force: true)
        if playing, let first = model.library.favourites().first?.station { model.play(first) }
        return model
    }

    /// UI tests and screenshots: `-GRScene favourites|schedule|search|nowplaying|settings|station`. Opens a screen without
    /// tapping, so the same script works in every language and on every device.
    private func applyLaunchScene(_ scene: String?) {
        guard let scene else { return }
        if let section = AppSection(rawValue: scene) { self.section = section; return }
        let first = library.favourites().first?.station
        switch scene {
        case "settings": showSettings = true
        case "nowplaying":
            if let first { play(first); showNowPlaying = true }
        case "playing":
            if let first { play(first) }
        #if !os(tvOS)
        case "captions":
            // Optional `-GRStationID <uuid>` plays a real directory station instead of the first favourite.
            Task {
                var target = first
                if let id = UserDefaults.standard.string(forKey: "GRStationID") { target = await station(id: id) ?? first }
                guard let target else { return }
                play(target); showNowPlaying = true
                if !ProcessInfo.processInfo.arguments.contains("-GRNoCaptions") { captions.start(player: player, station: target) }
            }
        #endif
        case "station":
            if let first { stationToOpen = first }
        default: break
        }
    }
    #endif

    // MARK: Directory

    func loadFacets() async {
        async let c = try? client.countries()
        async let l = try? client.languages()
        let (countries, languages) = await (c, l)
        if let countries { self.countries = countries.value.filter { $0.stationCount > 0 } }
        if let languages { self.languages = DirectoryFacet.mergedLanguages(languages.value.filter { $0.stationCount > 0 }) }
        isOffline = countries == nil || countries?.isFromCache == true
    }

    func countryName(for code: String, fallback: String = "") -> String {
        DirectoryNames.countryName(code: code, fallback: fallback.isEmpty ? (countries.first { $0.code == code }?.name ?? code) : fallback)
    }

    // MARK: Playback

    func playable(_ station: Station) -> PlayableStation {
        let place = [station.state, countryName(for: station.countryCode, fallback: station.country)].filter { !$0.isEmpty }
        return PlayableStation(id: station.id, name: station.name, streamURL: station.streamURL,
                               artworkURL: station.faviconURL, subtitle: place.joined(separator: ", "))
    }

    /// The station the player has, as a directory entry (from the library or recents).
    var currentStation: Station? {
        guard let id = player.station?.id else { return nil }
        if let cached = lastPlayed, cached.id == id { return cached }
        return library.saved(id)?.station
    }
    private var lastPlayed: Station?

    func play(_ station: Station) {
        lastPlayed = station
        player.bufferSeconds = settings.bufferSeconds
        player.lowDataMode = settings.lowDataMode
        player.play(playable(station))
        #if !os(tvOS)
        // Captions follow the station: restart them in the new station's language.
        if captions.isOn { captions.start(player: player, station: station) }
        #endif
        library.recordPlay(station)
        playFeedback += 1
        if settings.countClicks, !isSampleMode {
            let client = client, id = station.id
            Task.detached { await client.registerClick(stationID: id) }
        }
    }

    func togglePlay(_ station: Station) {
        if player.station?.id == station.id { player.togglePlayPause() } else { play(station) }
    }

    func isCurrent(_ station: Station) -> Bool { player.station?.id == station.id }

    private func stepFavourite(by delta: Int) {
        let favourites = library.favourites().compactMap(\.station)
        guard !favourites.isEmpty else { return }
        let index = favourites.firstIndex { $0.id == player.station?.id } ?? -delta
        let next = favourites[(index + delta + favourites.count) % favourites.count]
        play(next)
    }

    private func playerChanged() {
        #if !os(tvOS)
        WidgetBridge.update(model: self)
        if captions.isOn, player.station == nil || player.state == .idle { captions.stop() }
        #endif
        #if os(iOS)
        liveActivity?.update(model: self)
        WatchBridge.shared.update()
        #endif
    }

    private func libraryChanged() {
        #if !os(tvOS)
        WidgetBridge.update(model: self)
        // Teach Siri the names of saved stations, so "Play Kyma on Glass Radio" works without a follow-up question.
        GlassRadioShortcuts.updateAppShortcutParameters()
        #endif
        #if os(iOS)
        WatchBridge.shared.update()
        #endif
    }

    // MARK: Library actions

    func isFavourite(_ station: Station) -> Bool { library.isFavourite(station.id) }

    func toggleFavourite(_ station: Station) {
        let result = library.toggleFavourite(station)
        saveFeedback += 1
        if result.isFavourite {
            show(String(localized: "Saved to Favourites"), undo: nil)
            #if !os(tvOS)
            Task { await ArtworkCache.shared.storeWidgetIcon(for: station) }
            #endif
        } else {
            show(String(localized: "Removed from Favourites"), undo: result.undo)
        }
    }

    func show(_ message: String, undo: LibraryUndo?) {
        withAnimation(.snappy) { toast = Toast(message: message, undo: undo) }
        let id = toast?.id
        Task {
            try? await Task.sleep(for: .seconds(undo == nil ? 2.5 : 6))
            if toast?.id == id { withAnimation(.snappy) { toast = nil } }
        }
    }

    func performUndo(_ undo: LibraryUndo) {
        library.undo(undo)
        withAnimation(.snappy) { toast = nil }
        #if !os(tvOS)
        Task { await reminders.reschedule(shows: library.allShows()) }
        #endif
    }

    // MARK: Deep links

    func handle(_ url: URL) {
        guard let link = DeepLink(url: url) else { return }
        handle(link)
    }

    func handle(_ link: DeepLink) {
        switch link {
        case .station(let id):
            Task { if let s = await station(id: id) { stationToOpen = s } }
        case .play(let id):
            Task { if let s = await station(id: id) { play(s) } }
        case .search(let q):
            searchRequest = q
            section = .search
        case .nowPlaying:
            if player.station != nil { showNowPlaying = true }
        }
    }

    /// A station by its directory ID: from the library first (works offline), then the directory.
    func station(id: String) async -> Station? {
        if let saved = library.saved(id)?.station { return saved }
        if let recent = library.recents(limit: 50).first(where: { $0.id == id }) { return recent }
        return try? await client.stations(uuids: [id]).value.first
    }
}
