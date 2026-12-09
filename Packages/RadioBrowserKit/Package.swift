// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "RadioBrowserKit",
    defaultLocalization: "en",
    platforms: [.iOS("26.0"), .macOS("26.0"), .tvOS("26.0")],
    products: [.library(name: "RadioBrowserKit", targets: ["RadioBrowserKit"])],
    targets: [
        // The community Radio Browser directory (https://www.radio-browser.info): models, mirror failover, cache,
        // and locale-aware sorting. Foundation only.
        .target(name: "RadioBrowserKit"),
        .testTarget(name: "RadioBrowserKitTests", dependencies: ["RadioBrowserKit"], resources: [.copy("Fixtures")])
    ],
    swiftLanguageModes: [.v6]
)
