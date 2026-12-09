import SwiftUI
import SwiftData
import DesignSystem
import RadioBrowserKit

/// Glass Radio for Apple TV. The same model, directory, player and library as the iPhone, iPad and Mac app, with
/// screens made for the Siri Remote: focus, shelves of large tiles, and a full-screen Now Playing.
///
/// Left out on TV, because they need a phone in your hand or have no tvOS API: Near Me (no location), show reminders,
/// wake alarms and calendar, widgets, Live Activities, Handoff, sharing, editing station profiles and importing
/// playlists. Favourites made on the other devices arrive here through iCloud sync (DECISIONS.md #16).
@main
struct GlassRadioTVApp: App {
    @State private var model: AppModel
    @State private var router = TVRouter()

    init() {
        // Apple TV keeps little on its own disk and typing on it is slow, so iCloud sync is on by default here when the
        // TV is signed in to iCloud. The data stays in the listener's own private iCloud database.
        if FileManager.default.ubiquityIdentityToken != nil {
            UserDefaults.standard.register(defaults: ["cloudSync": true])
        }
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        WindowGroup {
            TVRootView()
                .environment(model)
                .environment(router)
                .modelContainer(model.container)
                .skinned(model.settings.skin)
                .onOpenURL { model.handle($0) }
                .task { await model.loadFacets() }
        }
    }
}

enum TVTab: String, Hashable {
    case discover, browse, favourites, search, settings
}

/// Screens pushed inside a tab.
enum TVRoute: Hashable {
    case station(Station)
    case country(DirectoryFacet)
    case region(country: DirectoryFacet, region: DirectoryFacet)
    case language(DirectoryFacet)
    case genre(String)
    case recents
    case category(UUID)
    case privacy
    case about
}

/// Which tab is showing and each tab's navigation path, so a context-menu action can push onto the visible stack.
@Observable
final class TVRouter {
    var tab: TVTab = .discover
    var paths: [TVTab: [TVRoute]] = [:]

    func path(_ tab: TVTab) -> Binding<[TVRoute]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }

    func open(_ route: TVRoute) {
        if tab == .settings { tab = .discover }
        paths[tab, default: []].append(route)
    }
}

struct TVRootView: View {
    @Environment(AppModel.self) private var model
    @Environment(TVRouter.self) private var router
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var router = router
        @Bindable var model = model
        TabView(selection: $router.tab) {
            Tab("Discover", systemImage: "sparkles", value: TVTab.discover) {
                stack(.discover) { TVDiscoverView() }
            }
            Tab("Browse", systemImage: "globe", value: TVTab.browse) {
                stack(.browse) { TVBrowseView() }
            }
            Tab("Favourites", systemImage: "heart", value: TVTab.favourites) {
                stack(.favourites) { TVFavouritesView() }
            }
            Tab("Settings", systemImage: "gearshape", value: TVTab.settings) {
                stack(.settings) { TVSettingsView() }
            }
            Tab(value: TVTab.search, role: .search) {
                stack(.search) { TVSearchView() }
            }
        }
        .background(SkinBackground().ignoresSafeArea())
        // The Siri Remote's Play/Pause button works on every screen.
        .onPlayPauseCommand { model.player.togglePlayPause() }
        .overlay(alignment: .bottom) { TVToast() }
        .onChange(of: model.stationToOpen) { _, station in
            guard let station else { return }
            router.open(.station(station))
            model.stationToOpen = nil
        }
        // Now Playing covers the screen; the remote's Back button returns. (Not a tab: a sixth tab doesn't fit the
        // tvOS tab bar and cuts off Search.)
        .fullScreenCover(isPresented: $model.showNowPlaying) {
            TVNowPlayingView()
                .environment(model)
                .environment(router)
                .skinned(model.settings.skin)
        }
        .onChange(of: model.searchRequest) { _, request in
            if request != nil { router.tab = .search }
        }
        #if DEBUG
        .onAppear {
            if let scene = UserDefaults.standard.string(forKey: "GRScene") {
                switch scene {
                case "nowplaying": model.showNowPlaying = true
                case "browse": router.tab = .browse
                case "favourites": router.tab = .favourites
                case "settings": router.tab = .settings
                case "search": router.tab = .search
                case "station":
                    if let first = model.library.favourites().first?.station { router.open(.station(first)) }
                default: break
                }
            }
        }
        #endif
    }

    private func stack<Content: View>(_ tab: TVTab, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack(path: router.path(tab)) {
            content()
                .navigationDestination(for: TVRoute.self) { TVRouteView(route: $0) }
        }
    }
}

struct TVRouteView: View {
    let route: TVRoute
    @Environment(AppModel.self) private var model

    var body: some View {
        switch route {
        case .station(let station): TVStationView(station: station)
        case .country(let country): TVCountryView(country: country)
        case .region(let country, let region):
            TVStationListView(title: region.name,
                              query: StationQuery(countryCode: country.code.isEmpty ? nil : country.code, state: region.name, order: .clickCount, limit: 120))
        case .language(let language):
            TVStationListView(title: DirectoryNames.languageName(language.name, code: language.code),
                              query: StationQuery(language: language.name, order: .clickCount, limit: 120))
        case .genre(let genre):
            TVStationListView(title: genre.capitalized, query: StationQuery(tag: genre, order: .clickCount, limit: 120))
        case .recents: TVRecentsView()
        case .category(let id): TVCategoryView(categoryID: id)
        case .privacy: TVPrivacyView()
        case .about: TVAboutView()
        }
    }
}

/// The short message at the bottom of the screen ("Saved to Favourites").
private struct TVToast: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        if let toast = model.toast {
            Text(toast.message)
                .font(.headline)
                .padding(.horizontal, 36).padding(.vertical, 18)
                .controlGlass(in: Capsule(), interactive: false)
                .padding(.bottom, 60)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityIdentifier("toast")
        }
    }
}
