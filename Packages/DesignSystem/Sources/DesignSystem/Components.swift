import SwiftUI

// All user-visible text is passed in by the app, so every string lives in the app's String Catalog.

/// Row container: a translucent rounded card (never glass), or a hairline row for dense lists.
public struct RowContainer<Content: View>: View {
    var cards: Bool
    @Environment(\.theme) private var theme
    let content: Content

    public init(cards: Bool = true, @ViewBuilder content: () -> Content) {
        self.cards = cards
        self.content = content()
    }

    public var body: some View {
        if cards {
            content
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.rowBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            VStack(spacing: 0) {
                content.padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
                Rectangle().fill(theme.hairline).frame(height: 1)
            }
            .contentShape(Rectangle())
        }
    }
}

/// Station artwork: the station's own icon when it loads, otherwise a stable coloured tile with its initial.
public struct StationArtwork: View {
    let name: String
    let url: URL?
    var size: CGFloat
    var cornerRadius: CGFloat?

    /// Logos load over HTTPS only (App Transport Security exempts audio, not images); http links are upgraded.
    static func secure(_ url: URL?) -> URL? {
        guard let url, url.scheme == "https" || url.scheme == "http" else { return nil }
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.scheme = "https"
        return parts?.url
    }

    public init(name: String, url: URL?, size: CGFloat = 52, cornerRadius: CGFloat? = nil) {
        self.name = name; self.url = url; self.size = size; self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius ?? size * 0.24, style: .continuous)
        ZStack {
            Monogram(name: name, size: size)
            if let url = Self.secure(url) {
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                            .background(Color.white)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

/// The coloured initial tile used when a station has no artwork.
public struct Monogram: View {
    let name: String
    let size: CGFloat
    public init(name: String, size: CGFloat) { self.name = name; self.size = size }
    public var body: some View {
        let initial = name.trimmingCharacters(in: .whitespaces).first(where: { $0.isLetter || $0.isNumber }).map { String($0).uppercased() } ?? "•"
        ZStack {
            LinearGradient(colors: [placeholderColor(for: name), placeholderColor(for: name).opacity(0.7)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: size * 0.62, weight: .light))
                .foregroundStyle(.white.opacity(0.14))
                .offset(x: size * 0.18, y: size * 0.2)
            Text(initial)
                .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
    }
}

/// A red "LIVE" capsule with a softly pulsing dot (still under Reduce Motion).
public struct LiveBadge: View {
    let label: LocalizedStringKey
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    public init(_ label: LocalizedStringKey) { self.label = label }
    public var body: some View {
        HStack(spacing: 5) {
            Circle().fill(theme.live).frame(width: 7, height: 7)
                .opacity(pulse ? 0.35 : 1)
            Text(label).font(.caption2.weight(.heavy)).tracking(0.6)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(theme.live.opacity(0.16), in: Capsule())
        .foregroundStyle(theme.skin == .aegean ? Color.white : theme.live)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

/// A small animated level meter for the playing station. Decorative; still under Reduce Motion or when paused.
public struct LevelMeter: View {
    var isPlaying: Bool
    var bars: Int
    var color: Color?
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(isPlaying: Bool, bars: Int = 4, color: Color? = nil) {
        self.isPlaying = isPlaying; self.bars = bars; self.color = color
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: !isPlaying || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<bars, id: \.self) { i in
                    let phase = sin(t * (3.1 + Double(i) * 1.7) + Double(i)) * 0.5 + 0.5
                    let level = (isPlaying && !reduceMotion) ? 0.25 + 0.75 * phase : (isPlaying ? 0.6 : 0.25)
                    Capsule().fill(color ?? theme.accent)
                        .frame(width: 3)
                        .frame(height: max(3, 16 * level))
                }
            }
            .frame(height: 16, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

/// Play, pause or buffering, with system symbol effects.
public struct PlayStateSymbol: View {
    public enum Kind: Equatable { case play, pause, buffering, stop }
    let kind: Kind
    public init(_ kind: Kind) { self.kind = kind }
    public var body: some View {
        Group {
            switch kind {
            case .buffering:
                Image(systemName: "dot.radiowaves.left.and.right")
                    .symbolEffect(.variableColor.iterative.dimInactiveLayers, options: .repeat(.continuous))
            case .play: Image(systemName: "play.fill")
            case .pause: Image(systemName: "pause.fill")
            case .stop: Image(systemName: "stop.fill")
            }
        }
        .contentTransition(.symbolEffect(.replace))
    }
}

/// Placeholder rows while content loads. Pulses gently (still under Reduce Motion).
public struct SkeletonRows: View {
    var count: Int
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false
    public init(count: Int = 6) { self.count = count }
    public var body: some View {
        VStack(spacing: 10) {
            ForEach(0..<count, id: \.self) { i in
                RowContainer {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.hairline).frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 8) {
                            Capsule().fill(theme.hairline).frame(width: CGFloat(140 + (i * 37) % 90), height: 12)
                            Capsule().fill(theme.hairline).frame(width: CGFloat(90 + (i * 53) % 70), height: 10)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .opacity(dim ? 0.55 : 1)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dim = true }
        }
        .accessibilityHidden(true)
    }
}

/// Empty, error and offline states: a symbol, a short title, one sentence, and one clear action.
public struct StateMessage: View {
    let symbol: String
    let title: Text
    let message: Text?
    let actionTitle: Text?
    let action: (() -> Void)?
    @Environment(\.theme) private var theme

    public init(symbol: String, title: Text, message: Text? = nil, actionTitle: Text? = nil, action: (() -> Void)? = nil) {
        self.symbol = symbol; self.title = title; self.message = message; self.actionTitle = actionTitle; self.action = action
    }

    public var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(theme.accent)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            title.font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            if let message {
                message.font(.body).foregroundStyle(theme.secondaryText).multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(action: action) { actionTitle }
                    .prominentButton()
                    .padding(.top, 4)
            }
        }
        .padding(28)
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Section title used across lists.
public struct SectionTitle: View {
    let text: Text
    var trailing: AnyView?
    @Environment(\.theme) private var theme
    public init(_ text: Text, trailing: AnyView? = nil) { self.text = text; self.trailing = trailing }
    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            text.font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let trailing { trailing }
        }
        .padding(.top, 8)
    }
}

/// A small capsule with a tag or genre name.
public struct TagChip: View {
    let text: String
    var selected: Bool
    @Environment(\.theme) private var theme
    public init(_ text: String, selected: Bool = false) { self.text = text; self.selected = selected }
    public var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .foregroundStyle(selected ? theme.onAccent : theme.primaryText)
            .background(selected ? theme.accent : theme.rowBackground, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.hairline, lineWidth: selected ? 0 : 1))
    }
}

/// Lays out children in rows, wrapping as needed (tags, chips).
public struct FlowLayout: Layout {
    var spacing: CGFloat
    public init(spacing: CGFloat = 8) { self.spacing = spacing }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowHeight)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Segmented choice as a glass pill with a solid selected segment. Each segment is a button with the selected
/// trait, for VoiceOver and UI tests. Long words (Greek, Spanish) get a share of the width in proportion to their
/// length rather than an equal slice (LESSONS.md #5).
public struct PillPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    var identifierPrefix: String
    @Environment(\.theme) private var theme
    @Namespace private var ns

    public init(selection: Binding<Value>, options: [(Value, String)], identifierPrefix: String = "pill") {
        self._selection = selection; self.options = options; self.identifierPrefix = identifierPrefix
    }

    public var body: some View {
        ProportionalHStack(spacing: 2) {
            ForEach(options, id: \.0) { value, title in
                let on = value == selection
                Button { selection = value } label: {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                        .foregroundStyle(on ? (theme.skin == .aegean ? Color(hex: 0x12172B) : .white) : theme.primaryText)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background {
                            if on {
                                Capsule().fill(theme.skin == .aegean ? Color.white.opacity(0.92) : theme.accent)
                                    .matchedGeometryEffect(id: "selected", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("\(identifierPrefix)-\(String(describing: value))")
            }
        }
        .padding(4)
        .controlGlass(in: Capsule(), interactive: false)
        .animation(.snappy, value: selection)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Places its children in a row at their natural widths, sharing spare width equally; when they don't fit, each gets
/// a share in proportion to its natural width.
public struct ProportionalHStack: Layout {
    var spacing: CGFloat
    public init(spacing: CGFloat) { self.spacing = spacing }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let natural = ideals.map(\.width).reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: proposal.width ?? natural, height: ideals.map(\.height).max() ?? 0)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified).width }
        let available = bounds.width - spacing * CGFloat(max(0, subviews.count - 1))
        let total = ideals.reduce(0, +)
        let widths = total <= 0 ? ideals
            : total <= available ? ideals.map { $0 + (available - total) / CGFloat(ideals.count) }
            : ideals.map { $0 * available / total }
        var x = bounds.minX
        for (i, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                          proposal: ProposedViewSize(width: widths[i], height: bounds.height))
            x += widths[i] + spacing
        }
    }
}

/// A coloured rounded-square icon, as used for categories and settings rows.
public struct IconTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat
    public init(symbol: String, color: Color, size: CGFloat = 30) { self.symbol = symbol; self.color = color; self.size = size }
    public var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

#Preview("Components") {
    ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(Text(verbatim: "Popular near you"))
            RowContainer {
                HStack(spacing: 12) {
                    StationArtwork(name: "Kyma 98.4", url: nil)
                    VStack(alignment: .leading) {
                        Text(verbatim: "Kyma 98.4").font(.headline)
                        Text(verbatim: "Athens · AAC 128 kbps").font(.subheadline)
                    }
                    Spacer()
                    LevelMeter(isPlaying: true)
                }
            }
            HStack { LiveBadge("LIVE"); TagChip("jazz"); TagChip("news", selected: true) }
            SkeletonRows(count: 2)
            StateMessage(symbol: "wifi.slash", title: Text(verbatim: "You're offline"),
                         message: Text(verbatim: "Showing the last stations we found."), actionTitle: Text(verbatim: "Try again"), action: {})
        }
        .padding()
    }
    .skinBackdrop()
    .skinned(.aegean)
}

#Preview("Rows and artwork") {
    VStack(spacing: 12) {
        RowContainer { HStack { StationArtwork(name: "Kyma 98.4", url: nil); Text("Kyma 98.4"); Spacer(); LiveBadge("LIVE") } }
        RowContainer(cards: false) { HStack { Monogram(name: "Ñandú", size: 44); Text("Ñandú Estéreo") } }
        HStack { PlayStateSymbol(.play); PlayStateSymbol(.pause); PlayStateSymbol(.buffering); PlayStateSymbol(.stop); LevelMeter(isPlaying: true) }
        IconTile(symbol: "globe", color: .blue)
    }
    .padding()
    .skinned(.aegean)
}

#Preview("States") {
    ScrollView {
        SectionTitle(Text("Popular"))
        SkeletonRows(count: 3)
        StateMessage(symbol: "wifi.slash", title: Text("You're offline"), message: Text("Showing saved stations."),
                     actionTitle: Text("Try again")) {}
        FlowLayout { ForEach(["jazz", "news", "pop", "greek"], id: \.self) { TagChip($0, selected: $0 == "jazz") } }
    }
    .padding()
    .skinned(.light)
}

#Preview("Pickers and layout") {
    @Previewable @State var skin = Skin.aegean
    VStack {
        PillPicker(selection: $skin, options: [(.aegean, "Aegean"), (.light, "Light")])
        ProportionalHStack(spacing: 8) { Color.red; Color.blue }.frame(height: 40)
    }
    .padding()
    .skinned(skin)
}
