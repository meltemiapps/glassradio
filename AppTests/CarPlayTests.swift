#if os(iOS)
import CarPlay
import Testing
import RadioBrowserKit
@testable import GlassRadio

/// The CarPlay lists, driven the way the car drives them: fill the templates, then press rows.
@Suite("CarPlay", .serialized)
@MainActor
struct CarPlayTests {
    private func rows(_ template: CPListTemplate) -> [CPListItem] {
        template.sections.flatMap(\.items).compactMap { $0 as? CPListItem }
    }

    @Test func listsFavouritesAndPlaysTheOnePressed() async throws {
        let model = AppModel.preview()
        let car = CarPlaySceneDelegate()
        car.reload()
        let saved = model.library.favourites().compactMap(\.station)
        #expect(!saved.isEmpty)
        #expect(rows(car.favourites).map(\.text) == saved.prefix(CPListTemplate.maximumItemCount).map(\.name))

        let row = try #require(rows(car.favourites).last)
        let handler = try #require(row.handler)
        await withCheckedContinuation { done in handler(row) { done.resume() } }
        #expect(model.player.station?.name == row.text)

        car.reload()
        #expect(rows(car.favourites).filter(\.isPlaying).map(\.text) == [row.text])
        #expect(rows(car.recents).contains { $0.text == row.text })
        model.player.stop()
    }

    @Test func removedFavouriteLeavesTheList() throws {
        let model = AppModel.preview()
        let car = CarPlaySceneDelegate()
        car.reload()
        let before = rows(car.favourites).count
        let first = try #require(model.library.favourites().first?.station)
        _ = model.library.toggleFavourite(first)
        car.reload()
        #expect(rows(car.favourites).count == before - 1)
    }

    @Test func wideLogoIsFittedToASquare() {
        let wide = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 100)).image { _ in }
        let fitted = CarPlaySceneDelegate.fitted(wide)
        #expect(fitted.size.width == fitted.size.height)
        #expect(fitted.size.width <= CPListItem.maximumImageSize.width)
    }

    @Test func infoPlistDeclaresTheCarPlayScene() throws {
        let manifest = try #require(Bundle.main.object(forInfoDictionaryKey: "UIApplicationSceneManifest") as? [String: Any])
        let scenes = try #require(manifest["UISceneConfigurations"] as? [String: Any])
        let car = try #require((scenes["CPTemplateApplicationSceneSessionRoleApplication"] as? [[String: Any]])?.first)
        let name = try #require(car["UISceneDelegateClassName"] as? String)
        #expect(NSClassFromString(name) is CarPlaySceneDelegate.Type)
    }
}
#endif
