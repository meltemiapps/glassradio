import SwiftUI
import DesignSystem
import RadioBrowserKit

/// Stations near the listener. Location is asked for only here, only when they tap the button, at reduced accuracy,
/// and matched to a city on device; the directory receives place names, never coordinates.
struct NearMeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @State private var phase: Phase = .idle
    @State private var place: GazetteerPlace?
    @State private var city: [Station] = []
    @State private var region: [Station] = []
    @State private var country: [Station] = []
    @State private var locator: NearMeLocator?

    enum Phase { case idle, locating, loaded, denied, failed }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                switch phase {
                case .idle:
                    StateMessage(symbol: "location.circle", title: Text("Find stations near you"),
                                 message: Text("Glass Radio uses your approximate location once, on this device, to find the nearest town. Only the town, region and country names are sent to the station directory."),
                                 actionTitle: Text("Find Stations Near Me")) { Task { await locate() } }
                        .accessibilityIdentifier("near-me-start")
                case .locating:
                    HStack { ProgressView(); Text("Finding where you are…") }.padding(.vertical)
                    SkeletonRows(count: 4)
                case .denied:
                    StateMessage(symbol: "location.slash", title: Text("Location is off for Glass Radio"),
                                 message: Text("You can allow it in Settings, or browse by country instead."),
                                 actionTitle: Text("Open Settings")) { openSettings() }
                    NavigationLink(value: Route.countries) { Text("Browse countries") }.glassButton().frame(maxWidth: .infinity)
                case .failed:
                    StateMessage(symbol: "location.slash", title: Text("Couldn't find your location"),
                                 actionTitle: Text("Try again")) { Task { await locate() } }
                case .loaded:
                    if let place {
                        Label("\(place.city), \(place.region.isEmpty ? model.countryName(for: place.countryCode) : place.region)", systemImage: "location.fill")
                            .font(.headline).foregroundStyle(theme.accent)
                    }
                    group(city, title: Text("In \(place?.city ?? "")"))
                    group(region, title: Text("In \(place?.region ?? "")"))
                    group(country, title: Text("Popular in \(model.countryName(for: place?.countryCode ?? ""))"))
                    if city.isEmpty && region.isEmpty && country.isEmpty {
                        StateMessage(symbol: "radio", title: Text("No stations listed near you yet"),
                                     actionTitle: Text("Browse countries")) { phase = .idle }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 32)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .skinBackdrop()
        .navigationTitle(Text("Near Me"))
    }

    @ViewBuilder
    private func group(_ stations: [Station], title: Text) -> some View {
        if !stations.isEmpty {
            SectionTitle(title)
            ForEach(stations) { StationRow(station: $0) }
        }
    }

    private func locate() async {
        phase = .locating
        let locator = self.locator ?? NearMeLocator()
        self.locator = locator
        do {
            #if DEBUG
            let location: (Double, Double) = model.isSampleMode ? (37.98, 23.72) : try await { let l = try await locator.locate(); return (l.coordinate.latitude, l.coordinate.longitude) }()
            #else
            let l = try await locator.locate()
            let location = (l.coordinate.latitude, l.coordinate.longitude)
            #endif
            let url = Bundle.main.url(forResource: "cities", withExtension: "tsv")
            let found = await Task.detached { Gazetteer.nearest(to: location.0, location.1, in: Gazetteer.load(from: url)) }.value
            guard let found else { phase = .failed; return }
            place = found
            await load(found)
            phase = .loaded
        } catch NearMeLocator.Failure.denied {
            phase = .denied
        } catch {
            phase = .failed
        }
    }

    private func load(_ place: GazetteerPlace) async {
        let client = model.client
        var cityQuery = StationQuery(countryCode: place.countryCode, state: place.city, limit: 30)
        cityQuery.exactState = false
        var byName = StationQuery(name: place.city, countryCode: place.countryCode, limit: 20)
        byName.hideBroken = true
        async let c = try? client.search(cityQuery)
        async let n = try? client.search(byName)
        async let r = place.region.isEmpty ? nil : try? client.search(StationQuery(countryCode: place.countryCode, state: place.region, limit: 30))
        async let p = try? client.popular(countryCode: place.countryCode, limit: 20)
        let (cv, nv, rv, pv) = await (c, n, r, p)
        var seen = Set<String>()
        city = ((cv?.value ?? []) + (nv?.value ?? [])).filter { seen.insert($0.id).inserted }
        region = (rv?.value ?? []).filter { seen.insert($0.id).inserted }
        country = (pv?.value ?? []).filter { seen.insert($0.id).inserted }
    }

    private func openSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        #else
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") { openURL(url) }
        #endif
    }
}
