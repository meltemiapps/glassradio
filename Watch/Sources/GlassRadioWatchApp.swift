import SwiftUI
import WatchConnectivity

/// Glass Radio on Apple Watch: a remote for the iPhone. Shows what is playing, plays and pauses, steps through
/// favourites, and starts any favourite. Talks only to the listener's own iPhone (WatchConnectivity).
@main
struct GlassRadioWatchApp: App {
    @State private var remote = PhoneRemote()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-sampleFavourites") {
                    FavouritesScreen()
                } else {
                    NowPlayingScreen()
                }
                #else
                NowPlayingScreen()
                #endif
            }
            .environment(remote)
            .task { remote.activate() }
        }
    }
}

struct FavouriteStation: Codable, Identifiable, Hashable {
    var id: String
    var name: String
}

@MainActor
@Observable
final class PhoneRemote: NSObject {
    var station = ""
    var stationID = ""
    var track = ""
    var isPlaying = false
    var favourites: [FavouriteStation] = []
    var isReachable = false

    func activate() {
        #if DEBUG
        // App Store screenshots: `-sampleStations` shows invented stations without an iPhone.
        if ProcessInfo.processInfo.arguments.contains("-sampleStations") {
            let names = ["Kyma 98.4", "Onda Azul", "Harbour Jazz", "Aegean Jazz Café", "Thames Talk"]
            favourites = names.map { FavouriteStation(id: $0, name: $0) }
            station = names[0]; stationID = names[0]; isPlaying = true; isReachable = true
            return
        }
        #endif
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        apply(WCSession.default.receivedApplicationContext)
    }

    func send(_ command: String, id: String? = nil) {
        var message: [String: Any] = ["command": command]
        if let id { message["id"] = id }
        // Show the change at once; the phone's reply context confirms it.
        if command == "toggle" { isPlaying.toggle() }
        WCSession.default.sendMessage(message, replyHandler: { _ in }, errorHandler: { _ in })
    }

    fileprivate func apply(_ context: [String: Any]) {
        guard !context.isEmpty else { return }
        station = context["station"] as? String ?? ""
        stationID = context["stationID"] as? String ?? ""
        track = context["track"] as? String ?? ""
        isPlaying = (context["playing"] as? String) == "1"
        if let json = (context["favourites"] as? String)?.data(using: .utf8),
           let list = try? JSONDecoder().decode([FavouriteStation].self, from: json) {
            favourites = list
        }
    }
}

extension PhoneRemote: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        let context = session.receivedApplicationContext.compactMapValues { $0 as? String }
        let reachable = session.isReachable
        Task { @MainActor in self.apply(context); self.isReachable = reachable }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let context = applicationContext.compactMapValues { $0 as? String }
        Task { @MainActor in self.apply(context) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in self.isReachable = reachable }
    }
}

struct NowPlayingScreen: View {
    @Environment(PhoneRemote.self) private var remote

    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: 2) {
                Text(remote.station.isEmpty ? String(localized: "Nothing playing") : remote.station)
                    .font(.headline).lineLimit(2).multilineTextAlignment(.center)
                if !remote.track.isEmpty {
                    Text(remote.track).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                        .multilineTextAlignment(.center)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Button { remote.send("previous") } label: { Image(systemName: "backward.fill") }
                    .accessibilityLabel(Text("Previous favourite"))
                Button { remote.send("toggle") } label: {
                    Image(systemName: remote.isPlaying ? "pause.fill" : "play.fill").font(.title2)
                }
                .tint(.accentColor)
                .accessibilityLabel(remote.isPlaying ? Text("Pause") : Text("Play"))
                Button { remote.send("next") } label: { Image(systemName: "forward.fill") }
                    .accessibilityLabel(Text("Next favourite"))
            }
            .buttonStyle(.glass)
            NavigationLink {
                FavouritesScreen()
            } label: {
                Label("Favourites", systemImage: "heart.fill")
            }
            .buttonStyle(.glass)
        }
        .padding(.horizontal, 4)
        .navigationTitle("Glass Radio")
        .containerBackground(Color.accentColor.gradient.opacity(0.45), for: .navigation)
    }
}

struct FavouritesScreen: View {
    @Environment(PhoneRemote.self) private var remote
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if remote.favourites.isEmpty {
                Text("Save stations on your iPhone and they appear here.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(remote.favourites) { station in
                Button {
                    remote.send("play", id: station.id)
                    dismiss()
                } label: {
                    HStack {
                        Text(station.name).lineLimit(2)
                        Spacer()
                        if station.id == remote.stationID && remote.isPlaying {
                            Image(systemName: "waveform").foregroundStyle(Color.accentColor)
                                .symbolEffect(.variableColor.iterative)
                        }
                    }
                }
            }
        }
        .navigationTitle("Favourites")
    }
}
