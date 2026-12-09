// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DesignSystem",
    defaultLocalization: "en",
    platforms: [.iOS("26.0"), .macOS("26.0"), .tvOS("26.0")],
    products: [.library(name: "DesignSystem", targets: ["DesignSystem"])],
    targets: [
        // Theme tokens, backdrop, glass controls and shared components. The only place colours are defined.
        .target(name: "DesignSystem")
    ],
    swiftLanguageModes: [.v6]
)
