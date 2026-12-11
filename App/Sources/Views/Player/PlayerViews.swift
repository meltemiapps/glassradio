import SwiftUI
import AVKit
import DesignSystem
import StreamKit
import RadioBrowserKit

extension RadioPlayer.State {
    var symbolKind: PlayStateSymbol.Kind {
        switch self {
        case .playing: .pause
        case .connecting, .reconnecting: .buffering
        default: .play
        }
    }

    /// Short status for the UI ("Connecting…", "Live").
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

/// Play/pause button for the current station, with symbol effects. At least 44 pt.
struct TransportButton: View {
    @Environment(AppModel.self) private var model
    var size: CGFloat = 44
    var font: Font = .title3

    var body: some View {
        let state = model.player.state
        Button { model.player.togglePlayPause() } label: {
            PlayStateSymbol(state.symbolKind)
                .font(font)
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(state.isActive ? Text("Pause") : Text("Play"))
        .accessibilityIdentifier("transport-toggle")
        .keyboardShortcut(.space, modifiers: [])
    }
}

/// The iPhone mini player in the tab bar's bottom accessory (already glass: no glass on glass).
struct MiniPlayer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        if let station = model.player.station {
            HStack(spacing: 10) {
                Button { model.showNowPlaying = true } label: {
                    HStack(spacing: 10) {
                        StationArtwork(name: station.name, url: station.artworkURL, size: placement == .inline ? 26 : 32, cornerRadius: 7)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(station.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            if placement != .inline {
                                Text(model.player.track?.displayText ?? model.player.state.statusText)
                                    .font(.caption).foregroundStyle(theme.secondaryText).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Now Playing: \(station.name)"))
                .accessibilityHint(Text("Opens the player"))
                .accessibilityIdentifier("mini-player")
                TransportButton(size: 40, font: .title3)
            }
            .padding(.horizontal, 12)
        }
    }
}

/// iPad and Mac: a persistent glass bar at the bottom of the content.
struct PlaybackBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Namespace private var glass

    var body: some View {
        if let station = model.player.station {
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 14) {
                    Button { model.showNowPlaying = true } label: {
                        HStack(spacing: 12) {
                            StationArtwork(name: station.name, url: station.artworkURL, size: 42, cornerRadius: 10)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(station.name).font(.headline).lineLimit(1)
                                Text(model.player.track?.displayText ?? model.player.state.statusText)
                                    .font(.subheadline).foregroundStyle(theme.secondaryText).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Now Playing: \(station.name)"))
                    .accessibilityIdentifier("mini-player")
                    #if os(iOS)
                    .hoverEffect(.highlight)
                    #endif

                    LevelMeter(isPlaying: model.player.state == .playing)
                    HStack(spacing: 4) {
                        Button { model.player.onPrevious?() } label: {
                            Image(systemName: "backward.fill").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(Text("Previous favourite"))
                        TransportButton(size: 48, font: .title2)
                        Button { model.player.onNext?() } label: {
                            Image(systemName: "forward.fill").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(Text("Next favourite"))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 6)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .glassEffectID("transport", in: glass)

                    if let current = model.currentStation {
                        FavouriteButton(station: current)
                            .glassEffect(.regular.interactive(), in: Circle())
                            .glassEffectID("favourite", in: glass)
                    }
                    AirPlayButton().frame(width: 44, height: 44)
                }
                .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 6)
                .controlGlass(in: Capsule(), interactive: false)
            }
            .frame(maxWidth: 900)
        }
    }
}

/// The system route picker for AirPlay 2.
struct AirPlayButton: View {
    var body: some View {
        RoutePicker()
            .accessibilityLabel(Text("AirPlay"))
    }
}

#if os(iOS)
private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
#else
private struct RoutePicker: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.isRoutePickerButtonBordered = false
        return view
    }
    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {}
}
#endif

/// Heart toggle with haptics and an accessible label.
struct FavouriteButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let station: Station
    var size: CGFloat = 44

    var body: some View {
        let saved = model.library.isFavourite(station.id)
        Button { model.toggleFavourite(station) } label: {
            Image(systemName: saved ? "heart.fill" : "heart")
                .font(.title3)
                .foregroundStyle(saved ? theme.live : theme.primaryText)
                .symbolEffect(.bounce, value: saved)
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(saved ? Text("Remove \(station.name) from Favourites") : Text("Save \(station.name)"))
        .accessibilityIdentifier("favourite-\(station.id)")
        .id(model.saveFeedback)
    }
}

/// Full player: artwork with its colour bleeding into the backdrop, live title, transport, sleep timer, AirPlay,
/// sharing and the songs heard this session.
struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.playerNamespace) private var namespace
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var glass

