import Foundation
import WidgetKit
import DesignSystem
import StreamKit

/// Keeps the widgets' snapshot file in step with favourites and playback.
enum WidgetBridge {
    @MainActor private static var last: WidgetSnapshot?

    @MainActor
    static func update(model: AppModel) {
        var snapshot = WidgetSnapshot()
        snapshot.favourites = model.library.favourites().prefix(8).map { saved in
            WidgetSnapshot.Item(id: saved.stationID, name: saved.name,
                                subtitle: [saved.state, model.countryName(for: saved.countryCode, fallback: saved.country)].first { !$0.isEmpty } ?? "",
                                color: placeholderHex(for: saved.name))
        }
        if let station = model.player.station {
            snapshot.nowPlaying = WidgetSnapshot.Item(id: station.id, name: station.name, subtitle: station.subtitle ?? "",
                                                      color: placeholderHex(for: station.name))
            snapshot.isPlaying = model.player.state.isActive
            snapshot.trackText = model.player.track?.displayText
        }
        var comparable = snapshot
        comparable.updated = last?.updated ?? snapshot.updated
        guard comparable != last else { return }
        last = snapshot
        // Write off the main thread: file I/O in the App Group container must never hold up launch or playback.
        let toSave = snapshot
        Task.detached(priority: .utility) {
            toSave.save()
            await MainActor.run { WidgetCenter.shared.reloadAllTimelines() }
        }
    }
}
