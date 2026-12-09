// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Persistence",
    defaultLocalization: "en",
    platforms: [.iOS("26.0"), .macOS("26.0"), .tvOS("26.0")],
    products: [.library(name: "Persistence", targets: ["Persistence"])],
    dependencies: [.package(path: "../RadioBrowserKit")],
    targets: [
        // SwiftData models for everything the listener keeps: favourites, categories, recently played, station
        // profiles, people, schedules and alarms. On device; optional sync through the user's private CloudKit
        // database, off by default.
        .target(name: "Persistence", dependencies: ["RadioBrowserKit"]),
        .testTarget(name: "PersistenceTests", dependencies: ["Persistence", "RadioBrowserKit"])
    ],
    swiftLanguageModes: [.v6]
)