    var body: some View {
        NavigationStack {
            ScrollView {
                if let station = model.player.station {
                    content(station)
                } else {
                    StateMessage(symbol: "radio", title: Text("Nothing playing"),
                                 message: Text("Pick a station to start listening."),
                                 actionTitle: Text("Close"), action: { dismiss() })
                }
            }
            .skinBackdrop(tint: model.player.station.map { placeholderColor(for: $0.name) })
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Close", systemImage: "chevron.down") }
                        .accessibilityIdentifier("nowplaying-close")
                }
                if let station = model.currentStation {
                    ToolbarItem(placement: .primaryAction) {
                        ShareMenu(station: station, track: model.player.track)
                    }
                }
            }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        .presentationDragIndicator(.visible)
        .modifier(ZoomFromMiniPlayer(namespace: namespace))
    }

    @ViewBuilder
    private func content(_ station: PlayableStation) -> some View {
        VStack(spacing: 22) {
            StationArtwork(name: station.name, url: station.artworkURL, size: typeSize.isAccessibilitySize ? 160 : 240, cornerRadius: 36)
                .shadow(color: placeholderColor(for: station.name).opacity(0.45), radius: 40, y: 18)
                .padding(.top, 12)

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    if model.player.state == .playing { LiveBadge("LIVE") }
                    LevelMeter(isPlaying: model.player.state == .playing)
                }
                Text(station.name).font(.title.weight(.bold)).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle = station.subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline).foregroundStyle(theme.secondaryText)
                }
                Group {
                    if let track = model.player.track {
                        VStack(spacing: 2) {
                            Text(track.title).font(.title3.weight(.semibold))
                            if let artist = track.artist { Text(artist).font(.body).foregroundStyle(theme.secondaryText) }
                        }
                    } else {
                        Text(model.player.state.statusText).font(.body).foregroundStyle(theme.secondaryText)
                    }
                }
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .animation(.easeInOut, value: model.player.track)
                .accessibilityIdentifier("nowplaying-track")
            }
            .padding(.horizontal)

            if case .failed = model.player.state {
                Button { model.player.resume() } label: { Label("Try again", systemImage: "arrow.clockwise") }
                    .prominentButton()
            }

            GlassEffectContainer(spacing: 20) {
                HStack(spacing: 18) {
                    Button { model.player.onPrevious?() } label: {
                        Image(systemName: "backward.fill").font(.title2).frame(width: 60, height: 60)
                    }
                    .glassEffect(.regular.interactive(), in: Circle())
                    .glassEffectID("previous", in: glass)
                    .accessibilityLabel(Text("Previous favourite"))

                    TransportButton(size: 84, font: .system(size: 34, weight: .semibold))
                        .glassEffect(.regular.tint(theme.accent.opacity(0.35)).interactive(), in: Circle())
                        .glassEffectID("play", in: glass)

                    Button { model.player.onNext?() } label: {
                        Image(systemName: "forward.fill").font(.title2).frame(width: 60, height: 60)
                    }
                    .glassEffect(.regular.interactive(), in: Circle())
                    .glassEffectID("next", in: glass)
                    .accessibilityLabel(Text("Next favourite"))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                if let current = model.currentStation {
                    FavouriteButton(station: current).controlGlass(in: Circle())
                    AddToCategoryButton(station: current).controlGlass(in: Circle())
                }
                SleepTimerMenu().controlGlass(in: Circle())
                if FeatureFlags.liveTranscription {
                    CaptionsButton().controlGlass(in: Circle())
                }
                AirPlayButton().frame(width: 44, height: 44).controlGlass(in: Circle())
            }

            if model.captions.isOn {
                LiveCaptionsPanel().padding(.horizontal)
            }

            if model.player.trackHistory.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(Text("Heard on this station"))
                    ForEach(model.player.trackHistory.dropFirst().prefix(8), id: \.self) { track in
                        RowContainer(cards: false) {
                            Text(track.displayText).font(.subheadline)
                        }
                    }
                }
                .padding(.horizontal)
            }

            if let current = model.currentStation {
                ShowExtrasView(station: current).padding(.horizontal)
                NavigationLink(value: Route.station(current)) {
                    Label("Station profile", systemImage: "info.circle")
                }
                .glassButton()
                .accessibilityIdentifier("nowplaying-profile")
            }
        }
        .padding(.bottom, 40)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .navigationDestination(for: Route.self) { RouteView(route: $0) }
    }
}

private struct ZoomFromMiniPlayer: ViewModifier {
    let namespace: Namespace.ID?
    func body(content: Content) -> some View {
        #if os(iOS)
        if let namespace { content.navigationTransition(.zoom(sourceID: "player", in: namespace)) } else { content }
        #else
        content
        #endif
    }
}

