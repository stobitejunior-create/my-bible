// The look of the app: a plain, neutral page, clean cards on it, and real glass only for what floats (Apple's Liquid Glass
// on iOS 26 and later, a frosted blur before that). Glass takes its colour from what is behind it, so nothing here is tinted.

import SwiftUI

extension Palette {
    /// List rows and cards.
    var pane: Color { dark ? .white.opacity(0.06) : warm ? .white.opacity(0.6) : .white }
    /// The hairline round a card.
    var edge: Color { dark ? .white.opacity(0.07) : ink.opacity(0.07) }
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
