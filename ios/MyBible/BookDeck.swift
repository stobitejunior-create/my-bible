// A book as pages, like a printed one: the chapter is set in columns the size of the screen and swiped sideways. The chapters
// before and after are already laid out beside it, so a swipe goes straight from one into the next. Or (Scroll, in Aa) each
// chapter is one long page that scrolls up and down, with the next chapter below it.
// Highlights are painted over the book's own page without changing it. Places are kept as a count of characters, so they
// stay right when the letters get bigger or the screen turns.

import SwiftUI
import WebKit

/// Where to open a chapter.
enum Landing: Equatable {
    case first, last, part(Double), letter(Int), anchor(String)
    case words(before: String, hit: String, after: String)         // letters and numbers only, as BookText.bare makes them
    var js: String {
        func s(_ x: Any) -> String { String(decoding: (try? JSONSerialization.data(withJSONObject: x)) ?? Data("{}".utf8), as: UTF8.self) }
        switch self {
        case .first: return "{}"
        case .last: return "{\"last\":1}"
        case .part(let f): return s(["part": f])
        case .letter(let n): return s(["o": n])
        case .anchor(let a): return s(["a": a])
        case .words(let b, let h, let a): return s(["b": b, "h": h, "f": a]) }
    }
}
/// Words picked in a book.
struct BookSel: Equatable { let i: Int, s: Int, e: Int, q: String }

/// What the reading screen knows about the pages, and asks of them.
@MainActor @Observable final class Deck {
    var i = 0
    var page = 0
    var pages = 1
    var letter = 0                      // the first character on the page
    var sel: BookSel?
    var hit: String?                    // the highlight that was tapped
    var low = false                     // what is picked is near the bottom, where the panel would cover it
    func see(_ y0: Double, _ y1: Double) { let l = y1 > 0.7 && y0 > 0.34; if low != l { low = l } }       // its top and bottom, 0 to 1
    @ObservationIgnored weak var view: DeckView?
    var scroller: UIScrollView? { view?.now?.scroller }
    @ObservationIgnored var copy: (String) -> Void = { _ in }        // ⌘C and the right-click menu: the same quote as the Copy button
    @ObservationIgnored var guess = 1000.0               // letters on a page, roughly
    @ObservationIgnored var known: [Int: Int] = [:]      // how many pages each chapter opened so far has
    var part: Double { pages > 1 ? Double(page) / Double(pages - 1) : 0 }
    struct Other { weak var who: AnyObject?; let turn: (Int) -> Void, go: (Int, Landing) -> Void, clear: () -> Void }
    @ObservationIgnored var other: Other?                 // a PDF instead
    func turn(_ d: Int) { if let o = other { o.turn(d) } else { view?.turn(d) } }
    func go(_ i: Int, _ l: Landing) { if let o = other { o.go(i, l) } else { view?.show(i, l) } }
    func clear() { sel = nil; hit = nil; view?.unselect(); other?.clear() }
}

struct DeckLook: Equatable {
    var css = "", size = 19.0, lines = 1.55, text = 680.0                // how wide the words go
    var top: CGFloat = 50, bottom: CGFloat = 50
    var scroll = false                                     // up and down instead of pages
    /// One column or two, and the space beside the words.
    func grid(_ s: CGSize) -> (k: CGFloat, side: CGFloat) {
        let two = !scroll && s.width > s.height && s.width > 900, k: CGFloat = two ? 2 : 1, col = s.width / k
        return (k, max(two ? 54 : s.width > 600 ? 56 : 26, (col - min(text / k, size * (scroll ? 46 : 38))) / 2).rounded())
    }
    /// Roughly how many letters fit on a page.
    func letters(_ s: CGSize) -> Double { let g = grid(s); return max(100, g.k * (s.width / g.k - g.side * 2) * (s.height - top - bottom) / (size * size * lines * 0.47) * 0.6) }
}

