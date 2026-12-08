import SwiftUI
import SwiftData
import DesignSystem
import RadioBrowserKit
import Persistence

/// Everything a navigation stack can push.
enum Route: Hashable {
    case station(Station)
    case countries
    case country(DirectoryFacet)
    case region(countryCode: String, name: String)
    /// A region or town name in any country (from search).
    case regionAnywhere(String)
    case languages
    case language(DirectoryFacet)
    case genres
    case genre(String)
    case alphabet
    case nearMe
    case category(UUID)
    case smartGroup(SmartGroup)
    case recents
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Group {
            #if os(macOS)
            SplitRoot()
            #else
            if sizeClass == .compact { TabRoot() } else { SplitRoot() }
            #endif
        }
        .overlay(alignment: .bottom) { ToastView() }
        .sheet(isPresented: Binding(get: { model.showNowPlaying }, set: { model.showNowPlaying = $0 })) {
            NowPlayingView()
                .environment(model)
                .skinned(model.settings.skin)
                #if os(macOS)
                .frame(minWidth: 520, idealWidth: 560, minHeight: 640, idealHeight: 720)
                #endif
        }
        .sheet(isPresented: Binding(get: { model.showSettings }, set: { model.showSettings = $0 })) {
            NavigationStack { SettingsView() }
                .environment(model)
                .skinned(model.settings.skin)
                #if os(macOS)
                .frame(minWidth: 520, minHeight: 600)
                #endif
        }
        .sensoryFeedback(.impact(weight: .light), trigger: model.playFeedback)
        .sensoryFeedback(.success, trigger: model.saveFeedback)
        .userActivity(HandoffActivity.type, isActive: model.player.station != nil) { activity in
            guard let station = model.player.station else { return }
            activity.title = station.name
            activity.userInfo = ["stationID": station.id]
            activity.isEligibleForHandoff = true
            activity.isEligibleForSearch = false
            activity.webpageURL = URL(string: "https://www.radio-browser.info/history/\(station.id)")
        }
    }
}

/// iPhone: tabs, with the mini player as the tab bar's bottom accessory.
struct TabRoot: View {
    @Environment(AppModel.self) private var model
    @Namespace private var playerNamespace

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.section) {
            Tab("Discover", systemImage: "dot.radiowaves.left.and.right", value: AppSection.discover) {
                SectionStack { DiscoverView() }
            }
            Tab("Favourites", systemImage: "heart", value: AppSection.favourites) {
                SectionStack { FavouritesView() }
            }
            Tab("Schedule", systemImage: "calendar", value: AppSection.schedule) {
                SectionStack { ScheduleView() }
            }
            Tab(value: AppSection.search, role: .search) {
                SectionStack { SearchView(ownsSearchField: false) }
            }
        }
        .searchable(text: $model.searchText, prompt: Text("Stations, places, languages, genres"))
        .tabViewSearchActivation(.searchTabSelection)
        #if os(iOS)
        .tabBarMinimizeBehavior(.onScrollDown)
        #endif
        .modifier(MiniPlayerAccessory(isEnabled: model.player.station != nil, namespace: playerNamespace))
        .environment(\.playerNamespace, playerNamespace)
    }
}

/// The mini player as the tab bar's bottom accessory, shown only while something is playing (iOS 26.1+; on 26.0 the
/// accessory is always present and empty when idle).
private struct MiniPlayerAccessory: ViewModifier {
    let isEnabled: Bool
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isEnabled) { player }
        } else {
            content.tabViewBottomAccessory { player }
        }
        #else
        content
        #endif
    }

    private var player: some View {
        MiniPlayer().matchedTransitionSource(id: "player", in: namespace)
    }
}

