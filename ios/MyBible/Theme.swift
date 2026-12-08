// Themes (the same set as the Mac app: Light, Dark in soft Discord colours, Sepia, Black, or following the phone),
// reading fonts, and the highlight colours.

import SwiftUI

struct Palette {
    var bg: Color, card: Color, side: Color, ink: Color, muted: Color, faint: Color, line: Color, accent: Color, red: Color, sel: Color
    var dark: Bool

    static func hex(_ h: UInt32, _ a: Double = 1) -> Color { Color(.sRGB, red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, opacity: a) }
    static let light = Palette(bg: hex(0xffffff), card: hex(0xffffff), side: hex(0xf5f5f7), ink: hex(0x1d1d1f), muted: hex(0x6e6e73), faint: hex(0xa1a1a6), line: hex(0x000000, 0.09), accent: hex(0x0071e3), red: hex(0xb3141c), sel: hex(0x0071e3, 0.09), dark: false)
    static let dark = Palette(bg: hex(0x313338), card: hex(0x2b2d31), side: hex(0x2b2d31), ink: hex(0xdbdee1), muted: hex(0x949ba4), faint: hex(0x80848e), line: hex(0xffffff, 0.06), accent: hex(0x7983f5), red: hex(0xf0888b), sel: hex(0x7983f5, 0.12), dark: true)
    static let sepia = Palette(bg: hex(0xf4ecd8), card: hex(0xfaf4e4), side: hex(0xefe4c8), ink: hex(0x3b3024), muted: hex(0x7a6a55), faint: hex(0x8a7a64), line: hex(0x3b3024, 0.13), accent: hex(0x9c5a1e), red: hex(0xa3271c), sel: hex(0x9c5a1e, 0.1), dark: false)
    static let black = Palette(bg: hex(0x000000), card: hex(0x141416), side: hex(0x0c0c0d), ink: hex(0xe5e5e7), muted: hex(0x98989d), faint: hex(0x6c6c70), line: hex(0xffffff, 0.1), accent: hex(0x0a84ff), red: hex(0xff6b6b), sel: hex(0x0a84ff, 0.14), dark: true)

    static func of(_ theme: String, _ scheme: ColorScheme) -> Palette {
        switch theme { case "light": return .light; case "dark": return .dark; case "sepia": return .sepia; case "black": return .black
        default: return scheme == .dark ? .dark : .light }
    }
}

enum Themes {
    static let all: [(id: String, name: String)] = [("auto", "Automatic"), ("light", "Light"), ("dark", "Dark"), ("sepia", "Sepia"), ("black", "Black")]
}

struct HighlightColor: Identifiable { let id: String; let name: String; let swatch: Color; let light: Color; let dark: Color
    func fill(_ p: Palette) -> Color { p.dark ? dark : light }
}
enum Highlights {
    private static func c(_ id: String, _ name: String, _ sw: UInt32, _ l: (UInt32, Double), _ d: (UInt32, Double)) -> HighlightColor {
        HighlightColor(id: id, name: name, swatch: Palette.hex(sw), light: Palette.hex(l.0, l.1), dark: Palette.hex(d.0, d.1))
    }
    static let all: [HighlightColor] = [
        c("y", "Yellow", 0xffd60a, (0xffd60a, 0.32), (0xf0b232, 0.22)),
        c("o", "Orange", 0xff9f0a, (0xff9500, 0.24), (0xf08028, 0.24)),
        c("r", "Red", 0xff453a, (0xff3b30, 0.18), (0xed4245, 0.24)),
        c("p", "Pink", 0xff375f, (0xff375f, 0.16), (0xeb459e, 0.20)),
        c("v", "Purple", 0xaf52de, (0xaf52de, 0.18), (0x9b59b6, 0.26)),
        c("i", "Indigo", 0x5e5ce6, (0x5856d6, 0.18), (0x7289da, 0.26)),
        c("b", "Blue", 0x0a84ff, (0x0a84ff, 0.18), (0x5865f2, 0.26)),
        c("t", "Teal", 0x30b0c7, (0x30b0c7, 0.22), (0x1abc9c, 0.22)),
        c("g", "Green", 0x34c759, (0x34c759, 0.22), (0x23a55a, 0.22)),
        c("n", "Brown", 0xa2845e, (0xa2845e, 0.24), (0xaa825a, 0.26)),
        c("k", "Grey", 0x8e8e93, (0x8e8e93, 0.24), (0x96989d, 0.24)),
    ]
    /// A highlight as it looks on white paper, for a web page: "#ffe9a0".
    static func paper(_ id: String) -> String {
        guard let h = of(id) else { return "transparent" }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(h.light).getRed(&r, green: &g, blue: &b, alpha: &a)
        return "#" + [r, g, b].map { String(format: "%02x", Int(((1 - a + a * min(1, max(0, $0))) * 255).rounded())) }.joined()
    }
    static func of(_ id: String) -> HighlightColor? { all.first { $0.id == id } }
}

enum Fonts {
    static let all: [(id: String, name: String)] = [("newyork", "New York"), ("georgia", "Georgia"), ("palatino", "Palatino"), ("iowan", "Iowan Old Style"),
        ("charter", "Charter"), ("baskerville", "Baskerville"), ("hoefler", "Hoefler Text"), ("sf", "SF Pro"), ("avenir", "Avenir Next")]
    static func font(_ id: String, _ size: CGFloat) -> Font {
        switch id {
        case "newyork": return .system(size: size, design: .serif)
        case "sf": return .system(size: size)
        case "georgia": return .custom("Georgia", size: size)
        case "palatino": return .custom("Palatino", size: size)
        case "iowan": return .custom("Iowan Old Style", size: size)
        case "charter": return .custom("Charter", size: size)
        case "baskerville": return .custom("Baskerville", size: size)
        case "hoefler": return .custom("Hoefler Text", size: size)
        case "avenir": return .custom("Avenir Next", size: size)
        default: return .system(size: size, design: .serif)
        }
    }
    static let spacing: [(id: String, name: String, extra: CGFloat)] = [("compact", "Compact", 0.25), ("normal", "Normal", 0.5), ("relaxed", "Relaxed", 0.8)]
    static func lineSpacing(_ id: String, _ size: CGFloat) -> CGFloat { (spacing.first { $0.id == id }?.extra ?? 0.5) * size }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.light }
extension EnvironmentValues { var palette: Palette { get { self[PaletteKey.self] } set { self[PaletteKey.self] = newValue } } }