struct BookDeck: UIViewRepresentable {
    let deck: Deck, epub: Epub, look: DeckLook, marks: [BookMark], start: (Int, Landing)
    let tap: (Double) -> Void, moved: () -> Void, link: () -> Void
    func makeUIView(context: Context) -> DeckView {
        let v = DeckView(epub, deck); deck.view = v
        v.look = look; v.marks = marks; v.begin = start
        v.tap = tap; v.moved = moved; v.link = link; return v
    }
    func updateUIView(_ v: DeckView, context: Context) {
        v.tap = tap; v.moved = moved; v.link = link
        if v.marks != marks { v.marks = marks; v.paint() }
        if v.look != look { v.look = look; v.relook() }
    }
}

/// The long strip of chapters.
final class DeckView: UIView, UIScrollViewDelegate {
    let epub: Epub; unowned let deck: Deck
    var look = DeckLook(), marks: [BookMark] = [], begin: (Int, Landing)?
    var tap: (Double) -> Void = { _ in }, moved: () -> Void = {}, link: () -> Void = {}
    private let strip = UIScrollView()
    private var open: [Int: ChapterView] = [:]
    private var size = CGSize.zero
    private var beside: Task<Void, Never>?
    init(_ e: Epub, _ d: Deck) {
        epub = e; deck = d; super.init(frame: .zero)
        strip.isPagingEnabled = true; strip.showsHorizontalScrollIndicator = false; strip.showsVerticalScrollIndicator = false
        strip.contentInsetAdjustmentBehavior = .never; strip.delegate = self; strip.scrollsToTop = false; strip.alwaysBounceVertical = false
        if #available(iOS 26.0, *) { strip.topEdgeEffect.isHidden = true; strip.bottomEdgeEffect.isHidden = true }       // no line or blur over the page
        addSubview(strip); clipsToBounds = true
    }
    required init?(coder: NSCoder) { nil }
    var now: ChapterView? { open[deck.i] }
    private var turning = false

    override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { deck.view = self } }        // SwiftUI may make a spare one that is never shown
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 50, bounds.height > 50, bounds.size != size else { return }
        size = bounds.size; deck.guess = look.letters(size)
        strip.frame = bounds; measure()
        if let b = begin { begin = nil; show(b.0, b.1) }
        else { for (k, v) in open { v.frame = place(k); v.relay() }; strip.contentOffset = place(deck.i).origin; deck.known = [:] }
    }
    private func measure() { let n = CGFloat(epub.spine.count); tall = look.scroll; strip.contentSize = tall ? CGSize(width: size.width, height: size.height * n) : CGSize(width: size.width * n, height: size.height) }
    private var tall = false
    private func place(_ i: Int) -> CGRect { CGRect(x: tall ? 0 : CGFloat(i) * size.width, y: tall ? CGFloat(i) * size.height : 0, width: size.width, height: size.height) }
    func relook() {
        if tall != look.scroll, size != .zero { measure(); for (k, v) in open { v.frame = place(k) }; strip.contentOffset = place(deck.i).origin }
        deck.known = [:]; deck.guess = look.letters(size); for v in open.values { v.relay() }
    }
    func paint() { for v in open.values { v.paint() } }
    func unselect() { now?.run("getSelection().removeAllRanges()") }

    private func chapter(_ i: Int, _ l: Landing) -> ChapterView? {
        guard epub.spine.indices.contains(i) else { return nil }
        if let v = open[i] { v.land(l); return v }
        let v = ChapterView(i, self, l); v.frame = place(i); strip.addSubview(v); open[i] = v; v.load(); return v
    }
    /// Go straight to a place.
    func show(_ i: Int, _ l: Landing) {
        guard epub.spine.indices.contains(i), size != .zero else { begin = (i, l); return }
        beside?.cancel(); deck.sel = nil; deck.hit = nil
        deck.i = i; _ = chapter(i, l); strip.setContentOffset(place(i).origin, animated: false); turning = false
        settle()
    }
    /// One page on or back, into the next chapter at the end of this one.
    func turn(_ d: Int) {
        guard !turning, let v = now else { return }
        if deck.sel != nil { deck.clear() }
        if v.turn(d) { return }
        let to = deck.i + d; guard epub.spine.indices.contains(to) else { return }
        if open[to] == nil { _ = chapter(to, d > 0 ? .first : .last) }
        turning = true; strip.setContentOffset(place(to).origin, animated: true)
    }
    /// The page has stopped moving.
    func settle() {
        turning = false
        let i = min(epub.spine.count - 1, max(0, Int((tall ? strip.contentOffset.y / max(1, size.height) : strip.contentOffset.x / max(1, size.width)).rounded())))
        if deck.i != i { deck.i = i; deck.sel = nil; deck.hit = nil }
        if let v = now { if deck.pages != v.pages { deck.pages = v.pages }; if deck.page != v.page { deck.page = v.page }; if v.ready { deck.known[i] = v.pages; v.letter() } }
        beside?.cancel()
        beside = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150)); guard let self, !Task.isCancelled else { return }
            while now?.ready == false { try? await Task.sleep(for: .milliseconds(40)); if Task.isCancelled { return } }
            for (k, v) in open where abs(k - deck.i) > 1 { v.close(); open[k] = nil }
            _ = chapter(deck.i + 1, .first); _ = chapter(deck.i - 1, .last)
        }
    }
    func scrollViewDidEndDecelerating(_ s: UIScrollView) { settle(); moved() }
    func scrollViewDidEndScrollingAnimation(_ s: UIScrollView) { settle(); moved() }
    func scrollViewDidEndDragging(_ s: UIScrollView, willDecelerate d: Bool) { if !d { settle(); moved() } }
    func scrollViewWillBeginDragging(_ s: UIScrollView) { if deck.hit != nil { deck.hit = nil } }
}