/// iPad and Mac: sidebar, content and a persistent glass playback bar.
struct SplitRoot: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \StationCategory.sortIndex) private var categories: [StationCategory]
    @State private var selection: SidebarItem? = .section(.discover)

    enum SidebarItem: Hashable {
        case section(AppSection)
        case category(UUID)
        case browse(Route)
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section {
                    sidebarRow(.discover, "Discover", "dot.radiowaves.left.and.right")
                    sidebarRow(.search, "Search", "magnifyingglass")
                    sidebarRow(.favourites, "Favourites", "heart")
                    sidebarRow(.schedule, "Schedule", "calendar")
                }
                Section("Browse") {
                    Label("Near Me", systemImage: "location").tag(SidebarItem.browse(.nearMe))
                    Label("Countries", systemImage: "globe.europe.africa").tag(SidebarItem.browse(.countries))
                    Label("Languages", systemImage: "character.bubble").tag(SidebarItem.browse(.languages))
                    Label("Genres", systemImage: "guitars").tag(SidebarItem.browse(.genres))
                    Label("A–Z", systemImage: "character.textbox").tag(SidebarItem.browse(.alphabet))
                }
                if !categories.isEmpty {
                    Section("Categories") {
                        ForEach(categories) { category in
                            Label {
                                Text(category.name)
                            } icon: {
                                Image(systemName: category.symbol).foregroundStyle(Color(hex: UInt32(category.colorHex)))
                            }
                            .tag(SidebarItem.category(category.categoryID))
                        }
                    }
                }
            }
            .navigationTitle("Glass Radio")
            .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 320)
            #if os(macOS)
            .safeAreaInset(edge: .bottom) {
                Button { model.showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                    .buttonStyle(.borderless)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("sidebar-settings")
            }
            #endif
        } detail: {
            detail
                .id(selection)
                .safeAreaInset(edge: .bottom) {
                    if model.player.station != nil {
                        PlaybackBar().padding(.horizontal, 16).padding(.bottom, 10)
                    }
                }
        }
        .onChange(of: model.section, initial: true) { _, new in
            if selection != .section(new) { selection = .section(new) }
        }
        .onChange(of: selection) { _, new in
            if case .section(let s)? = new, model.section != s { model.section = s }
        }
    }

    private func sidebarRow(_ section: AppSection, _ title: LocalizedStringKey, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .tag(SidebarItem.section(section))
            .accessibilityIdentifier("sidebar-\(section.rawValue)")
    }

    @ViewBuilder private var detail: some View {
        switch selection ?? .section(.discover) {
        case .section(.discover): SectionStack { DiscoverView() }
        case .section(.search): SectionStack { SearchView() }
        case .section(.favourites): SectionStack { FavouritesView() }
        case .section(.schedule): SectionStack { ScheduleView() }
        case .category(let id): SectionStack { CategoryView(categoryID: id) }
        case .browse(let route): SectionStack { RouteView(route: route) }
        }
    }
}

/// A navigation stack that knows every route and opens stations requested from outside (deep links, Handoff).
struct SectionStack<Content: View>: View {
    @Environment(AppModel.self) private var model
    @State private var path = NavigationPath()
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
        .onChange(of: model.stationToOpen, initial: true) { _, station in
            guard let station else { return }
            path.append(Route.station(station))
            model.stationToOpen = nil
        }
    }
}

struct RouteView: View {
    let route: Route
    var body: some View {
        switch route {
        case .station(let s): StationDetailView(station: s)
        case .countries: CountriesView()
        case .country(let c): RegionsView(country: c)
        case .region(let code, let name):
            StationListView(title: name.isEmpty ? DirectoryNames.countryName(code: code, fallback: code) : name,
                            query: StationQuery(countryCode: code, state: name.isEmpty ? nil : name, limit: 100))
        case .regionAnywhere(let name): StationListView(title: name, query: StationQuery(state: name, limit: 100))
        case .languages: LanguagesView()
        case .language(let l): StationListView(title: DirectoryNames.languageName(l.name, code: l.code), query: StationQuery(language: l.name, limit: 100))
        case .genres: GenresView()
        case .genre(let g): StationListView(title: g.capitalized, query: StationQuery(tag: g, limit: 100))
        case .alphabet: AlphabetView()
        case .nearMe: NearMeView()
        case .category(let id): CategoryView(categoryID: id)
        case .smartGroup(let g): StaticStationList(title: g.title, stations: g.stations)
        case .recents: RecentsView()
        }
    }
}

private struct PlayerNamespaceKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }
extension EnvironmentValues {
    var playerNamespace: Namespace.ID? {
        get { self[PlayerNamespaceKey.self] }
        set { self[PlayerNamespaceKey.self] = newValue }
    }
}

/// "Saved to Favourites" and similar, with Undo for destructive actions.
struct ToastView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        if let toast = model.toast {
            HStack(spacing: 14) {
                Text(toast.message).font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.primaryText)
                if let undo = toast.undo {
                    Button("Undo") { model.performUndo(undo) }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(theme.accent)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("toast-undo")
                }
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .controlGlass(in: Capsule(), interactive: false)
            .padding(.bottom, 120)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isStaticText)
        }
    }
}

#Preview("iPhone") {
    let model = AppModel(inMemory: true)
    return RootView().environment(model).modelContainer(model.container).skinned(.aegean)
}
