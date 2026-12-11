import SwiftUI
import DesignSystem
import RadioBrowserKit
import StreamKit

extension RadioPlayer.State {
    var statusText: String {
        switch self {
        case .idle: String(localized: "Stopped")
        case .connecting: String(localized: "Connecting…")
        case .playing: String(localized: "Live")
        case .paused: String(localized: "Paused")
        case .reconnecting: String(localized: "Reconnecting…")
        case .failed(.unsupportedFormat): String(localized: "This stream's format can't be played")
        case .failed(.offline): String(localized: "You're offline")
        case .failed(.unreachable): String(localized: "The station isn't answering")
        }
    }
}

extension AppModel {
    /// "Athens, Greece" or the country alone.
    func placeText(_ station: Station) -> String {
        [station.state, countryName(for: station.countryCode, fallback: station.country)].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

// MARK: Focus

/// Liquid Glass for TV: tiles and buttons sit on clear glass and, when focused, lift, grow and take on the accent tint,
/// so the focused item is obvious from the sofa.
struct TVGlassStyle<S: Shape>: ButtonStyle {
    var shape: S
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        TVGlassBody(configuration: configuration, shape: shape, prominent: prominent)
    }
}

private struct TVGlassBody<S: Shape>: View {
    let configuration: ButtonStyleConfiguration
    let shape: S
    let prominent: Bool
    @Environment(\.isFocused) private var focused
    @Environment(\.theme) private var theme

    var body: some View {
        configuration.label
            .foregroundStyle(prominent && focused ? theme.onAccent : theme.primaryText)
            .background {
                if prominent && focused { shape.fill(theme.accent) }
            }
            .glassEffect(.regular.tint(focused && !prominent ? theme.accent.opacity(0.45) : nil), in: shape)
            .scaleEffect(configuration.isPressed ? 1.02 : (focused ? 1.08 : 1))
            .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: focused ? 24 : 0, y: focused ? 16 : 0)
            .animation(.snappy(duration: 0.2), value: focused)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == TVGlassStyle<RoundedRectangle> {
    /// Glass card that lifts on focus.
    static var tvTile: TVGlassStyle<RoundedRectangle> { TVGlassStyle(shape: RoundedRectangle(cornerRadius: 28, style: .continuous)) }
}

extension ButtonStyle where Self == TVGlassStyle<Capsule> {
    static var tvCapsule: TVGlassStyle<Capsule> { TVGlassStyle(shape: Capsule()) }
    /// The main action on a screen: glass that fills with the accent colour when focused.
    static var tvProminent: TVGlassStyle<Capsule> { TVGlassStyle(shape: Capsule(), prominent: true) }
}

extension ButtonStyle where Self == TVGlassStyle<Circle> {
    static var tvCircle: TVGlassStyle<Circle> { TVGlassStyle(shape: Circle()) }
}

// MARK: Station tiles

/// A station as a large focusable tile. Select plays it (or pauses it if it is already playing); press and hold for
/// the station page and favourites.
struct StationTile: View {
    let station: Station
    var width: CGFloat = 260
    @Environment(AppModel.self) private var model
    @Environment(TVRouter.self) private var router
    @Environment(\.theme) private var theme

    var body: some View {
        let current = model.isCurrent(station)
        Button { model.togglePlay(station) } label: {
            VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .bottomTrailing) {
                    StationArtwork(name: station.name, url: station.faviconURL, size: width - 40, cornerRadius: 22)
                    if current {
                        LevelMeter(isPlaying: model.player.state.isActive, bars: 5, color: .white)
                            .scaleEffect(1.6)
                            .padding(14)
                            .padding(10)
                            .background(.black.opacity(0.45), in: Capsule())
                            .padding(12)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(station.name).font(.headline).lineLimit(1)
                    Text(model.placeText(station)).font(.caption).foregroundStyle(theme.secondaryText).lineLimit(1)
                }
                .frame(width: width - 40, alignment: .leading)
            }
            .padding(20)
        }
        .buttonStyle(.tvTile)
        .contextMenu { StationMenu(station: station) }
        .accessibilityLabel(Text(station.name))
        .accessibilityValue(Text(current ? model.player.state.statusText : model.placeText(station)))
        .accessibilityIdentifier("tile-\(station.id)")
    }
}

/// Press-and-hold actions for a station.
struct StationMenu: View {
    let station: Station
    @Environment(AppModel.self) private var model
    @Environment(TVRouter.self) private var router