/// The page itself: the words picked get our own panel, not the system's menu.
private final class BookWeb: WKWebView {
    override func canPerformAction(_ a: Selector, withSender s: Any?) -> Bool { Mac.on ? super.canPerformAction(a, withSender: s) : a == #selector(copy(_:)) && s is UIKeyCommand }
    override func buildMenu(with b: any UIMenuBuilder) { super.buildMenu(with: b); if !Mac.on { for m in [UIMenu.Identifier.standardEdit, .lookup, .learn, .share, .replace, .textStyle, .find, .speech] { b.remove(menu: m) } } }
}

/// One chapter, in pages.
final class ChapterView: UIView, WKNavigationDelegate, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    let i: Int; unowned let deck: DeckView
    private(set) var pages = 1, ready = false
    private let web: WKWebView
    private var want: Landing?
    private var at = 0                   // the first character on the page, to come back to when the page is laid out again
    private var loaded = false
    var scroller: UIScrollView { web.scrollView }
    private var tall: Bool { deck.look.scroll }
    private var end: CGFloat { max(0, web.scrollView.contentSize.height - bounds.height) }          // how far down it scrolls
    var page: Int {
        let s = web.scrollView; guard s.bounds.width > 0, s.bounds.height > 0 else { return 0 }
        if tall { return s.contentOffset.y >= end - 2 ? pages - 1 : min(pages - 1, max(0, Int(s.contentOffset.y / s.bounds.height))) }
        return max(0, Int((s.contentOffset.x / s.bounds.width).rounded()))
    }

