// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "RecordingKit",
    defaultLocalization: "en",
    platforms: [.iOS("26.0"), .macOS("26.0"), .tvOS("26.0")],
    products: [.library(name: "RecordingKit", targets: ["RecordingKit"])],
    targets: [
        // Cloud recording through AsBroadcast's app API: sign-in with the App Transaction, recordings, weekly
        // repeats, minutes and purchases. Foundation only; StoreKit stays in the app.
        .target(name: "RecordingKit"),
        .testTarget(name: "RecordingKitTests", dependencies: ["RecordingKit"])
    ],
    swiftLanguageModes: [.v6]
)