struct SleepTimerMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            Button("Off") { model.player.setSleepTimer(minutes: nil) }
            ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                Button("\(minutes) minutes") { model.player.setSleepTimer(minutes: minutes) }
            }
        } label: {
            Image(systemName: model.player.sleepTimerEndsAt == nil ? "moon.zzz" : "moon.zzz.fill")
                .font(.title3)
                .frame(width: 44, height: 44)
                .overlay(alignment: .bottom) {
                    if let end = model.player.sleepTimerEndsAt {
                        Text(timerInterval: Date()...end, countsDown: true)
                            .font(.caption2.monospacedDigit()).offset(y: 14)
                    }
                }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Sleep timer"))
        .accessibilityIdentifier("sleep-timer")
    }
}

#if os(macOS)
/// The menu bar extra: favourites one click away, and the transport.
struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let station = model.player.station {
                HStack(spacing: 10) {
                    StationArtwork(name: station.name, url: station.artworkURL, size: 40, cornerRadius: 9)
                    VStack(alignment: .leading) {
                        Text(station.name).font(.headline).lineLimit(1)
                        Text(model.player.track?.displayText ?? model.player.state.statusText).font(.caption).lineLimit(1)
                    }
                    Spacer()
                    TransportButton(size: 36)
                }
                Divider()
            }
            Text("Favourites").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            let favourites = model.library.favourites().prefix(10)
            if favourites.isEmpty {
                Text("Save stations with the heart to play them from here.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(Array(favourites), id: \.stationID) { saved in
                if let station = saved.station {
                    Button { model.play(station) } label: {
                        HStack {
                            StationArtwork(name: station.name, url: station.faviconURL, size: 22, cornerRadius: 5)
                            Text(station.name).lineLimit(1)
                            Spacer()
                            if model.isCurrent(station) { LevelMeter(isPlaying: model.player.state == .playing, bars: 3) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider()
            Button("Open Glass Radio") { NSApp.activate() }
                .buttonStyle(.plain)
        }
        .padding(14)
        .frame(width: 300)
    }
}
#endif

#Preview("Now Playing") {
    let model = AppModel(inMemory: true)
    model.play(Station(id: "p", name: "Kyma 98.4", streamURL: URL(string: "https://example.com/s")!, state: "Attica"))
    return NowPlayingView().environment(model).skinned(.aegean)
}

/// Turns live captions on or off for the station playing.
struct CaptionsButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.captions.toggle(player: model.player, station: model.currentStation)
        } label: {
            Image(systemName: model.captions.isOn ? "captions.bubble.fill" : "captions.bubble")
                .font(.title3).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(model.captions.isOn ? "Turn off live captions" : "Turn on live captions"))
        .accessibilityIdentifier("nowplaying-captions")
    }
}

/// What is being said on air, transcribed on this device.
/// Which language captions listen for: the station's (automatic) or one the listener picks.
struct CaptionLanguageMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let captions = model.captions
        Menu {
            Picker("Caption language", selection: Binding(
                get: { captions.languageChoice ?? "" },
                set: { value in
                    captions.languageChoice = value.isEmpty ? nil : value
                    if captions.isOn { captions.start(player: model.player, station: model.currentStation) }
                })) {
                Text("Station's language").tag("")
                ForEach(LiveCaptions.menuLanguages, id: \.self) { code in
                    Text(Self.name(code)).tag(code)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "globe")
                Text(captions.activeLanguage.map { Self.name($0.identifier) } ?? String(localized: "Auto"))
            }
            .font(.caption)
            .foregroundStyle(theme.secondaryText)
        }
        .accessibilityIdentifier("captions-language")
    }

    static func name(_ identifier: String) -> String {
        let locale = Locale(identifier: identifier)
        guard let code = locale.language.languageCode?.identifier else { return identifier }
        return Locale.current.localizedString(forLanguageCode: code)?.localizedCapitalized ?? identifier
    }
}

struct LiveCaptionsPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let captions = model.captions
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Live captions", systemImage: "captions.bubble").font(.headline)
                Spacer()
                CaptionLanguageMenu()
            }
            switch captions.status {
            case .preparing:
                HStack(spacing: 8) { ProgressView(); Text("Getting ready…").foregroundStyle(theme.secondaryText) }
            case .unavailable(let reason):
                Text(reason).foregroundStyle(theme.secondaryText)
            case .listening, .off:
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            if captions.lines.isEmpty && captions.partial.isEmpty {
                                Text("Listening for speech…").foregroundStyle(theme.secondaryText)
                            }
                            ForEach(Array(captions.lines.enumerated()), id: \.offset) { _, line in
                                Text(line)
                            }
                            if !captions.partial.isEmpty {
                                Text(captions.partial).foregroundStyle(theme.secondaryText)
                            }
                            Color.clear.frame(height: 1).id("end")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 180)
                    .onChange(of: captions.lines.count + captions.partial.count) { proxy.scrollTo("end", anchor: .bottom) }
                }
                .accessibilityIdentifier("captions-text")
            }
        }
        .font(.body)
        .padding()
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
    }
}
