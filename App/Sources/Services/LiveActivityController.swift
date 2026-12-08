#if os(iOS)
import ActivityKit
import Foundation
import DesignSystem
import StreamKit

/// One Live Activity (Lock Screen and Dynamic Island) for the station that is playing. Local updates only; no push.
@MainActor
final class LiveActivityController {
    private var activity: Activity<RadioActivityAttributes>?
    private var lastState: RadioActivityAttributes.ContentState?

    func update(model: AppModel) {
        let player = model.player
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard let station = player.station else {
            end()
            return
        }
        let state = RadioActivityAttributes.ContentState(isPlaying: player.state.isActive, trackText: player.track?.displayText,
                                                         sleepEndsAt: player.sleepTimerEndsAt)
        if let activity, activity.attributes.stationID == station.id {
            guard state != lastState else { return }
            lastState = state
            // Activity is a thread-safe ActivityKit handle that isn't marked Sendable.
            nonisolated(unsafe) let handle = activity
            Task { await handle.update(ActivityContent(state: state, staleDate: nil)) }
            return
        }
        end()
        guard player.state.isActive else { return }
        let attributes = RadioActivityAttributes(stationID: station.id, stationName: station.name,
                                                 subtitle: station.subtitle ?? "", color: placeholderHex(for: station.name))
        activity = try? Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: nil), pushType: nil)
        lastState = state
    }

    func end() {
        guard let activity else { return }
        self.activity = nil
        lastState = nil
        nonisolated(unsafe) let handle = activity
        Task { await handle.end(nil, dismissalPolicy: .immediate) }
    }
}
#endif
