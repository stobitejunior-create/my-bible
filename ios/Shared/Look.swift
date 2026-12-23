// How verses look: the fonts, and the coloured backgrounds of the full-screen verses, verse pictures and verse widget.

import SwiftUI

enum Backs {
    private static func hex(_ x: UInt32) -> Color { Color(.sRGB, red: Double(x >> 16 & 255) / 255, green: Double(x >> 8 & 255) / 255, blue: Double(x & 255) / 255) }
    static let all: [(name: String, colors: [Color], ink: Color)] = [
        ("Dawn", [hex(0xf6d5b8), hex(0xe8a0a0), hex(0x8b6fae)], .white),
        ("Night", [hex(0x0f2027), hex(0x203a43), hex(0x2c5364)], .white),
        ("Sea", [hex(0x2b5876), hex(0x4e4376)], .white),
        ("Olive", [hex(0x556b2f), hex(0x8f9d5a)], .white),
        ("Paper", [hex(0xf7f1e3), hex(0xeadfc6)], hex(0x3b3024)),
        ("Ink", [hex(0x111111), hex(0x2a2a2a)], hex(0xf2f2f2)),
        ("Sky", [hex(0x89c2f5), hex(0x4a7fd4)], .white),
        ("Rose", [hex(0xffdde1), hex(0xee9ca7)], hex(0x4a2030)),
    ]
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
