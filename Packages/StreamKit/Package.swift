// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "StreamKit",
    defaultLocalization: "en",
    platforms: [.iOS("26.0"), .macOS("26.0"), .tvOS("26.0")],
    products: [.library(name: "StreamKit", targets: ["StreamKit"])],
    targets: [
        // Live radio playback: AVPlayer, ICY metadata, reconnect with backoff, lock screen and remote commands,
        // sleep timer. Apple frameworks only.
        .target(name: "StreamKit"),
        .testTarget(name: "StreamKitTests", dependencies: ["StreamKit"], resources: [.copy("Fixtures")])
    ],
    swiftLanguageModes: [.v6]
)
