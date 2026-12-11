import SwiftUI
import DesignSystem
import RadioBrowserKit

/// The few settings that make sense on a TV.
struct TVSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section {
                Picker(selection: $settings.skin) {
                    Text("Aegean").tag(Skin.aegean)
                    Text("Light").tag(Skin.light)
                } label: { Text("Look") }
                Picker(selection: $settings.homeRegion) {
                    Text("From this device's region").tag("")
                    ForEach(LocaleSorting.sorted(model.countries, by: { model.countryName(for: $0.code, fallback: $0.name) })) { c in
                        Text(model.countryName(for: c.code, fallback: c.name)).tag(c.code)
                    }
                } label: { Text("Popular stations from") }
            } header: { Text("Discover") } footer: {
                Text("The first screen shows popular stations from this region. It uses your region setting, not your location.")
            }

            Section {
                Picker(selection: $settings.bufferSeconds) {
                    Text("Automatic").tag(0.0)
                    ForEach([5.0, 10.0, 20.0, 30.0], id: \.self) { Text("\(Int($0)) seconds").tag($0) }
                } label: { Text("Buffer") }
                Toggle(isOn: $settings.lowDataMode) { Text("Low data mode") }
            } header: { Text("Playback") } footer: {
                Text("A longer buffer rides out weak signal. Low data mode asks streams for their lowest quality.")
            }

            Section {
                Toggle(isOn: $settings.cloudSync) { Text("iCloud sync") }
            } header: { Text("Sync") } footer: {
                Text("Your favourites, categories and schedules sync through your own private iCloud database, so stations saved on your iPhone, iPad or Mac appear here. Takes effect the next time you open Glass Radio.")
            }

            Section {
                Toggle(isOn: $settings.countClicks) { Text("Help the directory count plays") }
            } header: { Text("Station directory") } footer: {
                Text("Off by default. When on, Glass Radio tells the community directory which station you played, so its popular lists stay useful. Nothing else is sent.")
            }

            Section {
                NavigationLink(value: TVRoute.privacy) { Text("Privacy") }
                NavigationLink(value: TVRoute.about) { Text("About") }
            }
        }
        .frame(maxWidth: 1100)
        .frame(maxWidth: .infinity)
        .background(TVBackground(dim: 0.45).ignoresSafeArea())
    }
}

struct TVPrivacyView: View {
    @Environment(\.theme) private var theme
    var body: some View {
        TVScreen {
            Text("Privacy").font(.title2.weight(.bold))
            VStack(alignment: .leading, spacing: 24) {
                Text("Glass Radio has no accounts, no analytics, no advertising, no crash reporting and no tracking. Nothing about you is collected by us or anyone else.")
                Text("Stations stream straight from each broadcaster to your Apple TV. The station list comes from Radio Browser, which sees an ordinary request without any identifier.")
                Text("Glass Radio is free, open-source software under the GNU GPL, version 3 or later.").foregroundStyle(theme.secondaryText)
            }
            .font(.title3)
            .frame(maxWidth: 1200, alignment: .leading)
            Text(verbatim: "github.com/meltemiapps/glassradio").font(.title3).foregroundStyle(theme.accent)
        }
    }
}

struct TVAboutView: View {
    @Environment(\.theme) private var theme
    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return "\(v) (\(b))"
    }
    var body: some View {
        TVScreen {
            HStack(spacing: 30) {
                IconTile(symbol: "dot.radiowaves.left.and.right", color: Theme.aegeanGlowTop, size: 110)
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: "Glass Radio").font(.title.weight(.bold))
                    Text(verbatim: version).font(.callout).foregroundStyle(theme.secondaryText)
                }
            }
            VStack(alignment: .leading, spacing: 18) {
                Text("Station directory: Radio Browser, a free community project (radio-browser.info).")
                Text("Glass Radio is free, open-source software under the GNU GPL, version 3 or later.")
                Text("© 2026 Meltemi Apps").foregroundStyle(theme.secondaryText)
            }
            .font(.title3)
            Text(verbatim: "github.com/meltemiapps/glassradio").font(.title3).foregroundStyle(theme.accent)
        }
    }
}