    init(_ i: Int, _ d: DeckView, _ l: Landing) {
        self.i = i; deck = d; want = l
        let c = WKWebViewConfiguration()
        c.setURLSchemeHandler(EpubScheme(d.epub), forURLScheme: "epub")
        c.defaultWebpagePreferences.preferredContentMode = .mobile         // else it shrinks the pages to fit them all in
        c.defaultWebpagePreferences.allowsContentJavaScript = false        // books' own scripts don't run
        web = BookWeb(frame: CGRect(x: 0, y: 0, width: 300, height: 300), configuration: c)
        super.init(frame: .zero)
        c.userContentController.add(Ear(self), contentWorld: .defaultClient, name: "app")
        web.isOpaque = false; web.backgroundColor = .clear; web.alpha = 0; web.navigationDelegate = self; web.allowsLinkPreview = false
        let s = web.scrollView
        s.backgroundColor = .clear; s.isPagingEnabled = true; s.bounces = false; s.showsHorizontalScrollIndicator = false; s.showsVerticalScrollIndicator = false
        s.contentInsetAdjustmentBehavior = .never; s.delegate = self; s.scrollsToTop = false; s.pinchGestureRecognizer?.isEnabled = false
        if #available(iOS 26.0, *) { s.topEdgeEffect.isHidden = true; s.bottomEdgeEffect.isHidden = true }
        addSubview(web)
        let t = UITapGestureRecognizer(target: self, action: #selector(tapped)); t.delegate = self; t.cancelsTouchesInView = false; web.addGestureRecognizer(t)
    }
    /// Taps are heard here and not by the page: on an iPhone or iPad a page is only told about taps on links and buttons, not on plain words.
    @objc private func tapped(_ g: UITapGestureRecognizer) { tap(g.location(in: web)) }
    func tap(_ q: CGPoint) {
        let w = max(1, web.bounds.width)
        run("return window.__b ? __b.tap(\(q.x),\(q.y)) : {}") { [weak self] r in
            guard let self else { return }
            let d = r as? [String: Any] ?? [:]
            if d["link"] != nil { return }
            if d["had"] != nil { deck.unselect(); deck.deck.clear() } else if d["hit"] != nil { heard(d) } else { deck.tap(q.x / w) }       // also when the page can't answer, so you can always get out
        }
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }
    /// A touch that stops the page while it is rolling is not a tap.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive t: UITouch) -> Bool { !(tall && web.scrollView.isDecelerating) }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() { super.layoutSubviews(); web.frame = bounds }
    func close() { web.stopLoading(); web.configuration.userContentController.removeAllScriptMessageHandlers(); removeFromSuperview() }

    func load() {
        web.frame = bounds
        web.configuration.userContentController.addUserScript(WKUserScript(source: Self.script + "__b.css(\(Self.js(css)));", injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        let path = deck.epub.spine[i]
        let enc = path.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        if let u = URL(string: "epub://book/" + enc) { web.load(URLRequest(url: u)) }
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { loaded = true; relay() }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: any Error) { loaded = true; relay() }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: any Error) { ready = true }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { ready = false; loaded = false; want = .letter(at); w.reload() }

    // MARK: laying out
    private var css: String {
        let w = max(1, bounds.width), h = max(1, bounds.height), l = deck.look, g = l.grid(CGSize(width: w, height: h)), k = g.k, side = g.side
        if l.scroll { return l.css + """

        html{width:\(w)px!important;height:auto!important;min-height:0!important;max-height:none!important;box-sizing:border-box!important;margin:0!important;padding:\(l.top)px 0 \(l.bottom)px!important;columns:auto!important;overflow-x:hidden!important}
        body{display:block!important;position:static!important;float:none!important;width:auto!important;height:auto!important;min-width:0!important;max-width:none!important;min-height:0!important;max-height:none!important;box-sizing:border-box!important;margin:0!important;padding:0 \(side)px!important;columns:auto!important;overflow:visible!important}
        img,svg,image,video{max-width:100%!important;max-height:\(Int(h - l.top - l.bottom - 8))px!important;object-fit:contain}
        :root{--k:1;--v:1}
        """ }
        return l.css + """

        html{width:\(w)px!important;height:\(h)px!important;min-height:0!important;max-height:none!important;box-sizing:border-box!important;margin:0!important;padding:\(l.top)px 0 \(l.bottom)px!important;column-count:\(Int(k))!important;column-gap:0!important;column-fill:auto!important;overflow:visible!important}
        body{display:block!important;position:static!important;float:none!important;width:auto!important;height:auto!important;min-width:0!important;max-width:none!important;min-height:0!important;max-height:none!important;box-sizing:border-box!important;margin:0!important;padding:0 \(side)px!important;columns:auto!important;overflow:visible!important}
        img,svg,image,video{max-width:100%!important;max-height:\(Int(h - l.top - l.bottom - 8))px!important;object-fit:contain;break-inside:avoid}
        :root{--k:\(Int(k));--v:0}
        """
    }
    func relay() {
        guard loaded, bounds.width > 50 else { return }
        web.frame = bounds; let s = web.scrollView; s.isPagingEnabled = !tall; s.showsVerticalScrollIndicator = tall; s.decelerationRate = .normal
        let l = want ?? .letter(at)
        run("__b.css(\(Self.js(css))); __b.paint(\(painted)); return await __b.land(\(l.js))") { [weak self] r in self?.landed(r) }
    }
    func land(_ l: Landing) {
        guard ready else { want = l; return }
        // the chapters beside this one are only moved to their first or last page
        if l == .first { web.scrollView.contentOffset = .zero; return }
        if l == .last { web.scrollView.contentOffset = tall ? CGPoint(x: 0, y: end) : CGPoint(x: CGFloat(pages - 1) * bounds.width, y: 0); return }
        run("return await __b.land(\(l.js))") { [weak self] r in self?.landed(r) }
    }
    private func landed(_ r: Any?) {
        want = nil
        guard let d = r as? [String: Any], let n = d["n"] as? Int, let p = d["p"] as? Int else { ready = true; web.alpha = 1; return }
        pages = max(1, n); let s = web.scrollView, to = tall ? CGPoint(x: 0, y: d["y"] as? Double ?? 0) : CGPoint(x: CGFloat(min(pages - 1, max(0, p))) * bounds.width, y: 0), size = bounds.size
        s.contentOffset = to
        // The page can still be shorter than it is going to be, and then it goes back to the start: hold on until it has stayed put.
        arriving?.cancel(); arriving = Task { [weak self] in
            var good = 0
            for _ in 0..<80 {
                guard let self, !Task.isCancelled, bounds.size == size, !s.isTracking else { break }
                let there = abs(s.contentOffset.x - to.x) < 2 && abs(s.contentOffset.y - to.y) < 2, room = tall ? s.contentSize.height + 2 >= min(to.y + bounds.height, to.y + 1) : s.contentSize.width + 2 >= to.x + bounds.width
                if there && room { good += 1; if good > 2 { break } } else { good = 0; s.contentOffset = to }
                try? await Task.sleep(for: .milliseconds(25))
            }
            guard let self, !Task.isCancelled else { return }
            let first = !ready; ready = true
            if first { UIView.animate(withDuration: 0.15) { self.web.alpha = 1 } }
            if deck.deck.i == i { deck.settle(); deck.moved() }
        }
    }
    private var arriving: Task<Void, Never>?
    /// Remember which character the page starts with.
    func letter(_ tries: Int = 12) {
        let s = web.scrollView, x = s.contentOffset.x, y = s.contentOffset.y
        run("return Math.abs(scrollX-\(x))<3 && Math.abs(scrollY-\(y))<3 || \(tries)<1 ? __b.first() : -1") { [weak self] r in
            guard let self, let n = r as? Int else { return }
            if n < 0 { Task { [weak self] in try? await Task.sleep(for: .milliseconds(50)); self?.letter(tries - 1) }; return }       // the page hasn't heard yet that it was moved
            at = n; if deck.deck.i == i, deck.deck.letter != n { deck.deck.letter = n; deck.moved() }
        }
    }
    func paint() { if loaded { run("__b.paint(\(painted))") } }
    private var painted: String { Self.js(deck.marks.filter { $0.i == i }.map { ["id": $0.id, "s": $0.s, "e": $0.e, "q": $0.q, "c": $0.color, "n": $0.note.isEmpty ? 0 : 1] as [String: Any] }) }

    /// False at the end of the chapter.
    func turn(_ d: Int) -> Bool {
        if tall {
            let s = web.scrollView, y = s.contentOffset.y, to = min(end, max(0, y + CGFloat(d) * (bounds.height - deck.look.top - 50)))
            guard abs(to - y) > 2 else { return false }
            s.setContentOffset(CGPoint(x: 0, y: to), animated: true); return true
        }
        let p = (goal ?? page) + d; guard p >= 0, p < pages else { return false }
        goal = p
        web.scrollView.setContentOffset(CGPoint(x: CGFloat(p) * bounds.width, y: 0), animated: true); return true
    }
    func scrollViewDidEndDecelerating(_ s: UIScrollView) { done() }
    func scrollViewDidEndScrollingAnimation(_ s: UIScrollView) { done() }
    func scrollViewDidEndDragging(_ s: UIScrollView, willDecelerate d: Bool) { if !d { done() } }
    private var still: Task<Void, Never>?
    func scrollViewDidScroll(_ s: UIScrollView) {
        if !tall { if s.contentOffset.y != 0 { s.contentOffset.y = 0 }; return }         // pages never move up or down
        if s.contentOffset.x != 0 { s.contentOffset.x = 0 }
        guard ready, deck.deck.i == i else { return }
        still?.cancel(); still = Task { [weak self] in try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { self?.done() } }      // keys and the trackpad don't say when they stop
    }
    func viewForZooming(in s: UIScrollView) -> UIView? { nil }
    private var goal: Int?               // where it is turning to, so quick taps each count
    func scrollViewWillBeginDragging(_ s: UIScrollView) { goal = nil }
    private func done() {
        if let g = goal, abs(web.scrollView.contentOffset.x - CGFloat(g) * bounds.width) > 2 { return }        // another tap has sent it further
        goal = nil; guard deck.deck.i == i else { return }; deck.settle(); deck.moved()
    }

    // MARK: talking to the page
    static func js(_ x: Any) -> String { if let s = x as? String { return String(String(decoding: try! JSONSerialization.data(withJSONObject: [s]), as: UTF8.self).dropFirst().dropLast()) }; return String(decoding: (try? JSONSerialization.data(withJSONObject: x)) ?? Data("[]".utf8), as: UTF8.self) }
    func run(_ s: String, _ then: ((Any?) -> Void)? = nil) {
        web.callAsyncJavaScript(s, arguments: [:], in: nil, in: .defaultClient) { r in if case .success(let v) = r { then?(v) } else { then?(nil) } }
    }
    private final class Ear: NSObject, WKScriptMessageHandler {
        weak var v: ChapterView?; init(_ v: ChapterView) { self.v = v }
        func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) { if let d = m.body as? [String: Any] { v?.heard(d) } }
    }
    private func heard(_ d: [String: Any]) {
        guard deck.deck.i == i else { return }
        if let a = d["y0"] as? Double, let b = d["y1"] as? Double { deck.deck.see(a, b) }
        if let t = d["copy"] as? String { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [deck] in deck.deck.copy(t) } }
        if let h = d["hit"] as? String { deck.deck.sel = nil; deck.deck.hit = h }
        if let q = d["q"] as? String, let s = d["s"] as? Int, let e = d["e"] as? Int { let n = q.isEmpty ? nil : BookSel(i: i, s: s, e: e, q: q); if n != nil { deck.deck.hit = nil }; if deck.deck.sel != n { deck.deck.sel = n } }
    }
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let u = a.request.url else { return decisionHandler(.cancel) }
        if a.navigationType != .linkActivated { return decisionHandler(u.scheme == "epub" ? .allow : .cancel) }
        decisionHandler(.cancel)
        if u.scheme == "epub" {
            let path = String(u.path.dropFirst()).removingPercentEncoding ?? "", spot = u.fragment?.removingPercentEncoding
            if let n = deck.epub.spineIndex(path) { deck.link(); deck.show(n, spot.map { .anchor($0) } ?? .first) }
        } else if let s = u.scheme, ["http", "https", "mailto"].contains(s) { UIApplication.shared.open(u) }
    }

    /// Lives beside the book's page, where the book can't see it.
    private static let script = """
    window.__b=(function(){
      var r=document.documentElement, st=document.createElement('style'), marks=[], list=null, bare=null, had=false;
      r.appendChild(st);
      document.addEventListener('DOMContentLoaded',function(){ document.querySelectorAll('meta[name=viewport]').forEach(function(x){ x.remove(); }); var h=document.head||r, m=document.createElement('meta'); m.name='viewport'; m.content='width=device-width,initial-scale=1,minimum-scale=1,maximum-scale=1,user-scalable=no,shrink-to-fit=no'; h.appendChild(m); h.appendChild(st);
        document.querySelectorAll('a[href]').forEach(function(a){ var b=a.closest('p,div,h1,h2,h3,h4,h5,h6,li,td'), t=a.textContent.trim(); if(t&&b&&b.textContent.trim()==t) a.setAttribute('data-alone',''); }); });        // a chapter's name that is also a link: not blue
      function post(x){ webkit.messageHandlers.app.postMessage(x); }
      function nodes(){ if(list) return list; list=[]; var w=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT), n, s=0; while(n=w.nextNode()){ if(n.data.length){ list.push({n:n,s:s}); s+=n.data.length; } } list.total=s; return list; }
      function at(o,end){ var l=nodes(), a=0, b=l.length-1; if(b<0) return [document.body,0]; o=Math.max(0,Math.min(o,l.total)); while(a<b){ var m=(a+b+1)>>1; if(end? l[m].s<o : l[m].s<=o) a=m; else b=m-1; } return [l[a].n,Math.min(o-l[a].s,l[a].n.data.length)]; }
      function range(s,e){ var x=document.createRange(), a=at(s,false), b=at(e,true); x.setStart(a[0],a[1]); x.setEnd(b[0],b[1]); return x; }
      function count(n,o){ var x=document.createRange(); x.setStart(document.body,0); try{ x.setEnd(n,o); }catch(e){ return 0; } return x.toString().length; }
      function letters(){ if(bare) return bare; var l=nodes(), s=[], m=[]; for(var k=0;k<l.length;k++){ var t=l[k].n.data; for(var j=0;j<t.length;j++){ var c=t.charCodeAt(j); if(c>64&&c<91) c+=32; if((c>96&&c<123)||(c>47&&c<58)){ s.push(String.fromCharCode(c)); m.push(l[k].s+j); } } } bare={t:s.join(''),m:m}; return bare; }
      function find(b,h,f){ var x=letters(), k=x.t.indexOf(b+h+f), o=b.length; if(k<0){ k=x.t.indexOf(b+h); } if(k<0){ k=x.t.indexOf(h+f); o=0; } if(k<0){ k=x.t.indexOf(h); o=0; } if(k<0||!h) return null; return [x.m[k+o], x.m[k+o+h.length-1]+1]; }
      function tallPage(){ return getComputedStyle(r).getPropertyValue('--v').trim()=='1'; }
      function topOf(x){ var a=x.getClientRects(), b=a.length?a[0]:x.getBoundingClientRect(); return b.top+scrollY; }
      function pageAt(x){ if(tallPage()) return Math.max(0,Math.floor(topOf(x)/innerHeight)); var a=x.getClientRects(), b=null; for(var k=0;k<a.length&&!b;k++) if(a[k].width||a[k].height) b=a[k]; if(!b) b=x.getBoundingClientRect(); return Math.max(0,Math.floor((b.left+scrollX+1)/innerWidth)); }
      function pages(){
        var g=document.getElementById('appgap'); if(g) g.remove();
        if(tallPage()) return Math.max(1,Math.ceil((r.getBoundingClientRect().height-4)/innerHeight));
        var k=parseInt(getComputedStyle(r).getPropertyValue('--k'))||1, w=innerWidth/k, n=Math.max(1,Math.round(r.scrollWidth/w));
        if(k==2&&n%2&&n>1){ g=document.createElement('div'); g.id='appgap'; g.style.cssText='break-before:column;height:4px'; document.body.appendChild(g); n++; }
        return Math.max(1,Math.ceil(n/k));
      }
      function bare0(s){ return s.toLowerCase().replace(/[^a-z0-9]/g,''); }
      var B={
        css:function(t){ if(st.textContent!==t) st.textContent=t; },
        land:async function(l){
          await Promise.race([Promise.all([document.fonts?document.fonts.ready:0].concat(Array.from(document.images).map(function(i){ return i.complete?0:new Promise(function(y){ i.onload=i.onerror=y; }); }))),new Promise(function(y){ setTimeout(y,1200); })]);
          var n=pages(), p=0, f=null, v=tallPage(), y=0, end=Math.max(0,r.getBoundingClientRect().height-innerHeight), pad=parseFloat(getComputedStyle(r).paddingTop), x=null;
          if(l.last){ p=n-1; y=end; }
          else if(l.part!==undefined){ p=Math.round(l.part*(n-1)); y=l.part*end; }
          else if(l.o!==undefined){ if(l.o>0){ x=range(l.o,l.o+1); p=pageAt(x); if(v) y=topOf(x)-pad-4; } }
          else if(l.a){ var t=document.getElementById(l.a)||document.getElementsByName(l.a)[0]; if(t){ p=pageAt(t); if(v) y=topOf(t)-pad-4; } }
          else if(l.h!==undefined){ f=find(l.b,l.h,l.f); if(f){ x=range(f[0],f[1]); p=pageAt(x); if(v) y=topOf(x)-innerHeight*0.3; } }
          if(f&&window.Highlight){ CSS.highlights.set('flash',new Highlight(range(f[0],f[1]))); setTimeout(function(){ CSS.highlights.delete('flash'); },4000); }
          return {n:n,p:Math.min(p,n-1),y:Math.max(0,Math.min(y,end))};
        },
        first:function(){
          var cs=getComputedStyle(document.body), x=parseFloat(cs.paddingLeft)+4, y0=parseFloat(getComputedStyle(r).paddingTop)+6;
          for(var y=y0;y<innerHeight;y+=14){ var c=document.caretRangeFromPoint(x,y); if(c&&c.startContainer.nodeType==3){ var o=count(c.startContainer,c.startOffset); if(tallPage()) return scrollY<4?0:o; if(pageAt(range(o,o+1))==Math.round(scrollX/innerWidth)) return o; } }
          return 0;
        },
        paint:function(l){
          if(!window.Highlight) return;
          marks=[]; var by={}, noted=[];
          for(var k=0;k<l.length;k++){ var m=l[k], s=m.s, e=m.e, x=range(s,e);
            if(bare0(x.toString())!==bare0(m.q)){ var f=find('',bare0(m.q),''); if(!f) continue; s=f[0]; e=f[1]; x=range(s,e); }       // the book's file changed: look for the words
            marks.push({id:m.id,s:s,e:e,x:x}); if(m.c) (by[m.c]=by[m.c]||[]).push(x); if(m.n) noted.push(x); }
          CSS.highlights.forEach(function(v,k){ if(k!=='flash') CSS.highlights.delete(k); });
          for(var c in by){ CSS.highlights.set('c-'+c,new (Function.prototype.bind.apply(Highlight,[null].concat(by[c])))()); }
          if(noted.length) CSS.highlights.set('noted',new (Function.prototype.bind.apply(Highlight,[null].concat(noted)))());
        },
        tap:function(x,y){
          var t=document.elementFromPoint(x,y); if(t&&t.closest&&t.closest('a[href]')) return {link:1};
          if(had||picked()){ had=false; return {had:1}; }
          for(var k=marks.length-1;k>=0;k--){ var a=marks[k].x.getClientRects(); for(var j=0;j<a.length;j++) if(x>=a[j].left-3&&x<=a[j].right+3&&y>=a[j].top-4&&y<=a[j].bottom+4){ var z=tall(marks[k].x); return {hit:marks[k].id,y0:z[0],y1:z[1]}; } }
          return {};
        },
        info:function(){ return {w:innerWidth,h:innerHeight,sw:r.scrollWidth,sh:r.scrollHeight,x:scrollX,marks:marks.length,total:nodes().total}; }
      };
      function tall(x){ var a=x.getClientRects(), t=1e9, b=0; for(var k=0;k<a.length;k++) if(a[k].width&&a[k].right>0&&a[k].left<innerWidth){ t=Math.min(t,a[k].top); b=Math.max(b,a[k].bottom); } return [t/innerHeight,b/innerHeight]; }
      function picked(){ var s=getSelection(); if(!s.rangeCount||s.isCollapsed) return null; var x=s.getRangeAt(0), t=x.toString(); if(!t.trim()) return null; var a=count(x.startContainer,x.startOffset), lead=t.length-t.trimStart().length; var y=tall(x); return {s:a+lead,e:a+lead+t.trim().length,q:t.trim(),y0:y[0],y1:y[1]}; }
      document.addEventListener('copy',function(e){ var x=picked(); if(x){ e.preventDefault(); post({copy:x.q}); } });
      var tm; document.addEventListener('selectionchange',function(){ clearTimeout(tm); tm=setTimeout(function(){ post(picked()||{q:'',s:0,e:0}); },220); });
      addEventListener('pointerdown',function(){ had=!!picked(); },true); addEventListener('touchstart',function(){ had=!!picked(); },{capture:true,passive:true});
      return B;
    })();

    """
}
