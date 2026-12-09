import SwiftUI
import DesignSystem
import RadioBrowserKit
import StreamKit
import FeedKit

/// Full-screen Now Playing, for leaving on while you listen: big artwork, what's on air, and glass controls. Play/Pause
/// on the Siri Remote works here as everywhere.
struct TVNowPlayingView: View {
    @Environment(AppModel.self) private var model
    @Environment(TVRouter.self) private var router
    @Environment(\.theme) private var theme
    @Namespace private var glass
    @FocusState private var playFocused: Bool

    var body: some View {
        ZStack {
            SkinBackground(tint: model.player.station.map { placeholderColor(for: $0.name) }).ignoresSafeArea()
            if let station = model.player.station {
                content(station)
            } else {
                StateMessage(symbol: "radio", title: Text("Nothing playing"), message: Text("Pick a station to start listening."),
                             actionTitle: Text("Discover")) { model.showNowPlaying = false; router.tab = .discover }
            }
        }
    }

    private func content(_ station: PlayableStation) -> some View {
        HStack(alignment: .center, spacing: 90) {
            StationArtwork(name: station.name, url: station.artworkURL, size: 520, cornerRadius: 56)
                .shadow(color: .black.opacity(0.4), radius: 40, y: 24)

            VStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 18) {
                    if model.player.state == .playing, model.currentShow == nil {
                        LiveBadge("LIVE").scaleEffect(1.4).padding(.leading, 8)
                    } else {
                        Text(model.player.state.statusText).font(.headline).foregroundStyle(theme.secondaryText)
                            .accessibilityIdentifier("nowplaying-status")
                    }
                }
                Text(station.name).font(.largeTitle.weight(.bold)).lineLimit(2)
                    .accessibilityIdentifier("nowplaying-station")
                if let subtitle = station.subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.title3).foregroundStyle(theme.secondaryText)
                }
                Group {
                    if let track = model.player.track {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(track.title).font(.title2.weight(.semibold))
                            if let artist = track.artist { Text(artist).font(.title3).foregroundStyle(theme.secondaryText) }
                        }
                    }
                }
                .contentTransition(.opacity)
                .animation(.easeInOut, value: model.player.track)

                controls(station)
                    .padding(.top, 20)

                if let show = model.currentShow { TVShowExtras(show: show) }

                if model.currentShow == nil, model.player.trackHistory.count > 1 {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Heard on this station").font(.headline).foregroundStyle(theme.secondaryText)
                        ForEach(model.player.trackHistory.suffix(4).reversed().dropFirst(), id: \.self) { track in
                            Text(track.displayText).font(.callout).foregroundStyle(theme.secondaryText).lineLimit(1)
                        }
                    }
                    .padding(.top, 10)
                }
            }
            .frame(maxWidth: 900, alignment: .leading)
        }
        .padding(80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func controls(_ station: PlayableStation) -> some View {
        let directory = model.currentStation
        return GlassEffectContainer(spacing: 30) {
            HStack(spacing: 30) {
                Button { model.player.onPrevious?() } label: {
                    Image(systemName: "backward.fill").font(.title2).frame(width: 100, height: 100)
                }
                .buttonStyle(.tvCircle)
                .glassEffectID("previous", in: glass)
                .accessibilityLabel(Text("Previous favourite"))

                Button { model.player.togglePlayPause() } label: {
                    PlayStateSymbol(model.player.state == .connecting ? .buffering : (model.player.state.isActive ? .pause : .play))
                        .font(.system(size: 50, weight: .semibold))
                        .frame(width: 140, height: 140)
                }
                .buttonStyle(.tvCircle)
                .glassEffectID("play", in: glass)
                .accessibilityLabel(model.player.state.isActive ? Text("Pause") : Text("Play"))
                .accessibilityIdentifier("nowplaying-play")
                .focused($playFocused)

                Button { model.player.onNext?() } label: {
                    Image(systemName: "forward.fill").font(.title2).frame(width: 100, height: 100)
                }
                .buttonStyle(.tvCircle)
                .glassEffectID("next", in: glass)
                .accessibilityLabel(Text("Next favourite"))

                if let directory {
                    let saved = model.isFavourite(directory)
                    Button { model.toggleFavourite(directory) } label: {
                        Image(systemName: saved ? "heart.fill" : "heart").font(.title2).frame(width: 100, height: 100)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.tvCircle)
                    .accessibilityLabel(saved ? Text("Remove \(station.name) from Favourites") : Text("Save \(station.name)"))
                    .accessibilityIdentifier("nowplaying-favourite")
                }

                TVSleepTimerMenu()

                if let directory {
                    Button { model.showNowPlaying = false; router.open(.station(directory)) } label: {
                        Image(systemName: "info.circle").font(.title2).frame(width: 100, height: 100)
                    }
                    .buttonStyle(.tvCircle)
                    .accessibilityLabel(Text("Station profile"))
                }
            }
        }
        .focusSection()
        .defaultFocus($playFocused, true)
    }
}

