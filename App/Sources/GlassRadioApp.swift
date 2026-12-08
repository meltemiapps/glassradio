import SwiftUI
import SwiftData
import DesignSystem
import RadioBrowserKit

@main
struct GlassRadioApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .modelContainer(model.container)
                .skinned(model.settings.skin)
                .onOpenURL { model.handle($0) }
                .onContinueUserActivity(HandoffActivity.type) { activity in
                    if let id = activity.userInfo?["stationID"] as? String { model.handle(.station(id)) }
                }
                .task {
                    await model.loadFacets()
                    await model.reminders.reschedule(shows: model.library.allShows())
                }
                #if os(macOS)
                .frame(minWidth: 760, minHeight: 520)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 780)
        .windowToolbarStyle(.unified)
        #endif
        .commands { GlassRadioCommands(model: model) }

        #if os(macOS)
        MenuBarExtra {
            MenuBarContent()
                .environment(model)
                .modelContainer(model.container)
        } label: {
            Label("Glass Radio", systemImage: model.player.state.isActive ? "dot.radiowaves.left.and.right" : "radio")
        }
        .menuBarExtraStyle(.window)

        Settings {
            NavigationStack { SettingsView() }
                .environment(model)
                .modelContainer(model.container)
                .skinned(model.settings.skin)
                .frame(width: 560, height: 640)
        }
        #endif
    }
}

/// Menu and keyboard commands (Mac menu bar; iPad keyboard shortcuts).
struct GlassRadioCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandMenu("Playback") {
            Button(model.player.state.isActive ? "Pause" : "Play") { model.player.togglePlayPause() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(model.player.station == nil)
            Button("Stop") { model.player.stop() }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(model.player.station == nil)
            Divider()
            Button("Next Favourite") { model.player.onNext?() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Button("Previous Favourite") { model.player.onPrevious?() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Divider()
            Button(favouriteTitle) {
                if let station = model.currentStation { model.toggleFavourite(station) }
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(model.currentStation == nil)
            Button("Now Playing") { model.showNowPlaying = true }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(model.player.station == nil)
        }
        CommandGroup(after: .sidebar) {
            Button("Discover") { model.section = .discover }.keyboardShortcut("1", modifiers: .command)
            Button("Search") { model.section = .search }.keyboardShortcut("2", modifiers: .command)
            Button("Favourites") { model.section = .favourites }.keyboardShortcut("3", modifiers: .command)
            Button("Schedule") { model.section = .schedule }.keyboardShortcut("4", modifiers: .command)
        }
        CommandGroup(after: .textEditing) {
            Button("Find Stations") { model.section = .search; model.searchRequest = model.searchRequest ?? "" }
                .keyboardShortcut("f", modifiers: .command)
        }
    }

    private var favouriteTitle: LocalizedStringKey {
        if let s = model.currentStation, model.isFavourite(s) { return "Remove from Favourites" }
        return "Save to Favourites"
    }
}

/// Handoff: the station on screen or playing continues on the listener's other devices.
enum HandoffActivity {
    static let type = "com.meltemiapps.glassradio.station"
}
