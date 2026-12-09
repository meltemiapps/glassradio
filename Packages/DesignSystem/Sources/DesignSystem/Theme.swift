import SwiftUI

/// Two looks, as in Akroasi. Aegean (default): the dark slate-blue backdrop with a teal glow and teal accent.
/// Light: the same layout on a pale sea-glass backdrop.
///
/// Every screen draws the skin's backdrop, so Liquid Glass always has colour to refract (a plain white system
/// background made Akroasi's glass look unstyled; see LESSONS.md #3).
public enum Skin: String, CaseIterable, Identifiable, Sendable {
    case aegean, light
    public var id: String { rawValue }
    public init(stored: String) { self = Skin(rawValue: stored) ?? .aegean }
}

/// The one place colours are defined. Values are Akroasi's shipped palette (DECISIONS.md #2).
public struct Theme: Sendable {
    public var skin: Skin
    public var accent: Color
    /// Text and icons drawn on the accent colour.
    public var onAccent: Color
    public var primaryText: Color
    public var secondaryText: Color
    public var rowBackground: Color
    public var hairline: Color
    /// A solid surface for Reduce Transparency and for sheets.
    public var solidSurface: Color
    public var danger: Color
    public var live: Color

    public var colorScheme: ColorScheme { skin == .aegean ? .dark : .light }

    // Aegean palette, from Akroasi (docs/design/iphone-mockup-tessera-skin.html).
    public static let aegeanGlowTop = Color(hex: 0x2E5A6A)
    public static let aegeanMid = Color(hex: 0x1A2D3C)
    public static let aegeanDeep = Color(hex: 0x0F1A24)
    public static let aegeanSolid = Color(hex: 0x16263A)
    public static let aegeanAccent = Color(hex: 0x5CC8C8)

    // The brief's sapphire tokens, kept for a one-file switch (unused; Akroasi's palette wins, DECISIONS.md #2).
    public static let sapphireCanvasTop = Color(hex: 0x061124)
    public static let sapphireCanvasBottom = Color(hex: 0x0D254C)
    public static let sapphireGlow = Color(hex: 0x163C78)
    public static let sapphireBloom = Color(hex: 0x0A84FF)
    public static let sapphireText = Color(hex: 0xE6F4FF)
    public static let sapphireSecondary = Color(hex: 0xA9C1E8)
    public static let sapphireIce = Color(hex: 0x64D2FF)

    /// - Parameters:
    ///   - highContrast: Increase Contrast is on; secondary text moves closer to primary, hairlines get stronger.
    ///   - solid: Reduce Transparency is on; card fills become opaque.
    public static func of(_ skin: Skin, highContrast: Bool = false, solid: Bool = false) -> Theme {
        switch skin {
        case .aegean:
            // #A6B7C3 on the darkest card colour is about 7:1; the accent #5CC8C8 about 8:1; ink on accent 8.7:1.
            Theme(skin: .aegean, accent: aegeanAccent, onAccent: Color(hex: 0x0F1C26),
                  primaryText: Color(hex: 0xF2F6F8),
                  secondaryText: highContrast ? Color(hex: 0xD6E0E6) : Color(hex: 0xA6B7C3),
                  rowBackground: solid ? Color(hex: 0x223649) : Color.white.opacity(highContrast ? 0.12 : 0.07),
                  hairline: Color.white.opacity(highContrast ? 0.3 : 0.09),
                  solidSurface: aegeanSolid,
                  danger: Color(hex: 0xFF8A80), live: Color(hex: 0xFF6B6B))
        case .light:
            // #0E6E78 on white is about 5.9:1; #4A5C68 about 6.9:1.
            Theme(skin: .light, accent: Color(hex: 0x0E6E78), onAccent: .white,
                  primaryText: Color(hex: 0x0F1C26),
                  secondaryText: highContrast ? Color(hex: 0x26343D) : Color(hex: 0x4A5C68),
                  rowBackground: solid ? .white : Color.white.opacity(highContrast ? 0.95 : 0.72),
                  hairline: Color.black.opacity(highContrast ? 0.3 : 0.1),
                  solidSurface: Color(hex: 0xEEF3F5),
                  danger: Color(hex: 0xB3261E), live: Color(hex: 0xC62828))
        }
    }

    public static let aegean = Theme.of(.aegean)
    public static let light = Theme.of(.light)

