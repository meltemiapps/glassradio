#if os(iOS)
import ActivityKit
import Foundation

/// The Live Activity and Dynamic Island for the station that is playing.
nonisolated struct RadioActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var isPlaying: Bool
        var trackText: String?
        var sleepEndsAt: Date?
    }
    var stationID: String
    var stationName: String
    var subtitle: String
    var color: UInt32
}
#endif
