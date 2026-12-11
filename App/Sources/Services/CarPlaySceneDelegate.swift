#if os(iOS)
import CarPlay
import UIKit
import RadioBrowserKit

/// CarPlay: Favourites and Recently Played as lists, and the system Now Playing screen.
///
/// CarPlay only shows the app once Apple grants the `com.apple.developer.carplay-audio` entitlement (NEEDS_HUMAN.md).
/// Until then this scene is declared but never connected on a real car; the Debug simulator build carries the
/// entitlement so the templates can be tried in the CarPlay simulator window.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    let favourites = CPListTemplate(title: String(localized: "Favourites"), sections: [])
    let recents = CPListTemplate(title: String(localized: "Recently Played"), sections: [])
    private var refreshTask: Task<Void, Never>?

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        favourites.tabImage = UIImage(systemName: "heart.fill")
        recents.tabImage = UIImage(systemName: "clock")
        favourites.emptyViewTitleVariants = [String(localized: "No favourites yet")]
        favourites.emptyViewSubtitleVariants = [String(localized: "Save stations on your iPhone and they appear here.")]
        recents.emptyViewTitleVariants = [String(localized: "Nothing played yet")]
        let tabs = CPTabBarTemplate(templates: [favourites, recents])
        interfaceController.setRootTemplate(tabs, animated: false, completion: nil)
        reload()
        // The library and player change on the phone too; refresh the lists while CarPlay is connected.
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                // Started from the car, the app may still be loading its library: look again quickly until it is there.
                try? await Task.sleep(for: AppModelProvider.model == nil ? .milliseconds(300) : .seconds(5))
                self?.reload()
            }
        }
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        refreshTask?.cancel()
        refreshTask = nil
        self.interfaceController = nil
    }

    private var lastSignature = ""

    func reload() {
        guard let model = AppModelProvider.model else { return }
        // Cars limit how long a list may be; anything past the limit is dropped by the system without notice.
        let limit = CPListTemplate.maximumItemCount
        let saved = Array(model.library.favourites().compactMap(\.station).prefix(limit))
        let recent = model.library.recents(limit: min(12, limit))
        let playingID = model.player.station?.id ?? ""
        let signature = (saved.map(\.id) + ["|"] + recent.map(\.id) + [playingID]).joined(separator: ",")
        guard signature != lastSignature else { return }
        lastSignature = signature
        favourites.updateSections([CPListSection(items: saved.map { item(for: $0, playingID: playingID) })])
        recents.updateSections([CPListSection(items: recent.map { item(for: $0, playingID: playingID) })])
    }

    private func item(for station: Station, playingID: String) -> CPListItem {
        let item = CPListItem(text: station.name, detailText: placeText(station),
                              image: UIImage(systemName: "dot.radiowaves.left.and.right"))
        item.isPlaying = station.id == playingID
        item.playingIndicatorLocation = .trailing
        item.handler = { [weak self] _, completion in
            AppModelProvider.model?.play(station)
            self?.showNowPlaying()
            completion()
        }
        if let url = station.faviconURL {
            Task {
                if let data = await ArtworkCache.shared.data(for: url), let image = UIImage(data: data) {
                    item.setImage(Self.fitted(image))
                }
            }
        }
        return item
    }

    /// Station logos come in any size and shape: scale them to the car's row size, centred in a square.
    static func fitted(_ image: UIImage) -> UIImage {
        let side = min(CPListItem.maximumImageSize.width, CPListItem.maximumImageSize.height)
        guard side > 0, image.size.width > 0, image.size.height > 0 else { return image }
        let scale = min(side / image.size.width, side / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
    }

    private func placeText(_ station: Station) -> String {
        let country = AppModelProvider.model?.countryName(for: station.countryCode, fallback: station.country) ?? station.country
        return [station.state, country].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func showNowPlaying() {
        guard let interfaceController else { return }
        let nowPlaying = CPNowPlayingTemplate.shared
        if interfaceController.topTemplate !== nowPlaying {
            interfaceController.pushTemplate(nowPlaying, animated: true, completion: nil)
        }
    }
}
#endif
