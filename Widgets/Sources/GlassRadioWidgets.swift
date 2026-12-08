import WidgetKit
import SwiftUI
import DesignSystem
#if os(iOS)
import ActivityKit
#endif

@main
struct GlassRadioWidgetBundle: WidgetBundle {
    var body: some Widget {
        FavouritesWidget()
        #if os(iOS)
        NowPlayingLiveActivity()
        #endif
    }
}

struct SnapshotEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: Date(), snapshot: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let snapshot = WidgetSnapshot.load()
        completion(SnapshotEntry(date: Date(), snapshot: context.isPreview && snapshot.favourites.isEmpty ? .sample : snapshot))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        // The app reloads timelines whenever favourites or playback change.
        completion(Timeline(entries: [SnapshotEntry(date: Date(), snapshot: WidgetSnapshot.load())], policy: .never))
    }
}

/// Favourites on the Home Screen, Lock Screen, Mac desktop and Notification Centre. One tap plays.
struct FavouritesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GlassRadioFavourites", provider: SnapshotProvider()) { entry in
            FavouritesWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBackdrop() }
        }
        .configurationDisplayName("Favourites")
        .description("Play your favourite stations with one tap.")
        #if os(iOS)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline])
        #else
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        #endif
    }
}

struct WidgetBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.aegeanMid, Theme.aegeanDeep], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.aegeanGlowTop, .clear], center: UnitPoint(x: 0.2, y: 0), startRadius: 0, endRadius: 260)
        }
    }
}

struct WidgetIcon: View {
    let item: WidgetSnapshot.Item
    var size: CGFloat
    var body: some View {
        Group {
            if let url = WidgetSnapshot.iconURL(for: item.id), let data = try? Data(contentsOf: url), let image = platformImage(data) {
                image.resizable().scaledToFill().background(Color.white)
            } else {
                Monogram(name: item.name, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }

    private func platformImage(_ data: Data) -> Image? {
        #if os(iOS)
        UIImage(data: data).map { Image(uiImage: $0) }
        #else
        NSImage(data: data).map { Image(nsImage: $0) }
        #endif
    }
}

struct FavouritesWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        let s = entry.snapshot
        switch family {
        #if os(iOS)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: s.isPlaying ? "dot.radiowaves.left.and.right" : "radio").font(.title2)
            }
            .widgetURL((s.nowPlaying ?? s.favourites.first).map { DeepLink.play($0.id).url })
        case .accessoryInline:
            Label(s.nowPlaying?.name ?? s.favourites.first?.name ?? String(localized: "Glass Radio"), systemImage: "radio")
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Label("Glass Radio", systemImage: "radio").font(.caption.weight(.semibold))
                Text(s.nowPlaying?.name ?? s.favourites.first?.name ?? String(localized: "Save a station")).font(.headline).lineLimit(1)
                if let track = s.trackText { Text(track).font(.caption).lineLimit(1) }
            }
            .widgetURL((s.nowPlaying ?? s.favourites.first).map { DeepLink.play($0.id).url })
        #endif
        case .systemSmall:
            small(s)
        default:
            grid(s, count: family == .systemLarge ? 8 : 4)
        }
    }

    private func small(_ s: WidgetSnapshot) -> some View {
        let item = s.nowPlaying ?? s.favourites.first
        return VStack(alignment: .leading, spacing: 8) {
            if let item {
                WidgetIcon(item: item, size: 56)
                Spacer(minLength: 0)
                Text(item.name).font(.headline).foregroundStyle(.white).lineLimit(2)
                Text(s.isPlaying ? (s.trackText ?? String(localized: "Playing")) : item.subtitle)
                    .font(.caption).foregroundStyle(Color(hex: 0xA6B7C3)).lineLimit(1)
            } else {
                Image(systemName: "heart").font(.title).foregroundStyle(Theme.aegeanAccent)
                Text("Save stations with the heart to play them from here.").font(.caption).foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(item.map { DeepLink.play($0.id).url })
    }

    private func grid(_ s: WidgetSnapshot, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Favourites", systemImage: "heart.fill").font(.caption.weight(.semibold)).foregroundStyle(Theme.aegeanAccent)
                Spacer()
                if s.isPlaying, let now = s.nowPlaying {
                    Text(now.name).font(.caption).foregroundStyle(.white).lineLimit(1)
                }
            }
            if s.favourites.isEmpty {
                Text("Save stations with the heart to play them from here.").font(.caption).foregroundStyle(.white)
                Spacer()
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(s.favourites.prefix(count)) { item in
                        Link(destination: DeepLink.play(item.id).url) {
                            VStack(spacing: 4) {
                                WidgetIcon(item: item, size: 48)
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.aegeanAccent, lineWidth: s.isPlaying && s.nowPlaying?.id == item.id ? 2 : 0))
                                Text(item.name).font(.caption2).foregroundStyle(.white).lineLimit(1)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

#if os(iOS)
/// Lock Screen and Dynamic Island while a station plays.
struct NowPlayingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RadioActivityAttributes.self) { context in
            HStack(spacing: 12) {
                WidgetIcon(item: .init(id: context.attributes.stationID, name: context.attributes.stationName, subtitle: "", color: context.attributes.color), size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.stationName).font(.headline).foregroundStyle(.white)
                    Text(context.state.trackText ?? context.attributes.subtitle).font(.subheadline).foregroundStyle(Color(hex: 0xA6B7C3)).lineLimit(1)
                }
                Spacer()
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                    .font(.title2).foregroundStyle(Theme.aegeanAccent)
                    .symbolEffect(.variableColor.iterative, isActive: context.state.isPlaying)
            }
            .padding()
            .activityBackgroundTint(Theme.aegeanDeep)
            .activitySystemActionForegroundColor(.white)
            .widgetURL(DeepLink.nowPlaying.url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    WidgetIcon(item: .init(id: context.attributes.stationID, name: context.attributes.stationName, subtitle: "", color: context.attributes.color), size: 44)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading) {
                        Text(context.attributes.stationName).font(.headline).lineLimit(1)
                        Text(context.state.trackText ?? context.attributes.subtitle).font(.caption).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill").foregroundStyle(Theme.aegeanAccent)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let end = context.state.sleepEndsAt {
                        Label { Text(timerInterval: Date()...end, countsDown: true) } icon: { Image(systemName: "moon.zzz") }
                            .font(.caption)
                    }
                }
            } compactLeading: {
                Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(Theme.aegeanAccent)
            } compactTrailing: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                    .symbolEffect(.variableColor.iterative, isActive: context.state.isPlaying)
            } minimal: {
                Image(systemName: "radio").foregroundStyle(Theme.aegeanAccent)
            }
            .widgetURL(DeepLink.nowPlaying.url)
        }
    }
}
#endif

#Preview("Medium", as: .systemMedium) {
    FavouritesWidget()
} timeline: {
    SnapshotEntry(date: Date(), snapshot: .sample)
}

#Preview("Small", as: .systemSmall) {
    FavouritesWidget()
} timeline: {
    SnapshotEntry(date: Date(), snapshot: .sample)
}

#if os(iOS)
#Preview("Live Activity", as: .content, using: RadioActivityAttributes(stationID: "preview", stationName: "Kyma 98.4",
                                                                      subtitle: "Attica, Greece", color: 0xB03A6E)) {
    NowPlayingLiveActivity()
} contentStates: {
    RadioActivityAttributes.ContentState(isPlaying: true, trackText: "Test Artist – Song 1", sleepEndsAt: nil)
}
#endif
