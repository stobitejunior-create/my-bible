// A chapter's verses, worked out once and kept, so swiping, scrolling and picking verses only have to draw them. The
// chapters on either side are made ready ahead of time.

import SwiftUI

final class PageVerse {
    let i: Int, raw: String, title: String?, body: AttributedString, count: Int
    let text: Text       // the body, with each word tagged
    init(_ i: Int, _ raw: String, _ st: VerseText.Style, words: Bool) {
        self.i = i; self.raw = raw; title = raw.contains("[[") ? VerseText.title(raw) : nil; body = VerseText.body(raw, st)
        count = words ? VerseText.words(String(body.characters)).count : 0
        text = words ? VerseText.wordText(body, verse: i + 1) : Text(body)
        var b = st; b.strongs = false; bareStyle = b
    }
    private let bareStyle: VerseText.Style
    /// Without the Strong's underlines, for when the verse is picked and has dots of its own.
    private(set) lazy var bare: Text = VerseText.wordText(VerseText.body(raw, bareStyle), verse: i + 1)
}

enum Pages {
    private struct Key: Hashable { let v: String, b: Int, c: Int, st: VerseText.Style, words: Bool }
    private static var kept: [(key: Key, page: [PageVerse])] = []       // the last used is last
    private static let lock = NSLock()
    static func get(_ v: String, _ b: Int, _ c: Int, _ st: VerseText.Style, words: Bool = true) -> [PageVerse] {
        let k = Key(v: v, b: b, c: c, st: st, words: words)
        func find() -> [PageVerse]? { lock.withLock { kept.firstIndex { $0.key == k }.map { i in let x = kept.remove(at: i); kept.append(x); return x.page } } }
        if let p = find() { return p }
        let p = Bible.chapter(v, b, c).enumerated().map { PageVerse($0.offset, $0.element, st, words: words) }
        return lock.withLock {
            if let had = kept.first(where: { $0.key == k }) { return had.page }      // made twice at once: keep the first
            kept.append((k, p)); if kept.count > 12 { kept.removeFirst() }
            return p
        }
    }
}

// MARK: turning
/// One chapter's page. The ones on either side are on the desk too, out of sight, so a swipe only has to move them.
struct Place: Hashable, Identifiable {
    let ver: String, b: Int, c: Int
    var id: Self { self }
    /// Where it comes in the whole Bible, so pages can be put side by side.
    var at: Int { Self.starts[b] + c }
    private static let starts: [Int] = { var n = 0; return (0..<66).map { b in defer { n += Bible.chapters(b) }; return n } }()
}
/// What each page on the desk knows about itself. Not observed.
@MainActor final class Desk {
    final class Page { let map = WordMap(); weak var scroll: UIScrollView? }
    private var pages: [Place: Page] = [:]
    var size = CGSize.zero
    func page(_ p: Place) -> Page { if let x = pages[p] { return x }; let x = Page(); pages[p] = x; return x }
    func keep(_ l: [Place]) { for k in pages.keys where !l.contains(k) { pages[k] = nil } }
}

/// How far the pages are pulled sideways. On its own, so only their position follows the finger. After the finger lifts, a spring
/// carries on at the finger's speed; it is worked out here frame by frame, so a page can be caught again while it still moves.
@MainActor @Observable final class Pull: NSObject {
    var x: CGFloat = 0
    @ObservationIgnored private(set) var busy = false       // held or moving: leave heavy work for later
    @ObservationIgnored private var v: CGFloat = 0
    @ObservationIgnored private var last = 0.0
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var w: CGFloat = 15         // how quickly it comes to rest
    func hold() { link?.invalidate(); link = nil; busy = true }
    func release(_ speed: CGFloat) { v = speed; w = 15; run() }
    /// Come to rest more gently. Without a speed it carries on at the one it has.
    func glide(_ w: CGFloat, speed: CGFloat? = nil) { if let speed { v = speed }; self.w = w; run() }
    private func run() {
        hold(); last = 0
        let l = CADisplayLink(target: self, selector: #selector(step)); l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common); link = l
    }
    @objc private func step(_ l: CADisplayLink) {
        let t = last == 0 ? l.targetTimestamp - l.timestamp : min(1 / 30, l.targetTimestamp - last); last = l.targetTimestamp       // a late frame never makes it leap
        let k = v + w * x, e = exp(-w * t)
        let nx = (x + k * t) * e; v = (v - w * k * t) * e
        if abs(nx) < 0.4, abs(v) < 12 { x = 0; v = 0; link?.invalidate(); link = nil; busy = false } else { x = nx }
    }
}
struct Pulled: ViewModifier { let pull: Pull; func body(content: Content) -> some View { content.offset(x: pull.x) } }

/// A sideways swipe, with a finger or two fingers on a trackpad. Once it is sideways the page doesn't scroll, and the other way round.
struct SideSwipe: UIGestureRecognizerRepresentable {
    let allowed: () -> Bool
    let moved: (UIGestureRecognizer.State, CGFloat, CGFloat) -> Void      // how far, how fast
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var allowed: () -> Bool = { true }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let g = g as? UIPanGestureRecognizer, allowed() else { return false }
            let t = g.translation(in: nil), v = g.velocity(in: nil), d = t == .zero ? v : t
            return abs(d.x) > abs(d.y) * 1.2
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy o: UIGestureRecognizer) -> Bool { o is UIPanGestureRecognizer && o.view is UIScrollView }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer(); g.delegate = context.coordinator; g.maximumNumberOfTouches = 1; g.allowedScrollTypesMask = .continuous
        context.coordinator.allowed = allowed; return g
    }
    func updateUIGestureRecognizer(_ g: UIPanGestureRecognizer, context: Context) { context.coordinator.allowed = allowed }
    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        if g.state == .began { g.setTranslation(.zero, in: nil) }        // start from here, without a jump
        moved(g.state, g.translation(in: nil).x, g.velocity(in: nil).x)
    }
}
