// The look of the app: a plain, neutral page with white frosted glass on it. Each shape has a thin outline, a soft shadow and,
// where it stands for something, a faint blur of that thing's own colour inside it. The page itself is never tinted.
// What floats is real glass (Apple's Liquid Glass on iOS 26 and later, a frosted blur before that).

import SwiftUI

extension Palette {
    /// List rows and cards.
    var pane: Color { dark ? .white.opacity(0.06) : warm ? .white.opacity(0.6) : .white }
    /// The hairline round a card.
    var edge: Color { dark ? .white.opacity(0.11) : ink.opacity(0.09) }
    /// The light caught just inside that line, brightest at the top.
    var rim: LinearGradient { LinearGradient(colors: [.white.opacity(dark ? 0.14 : 1), .white.opacity(dark ? 0.02 : 0.5)], startPoint: .top, endPoint: .bottom) }
    var warm: Bool { !dark && accent == Palette.sepia.accent }
}

/// The plain page behind everything. `quiet` is the paper you read on.
struct GlassBack: View {
    @Environment(\.palette) private var p
    var quiet = false
    var body: some View { (quiet ? p.bg : p.side).ignoresSafeArea().accessibilityHidden(true) }
}

extension View {
    /// Real glass, for what floats over the page. `tint` colours it; `touch` makes it react to a finger.
    @ViewBuilder func glass(_ p: Palette, _ shape: some InsettableShape = Capsule(), tint: Color? = nil, touch: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(tint ?? (p.dark ? nil : p.card.opacity(0.55))).interactive(touch), in: shape)
                .overlay { shape.strokeBorder(p.edge, lineWidth: 0.7).allowsHitTesting(false) }
        }
        else {
            background { shape.fill(tint ?? p.card.opacity(0.35)) }.background { shape.fill(.ultraThinMaterial) }
                .overlay { shape.strokeBorder(p.edge, lineWidth: 0.8).allowsHitTesting(false) }
                .shadow(color: .black.opacity(p.dark ? 0.35 : 0.1), radius: 14, y: 5)
        }
    }
    /// A pane of white frosted glass that sits on the page: cards, tiles and chips. `glow` is the colour of what it holds,
    /// blurred into two of its corners.
    func pane(_ p: Palette, _ shape: some InsettableShape, on: Bool = false, glow: [Color] = []) -> some View {
        background {
            shape.fill(p.pane)
                .shadow(color: .black.opacity(p.dark ? 0.22 : 0.055), radius: 12, y: 6).shadow(color: .black.opacity(p.dark ? 0.12 : 0.035), radius: 1.5, y: 1)
                .overlay { if !glow.isEmpty { Glow(colors: glow, k: p.dark ? 0.2 : 0.17).clipShape(shape) } }
                .overlay { if on { shape.fill(p.accent.opacity(p.dark ? 0.24 : 0.12)) } }
        }
        .overlay {
            ZStack { shape.inset(by: 0.8).strokeBorder(p.rim, lineWidth: 1); shape.strokeBorder(on ? p.accent.opacity(0.55) : p.edge, lineWidth: 0.8) }.allowsHitTesting(false)
        }
    }
}

/// Soft colour in the bottom left and top right corners. Drawn as fades, which look like a blur and cost nothing to scroll.
struct Glow: View {
    let colors: [Color]; var k = 0.17
    var body: some View {
        GeometryReader { g in
            let soft = g.size.width > 260 || g.size.height < 60, k = soft ? k * 0.42 : k      // fainter on long lists and small chips
            let r = min(soft ? 170 : 230, max(70, max(g.size.width, g.size.height) * 0.75)), a = colors[0], b = colors[colors.count - 1]
            ZStack { fade(a, UnitPoint(x: 0.04, y: 1), r, k); fade(b, UnitPoint(x: 0.98, y: 0), r, k) }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
    private func fade(_ c: Color, _ at: UnitPoint, _ r: CGFloat, _ k: Double) -> some View {
        RadialGradient(stops: [.init(color: c.opacity(k), location: 0), .init(color: c.opacity(k * 0.55), location: 0.4), .init(color: c.opacity(k * 0.15), location: 0.75), .init(color: c.opacity(0), location: 1)], center: at, startRadius: 0, endRadius: r)
    }
}
