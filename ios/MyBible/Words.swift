// Hold a word: its Strong's entry opens (when it has one). Hold and slide, or hold a word without Strong's, to highlight:
// handles let you take in more words, across as many verses as you like. Tapping a verse still opens the verse bar.
// The words are drawn by WordRenderer, which also notes where each word is so presses and handles can find them.

import SwiftUI
import UIKit

struct WordTag: TextAttribute { let i: Int; var v = 0 }      // v = the verse, when several are in one paragraph

/// Where each word was drawn (in the verse text's own space). Filled in while drawing; not observed.
final class WordBox { var rects: [Int: CGRect] = [:]; var frame: CGRect? }

/// Where every verse's text is on the page, so a finger can be followed from one verse into the next. Not observed.
final class WordMap {
    // A verse can be drawn twice for a moment while the page changes, and the old one may report last: keep both until one goes.
    private var all: [Int: [WordBox]] = [:]
    private var places: [Int: (box: WordBox, frame: CGRect)] { all.compactMapValues { l in l.last.flatMap { b in b.frame.map { (b, $0) } } } }
    private func place(_ v: Int) -> (box: WordBox, frame: CGRect)? { all[v]?.last.flatMap { b in b.frame.map { (b, $0) } } }
    func place(_ v: Int, _ box: WordBox, _ f: CGRect) { box.frame = f; back(v, box) }
    /// A verse scrolled back into view in the same place doesn't report its place again, so it keeps the one it had.
    func back(_ v: Int, _ box: WordBox) { if box.frame != nil { all[v, default: []].removeAll { $0 === box }; all[v, default: []].append(box) } }
    func remove(_ v: Int, _ box: WordBox) { all[v]?.removeAll { $0 === box } }
    func frame(_ v: Int) -> CGRect? { place(v)?.frame }
    func rect(_ s: WordSpot) -> CGRect? { place(s.v).flatMap { p in p.box.rects[s.w]?.offsetBy(dx: p.frame.minX, dy: p.frame.minY) } }
    /// The word nearest a point on the page.
    func spot(_ p: CGPoint) -> WordSpot? {
        func gap(_ f: CGRect) -> CGFloat { max(0, f.minY - p.y, p.y - f.maxY) }
        let l = places.filter { !$0.value.box.rects.isEmpty }
        guard let g = l.values.map({ gap($0.frame) }).min() else { return nil }
        // verses of one paragraph share a frame, so compare their words
        return l.filter { gap($0.value.frame) == g }.compactMap { v, x -> (WordSpot, CGFloat)? in
            let q = CGPoint(x: p.x - x.frame.minX, y: p.y - x.frame.minY)
            return VerseText.nearest(q, x.box.rects).map { (WordSpot(v: v, w: $0), VerseText.score(q, x.box.rects[$0]!)) }
        }.min { $0.1 < $1.1 }?.0
    }
}

struct WordRenderer: TextRenderer {
    let box: WordBox
    var whole: Color? = nil        // the verse's own highlight: follows the text line by line
    let fills: [Int: Color]
    let sel: ClosedRange<Int>?
    let selColor: Color
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        var rects: [Int: CGRect] = [:]
        for line in layout { for run in line { if let t = run[WordTag.self] { let r = run.typographicBounds.rect; rects[t.i] = rects[t.i].map { $0.union(r) } ?? r } } }
        box.rects = rects
        if let whole { Self.paint(Array(rects.keys), whole, rects, &ctx) }
        var byColor: [String: (Color, [Int])] = [:]
        for (i, c) in fills { let k = "\(c)"; byColor[k, default: (c, [])].1.append(i) }
        for (_, v) in byColor { Self.paint(v.1, v.0, rects, &ctx) }
        if let sel { Self.paint(Array(sel), selColor, rects, &ctx) }
        for line in layout { ctx.draw(line) }
    }
    /// Colour behind some words, joined across the spaces between neighbours on the same line.
    static func paint(_ idx: [Int], _ col: Color, _ rects: [Int: CGRect], _ ctx: inout GraphicsContext) {
        var run: CGRect? = nil, last = -10
        func flush(_ ctx: inout GraphicsContext) { if let r = run { ctx.fill(Path(roundedRect: r.insetBy(dx: -2.5, dy: -0.5), cornerRadius: 4), with: .color(col)) }; run = nil }
        for i in idx.sorted() {
            guard let r = rects[i] else { continue }
            if let cur = run, i == last + 1, abs(cur.midY - r.midY) < 2 { run = cur.union(r) } else { flush(&ctx); run = r }
            last = i
        }
        flush(&ctx)
    }
}

