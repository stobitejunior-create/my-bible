// Turns a verse's markup into styled text: italics, red letters, God's words, and a dotted underline on words that
// have a Strong's number. Like most Bible apps, a number that covers a phrase ("only begotten") marks only its last word.

import SwiftUI

struct VersePiece { var text: String; var italic: Bool; var red: Bool; var god: Bool; var title: Bool }
struct VerseGroup { var pieces: [VersePiece]; var ids: [String] }

enum VerseText {
    private static let tok = try! NSRegularExpression(pattern: #"\[\[|\]\]|\[([HG])(\d+)\]|<em>|</em>|[{}«»]|[^\[\]<{}«»]+|[\[\]<]"#)

    static func groups(_ s: String) -> [VerseGroup] {
        var out: [VerseGroup] = [], buf: [VersePiece] = []
        var title = false, em = false, red = false, god = false
        let ns = s as NSString
        let hasWord = { (p: [VersePiece]) in p.contains { $0.text.rangeOfCharacter(from: .alphanumerics) != nil } }
        for m in tok.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let t = ns.substring(with: m.range)
            switch t {
            case "[[", "]]": if !buf.isEmpty { out.append(VerseGroup(pieces: buf, ids: [])); buf = [] }; title = t == "[["
            case "<em>": em = true
            case "</em>": em = false
            case "{": red = true
            case "}": red = false
            case "«": god = true
            case "»": god = false
            default:
                if m.range(at: 1).location != NSNotFound {
                    let id = ns.substring(with: m.range(at: 1)) + ns.substring(with: m.range(at: 2))
                    if hasWord(buf) { out.append(VerseGroup(pieces: buf, ids: [id])); buf = [] }
                    else if var g = out.last, hasWord(g.pieces), !g.ids.contains(id), !(id == "H853" && !g.ids.isEmpty) { g.ids.append(id); out[out.count - 1] = g }
                } else { buf.append(VersePiece(text: t, italic: em, red: red, god: red || god, title: title)) }
            }
        }
        if !buf.isEmpty { out.append(VerseGroup(pieces: buf, ids: [])) }
        return out
    }

    static func plain(_ s: String) -> String {
        groups(s).flatMap { $0.pieces }.filter { !$0.title }.map(\.text).joined().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
    static func title(_ s: String) -> String? {
        let t = groups(s).flatMap { $0.pieces }.filter(\.title).map(\.text).joined().trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : t
    }
    static func hasGod(_ s: String) -> Bool { s.contains("{") || s.contains("«") }

    /// The words that carry Strong's numbers, in order (the last word of each phrase), for the verse view's buttons.
    static func strongsWords(_ s: String) -> [(word: String, ids: [String])] {
        groups(s).filter { !$0.ids.isEmpty && !($0.pieces.first?.title ?? false) }.compactMap { g in
            let words = g.pieces.map(\.text).joined().components(separatedBy: .whitespaces).map { $0.trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }
            return words.last.map { ($0, g.ids) }
        }
    }

    struct Style: Hashable { var red: Color; var ink: Color; var faint: Color; var underline: Color; var showRed: Bool; var strongs: Bool; var godOnly: Bool }

    /// The verse body (titles left out) as styled text.
    static func body(_ s: String, _ st: Style) -> AttributedString {
        var out = AttributedString()
        var skipped = false, any = false
        for g in groups(s) {
            var pieces = g.pieces.filter { !$0.title }
            if pieces.isEmpty { continue }
            if st.godOnly {
                var kept: [VersePiece] = []
                for p in pieces {
                    if !p.god { if any && !p.text.trimmingCharacters(in: .whitespaces).isEmpty { skipped = true }; continue }
                    var q = p
                    if !any || skipped { q.text = String(q.text.drop(while: { $0 == " " })) }
                    if skipped { var gap = AttributedString("… "); gap.foregroundColor = st.faint; out += gap; skipped = false }
                    any = true; kept.append(q)
                }
                pieces = kept
                if pieces.isEmpty { continue }
            }
            // the Strong's underline goes on the last word only
            var markFrom = -1, markEnd = -1   // the marked word's span in the group's joined text
            if st.strongs && !g.ids.isEmpty {
                let joined = pieces.map(\.text).joined()
                let trimmed = joined.replacingOccurrences(of: #"[\s,.;:!?)”’"\]—–-]+$"#, with: "", options: .regularExpression)
                if let r = trimmed.range(of: #"\S+$"#, options: .regularExpression) { markFrom = trimmed.distance(from: trimmed.startIndex, to: r.lowerBound); markEnd = trimmed.count }
            }
            var pos = 0
            for p in pieces {
                let chars = Array(p.text)
                var i = 0
                while i < chars.count {
                    // split a piece at the marked word's edges
                    let inMark = markFrom >= 0 && pos + i >= markFrom && pos + i < markEnd
                    var j = i
                    while j < chars.count, (markFrom >= 0 && pos + j >= markFrom && pos + j < markEnd) == inMark { j += 1 }
                    var a = AttributedString(String(chars[i..<j]))
                    if p.italic { a.inlinePresentationIntent = .emphasized }
                    if st.showRed && p.red { a.foregroundColor = st.red }
                    if inMark { a.underlineStyle = Text.LineStyle(pattern: .dot, color: st.underline) }
                    out += a
                    i = j
                }
                pos += chars.count
            }
        }
        var s = out
        // trim leading/trailing spaces
        while let f = s.characters.first, f == " " { s.removeSubrange(s.startIndex..<s.index(afterCharacter: s.startIndex)) }
        return s
    }

    // MARK: highlighted words
    /// The verse as it reads on screen (no titles, no markup); word highlights are found in this.
    static func shown(_ raw: String) -> String {
        String(body(raw, Style(red: .clear, ink: .clear, faint: .clear, underline: .clear, showRed: false, strongs: false, godOnly: false)).characters)
    }
    /// Where the `i`th copy of `q` is in `s`.
    static func find(_ s: String, _ q: String, _ i: Int) -> Range<String.Index>? {
        guard !q.isEmpty else { return nil }
        var from = s.startIndex, n = 0
        while let r = s.range(of: q, range: from..<s.endIndex) { if n == i { return r }; n += 1; from = r.upperBound }
        return nil
    }
    /// Words (runs of non-spaces) and where they are, for picking words to highlight.
    static func words(_ s: String) -> [Range<String.Index>] {
        var out: [Range<String.Index>] = [], i = s.startIndex
        while i < s.endIndex {
            while i < s.endIndex, s[i].isWhitespace { i = s.index(after: i) }
            let a = i
            while i < s.endIndex, !s[i].isWhitespace { i = s.index(after: i) }
            if a < i { out.append(a..<i) }
        }
        return out
    }
    /// Paint word highlights onto styled verse text.
    static func paint(_ a: AttributedString, _ words: [WordMark], _ color: (String) -> Color?) -> AttributedString {
        guard !words.isEmpty else { return a }
        var a = a; let s = String(a.characters)
        for w in words {
            guard let r = find(s, w.q, w.i), let col = color(w.c) else { continue }
            let lo = s.distance(from: s.startIndex, to: r.lowerBound), n = s.distance(from: r.lowerBound, to: r.upperBound)
            let start = a.characters.index(a.startIndex, offsetBy: lo), end = a.characters.index(start, offsetBy: n)
            a[start..<end].backgroundColor = col
        }
        return a
    }
}
