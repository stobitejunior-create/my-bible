// Copying a verse: the reference on the first line, the words under it. Apple Notes gets it as a real block quote, other apps
// that take formatting get a quote too, and everything else gets the plain words.

import UIKit
import UniformTypeIdentifiers

struct Quote {
    let ref: String, text: String
    var plain: String { ref + "\n" + text }
    func copy() {
        var item: [String: Any] = [UTType.utf8PlainText.identifier: plain]
        if let d = html.data(using: .utf8) { item[UTType.html.identifier] = d }
        if let d = notes { item["com.apple.notes.richtext"] = d }
        UIPasteboard.general.items = [item]
    }
    private var html: String {
        func e(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        return "<meta charset=\"utf-8\"><blockquote>\(e(ref))<br>\(e(text))</blockquote>"
    }
    // MARK: Apple Notes
    /// What Notes itself puts on the clipboard: the text, then each paragraph's length and style (here, "block quote").
    var notes: Data? {
        let lines = [ref + "\n", text]
        var d = Self.field(2, Data(lines.joined().utf8))
        for l in lines {
            let id = withUnsafeBytes(of: UUID().uuid) { Data($0) }
            let style = Self.number(2, 4) + Self.number(8, 1) + Self.field(9, id)        // natural alignment, quote level 1
            d += Self.field(5, Self.number(1, l.utf16.count) + Self.field(2, style))
        }
        let a = NSKeyedArchiver(requiringSecureCoding: true)
        a.setClassName("ICNotePasteboardData", for: NotesClip.self)
        a.encode(NotesClip(d), forKey: NSKeyedArchiveRootObjectKey)
        a.finishEncoding(); return a.encodedData
    }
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
