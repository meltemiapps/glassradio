import Foundation

/// `glassradio://` links, shared by the app, widgets, Live Activity, notifications and Handoff.
///
/// - `glassradio://station/<uuid>`: open the station's page.
/// - `glassradio://play/<uuid>`: play the station (widgets, reminders, alarms).
/// - `glassradio://search?q=<text>`: open Search with the text.
/// - `glassradio://nowplaying`: open Now Playing.
nonisolated enum DeepLink: Equatable, Sendable {
    case station(String)
    case play(String)
    case search(String)
    case nowPlaying

    static let scheme = "glassradio"

    init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return nil }
        let host = url.host()?.lowercased() ?? ""
        let id = url.pathComponents.dropFirst().first ?? ""
        switch host {
        case "station" where !id.isEmpty: self = .station(id)
        case "play" where !id.isEmpty: self = .play(id)
        case "search":
            let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value ?? ""
            self = .search(q)
        case "nowplaying": self = .nowPlaying
        default: return nil
        }
    }

    var url: URL {
        var c = URLComponents()
        c.scheme = Self.scheme
        switch self {
        case .station(let id): c.host = "station"; c.path = "/" + id
        case .play(let id): c.host = "play"; c.path = "/" + id
        case .search(let q): c.host = "search"; c.queryItems = [URLQueryItem(name: "q", value: q)]
        case .nowPlaying: c.host = "nowplaying"
        }
        return c.url ?? URL(fileURLWithPath: "/")
    }
}
