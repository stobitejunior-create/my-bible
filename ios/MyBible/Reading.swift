// Extra ways to read: verses run together as paragraphs, the page scrolling by itself, and finding verses by their words.

import SwiftUI

// MARK: paragraphs
/// One verse inside a paragraph.
struct FlowVerse: Identifiable { let n: Int; let text: Text; var whole: Color?, fills: [Int: Color], sel: ClosedRange<Int>?, picked: Bool, tint: Color?, note: Bool; var id: Int { n } }

struct FlowRow: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let verses: [FlowVerse]; let map: WordMap
    let onPress: (Int, UIGestureRecognizer.State, CGPoint) -> Void, onTap: (Int) -> Void
    @State private var boxes = Boxes()
    final class Boxes { private var b: [Int: WordBox] = [:]; func of(_ n: Int) -> WordBox { if let x = b[n] { return x }; let x = WordBox(); b[n] = x; return x } }
    var body: some View {
        let first = verses.first?.n ?? 1
        Self.join(verses.flatMap { v -> [Text] in
            [Text("\(v.n)\u{00A0}").font(.system(size: max(10, m.fontSize * 0.58), weight: .medium).monospacedDigit()).foregroundColor(v.note ? p.accent : p.faint).baselineOffset(m.fontSize * 0.28).customAttribute(NumberTag(v: v.n)), v.text, Text("  ")]
        })
            .font(Fonts.font(m.font, m.fontSize)).foregroundStyle(p.ink)
            .lineSpacing(Fonts.lineSpacing(m.spacing, m.fontSize))
            .textRenderer(FlowRenderer(verses: verses, box: { boxes.of($0) }, selColor: p.accent.opacity(0.28), dots: p.ink.opacity(0.6))).id(p.ink)
            .gesture(WordPress { onPress(first, $0, $1) })
            .onTapGesture(coordinateSpace: .named("chapter")) { pt in if let s = map.spot(pt) { onTap(s.v) } }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("chapter")) } action: { f in for v in verses { map.place(v.n, boxes.of(v.n), f) } }
            .onAppear { for v in verses { map.back(v.n, boxes.of(v.n)) } }
            .onDisappear { for v in verses { map.remove(v.n, boxes.of(v.n)) } }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, m.fontSize * 0.8)
    }
    /// Joined in halves, so a long paragraph never nests too deep.
    static func join(_ t: [Text]) -> Text { t.count < 2 ? t.first ?? Text("") : join(Array(t[..<(t.count / 2)])) + join(Array(t[(t.count / 2)...])) }
    /// Split a chapter into paragraphs: at the end of a sentence once there are four verses, and never more than eight.
    static func split<T>(_ l: [T], ends: (T) -> Bool, starts: (T) -> Bool) -> [[T]] {
        var out: [[T]] = [], cur: [T] = []
        for x in l {
            if !cur.isEmpty, starts(x) { out.append(cur); cur = [] }
            cur.append(x)
            if cur.count >= 8 || (cur.count >= 4 && ends(x)) { out.append(cur); cur = [] }
        }
        if !cur.isEmpty { if cur.count < 3, let l = out.last, l.count < 7, !starts(cur[0]) { out[out.count - 1] = l + cur } else { out.append(cur) } }
        return out
    }
}
struct NumberTag: TextAttribute { let v: Int }
struct FlowRenderer: TextRenderer {
    let verses: [FlowVerse]; let box: (Int) -> WordBox; let selColor: Color, dots: Color
    var displayPadding: EdgeInsets { EdgeInsets(top: 2, leading: 4, bottom: 6, trailing: 4) }
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        var all: [Int: [Int: CGRect]] = [:]
        for line in layout { for run in line { if let t = run[WordTag.self] { let r = run.typographicBounds.rect; all[t.v, default: [:]][t.i] = all[t.v]?[t.i].map { $0.union(r) } ?? r } } }
        for v in verses {
            let rects = all[v.n] ?? [:]; box(v.n).rects = rects
            if let c = v.tint { WordRenderer.paint(Array(rects.keys), c, rects, &ctx) }
            if let c = v.whole { WordRenderer.paint(Array(rects.keys), c, rects, &ctx) }
            for (c, idx) in Dictionary(grouping: v.fills, by: { $0.value }) { WordRenderer.paint(idx.map(\.key), c, rects, &ctx) }
            if let s = v.sel { WordRenderer.paint(Array(s), selColor, rects, &ctx) }
        }
        for line in layout { ctx.draw(line) }
        for v in verses where v.picked {
            // the dots start under the verse's number; its line is the first word's, or its own when it ends a line
            var r = Array((all[v.n] ?? [:]).values)
            for line in layout { for run in line where run[NumberTag.self]?.v == v.n { let n = run.typographicBounds.rect, l = line.typographicBounds.rect; r.append(CGRect(x: n.minX, y: r.first { $0.midY > l.minY && $0.midY < l.maxY }?.minY ?? l.minY, width: n.width, height: r.first { $0.midY > l.minY && $0.midY < l.maxY }?.height ?? l.height)) } }
            WordRenderer.underline(r, dots, &ctx)
        }
    }
}