    /// Colours offered for user categories. Each reads at 4.5:1 or better with white symbols on top.
    public static let categoryPalette: [UInt32] = [0x0E7C86, 0x2F6FDB, 0x6E4BD8, 0xB0306A, 0xC2410C, 0x2B8A3E, 0x8A5A00, 0x4A5C68]
}

public extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.aegean }
public extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Full-screen backdrop for the current skin: a soft teal glow from the top over deep slate blue. Content scrolls
/// over it; glass stays on controls only. Solid under Reduce Transparency.
public struct SkinBackground: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// Optional colour that bleeds softly from the top (station artwork on Now Playing).
    var tint: Color?

    public init(tint: Color? = nil) { self.tint = tint }

    public var body: some View {
        switch theme.skin {
        case .aegean:
            if reduceTransparency {
                Theme.aegeanSolid
            } else {
                ZStack {
                    LinearGradient(colors: [Theme.aegeanMid, Theme.aegeanDeep], startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [(tint ?? Theme.aegeanGlowTop).opacity(tint == nil ? 1 : 0.55), .clear],
                                   center: UnitPoint(x: 0.2, y: 0), startRadius: 0, endRadius: 560)
                }
            }
        case .light:
            if reduceTransparency {
                Color(hex: 0xEEF3F5)
            } else {
                ZStack {
                    LinearGradient(colors: [Color(hex: 0xF4F8F9), Color(hex: 0xE3ECEF)], startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [(tint ?? Color(hex: 0x9ED8DC)).opacity(0.5), .clear],
                                   center: UnitPoint(x: 0.2, y: 0), startRadius: 0, endRadius: 560)
                }
            }
        }
    }
}

/// Applies the skin's theme, accent and colour scheme, adjusted for Increase Contrast and Reduce Transparency.
private struct Skinned: ViewModifier {
    let skin: Skin
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let theme = Theme.of(skin, highContrast: contrast == .increased, solid: reduceTransparency)
        content
            .environment(\.theme, theme)
            .tint(theme.accent)
            .preferredColorScheme(theme.colorScheme)
    }
}

public extension View {
    func skinned(_ skin: Skin) -> some View { modifier(Skinned(skin: skin)) }

    /// The skin's backdrop behind a scrolling screen, form or sheet.
    func skinBackdrop(tint: Color? = nil) -> some View {
        #if os(tvOS)
        background(SkinBackground(tint: tint).ignoresSafeArea())
        #else
        scrollContentBackground(.hidden).background(SkinBackground(tint: tint).ignoresSafeArea())
        #endif
    }

    /// Glass for floating controls only (mini player, transport, pills). The system glass turns solid by itself
    /// when Reduce Transparency is on. Never put glass on glass.
    func controlGlass<S: Shape>(in shape: S, interactive: Bool = true, tint: Color? = nil) -> some View {
        glassEffect(interactive ? .regular.tint(tint).interactive() : .regular.tint(tint), in: shape)
    }

    /// The main action on a screen: a filled accent capsule with `theme.onAccent` text.
    func prominentButton() -> some View { modifier(ProminentButton()) }

    /// A secondary glass button. On macOS the system glass style fills itself with the tint and forces a white
    /// label (unreadable on the teal), so there the app draws the glass itself (LESSONS.md #4).
    func glassButton() -> some View {
        #if os(macOS)
        buttonStyle(MacGlassButtonStyle())
        #else
        buttonStyle(.glass)
        #endif
    }
}

private struct ProminentButton: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View { content.buttonStyle(AccentButtonStyle(theme: theme)) }
}

/// Filled accent capsule with `onAccent` text, at least 44 pt tall.
public struct AccentButtonStyle: ButtonStyle {
    let theme: Theme
    @Environment(\.isEnabled) private var isEnabled
    public init(theme: Theme) { self.theme = theme }
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(theme.onAccent)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(theme.accent.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// Glass capsule with the normal text colour, for macOS (see `glassButton()`).
public struct MacGlassButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .contentShape(Capsule())
            .glassEffect(.regular.interactive(), in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// Deterministic colour for stations without artwork, so placeholders stay stable between launches.
public func placeholderColor(for text: String) -> Color {
    Color(hex: placeholderHex(for: text))
}

public func placeholderHex(for text: String) -> UInt32 {
    let palette = Theme.categoryPalette
    let h = text.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
    return palette[h % palette.count]
}

#Preview("Backgrounds") {
    HStack(spacing: 0) {
        SkinBackground().skinned(.aegean)
        SkinBackground(tint: .pink).skinned(.light)
    }
}