struct TVSleepTimerMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            Button("Off") { model.player.setSleepTimer(minutes: nil) }
            ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                Button("\(minutes) minutes") { model.player.setSleepTimer(minutes: minutes) }
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: model.player.sleepTimerEndsAt == nil ? "moon.zzz" : "moon.zzz.fill").font(.title2)
                if let end = model.player.sleepTimerEndsAt {
                    Text(timerInterval: Date()...end, countsDown: true).font(.caption2.monospacedDigit())
                }
            }
            .frame(width: 100, height: 100)
        }
        .buttonStyle(.tvCircle)
        .accessibilityLabel(Text("Sleep timer"))
        .accessibilityIdentifier("sleep-timer")
    }
}

/// For a recorded show: progress, chapters to jump to, the line of the transcript being spoken, and the credits.
private struct TVShowExtras: View {
    let show: ShowContext
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if model.player.duration > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: min(model.player.position, model.player.duration), total: model.player.duration)
                    HStack {
                        Text(Duration.seconds(model.player.position), format: .time(pattern: .hourMinuteSecond))
                        Spacer()
                        Text(Duration.seconds(model.player.duration), format: .time(pattern: .hourMinuteSecond))
                    }
                    .font(.caption.monospacedDigit()).foregroundStyle(theme.secondaryText)
                }
            }
            if let cue = currentCue {
                VStack(alignment: .leading, spacing: 4) {
                    if let speaker = cue.speaker { Text(speaker).font(.caption.weight(.semibold)).foregroundStyle(theme.accent) }
                    Text(cue.text).font(.title3).lineLimit(3)
                }
                .accessibilityIdentifier("nowplaying-transcript")
            }
            let chapters = show.chapters.filter(\.isInTableOfContents)
            if !chapters.isEmpty {
                Text("Chapters").font(.headline).foregroundStyle(theme.secondaryText)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 24) {
                        ForEach(chapters) { chapter in
                            Button { model.player.seek(to: chapter.start) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(Duration.seconds(chapter.start), format: .time(pattern: .minuteSecond))
                                        .font(.caption.monospacedDigit()).foregroundStyle(theme.secondaryText)
                                    Text(chapter.title).font(.callout.weight(.semibold)).lineLimit(1)
                                }
                                .padding(.horizontal, 26).padding(.vertical, 14)
                            }
                            .buttonStyle(.tvCapsule)
                        }
                    }
                    .padding(.vertical, 20)
                }
                .scrollClipDisabled()
                .focusSection()
            }
            if !show.item.persons.isEmpty {
                Text(show.item.persons.map { "\($0.name) (\($0.role.capitalized))" }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(theme.secondaryText).lineLimit(2)
            }
        }
    }

    private var currentCue: TranscriptCue? {
        guard let transcript = show.transcript, transcript.isTimed else { return nil }
        let t = model.player.position
        return transcript.cues.last { $0.start <= t }
    }
}
