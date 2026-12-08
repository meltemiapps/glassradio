#if DEBUG
import SwiftUI
import DesignSystem
import RadioBrowserKit
import StreamKit
import Persistence

/// Previews for every view not previewed in its own file. All use the offline sample directory and library.
private struct PreviewHost<Content: View>: View {
    var playing = false
    var skin: Skin = .aegean
    @ViewBuilder var content: (AppModel) -> Content
    @State private var model: AppModel?

    var body: some View {
        let model = self.model ?? AppModel.preview(playing: playing)
        NavigationStack { content(model) }
            .environment(model)
            .modelContainer(model.container)
            .skinned(skin)
            .onAppear { if self.model == nil { self.model = model } }
    }
}

private extension AppModel {
    var firstStation: Station { library.favourites().first?.station ?? SampleDirectory.stations[0] }
    var someStations: [Station] { Array(SampleDirectory.stations.prefix(6)) }
}

// MARK: Browse

#Preview("Countries") { PreviewHost { _ in CountriesView() } }
#Preview("Regions") { PreviewHost { _ in RegionsView(country: DirectoryFacet(name: "Greece", code: "GR", stationCount: 120)) } }
#Preview("Languages") { PreviewHost { _ in LanguagesView() } }
#Preview("Genres") { PreviewHost { _ in GenresView() } }
#Preview("A–Z") { PreviewHost { _ in AlphabetView() } }
#Preview("Recently played") { PreviewHost { _ in RecentsView() } }
#Preview("Facet list") {
    PreviewHost { _ in
        FacetList(title: "Countries", facets: [DirectoryFacet(name: "Greece", code: "GR", stationCount: 120),
                                               DirectoryFacet(name: "Mexico", code: "MX", stationCount: 90)],
                  isLoading: false, failed: false, displayName: \.name, route: { Route.country($0) }, retry: {})
    }
}
#Preview("Near Me") { PreviewHost { _ in NearMeView() } }
#Preview("Quick play strip") { PreviewHost { m in ScrollView { QuickPlayStrip(stations: m.someStations, identifier: "preview") } } }
#Preview("Browse grid") { PreviewHost { _ in ScrollView { BrowseGrid().padding() } } }

// MARK: Search

#Preview("Search") { PreviewHost { _ in SearchView() } }
#Preview("Recent section") { PreviewHost { _ in ScrollView { RecentSection().padding() } } }
#Preview("Search suggestions") { PreviewHost(skin: .light) { m in SearchSuggestions(text: .constant("")).padding() } }

// MARK: Favourites

#Preview("Category") { PreviewHost { m in CategoryView(categoryID: m.library.categories().first?.categoryID ?? UUID()) } }
#Preview("New category") { PreviewHost { _ in CategoryEditor(category: nil) } }
#Preview("Share list") { PreviewHost { m in ShareListMenu(title: "Favourites", stations: m.someStations) } }

// MARK: Player

#Preview("Mini player", traits: .sizeThatFitsLayout) { PreviewHost(playing: true) { _ in MiniPlayer().padding() } }
#Preview("Playback bar") { PreviewHost(playing: true) { _ in Color.clear.safeAreaInset(edge: .bottom) { PlaybackBar() } } }
#Preview("Transport") { PreviewHost(playing: true) { _ in TransportButton() } }
#Preview("AirPlay") { PreviewHost { _ in AirPlayButton().frame(width: 44, height: 44) } }
#Preview("Favourite button") { PreviewHost { m in FavouriteButton(station: m.firstStation) } }
#Preview("Sleep timer") { PreviewHost(playing: true) { _ in SleepTimerMenu() } }
#if os(macOS)
#Preview("Menu bar") { PreviewHost(playing: true) { _ in MenuBarContent().frame(width: 320) } }
#endif

// MARK: Station

#Preview("Edit profile") { PreviewHost { m in ProfileEditor(station: m.firstStation) } }
#Preview("Add person") { PreviewHost { m in PersonEditor(station: m.firstStation, person: nil) } }
#Preview("Add show") { PreviewHost { m in ShowEditor(station: m.firstStation, show: nil) } }
#Preview("Show row") {
    PreviewHost { m in
        ShowRow(show: m.library.allShows().first ?? ScheduledShow(title: "Morning", weekday: 2, startMinute: 420,
                                                                     durationMinutes: 60, timeZoneID: "Europe/Athens"),
                stationName: m.firstStation.name).padding()
    }
}
#Preview("Show extras") { PreviewHost(playing: true) { m in ShowExtrasView(station: m.firstStation).padding() } }
#Preview("Person row") { PreviewHost { _ in PersonRow(name: "Eleni Example", role: "host", photo: nil).padding() } }
#Preview("Add to category button") { PreviewHost { m in AddToCategoryLabelButton(station: m.firstStation) } }

// MARK: Station components

#Preview("Play button") { PreviewHost { m in PlayButton(station: m.firstStation) } }
#Preview("Station menu") { PreviewHost { m in Menu("Station") { StationMenuItems(station: m.firstStation) } } }
#Preview("Add to category") { PreviewHost { m in AddToCategoryButton(station: m.firstStation) } }
#Preview("Add to category sheet") { PreviewHost { m in AddToCategorySheet(station: m.firstStation) } }
#Preview("Station list") { PreviewHost { _ in StationListView(title: "Greece", query: StationQuery(countryCode: "GR", limit: 30)) } }
#Preview("Static list") { PreviewHost { m in StaticStationList(title: "Picks", stations: m.someStations) } }
#Preview("Offline banner") { PreviewHost { _ in OfflineBanner().padding() } }
#Preview("Share") { PreviewHost { m in ShareMenu(station: m.firstStation, track: TrackInfo(artist: "Artist", title: "Song")) } }

// MARK: Settings

#Preview("Privacy") { PreviewHost { _ in PrivacyView() } }
#Preview("About") { PreviewHost { _ in AboutView() } }
#Preview("Alarms") { PreviewHost { _ in AlarmsView() } }
#Preview("New alarm") { PreviewHost { m in AlarmEditor(favourites: m.someStations) } }

// MARK: Root

#Preview("Root") { PreviewHost(playing: true) { _ in RootView() } }
#endif
