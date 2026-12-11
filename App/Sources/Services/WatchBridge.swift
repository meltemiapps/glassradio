#if os(iOS)
import Foundation
import WatchConnectivity

/// Apple Watch remote: sends what is playing and the favourites to the watch, and plays what the watch asks for.
///
/// Uses WatchConnectivity between the listener's own iPhone and Apple Watch only. Nothing goes to a server.
@MainActor
final class WatchBridge: NSObject {
    static let shared = WatchBridge()
    private weak var model: AppModel?
    private var lastContext: [String: String] = [:]

    func start(model: AppModel) {
        self.model = model
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Called when playback or the library changes.
    func update() {
        guard let model, WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
        let context = Self.context(for: model)
        guard context != lastContext else { return }
        lastContext = context
        try? WCSession.default.updateApplicationContext(context)
    }

    private static func context(for model: AppModel) -> [String: String] {
        let favourites = model.library.favourites().prefix(40).map { ["id": $0.stationID, "name": $0.name] }
        let favouritesJSON = (try? JSONEncoder().encode(Array(favourites))).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        return [
            "stationID": model.player.station?.id ?? "",
            "station": model.player.station?.name ?? "",
            "track": model.player.track?.displayText ?? "",
            "playing": model.player.state.isActive ? "1" : "0",
            "favourites": favouritesJSON
        ]
    }

    fileprivate func handle(_ message: [String: Any]) {
        guard let model, let command = message["command"] as? String else { return }
        switch command {
        case "toggle":
            if model.player.station == nil, let first = model.library.favourites().first?.station { model.play(first) }
            else { model.player.togglePlayPause() }
        case "next": model.player.onNext?()
        case "previous": model.player.onPrevious?()
        case "play":
            if let id = message["id"] as? String { model.handle(.play(id)) }
        default: break
        }
        lastContext = [:]
        update()
    }
}

extension WatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in self.update() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let command = message["command"] as? String, id = message["id"] as? String
        Task { @MainActor in self.handle(["command": command ?? "", "id": id ?? ""]) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        let command = message["command"] as? String, id = message["id"] as? String
        Task { @MainActor in self.handle(["command": command ?? "", "id": id ?? ""]) }
        replyHandler([:])
    }
}
#endif