extension VerseText {
    /// The verse's styled text with each word tagged, so the renderer can find it.
    static func wordText(_ a: AttributedString, verse: Int = 0) -> Text {
        let s = String(a.characters), ws = words(s)
        var out = Text(""), pos = 0
        func piece(_ from: Int, _ to: Int) -> AttributedString {
            let i = a.characters.index(a.startIndex, offsetBy: from), j = a.characters.index(a.startIndex, offsetBy: to)
            return AttributedString(a[i..<j])
        }
        for (k, r) in ws.enumerated() {
            let lo = s.distance(from: s.startIndex, to: r.lowerBound), hi = s.distance(from: s.startIndex, to: r.upperBound)
            if lo > pos { out = out + Text(piece(pos, lo)) }
            out = out + Text(piece(lo, hi)).customAttribute(WordTag(i: k, v: verse))
            pos = hi
        }
        if pos < s.count { out = out + Text(piece(pos, s.count)) }
        return out
    }
    /// The Strong's numbers for each word of the verse as shown (only the last word of each numbered phrase has them).
    static func wordStrongs(_ raw: String) -> [[String]] {
        var text = "", spans: [(Range<Int>, [String])] = []
        for g in groups(raw) {
            let t = g.pieces.filter { !$0.title }.map(\.text).joined()
            if t.isEmpty { continue }
            let a = text.count; text += t; spans.append((a..<text.count, g.ids))
        }
        let lead = text.prefix(while: { $0 == " " }).count
        let shownText = String(text.dropFirst(lead))
        let ws = words(shownText)
        var out = [[String]](repeating: [], count: ws.count)
        let starts = ws.map { shownText.distance(from: shownText.startIndex, to: $0.lowerBound) + lead }
        for (span, ids) in spans where !ids.isEmpty {
            if let k = starts.indices.last(where: { span.contains(starts[$0]) && shownText[ws[$0]].contains(where: { $0.isLetter || $0.isNumber }) }) { out[k] = ids }
        }
        return out
    }
    /// The colour on each word of the verse.
    static func wordColors(_ text: String, _ words: [Range<String.Index>], _ marks: [WordMark]) -> [String?] {
        var out = [String?](repeating: nil, count: words.count)
        for w in marks { if let r = find(text, w.q, w.i) { for (i, x) in words.enumerated() where x.overlaps(r) { out[i] = w.c } } }
        return out
    }
    /// Word highlights from a colour per word: each unbroken run of one colour is one highlight.
    static func wordMarks(_ text: String, _ words: [Range<String.Index>], _ cols: [String?]) -> [WordMark] {
        var out: [WordMark] = [], i = 0
        while i < cols.count {
            guard let col = cols[i] else { i += 1; continue }
            var j = i; while j + 1 < cols.count, cols[j + 1] == col { j += 1 }
            let r = words[i].lowerBound..<words[j].upperBound, q = String(text[r])
            var n = 0, from = text.startIndex
            while let f = text.range(of: q, range: from..<text.endIndex), f.lowerBound < r.lowerBound { n += 1; from = f.upperBound }
            out.append(WordMark(q: q, i: n, c: col)); i = j + 1
        }
        return out
    }
    /// For each word on screen, which word of the whole verse it is. They differ only in "God's words only" (-1 = the "…").
    static func fullIndex(_ raw: String, godOnly: Bool) -> [Int] {
        let text = shown(raw), ws = words(text)
        guard godOnly else { return Array(ws.indices) }
        var god: [Bool] = []
        for p in groups(raw).flatMap(\.pieces) where !p.title { god += Array(repeating: p.god, count: p.text.count) }
        let chars = Array(text), lead = god.count - chars.count
        var kept: [Int] = [], at = 0
        for (k, r) in ws.enumerated() {
            let n = text.distance(from: r.lowerBound, to: r.upperBound)
            while at < chars.count, chars[at].isWhitespace { at += 1 }
            if (at..<at + n).contains(where: { god[safe: $0 + lead] ?? false }) { kept.append(k) }
            at += n
        }
        let st = Style(red: .clear, ink: .clear, faint: .clear, underline: .clear, showRed: false, strongs: false, godOnly: true)
        let seen = String(body(raw, st).characters)
        var next = kept.makeIterator()
        return words(seen).map { seen[$0] == "…" ? -1 : next.next() ?? -1 }
    }
    /// The word nearest a point, from where the words were drawn.
    static func nearest(_ p: CGPoint, _ rects: [Int: CGRect]) -> Int? {
        rects.min { a, b in score(p, a.value) < score(p, b.value) }?.key
    }
    static func score(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(0, r.minX - p.x, p.x - r.maxX), dy = max(0, r.minY - p.y, p.y - r.maxY)
        return dy * 3 + dx
    }
}

