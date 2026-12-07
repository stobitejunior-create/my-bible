// Long-press a word: a small pop-up offers Strong's (when the word has a number) and Highlight. Highlight shows handles
// you drag to take in more words, like Tecarta. Tapping a verse still opens the verse bar.
// The words are drawn by WordRenderer, which also notes where each word is so presses and handles can find them.

import SwiftUI
import UIKit

struct WordTag: TextAttribute { let i: Int }

/// Where each word was drawn (in the verse text's own space). Filled in while drawing; not observed.
final class WordBox { var rects: [Int: CGRect] = [:] }

struct WordRenderer: TextRenderer {
    let box: WordBox
    let fills: [Int: Color]
    let sel: ClosedRange<Int>?
    let selColor: Color
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        var rects: [Int: CGRect] = [:]
        for line in layout { for run in line { if let t = run[WordTag.self] { let r = run.typographicBounds.rect; rects[t.i] = rects[t.i].map { $0.union(r) } ?? r } } }
        box.rects = rects
        // word highlights, joined across the spaces between words of the same colour on the same line
        func paint(_ idx: [Int], _ col: Color) {
            var run: CGRect? = nil, last = -10
            func flush() { if let r = run { ctx.fill(Path(roundedRect: r.insetBy(dx: -2.5, dy: -0.5), cornerRadius: 4), with: .color(col)) }; run = nil }
            for i in idx.sorted() {
                guard let r = rects[i] else { continue }
                if let cur = run, i == last + 1, abs(cur.midY - r.midY) < 2 { run = cur.union(r) } else { flush(); run = r }
                last = i
            }
            flush()
        }
        var byColor: [String: (Color, [Int])] = [:]
        for (i, c) in fills { let k = "\(c)"; byColor[k, default: (c, [])].1.append(i) }
        for (_, v) in byColor { paint(v.1, v.0) }
        if let sel { paint(Array(sel), selColor) }
        for line in layout { ctx.draw(line) }
    }
}

extension VerseText {
    /// The verse's styled text with each word tagged, so the renderer can find it.
    static func wordText(_ a: AttributedString) -> Text {
        let s = String(a.characters), ws = words(s)
        var out = Text(""), pos = 0
        func piece(_ from: Int, _ to: Int) -> AttributedString {
            let i = a.characters.index(a.startIndex, offsetBy: from), j = a.characters.index(a.startIndex, offsetBy: to)
            return AttributedString(a[i..<j])
        }
        for (k, r) in ws.enumerated() {
            let lo = s.distance(from: s.startIndex, to: r.lowerBound), hi = s.distance(from: s.startIndex, to: r.upperBound)
            if lo > pos { out = out + Text(piece(pos, lo)) }
            out = out + Text(piece(lo, hi)).customAttribute(WordTag(i: k))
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
    /// The word nearest a point, from where the words were drawn.
    static func nearest(_ p: CGPoint, _ rects: [Int: CGRect]) -> Int? {
        rects.min { a, b in score(p, a.value) < score(p, b.value) }?.key
    }
    private static func score(_ p: CGPoint, _ r: CGRect) -> CGFloat {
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

struct WordSel: Equatable { var v: Int; var lo: Int; var hi: Int }
struct WordSpot: Equatable { var v: Int; var w: Int }

/// The bar under picked words: colours, take the colour off, copy, done.
struct WordBar: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let sel: WordSel; let close: () -> Void
    var body: some View {
        let text = VerseText.shown(Bible.verse(m.version, m.book, m.chapter, sel.v)), ws = VerseText.words(text)
        let picked = ws.indices.contains(sel.lo) && ws.indices.contains(sel.hi) ? String(text[ws[sel.lo].lowerBound..<ws[sel.hi].upperBound]) : ""
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("“\(picked)”").font(.system(size: 13, weight: .medium)).foregroundStyle(p.muted).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button { UIPasteboard.general.string = picked } label: { Image(systemName: "doc.on.doc").font(.system(size: 14)).frame(width: 34, height: 30) }
                Button(action: close) { Text("Done").font(.system(size: 14, weight: .semibold)).padding(.horizontal, 14).frame(height: 30).background(Capsule().fill(p.accent)).foregroundStyle(.white) }
            }.foregroundStyle(p.ink)
            Text("Drag the handles to take in more words").font(.system(size: 11.5)).foregroundStyle(p.faint)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 10) {
                ForEach(Highlights.all) { h in
                    Button { m.colorWords(m.book, m.chapter, sel.v, Set(sel.lo...sel.hi), h.id); close() } label: { Circle().fill(h.swatch).frame(width: 32, height: 32) }.accessibilityLabel(h.name)
                }
                Button { m.colorWords(m.book, m.chapter, sel.v, Set(sel.lo...sel.hi), ""); close() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.muted).frame(width: 32, height: 32).background(Circle().fill(p.ink.opacity(0.07)))
                }.accessibilityLabel("Take the highlight off these words")
            }
        }
        .padding(16).frame(maxWidth: 420)
        .background(RoundedRectangle(cornerRadius: 24).fill(p.card).shadow(color: .black.opacity(p.dark ? 0.45 : 0.16), radius: 20, y: 8))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }
}
