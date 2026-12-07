// The glass look: soft colour behind every page, see-through panes on it, and real glass for anything that floats
// (Apple's Liquid Glass on iOS 26 and later, a frosted blur before that). Colours follow the reading theme.

import SwiftUI

extension Palette {
    /// A see-through pane: list rows and cards.
    var pane: Color { dark ? .white.opacity(0.075) : .white.opacity(0.6) }
    /// The light caught along a pane's edge.
    var edge: LinearGradient { LinearGradient(colors: [.white.opacity(dark ? 0.24 : 0.95), .white.opacity(dark ? 0.04 : 0.25), .white.opacity(dark ? 0.12 : 0.6)], startPoint: .topLeading, endPoint: .bottomTrailing) }
    var warm: Bool { !dark && accent == Palette.sepia.accent }
}

/// The soft colour behind a page. `quiet` keeps it faint, for reading.
struct GlassBack: View {
    @Environment(\.palette) private var p
    var quiet = false
    var body: some View {
        let k = (quiet ? 0.3 : 1) * (p.dark ? 0.3 : 0.26)
        let c: [Color] = p.warm ? [Palette.hex(0xe2a45c), Palette.hex(0xd9805f), Palette.hex(0xc9b458)] : [p.accent, Palette.hex(0xa66bf0), Palette.hex(0x2fb9c9)]
        GeometryReader { g in
            let r = max(g.size.width, g.size.height)
            ZStack {
                quiet ? p.bg : p.side
                glow(c[0].opacity(k), UnitPoint(x: 0.05, y: 0.02), r * 0.62)
                glow(c[1].opacity(k * 0.9), UnitPoint(x: 1.05, y: 0.36), r * 0.58)
                glow(c[2].opacity(k * 0.9), UnitPoint(x: 0.1, y: 0.98), r * 0.6)
            }
        }.ignoresSafeArea().accessibilityHidden(true)
    }
    private func glow(_ c: Color, _ at: UnitPoint, _ r: CGFloat) -> some View { RadialGradient(colors: [c, c.opacity(0)], center: at, startRadius: 0, endRadius: r) }
}

extension View {
    /// Real glass, for what floats over the page. `tint` colours it; `touch` makes it react to a finger.
    @ViewBuilder func glass(_ p: Palette, _ shape: some InsettableShape = Capsule(), tint: Color? = nil, touch: Bool = false) -> some View {
        if #available(iOS 26.0, *) { glassEffect(.regular.tint(tint).interactive(touch), in: shape) }
        else {
            background { shape.fill(tint ?? p.card.opacity(0.35)) }.background { shape.fill(.ultraThinMaterial) }
                .overlay { shape.strokeBorder(p.edge, lineWidth: 0.8).allowsHitTesting(false) }
                .shadow(color: .black.opacity(p.dark ? 0.35 : 0.1), radius: 14, y: 5)
        }
    }
    /// A see-through pane that sits on the page: cards and chips.
    func pane(_ p: Palette, _ shape: some InsettableShape, on: Bool = false) -> some View {
        background { shape.fill(on ? p.accent.opacity(p.dark ? 0.24 : 0.14) : p.pane) }
            .overlay { shape.strokeBorder(on ? AnyShapeStyle(p.accent.opacity(0.7)) : AnyShapeStyle(p.edge), lineWidth: 0.8).allowsHitTesting(false) }
    }
}