extension AppModel {
    /// Colour some words of a verse ("" takes the colour off them). Chapter is 0-based.
    func colorWords(_ b: Int, _ c: Int, _ v: Int, _ idx: Set<Int>, _ color: String) {
        let text = VerseText.shown(Bible.verse(version, b, c, v)), words = VerseText.words(text)
        var cols = VerseText.wordColors(text, words, mark(b, c, v)?.words ?? [])
        for i in idx where i < cols.count { cols[i] = color.isEmpty ? nil : color }
        setMark(b, c + 1, v, words: VerseText.wordMarks(text, words, cols))
    }
    /// The words taken in by a selection in this chapter, verse by verse.
    func picked(_ s: WordSel) -> [(v: Int, idx: [Int])] {
        (s.a.v...s.b.v).compactMap { v in
            let raw = Bible.verse(version, book, chapter, v)
            if godOn && !VerseText.hasGod(raw) { return nil }
            let map = VerseText.fullIndex(raw, godOnly: godOn)
            guard let r = s.range(v, map.count) else { return nil }
            return (v, map[r].filter { $0 >= 0 })
        }
    }
    func pickedText(_ s: WordSel) -> String {
        picked(s).map { p in
            let t = VerseText.shown(Bible.verse(version, book, chapter, p.v)), ws = VerseText.words(t)
            return p.idx.compactMap { i in ws[safe: i].map { String(t[$0]) } }.joined(separator: " ")
        }.joined(separator: " ")
    }
    func colorPicked(_ s: WordSel, _ color: String) { for p in picked(s) { colorWords(book, chapter, p.v, Set(p.idx), color) } }
}

/// A long press that knows where the finger is, and follows it until it lifts.
struct WordPress: UIGestureRecognizerRepresentable {
    let action: (UIGestureRecognizer.State, CGPoint) -> Void
    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer(); g.minimumPressDuration = 0.4; return g
    }
    func handleUIGestureRecognizerAction(_ r: UILongPressGestureRecognizer, context: Context) {
        action(r.state, context.converter.localLocation)
    }
}

/// A word on the page: the verse and the word's place in it.
struct WordSpot: Equatable, Comparable { var v: Int; var w: Int
    static func < (x: WordSpot, y: WordSpot) -> Bool { (x.v, x.w) < (y.v, y.w) }
}
/// The words from `a` to `b` (both included; `b` can be in a later verse).
struct WordSel: Equatable { var a: WordSpot; var b: WordSpot
    /// The part of verse `v`, which has `count` words, that is taken in.
    func range(_ v: Int, _ count: Int) -> ClosedRange<Int>? {
        guard v >= a.v, v <= b.v, count > 0 else { return nil }
        let lo = v == a.v ? a.w : 0, hi = v == b.v ? min(b.w, count - 1) : count - 1
        return lo <= hi ? lo...hi : nil
    }
}

/// The bar under picked words: colours, take the colour off, copy, done.
struct WordBar: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let sel: WordSel; let close: () -> Void
    @State private var copied = false
    var body: some View {
        let picked = m.pickedText(sel)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("“\(picked)”").font(.system(size: 13, weight: .medium)).foregroundStyle(p.muted).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button { Quote(ref: "\(HighlightBar.ref(m.book, m.chapter, Array(sel.a.v...sel.b.v))) (\(m.ver.abbr))", text: picked).copy(); copied = true } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 14)).frame(width: 34, height: 30) }
                Button(action: close) { Text("Done").font(.system(size: 14, weight: .semibold)).padding(.horizontal, 14).frame(height: 30).background(Capsule().fill(p.accent)).foregroundStyle(.white) }
            }.foregroundStyle(p.ink)
            Text("\(HighlightBar.ref(m.book, m.chapter, Array(sel.a.v...sel.b.v))) · drag the handles to take in more").font(.system(size: 11.5)).foregroundStyle(p.faint)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 10) {
                ForEach(Highlights.all) { h in
                    Button { m.colorPicked(sel, h.id); close() } label: { Circle().fill(h.swatch).frame(width: 32, height: 32) }.accessibilityLabel(h.name)
                }
                Button { m.colorPicked(sel, ""); close() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.muted).frame(width: 32, height: 32).background(Circle().fill(p.ink.opacity(0.07)))
                }.accessibilityLabel("Take the highlight off these words")
            }
        }
        .padding(16).frame(maxWidth: 420).onChange(of: sel) { copied = false }
        .glass(p, RoundedRectangle(cornerRadius: 30, style: .continuous), tint: p.card.opacity(0.45))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }
}
