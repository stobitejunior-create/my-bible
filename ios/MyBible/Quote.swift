// Copying a verse: the reference in bold on the first line, the words under it, with whatever you highlighted in bold and in
// its colour. Apple Notes gets it as a real block quote with Notes' own highlights, other apps that take formatting get a
// quote too, and everything else gets the plain words.

import UIKit
import UniformTypeIdentifiers

struct Quote {
    struct Part: Equatable { var text: String; let color: String }        // "" = not highlighted
    let ref: String, parts: [Part]
    var text: String { parts.map(\.text).joined() }
    /// Words with the colour on each. Neighbours in one colour join up, and a space is only coloured inside a highlight.
    init(ref: String, words: [(text: String, color: String)]) {
        var out: [Part] = []
        func add(_ t: String, _ c: String) { if let l = out.last, l.color == c { out[out.count - 1].text += t } else { out.append(Part(text: t, color: c)) } }
        for (i, w) in words.enumerated() {
            if i > 0 { add(" ", words[i - 1].color == w.color ? w.color : "") }
            add(w.text, w.color)
        }
        self.ref = ref; parts = out
    }
    var plain: String { ref + "\n" + text }
    func copy() {
        // In order, best first: apps take the first kind they know. (A dictionary of items has no fixed order, so Notes sometimes
        // took the web page and lost the block quote.)
        let kinds = [("com.apple.notes.richtext", notes), (UTType.html.identifier, Data(html.utf8)), (UTType.utf8PlainText.identifier, Data(plain.utf8))]
        let item = NSItemProvider()
        for (type, data) in kinds { if let data { item.registerDataRepresentation(forTypeIdentifier: type, visibility: .all) { done in done(data, nil); return nil } } }
        UIPasteboard.general.setItemProviders([item], localOnly: false, expirationDate: nil)
    }
    private var html: String {
        func e(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        return "<meta charset=\"utf-8\"><blockquote><b>\(e(ref))</b><br>\(parts.map { $0.color.isEmpty ? e($0.text) : "<b style=\"background-color:\(Highlights.paper($0.color))\">\(e($0.text))</b>" }.joined())</blockquote>"
    }
    // MARK: Apple Notes
    /// What Notes itself puts on the clipboard: the text, then the length and style of each run (here, "block quote", bold, and a highlight).
    var notes: Data? {
        func style() -> Data { Self.number(2, 4) + Self.number(8, 1) + Self.field(9, withUnsafeBytes(of: UUID().uuid) { Data($0) }) }     // natural alignment, quote level 1
        var d = Self.field(2, Data(plain.utf8))
        func run(_ t: String, _ style: Data, bold: Bool, ink: Int = 0) {
            d += Self.field(5, Self.number(1, t.utf16.count) + Self.field(2, style) + (bold ? Self.number(5, 1) : Data()) + (ink > 0 ? Self.number(14, ink) : Data()))
        }
        run(ref + "\n", style(), bold: true)
        let body = style()
        for x in parts { run(x.text, body, bold: !x.color.isEmpty, ink: Self.inks[x.color] ?? 0) }
        let a = NSKeyedArchiver(requiringSecureCoding: true)
        a.setClassName("ICNotePasteboardData", for: NotesClip.self)
        a.encode(NotesClip(d), forKey: NSKeyedArchiveRootObjectKey)
        a.finishEncoding(); return a.encodedData
    }
    /// Notes has five highlights: 1 purple, 2 pink, 3 orange, 4 mint, 5 blue. Each of ours goes to the nearest.
    private static let inks = ["v": 1, "i": 1, "k": 1, "r": 2, "p": 2, "y": 3, "o": 3, "n": 3, "g": 4, "t": 4, "b": 5]
    private static func varint(_ n: Int) -> Data { var n = n, d = Data(); while n > 127 { d.append(UInt8(n & 127) | 128); n >>= 7 }; d.append(UInt8(n)); return d }
    private static func number(_ f: Int, _ n: Int) -> Data { varint(f << 3) + varint(n) }
    private static func field(_ f: Int, _ x: Data) -> Data { varint(f << 3 | 2) + varint(x.count) + x }
}
@objc(BibleNotesClip) final class NotesClip: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool { true }
    let d: Data
    init(_ d: Data) { self.d = d }
    init?(coder: NSCoder) { nil }
    func encode(with c: NSCoder) { c.encode(d as NSData, forKey: "attributedStringData") }
}