// MARK: auto-scroll
/// Moves the page down by itself, steadily, and goes on to the next chapter. It waits while you touch the page.
@Observable final class AutoScroll: NSObject {
    var on = false
    var paused = false
    var next: Int? = nil                // seconds until the next chapter, once the end is reached
    @ObservationIgnored weak var page: UIScrollView?
    @ObservationIgnored var hold = false
    @ObservationIgnored var speed: () -> Double = { 14 }
    @ObservationIgnored var onEnd: () -> Bool = { false }
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var y: CGFloat?
    @ObservationIgnored private var wait = 0.0
    @ObservationIgnored private var turnAt: Double?
    func start() { stop(); on = true; paused = false; y = nil; turnAt = nil; wait = CACurrentMediaTime() + 1.2
        let l = CADisplayLink(target: self, selector: #selector(step)); l.add(to: .main, forMode: .common); link = l; UIApplication.shared.isIdleTimerDisabled = true }
    func stop() { link?.invalidate(); link = nil; next = nil; if on { on = false; UIApplication.shared.isIdleTimerDisabled = false } }
    func skip() { turnAt = nil; next = nil; y = nil; wait = CACurrentMediaTime() + 2; if !onEnd() { stop() } }
    @objc private func step(_ l: CADisplayLink) {
        let now = l.timestamp
        guard !paused, !hold, let s = page, s.window != nil else { y = nil; turnAt = nil; if next != nil { next = nil }; return }
        if s.isTracking || s.isDragging || s.isDecelerating { y = nil; turnAt = nil; if next != nil { next = nil }; return }
        guard now > wait else { return }
        let end = s.contentSize.height + s.adjustedContentInset.bottom - s.bounds.height, v = max(2, speed())
        if s.contentOffset.y >= end - 1 {
            // what is still on the screen needs time to be read
            let t = turnAt ?? now + min(25, max(5, Double(min(s.bounds.height, s.contentSize.height)) * 0.4 / v)); turnAt = t
            let left = Int((t - now).rounded(.up)); if next != left { next = left }
            if now >= t { skip() }
            return
        }
        turnAt = nil; if next != nil { next = nil }
        if y == nil || abs(y! - s.contentOffset.y) > 2 { y = s.contentOffset.y }
        y! += v * min(0.1, l.targetTimestamp - l.timestamp)
        let k = s.traitCollection.displayScale
        s.contentOffset.y = min(end, (y! * k).rounded() / k)
    }
}
/// Finds the scroll view it sits in.
struct PageFinder: UIViewRepresentable {
    let found: (UIScrollView) -> Void
    final class V: UIView { var found: ((UIScrollView) -> Void)?
        override func didMoveToWindow() { super.didMoveToWindow(); guard window != nil else { return }; var v = superview; while let x = v { if let s = x as? UIScrollView { found?(s); return }; v = x.superview } } }
    func makeUIView(context: Context) -> V { let v = V(); v.found = found; v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ v: V, context: Context) {}
}
struct AutoBar: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let auto: AutoScroll
    static let speeds = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4, 5]
    static func name(_ s: Double) -> String { String(format: "%g×", s) }
    var body: some View {
        HStack(spacing: 2) {
            Button { auto.paused.toggle() } label: { Image(systemName: auto.paused ? "play.fill" : "pause.fill").font(.system(size: 19)).frame(width: 46, height: 44) }.accessibilityLabel(auto.paused ? "Scroll" : "Pause")
            Button { change(-1) } label: { Image(systemName: "minus").font(.system(size: 16, weight: .semibold)).frame(width: 42, height: 44) }.disabled(m.autoSpeed <= Self.speeds[0]).accessibilityLabel("Slower")
            Text(Self.name(m.autoSpeed)).font(.system(size: 15, weight: .semibold)).monospacedDigit().frame(width: 48).accessibilityLabel("Speed \(Self.name(m.autoSpeed))")
            Button { change(1) } label: { Image(systemName: "plus").font(.system(size: 16, weight: .semibold)).frame(width: 42, height: 44) }.disabled(m.autoSpeed >= Self.speeds.last!).accessibilityLabel("Faster")
            if let n = auto.next { Button { auto.skip() } label: { Text("Next in \(n)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(p.accent).padding(.horizontal, 8).frame(height: 44) } }
            Button { auto.stop() } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 40, height: 44) }.accessibilityLabel("Stop auto-scroll")
        }.foregroundStyle(p.ink).padding(.horizontal, 6).padding(.vertical, 3).glass(p, tint: p.card.opacity(0.35)).padding(.bottom, 8)
    }
    private func change(_ d: Int) { let i = Self.speeds.enumerated().min { abs($0.element - m.autoSpeed) < abs($1.element - m.autoSpeed) }!.offset; m.autoSpeed = Self.speeds[max(0, min(Self.speeds.count - 1, i + d))]; UISelectionFeedbackGenerator().selectionChanged() }
}

// MARK: finding verses
/// Every verse's words, ready to search. A verse is found when it has all the words you typed, in any order; the start of a
/// word is enough ("believ" finds believe, believed and believeth). Verses with the words exactly as typed come first.
enum Finder {
    struct Hit { let b: Int, c: Int, v: Int, text: String }
    private struct Index { var refs: [(Int, Int, Int)] = [], text: [String] = [], words: [[UInt8]] = [] }
    private static var cache: [String: Index] = [:]
    private static let lock = NSLock()
    /// Lower-case letters and numbers; apostrophes vanish, everything else is a space.
    static func clean(_ s: String) -> [UInt8] {
        var out: [UInt8] = [32]
        for u in s.unicodeScalars {
            switch u.value {
            case 65...90: out.append(UInt8(u.value + 32))
            case 97...122, 48...57: out.append(UInt8(u.value))
            case 39, 0x2018, 0x2019: continue
            default: if out.last != 32 { out.append(32) }
            }
        }
        if out.last != 32 { out.append(32) }
        return out
    }
    static func words(_ q: String) -> [[UInt8]] { clean(q).split(separator: 32).map(Array.init) }
    /// The same as VerseText.plain, but quick enough for the whole Bible.
    static func plain(_ s: String) -> String {
        let a = Array(s.utf8); var o: [UInt8] = [], i = 0, title = false
        func at(_ k: Int) -> UInt8 { k < a.count ? a[k] : 0 }
        o.reserveCapacity(a.count)
        while i < a.count {
            let c = a[i]
            if c == 91, at(i + 1) == 91 { title = true; i += 2; continue }                      // [[
            if c == 93, at(i + 1) == 93 { title = false; i += 2; continue }                     // ]]
            if c == 91, at(i + 1) == 72 || at(i + 1) == 71, (48...57).contains(at(i + 2)) { var j = i + 2; while (48...57).contains(at(j)) { j += 1 }; if at(j) == 93 { i = j + 1; continue } }
            if c == 60 { if at(i + 1) == 101, at(i + 2) == 109, at(i + 3) == 62 { i += 4; continue }; if at(i + 1) == 47, at(i + 2) == 101, at(i + 3) == 109, at(i + 4) == 62 { i += 5; continue } }
            if c == 123 || c == 125 { i += 1; continue }
            if c == 0xC2, at(i + 1) == 0xAB || at(i + 1) == 0xBB { i += 2; continue }
            if !title { if c == 32 || c == 10 || c == 9 { if let l = o.last, l != 32 { o.append(32) } } else { o.append(c) } }
            i += 1
        }
        while o.last == 32 { o.removeLast() }
        return String(decoding: o, as: UTF8.self)
    }
    private static func index(_ ver: String) -> Index {
        lock.lock(); defer { lock.unlock() }
        if let x = cache[ver] { return x }
        var x = Index()
        for (b, book) in Bible.text(ver).enumerated() { for (c, ch) in book.enumerated() { for (i, s) in ch.enumerated() { let t = plain(s); x.refs.append((b, c, i + 1)); x.text.append(t); x.words.append(clean(t)) } } }
        cache = [ver: x]; return x
    }
    static func warm(_ ver: String) { _ = index(ver) }
    static func search(_ ver: String, _ q: String, limit: Int = 300) -> (hits: [Hit], total: Int) {
        let ws = words(q); guard !ws.isEmpty else { return ([], 0) }
        let x = index(ver), starts = ws.map { [32] + $0 }, wholes = ws.map { [32] + $0 + [32] }
        func has(_ h: [UInt8], _ n: [UInt8]) -> Bool { h.withUnsafeBytes { a in n.withUnsafeBytes { b in memmem(a.baseAddress!, a.count, b.baseAddress!, b.count) != nil } } }
        var exact: [Int] = [], part: [Int] = []
        for i in x.words.indices where starts.allSatisfy({ has(x.words[i], $0) }) { if wholes.allSatisfy({ has(x.words[i], $0) }) { exact.append(i) } else { part.append(i) } }
        return ((exact + part).prefix(limit).map { Hit(b: x.refs[$0].0, c: x.refs[$0].1, v: x.refs[$0].2, text: x.text[$0]) }, exact.count + part.count)
    }
}

// MARK: Strong's for versions without numbers
extension VerseText {
    private static func stem(_ w: String) -> String {
        for e in ["eth", "est", "ing", "ed", "es", "s", "e"] where w.count > e.count + 2 && w.hasSuffix(e) { return String(w.dropLast(e.count)) }
        return w
    }
    private static let older: [String: Set<String>] = ["you": ["ye", "thee", "thou"], "your": ["thy", "thine"], "yours": ["thine"], "has": ["hath"], "have": ["hast"], "does": ["doth"], "says": ["saith"], "said": ["saith"], "spoke": ["spake"], "are": ["art"], "will": ["shall", "wilt", "shalt"], "shall": ["will"],
        "assuredly": ["verily", "truly"], "truly": ["verily"], "spirit": ["ghost"], "gave": ["given"], "brothers": ["brethren"], "demons": ["devils", "devil"], "demon": ["devil"], "teacher": ["master"], "love": ["charity"], "sheol": ["hell", "grave"], "hades": ["hell"], "to": [], "the": []]
    /// The Strong's numbers the KJV has for this word in the same verse: the same word, an older form of it, or the same stem,
    /// whichever is nearest to the same place in the verse. `at` is how far through the verse the word is (0 to 1).
    static func borrowed(_ word: String, at: Double, kjv raw: String) -> (word: String, ids: [String])? {
        let norm = { (s: String) in String(decoding: Finder.clean(s).filter { $0 != 32 }, as: UTF8.self) }
        let w = norm(word); guard !w.isEmpty else { return nil }
        let t = shown(raw), ws = words(t), ids = wordStrongs(raw); var best: (Double, Int)? = nil
        for (k, r) in ws.enumerated() where !(ids[safe: k] ?? []).isEmpty {
            let x = norm(String(t[r])), same: Double? = x == w ? 0 : older[w]?.contains(x) == true ? 0.3 : w.count > 3 && stem(x) == stem(w) ? 0.3 : nil
            if let same { let d = same + abs(Double(k) / Double(max(1, ws.count)) - at); if best == nil || d < best!.0 { best = (d, k) } }
        }
        return best.map { (String(t[ws[$0.1]]).trimmingCharacters(in: .punctuationCharacters), ids[$0.1]) }
    }
}