    var body: some View {
        Button { model.togglePlay(station) } label: {
            model.isCurrent(station) && model.player.state.isActive
                ? Label("Pause", systemImage: "pause.fill") : Label("Play", systemImage: "play.fill")
        }
        Button { model.toggleFavourite(station) } label: {
            model.isFavourite(station)
                ? Label("Remove from Favourites", systemImage: "heart.slash") : Label("Save to Favourites", systemImage: "heart")
        }
        Button { router.open(.station(station)) } label: { Label("Station profile", systemImage: "info.circle") }
    }
}

/// A titled horizontal row of station tiles.
struct StationShelf: View {
    let title: Text
    let stations: [Station]
    var seeAll: TVRoute?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                title.font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if let seeAll {
                    NavigationLink(value: seeAll) { Text("See all").font(.callout.weight(.semibold)).padding(.horizontal, 24).padding(.vertical, 10) }
                        .buttonStyle(.tvCapsule)
                }
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 40) {
                    ForEach(stations) { StationTile(station: $0) }
                }
                .padding(.vertical, 30)
            }
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
        }
        .focusSection()
    }
}

/// Stations in a wrapping grid, for full lists.
struct StationGrid: View {
    let stations: [Station]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 300), spacing: 40)], spacing: 50) {
            ForEach(stations) { StationTile(station: $0) }
        }
        .padding(.vertical, 30)
    }
}

/// A glass capsule naming a place, language or genre.
struct FacetButton: View {
    let title: String
    var count: Int?
    let route: TVRoute

    var body: some View {
        NavigationLink(value: route) {
            HStack(spacing: 14) {
                Text(title).font(.headline).lineLimit(1)
                if let count, count > 0 {
                    Text(count, format: .number).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 30).padding(.vertical, 18)
        }
        .buttonStyle(.tvCapsule)
    }
}

/// Screen backdrop and margins shared by every TV screen.
struct TVScreen<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) { content }
                .padding(.horizontal, 80)
                .padding(.vertical, 40)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollClipDisabled()
        .background(TVBackground().ignoresSafeArea())
    }
}

/// The offline note: stations still play from what was cached.
struct TVOfflineBanner: View {
    @Environment(\.theme) private var theme
    var body: some View {
        Label("You're offline. Showing the last stations we found.", systemImage: "wifi.slash")
            .font(.callout)
            .foregroundStyle(theme.secondaryText)
            .padding(.horizontal, 30).padding(.vertical, 16)
            .controlGlass(in: Capsule(), interactive: false)
    }
}

/// Loading placeholder tiles.
struct TVLoadingShelf: View {
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 40) {
            ForEach(0..<6, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 28, style: .continuous).fill(theme.rowBackground).frame(width: 260, height: 300)
            }
        }
        .padding(.vertical, 30)
        .accessibilityHidden(true)
    }
}

/// The Apple TV backdrop: the flowing-glass wallpaper under a soft dark veil, so white text and glass tiles stay
/// readable. Falls back to the plain skin background for the Light look and when Reduce Transparency is on.
struct TVBackground: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// Optional colour that bleeds softly from the top (station artwork on Now Playing).
    var tint: Color? = nil
    /// Extra darkening for text-heavy screens such as Settings, where small grey text sits over the bright glass.
    var dim: Double = 0

    var body: some View {
        if theme.skin == .aegean && !reduceTransparency {
            ZStack {
                Image("Wallpaper")
                    .resizable()
                    .scaledToFill()
                    .accessibilityHidden(true)
                LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.15), .black.opacity(0.45)],
                               startPoint: .top, endPoint: .bottom)
                if dim > 0 { Color.black.opacity(dim) }
                if let tint {
                    RadialGradient(colors: [tint.opacity(0.45), .clear],
                                   center: UnitPoint(x: 0.2, y: 0), startRadius: 0, endRadius: 900)
                }
            }
        } else {
            SkinBackground(tint: tint)
        }
    }
}
