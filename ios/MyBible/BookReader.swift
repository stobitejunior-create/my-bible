// Reading a book: only the page. Swipe, or tap near an edge, to turn it; tap the middle for the buttons, and again to put them
// away. Hold words to highlight them. The buttons float over the page, so it never moves.

import SwiftUI
import PDFKit

/// A book to open, and where: your own place unless it says otherwise.
struct BookAsk: Identifiable, Equatable {
    let book: Book; var i = -1; var landing: Landing? = nil
    var id: String { "\(book.id) \(i) \(String(describing: landing))" }
    init(_ b: Book) { book = b }
    init(_ b: Book, _ h: BookHit) { book = b; i = h.i; landing = h.landing }
    init(_ b: Book, _ x: BookMark) { book = b; i = x.i; landing = .words(before: "", hit: BookText.bare(x.q), after: ""); if !x.pdf { landing = .letter(x.s) } }
}

extension BookAsk {
    /// Open it over everything. A Mac keeps sheets in front of all else, so there they close first; `back` runs when the book closes.
    @MainActor func show(_ m: AppModel, back: @escaping () -> Void = {}) {
        guard let root = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow ?? ($0 as? UIWindowScene)?.windows.first }).first?.rootViewController else { return }
        var top = root, base = root
        while let n = top.presentedViewController, !n.isBeingDismissed { top = n; if [.fullScreen, .overFullScreen].contains(n.modalPresentationStyle) { base = n } }
        let h = AskedHost(rootView: AskedBook(ask: self).environment(m)); h.modalPresentationStyle = .fullScreen
        if Mac.on, top !== base { h.gone = back; base.dismiss(animated: false) { base.present(h, animated: true) } } else { top.present(h, animated: true) }
    }
}
private final class AskedHost<V: View>: UIHostingController<V> {
    var gone: () -> Void = {}
    override func viewDidDisappear(_ a: Bool) { super.viewDidDisappear(a); if isBeingDismissed || presentingViewController == nil { gone(); gone = {} } }
}
private struct AskedBook: View {
    @Environment(AppModel.self) private var m
    @Environment(\.colorScheme) private var scheme
    let ask: BookAsk
    var body: some View { BookReader(book: ask.book, ask: ask).carry(m, Palette.of(m.theme, scheme)) }
}

struct BookReader: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let book: Book
    var at: String? = nil            // open at this chapter ("path#anchor", from Shuffle); your saved place is left alone
    var ask: BookAsk? = nil          // open at these words; your saved place is left alone
    @State private var src: (any BookSource)? = nil
    @State private var epub: Epub? = nil
    @State private var start: (Int, Landing)? = nil
    @State private var failed = false
    @State private var deck = Deck()
    @State private var chrome = false
    @State private var sheet: Sheet? = nil
    @State private var text: (text: [Data], names: [String])? = nil         // the whole book's words: for page numbers and searching
    @State private var count = 1             // PDF pages
    @State private var slide: Double? = nil
    @State private var back: (i: Int, letter: Int, page: Int)? = nil
    @State private var said: String? = nil
    @State private var pager = Pager()
    @State private var safe = EdgeInsets()
    @State private var plan: String?         // the reading schedule this is read for (Schedule.swift)
    @State private var strayed = false       // jumped away from it, or its place was set by hand: noted again after a few pages
    @State private var turns = 0
    @State private var locked = false            // copy-protected
    @State private var hush: Task<Void, Never>?
    @AppStorage("bookSize") private var size = 19.0
    @AppStorage("bookFont") private var font = "newyork"
    @AppStorage("bookLines") private var lines = 1.55
    @AppStorage("bookScroll") private var scroll = false         // up and down; otherwise pages are swiped sideways
    @AppStorage("bookHint") private var hinted = false
    @AppStorage("readWidth") private var readWidth = Mac.readWidth
    enum Sheet: Identifiable { case contents, type, search(String), note(String), library(String); var id: String { "\(self)" } }
    private var pdf: Bool { src is PDFSource }
    private var open: Bool { epub != nil || pdf }
    private var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    var body: some View {
        ZStack {
            p.bg.ignoresSafeArea()
            if let e = epub, let start {
                BookDeck(deck: deck, epub: e, look: look, marks: marks, start: start, tap: tapped, moved: save, link: leave).ignoresSafeArea()
                    .overlay(alignment: .bottom) { if !chrome && !scroll { number.padding(.bottom, phone ? 20 : 18).ignoresSafeArea(edges: .bottom).transition(.opacity) } }
            } else if let s = src as? PDFSource, let start {
                PDFPages(deck: deck, pager: pager, data: s.d, count: $count, marks: marks, start: start, dark: p.dark, scroll: scroll, tap: tapped, moved: save).id(scroll).ignoresSafeArea()
                    .onChange(of: scroll) { self.start = (deck.i, .first) }
            } else if failed {
                VStack(spacing: 10) {
                    if locked { Image(systemName: "lock").font(.system(size: 34)).foregroundStyle(p.faint).padding(.bottom, 4) }
                    Text(locked ? "This book is copy-protected" : "Couldn’t open this book.").font(.system(size: 17, weight: .semibold)).foregroundStyle(p.ink)
                    Text(locked ? "Only the app or shop it came from can open it. If you have another copy without protection, put that in your books folder instead." : "Check it opens in Files, then try again.").font(.system(size: 14)).foregroundStyle(p.muted).multilineTextAlignment(.center).frame(maxWidth: 380).padding(.horizontal, 24)
                    Button("Close") { dismiss() }.buttonStyle(PillStyle(p: p))
                }
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Opening “\(book.title)”…").font(.system(size: 14)).foregroundStyle(p.muted).multilineTextAlignment(.center)
                    Text("If it isn’t on this device yet, it downloads from iCloud first.").font(.system(size: 12)).foregroundStyle(p.faint).multilineTextAlignment(.center)
                }.padding(30)
            }
            if !open && !failed { VStack { HStack { closeButton; Spacer() }; Spacer() }.padding(16) }
        }
        .overlay(alignment: .top) { if chrome && open { top.transition(.opacity.combined(with: .offset(y: -10))) } }
        .overlay(alignment: .bottom) { if chrome && open { bottom.transition(.opacity.combined(with: .offset(y: 10))) } }
        .overlay(alignment: .bottom) { panel.animation(.snappy(duration: 0.2), value: deck.sel).animation(.snappy(duration: 0.2), value: deck.hit) }
        .overlay(alignment: .top) { if let said { Text(said).font(.system(size: 14, weight: .semibold)).foregroundStyle(p.ink).padding(.horizontal, 18).frame(height: 38).glass(p, tint: p.card.opacity(0.5)).padding(.top, 14).transition(.opacity).allowsHitTesting(false) } }
        .modifier(PointerNear(on: Mac.on && open) { near in if near { withAnimation(.easeOut(duration: 0.2)) { chrome = true } } else if chrome, slide == nil, sheet == nil { withAnimation(.easeOut(duration: 0.3)) { chrome = false } } })
        .statusBarHidden(!chrome)
        .persistentSystemOverlays(chrome ? .automatic : .hidden)
        .preferredColorScheme(p.dark ? .dark : .light)
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { s in if s.top > safe.top || safe.bottom != s.bottom { safe = EdgeInsets(top: max(safe.top, s.top), leading: 0, bottom: s.bottom, trailing: 0) } }
        .task { await load() }
        .onAppear { m.bookOpen = book.key }.onDisappear { if m.bookOpen == book.key { m.bookOpen = nil } }
        .onChange(of: deck.sel) { _, s in if s != nil, chrome { withAnimation { chrome = false } } }
        .keys(key)
        .sheet(item: $sheet) { s in sheetView(s).carry(m, p) }
    }

    // MARK: opening
    private func load() async {
        guard let s = await Shelf.shared.open(book) else { failed = true; return }
        Shelf.shared.noteCover(book, s); deck.copy = { quote($0).copy(); copied() }
        var d = m.rpos[book.key]
        if at == nil, ask == nil {
            let s = m.plan(m.planBook).flatMap { $0.bible ? nil : $0 } ?? m.planFor(book); m.planBook = nil; plan = s?.id
            if let s { d = ["i": s.at.i, "f": s.at.f, "o": s.at.o] }       // from its place, which may not be the book's
            if let s, !s.begun, !s.anchor.isEmpty, s.at.o == 0 { d?["a"] = s.anchor }
        }
        let i0 = d?["i"] as? Int ?? 0, f0 = d?["f"] as? Double ?? 0
        if s is PDFSource { start = ask?.landing.map { (max(0, ask!.i), $0) } ?? (i0, .first); src = s }
        else if let e = await Task.detached(priority: .userInitiated, operation: { Epub(s) }).value {
            if e.locked { locked = true; failed = true; return }
            func ok(_ i: Int) -> Int { min(max(0, i), e.spine.count - 1) }
            if let a = ask, let l = a.landing { start = (ok(a.i), l) }
            else if let at, let i = e.spineIndex(at) { start = (i, at.contains("#") ? .anchor(at.components(separatedBy: "#").last ?? "") : .first) }
            else if let a = d?["a"] as? String { start = (ok(i0), .anchor(a)) }
            else if let o = d?["o"] as? Int, o > 0 { start = (ok(i0), .letter(o)) }
            else { start = (ok(i0), f0 > 0 ? .part(f0) : .first) }
            deck.i = start!.0; src = s; epub = e
        } else { failed = true; return }
        if !hinted { hinted = true; say(Mac.on ? "Click the middle of the page for the buttons" : "Tap the middle of the page for the buttons", 3.5) }
        let b = book; text = await Task.detached(priority: .utility) { BookText.read(b, s) }.value
    }
    private func save() {
        if at != nil || ask != nil || !open { return }
        let n = max(1, epub?.spine.count ?? count)
        let pct = pdf ? Double(deck.i + 1) / Double(n) : lens == nil ? (Double(deck.i) + deck.part) / Double(n) : Double(pageNow + 1) / Double(max(1, pageAll))
        m.setPlace(book.key, ["i": deck.i, "f": pdf ? 0 : deck.part, "o": deck.letter, "pct": min(1, pct), "title": book.title, "author": book.author, "fn": book.file, "k": pdf ? "pdf" : "epub"])
        notePlan()
    }
    private func notePlan() {
        guard let s = m.plan(plan) else { return }
        if strayed { turns += 1; if turns < 3 { return } }
        var a = Sched.At(i: deck.i, f: pdf ? 0 : Double(deck.page) / Double(max(1, deck.pages)), o: deck.letter, name: part(deck.i))       // where the page begins: its own words are still to be read
        if a.i == s.at.i, a.o == s.at.o { strayed = false; return }
        if !pdf, a.o == 0, deck.page > 0 { return }       // just opened: which words are on the page isn't known yet
        if pdf ? deck.i == count - 1 && s.to.i >= count : deck.i == (epub?.spine.count ?? 0) - 1 && deck.page >= deck.pages - 1 && s.to.f >= 1 { a = s.last }       // the last page of the book
        else if !pdf, s.to.f > 0, s.to.f < 1, a.i == s.to.i, a.f + 0.5 / Double(max(1, deck.pages)) >= s.to.f { a = s.last }       // the next chapter begins on this page
        guard s.pos(a) >= s.start - s.unit else { return }
        strayed = false; if let t = m.reached(s.id, a) { UINotificationFeedbackGenerator().notificationOccurred(.success); say(t, 2.6) }
    }
    /// You picked the last words you read.
    private func stopped(_ x: BookSel) {
        guard let s = m.plan(plan) else { return }
        let t = m.reached(s.id, Sched.At(i: x.i, f: pdf ? 0 : Double(deck.page) / Double(max(1, deck.pages)), o: pdf ? 0 : x.s, name: part(x.i))); strayed = true; turns = 0
        deck.clear(); UINotificationFeedbackGenerator().notificationOccurred(.success); say(t ?? "You’ll carry on from here", 2.2)
    }
    private func close() { if !strayed { save() }; dismiss() }

    // MARK: page numbers
    private var lens: [Int]? { epub == nil ? nil : text?.text.map(\.count) }
    private var perPage: Double {
        guard let l = lens else { return deck.guess }
        let k = deck.known.filter { l.indices.contains($0.key) && l[$0.key] > 400 }, n = k.values.reduce(0) { $0 + Double($1) - 0.5 }
        return max(100, (Double(k.keys.reduce(0) { $0 + l[$1] }) + deck.guess * 12) / (n + 12))        // the guess counts for less as you read, so the total doesn't jump
    }
    /// How many pages each chapter has: counted if it has been opened, else worked out from its length.
    private var counts: [Int] { _ = deck.pages; guard let l = lens else { return [] }; let w = perPage; return l.indices.map { $0 == deck.i ? deck.pages : deck.known[$0] ?? max(1, Int((Double(l[$0]) / w).rounded(.up))) } }
    private var pageNow: Int { pdf ? deck.i : counts.prefix(deck.i).reduce(0, +) + deck.page }
    private var pageAll: Int { pdf ? count : max(1, counts.reduce(0, +)) }
    private var number: some View {
        Text(lens == nil ? " " : "\(pageNow + 1) of \(pageAll)").font(.system(size: 12)).monospacedDigit().foregroundStyle(p.faint).allowsHitTesting(false)
    }
    private func spot(_ page: Int) -> (Int, Landing) {
        if pdf { return (page, .first) }
        var left = page; for (i, n) in counts.enumerated() { if left < n { return (i, left == 0 ? .first : .part(Double(left) / Double(max(1, n - 1)))) }; left -= n }
        return (max(0, counts.count - 1), .last)
    }

    // MARK: the buttons
    private var closeButton: some View { Button { close() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).frame(width: 46, height: 46).contentShape(Circle()) }.buttonStyle(.plain).foregroundStyle(p.ink).glass(p, Circle(), touch: true).accessibilityLabel("Close book") }
    private var top: some View {
        HStack(spacing: 10) {
            closeButton
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                icon("magnifyingglass", "Search in this book") { sheet = .search("") }
                if open { Button { sheet = .type } label: { Text("Aa").font(.system(size: 17, weight: .medium)).frame(width: 46, height: 46).contentShape(Rectangle()) }.accessibilityLabel("Text, colours and scrolling") }
                icon("list.bullet", "Contents and highlights") { sheet = .contents }
            }.buttonStyle(.plain).padding(.horizontal, 6).glass(p, touch: true)
        }
        .overlay { if !phone { VStack(spacing: 1) { Text(book.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(p.ink).lineLimit(1); Text(book.author).font(.system(size: 12)).foregroundStyle(p.muted).lineLimit(1) }.padding(.horizontal, 200).allowsHitTesting(false) } }
        .foregroundStyle(p.ink).padding(.horizontal, 16).padding(.top, phone ? 4 : 12).padding(.bottom, 30)
        .background { LinearGradient(stops: [.init(color: p.bg, location: 0), .init(color: p.bg, location: 0.78), .init(color: p.bg.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false) }
    }
    private func icon(_ n: String, _ say: String, _ go: @escaping () -> Void) -> some View { Button(action: go) { Image(systemName: n).font(.system(size: 17, weight: .medium)).frame(width: 46, height: 46).contentShape(Rectangle()) }.accessibilityLabel(say) }
    private var bottom: some View {
        let all = pageAll, now = slide.map { Int($0.rounded()) } ?? pageNow, i = slide == nil ? deck.i : spot(now).0
        return VStack(spacing: 10) {
            if let b = back { Button { back = nil; strayed = false; deck.go(b.i, .letter(b.letter)) } label: { Label("Back to page \(b.page + 1)", systemImage: "arrow.uturn.backward").font(.system(size: 14, weight: .medium)).padding(.horizontal, 16).frame(height: 38) }.buttonStyle(.plain).glass(p, touch: true) }
            if let s = m.plan(plan) {
                HStack(spacing: 10) {
                    Image(systemName: "calendar").font(.system(size: 13, weight: .medium))
                    Text(strayed ? "Your schedule is at \(s.say(s.at).ifEmpty("another page"))" : s.today(per: perPage) ?? "\(Int(s.part * 100))% of your schedule").lineLimit(1)
                    if strayed { Button("Move it here") { strayed = false; turns = 0; notePlan() }.fontWeight(.semibold).foregroundStyle(p.accent).buttonStyle(.plain).fixedSize() }
                }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).frame(height: 38).glass(p)
            }
            VStack(spacing: 2) {
                if let t = epub?.title(at: i) { Text(t).font(.system(size: 13, weight: .medium)).lineLimit(1) }
                if all > 1 { Slider(value: Binding(get: { slide ?? Double(pageNow) }, set: { slide = $0 }), in: 0...Double(all - 1)) { on in if !on, let s = slide { let to = spot(Int(s.rounded())); leave(); slide = nil; deck.go(to.0, to.1) } }.tint(p.accent) }
                HStack {
                    Text("\(now + 1) of \(all)")
                    Spacer()
                    if slide == nil, epub != nil { let left = deck.pages - deck.page - 1; Text(left == 0 ? "Last page in this chapter" : "\(left) \(left == 1 ? "page" : "pages") left in this chapter") }
                }.font(.system(size: 12)).monospacedDigit().foregroundStyle(p.muted)
            }
            .padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: 620).glass(p, RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .foregroundStyle(p.ink).padding(.horizontal, 16).padding(.bottom, phone ? 4 : 18)
    }
    private func tapped(_ x: Double) {
        if deck.sel != nil || deck.hit != nil { deck.clear(); return }
        if chrome { withAnimation(.easeOut(duration: 0.2)) { chrome = false }; return }
        if scroll { withAnimation(.easeOut(duration: 0.2)) { chrome = true } } else if x < 0.22 { deck.turn(-1) } else if x > 0.78 { deck.turn(1) } else { withAnimation(.easeOut(duration: 0.2)) { chrome = true } }
    }
    /// About to jump somewhere else in the book: remember this page.
    private func leave() { if !strayed { save() }; strayed = plan != nil; turns = 0; back = (deck.i, deck.letter, pageNow) }
    private func say(_ s: String, _ secs: Double = 1.4) { hush?.cancel(); withAnimation(.snappy) { said = s }; hush = Task { try? await Task.sleep(for: .seconds(secs)); if !Task.isCancelled { withAnimation { said = nil } } } }
    private func key(_ k: Key) -> Bool {
        if sheet != nil { return false }
        switch k {
        case .esc: if deck.sel != nil || deck.hit != nil { deck.clear() } else { close() }
        case .right, .space, .pageDown: if pdf, scroll, k != .right { if !pager.page(1) { deck.turn(1) } } else { deck.turn(1) }
        case .left, .spaceBack, .pageUp: if pdf, scroll, k != .left { if !pager.page(-1) { deck.turn(-1) } } else { deck.turn(-1) }
        case .home: deck.go(0, .first)
        case .end: deck.go(max(0, (epub?.spine.count ?? count) - 1), .last)
        case .up, .down: if scroll { if !pdf { pager.view = deck.scroller }; _ = pager.scroll(k) } else { deck.turn(k == .down ? 1 : -1) } }
        return true
    }

    // MARK: highlights
    private var marks: [BookMark] { m.marks(in: book) }
    private func part(_ i: Int) -> String { pdf ? "Page \(i + 1)" : epub?.title(at: i) ?? "" }
    @ViewBuilder private var panel: some View {
        if let id = deck.hit, let x = m.hi[id] {
            PickPanel(current: x.color, anyColor: true, color: { c in if c.isEmpty, x.note.isEmpty { m.dropHi(id) } else { var y = x; y.color = c; m.setHi(y) } }, hint: x.note.isEmpty ? "Tap its colour to take the highlight off" : x.note, close: { deck.clear() }, top: deck.low) {
                Button { deck.clear(); sheet = .note(id) } label: { PickTile(name: x.note.isEmpty ? "Note" : "My note", icon: "note.text") }
                Button { x.quote.copy(); deck.clear(); copied() } label: { PickTile(name: "Copy", icon: "square.on.square") }
                ShareLink(item: x.quote.plain) { PickTile(name: "Share", icon: "square.and.arrow.up") }
                Button { m.dropHi(id); deck.clear() } label: { PickTile(name: "Remove", icon: "trash") }
            }.buttonStyle(.plain).transition(.offset(y: deck.low ? -190 : 190).combined(with: .opacity))
        } else if let s = deck.sel {
            let q = quote(s.q), planned = m.plan(plan) != nil
            PickPanel(current: "", anyColor: false, color: { c in if !c.isEmpty { m.highlight(book, s, c, part: part(s.i)) } }, hint: "Drag the ends to take in more words", close: { deck.clear() }, top: deck.low) {
                if planned { Button { stopped(s) } label: { PickTile(name: "Stopped here", icon: "flag") } }
                Button { let x = m.highlight(book, s, (UserDefaults.standard.string(forKey: "recentColors") ?? "y").split(separator: " ").first.map(String.init) ?? "y", part: part(s.i)); deck.clear(); sheet = .note(x.id) } label: { PickTile(name: "Note", icon: "note.text") }
                Button { q.copy(); deck.clear(); copied() } label: { PickTile(name: "Copy", icon: "square.on.square") }
                ShareLink(item: q.plain) { PickTile(name: "Share", icon: "square.and.arrow.up") }
                if s.q.count < 80 { Button { let w = s.q; deck.clear(); sheet = .library(w) } label: { PickTile(name: "All books", icon: "books.vertical") } }
            }.buttonStyle(.plain).transition(.offset(y: deck.low ? -190 : 190).combined(with: .opacity))
        }
    }
    private func quote(_ s: String) -> Quote { Quote(ref: BookMark.ref(book.title, book.author), words: s.split(whereSeparator: \.isWhitespace).map { (String($0), "") }) }
    private func copied() { UINotificationFeedbackGenerator().notificationOccurred(.success); say("Copied") }

    // MARK: sheets
    @ViewBuilder private func sheetView(_ s: Sheet) -> some View {
        switch s {
        case .contents: BookContents(book: book, epub: epub, count: count, here: deck.i) { i, l in leave(); sheet = nil; deck.go(i, l); withAnimation { chrome = false } }
        case .type: typeSheet.presentationDetents([.height(pdf ? 250 : phone ? 500 : 540)])
        case .note(let id): BookNoteSheet(id: id).presentationDetents([.medium, .large])
        case .search(let q): InBookSearch(book: book, text: text, first: q) { h in leave(); sheet = nil; deck.go(h.i, h.landing); withAnimation { chrome = false } }
        case .library(let q): LibrarySearchSheet(first: q)
        }
    }
    private var typeSheet: some View {
        VStack(alignment: .leading, spacing: 20) {
            Picker("Pages", selection: $scroll) { Label("Swipe", systemImage: "arrow.left.and.right").tag(false); Label("Scroll", systemImage: "arrow.up.and.down").tag(true) }.pickerStyle(.segmented).labelStyle(.titleAndIcon)
            HStack(spacing: 14) {
                ForEach(Themes.all, id: \.id) { t in
                    let c = Palette.of(t.id, .light), on = m.theme == t.id
                    Button { m.theme = t.id } label: {
                        VStack(spacing: 6) {
                            Text("Aa").font(.system(size: 18, weight: .semibold, design: .serif)).foregroundStyle(c.ink).frame(maxWidth: .infinity).frame(height: 54)
                                .background { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(c.bg) }
                                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? p.accent : p.ink.opacity(0.15), lineWidth: on ? 2.5 : 1) }
                            Text(t.id == "auto" ? "Auto" : t.name).font(.system(size: 12, weight: on ? .semibold : .regular)).foregroundStyle(on ? p.accent : p.muted)
                        }
                    }.buttonStyle(.plain)
                }
            }
            if !pdf {
            HStack(spacing: 0) {
                Button { size = max(13, size - 1) } label: { Text("A").font(.system(size: 16, weight: .medium)).frame(maxWidth: .infinity).frame(height: 48).contentShape(Rectangle()) }.accessibilityLabel("Smaller letters")
                Rectangle().fill(p.line).frame(width: 1, height: 24)
                Button { size = min(34, size + 1) } label: { Text("A").font(.system(size: 25, weight: .medium)).frame(maxWidth: .infinity).frame(height: 48).contentShape(Rectangle()) }.accessibilityLabel("Bigger letters")
            }.buttonStyle(.plain).pane(p, RoundedRectangle(cornerRadius: 14, style: .continuous))
            ScrollViewReader { r in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Fonts.all, id: \.id) { f in
                            let on = font == f.id
                            Button { font = f.id } label: {
                                VStack(spacing: 4) { Text("Ag").font(Fonts.font(f.id, 24)).foregroundStyle(p.ink); Text(f.name).font(.system(size: 11, weight: on ? .semibold : .regular)).foregroundStyle(on ? p.accent : p.muted).lineLimit(1) }
                                    .padding(.horizontal, 12).frame(minWidth: 84).frame(height: 66).contentShape(Rectangle()).pane(p, RoundedRectangle(cornerRadius: 14, style: .continuous), on: on)
                            }.buttonStyle(.plain).id(f.id).accessibilityLabel("Font: " + f.name)
                        }
                    }.padding(.horizontal, 24)
                }.padding(.horizontal, -24).onAppear { r.scrollTo(font, anchor: .center) }
            }
            Picker("Lines", selection: $lines) { Text("Close").tag(1.4); Text("Normal").tag(1.55); Text("Open").tag(1.8) }.pickerStyle(.segmented)
            if !phone { WidthRow(width: $readWidth).foregroundStyle(p.muted) }
            }
            Spacer(minLength: 0)
        }.padding(24).padding(.top, 6).foregroundStyle(p.ink).tint(p.accent).background(GlassBack())
    }
    private var look: DeckLook {
        func hex(_ c: Color) -> String { let u = UIColor(c); var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; u.getRed(&r, green: &g, blue: &b, alpha: &a); return String(format: "rgba(%d,%d,%d,%.2f)", Int(r * 255), Int(g * 255), Int(b * 255), a) }
        let fam: String = ["newyork": "ui-serif, Georgia, serif", "georgia": "Georgia, serif", "palatino": "Palatino, serif", "iowan": "'Iowan Old Style', serif", "charter": "Charter, serif", "baskerville": "Baskerville, serif", "sf": "-apple-system, sans-serif", "avenir": "'Avenir Next', sans-serif", "hoefler": "'Hoefler Text', serif"][font] ?? "ui-serif, serif"
        let css = """
        html,body{background:transparent!important;color:\(hex(p.ink))!important}
        body{font-family:\(fam)!important;font-size:\(Int(size))px!important;line-height:\(lines)!important;-webkit-text-size-adjust:100%;overflow-wrap:break-word;hyphens:auto;-webkit-hyphens:auto;widows:2;orphans:2}
        body *{color:inherit!important;background-color:transparent!important;font-family:inherit!important;max-width:100%}
        p,li,div{font-size:1em!important;line-height:inherit!important}
        h1,h2,h3,h4{line-height:1.25!important;break-after:avoid;hyphens:none;-webkit-hyphens:none}
        a{color:\(hex(p.accent))!important;text-decoration:none}
        h1 a,h2 a,h3 a,h4 a,h5 a,h6 a,a[data-alone]{color:inherit!important}
        a *{text-decoration:none!important}
        ::selection{background:\(hex(p.accent.opacity(0.28)))}
        \(Highlights.all.map { "::highlight(c-\($0.id)){background-color:\(hex($0.fill(p)))}" }.joined())
        ::highlight(noted){text-decoration:underline;text-decoration-color:\(hex(p.muted));text-decoration-thickness:1.5px}
        ::highlight(flash){background-color:\(hex(p.accent.opacity(0.3)))}
        """
        return DeckLook(css: css, size: size, lines: lines, text: readWidth, top: phone ? max(28, safe.top + 8) : 64, bottom: phone ? max(40, safe.bottom + 18) : 58, scroll: scroll)
    }
}

/// On a Mac the buttons come when the pointer goes to the top or bottom of the window, and go when it leaves.
private struct PointerNear: ViewModifier {
    let on: Bool; let near: (Bool) -> Void
    @State private var was = false
    @State private var h: CGFloat = 800
    func body(content: Content) -> some View {
        if on { content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h = $0 }
            .onContinuousHover { x in
                var n = false; if case .active(let pt) = x { n = pt.y < 70 || (was && (pt.y < 110 || pt.y > h - 130)) }
                if n != was { was = n; near(n) }
            }
        } else { content }
    }
}

/// The chapters, and what you have highlighted.
struct BookContents: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let book: Book; let epub: Epub?; let count: Int; let here: Int
    let go: (Int, Landing) -> Void
    @State private var tab = 0
    var body: some View {
        let l = m.marks(in: book)
        NavigationStack {
            ScrollViewReader { r in
                List {
                    if tab == 1 {
                        if l.isEmpty { Text("Hold a word while reading, drag to take in more, then pick a colour.").font(.system(size: 15)).foregroundStyle(p.muted).listRowBackground(Color.clear) }
                        ForEach(l) { x in Button { go(x.i, BookAsk(book, x).landing ?? .first) } label: { BookMarkRow(x: x) }.modifier(BookMarkMenu(x: x)).listRowBackground(p.pane) }
                    } else if let e = epub {
                        if e.toc.isEmpty { ForEach(e.spine.indices, id: \.self) { i in row("Part \(i + 1)", i, i == here, .first).id(i) } }
                        let now = e.toc.lastIndex { (e.spineIndex($0.href) ?? .max) <= here }
                        ForEach(Array(e.toc.enumerated()), id: \.offset) { n, t in if let i = e.spineIndex(t.href) { row(t.title, i, n == now, t.href.contains("#") ? .anchor(t.href.components(separatedBy: "#").last ?? "") : .first, t.depth).id(n) } }
                            .onAppear { if let now { r.scrollTo(now, anchor: .center) } }
                    } else { ForEach(0..<count, id: \.self) { i in row("Page \(i + 1)", i, i == here, .first).id(i) }.onAppear { r.scrollTo(here, anchor: .center) } }
                }
            }
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .top, spacing: 0) { Picker("", selection: $tab) { Text("Contents").tag(0); Text(l.isEmpty ? "Highlights" : "Highlights (\(l.count))").tag(1) }.pickerStyle(.segmented).padding(.horizontal, 20).padding(.vertical, 8).background(.bar) }
            .background(GlassBack())
            .navigationTitle(book.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { BookShare.shared.share(book) } } label: { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Share book") }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }.tint(p.accent)
    }
    private func row(_ t: String, _ i: Int, _ on: Bool, _ l: Landing, _ indent: Int = 0) -> some View {
        Button { go(i, l) } label: { HStack { Text(t).fontWeight(on ? .semibold : .regular).foregroundStyle(on ? p.accent : p.ink).padding(.leading, CGFloat(indent) * 14); Spacer() }.contentShape(Rectangle()) }.listRowBackground(p.pane)
    }
}

// MARK: PDF
private final class PlainPDF: PDFView {
    var shown: () -> Void = {}, copied: () -> Void = {}
    override func copy(_ s: Any?) { copied() }
    override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { shown() } }       // SwiftUI may make a spare one that is never shown
    override func canPerformAction(_ a: Selector, withSender s: Any?) -> Bool { Mac.on ? super.canPerformAction(a, withSender: s) : false }
}
/// A PDF, a page at a time or scrolled up and down; the Mac shows two side by side. Highlights are drawn over it; the file isn't changed.
struct PDFPages: UIViewRepresentable {
    let deck: Deck, pager: Pager, data: Data
    @Binding var count: Int
    let marks: [BookMark], start: (Int, Landing), dark: Bool, scroll: Bool, tap: (Double) -> Void, moved: () -> Void
    func makeCoordinator() -> Coord { Coord(self) }
    func makeUIView(context: Context) -> PDFView {
        let v = PlainPDF(), c = context.coordinator; c.v = v; v.shown = { [weak c] in c?.join() }; v.copied = { [weak v, deck] in if let s = v?.currentSelection?.string { deck.copy(s.replacingOccurrences(of: "-\n", with: "")) } }
        v.displayDirection = scroll ? .vertical : .horizontal; v.displayMode = scroll ? (Mac.on ? .twoUpContinuous : .singlePageContinuous) : Mac.on ? .twoUp : .singlePage
        if !scroll {
            if Mac.on { let g = UIPanGestureRecognizer(target: c, action: #selector(Coord.swiped)); g.allowedScrollTypesMask = .continuous; g.allowedTouchTypes = []; g.delegate = c; v.addGestureRecognizer(g) }        // two fingers on the trackpad
            else { v.usePageViewController(true, withViewOptions: nil) }
        }
        v.backgroundColor = dark ? UIColor(white: 0.1, alpha: 1) : UIColor(white: 0.94, alpha: 1); v.pageShadowsEnabled = Mac.on
        v.document = PDFDocument(data: data); v.autoScales = true
        let nc = NotificationCenter.default
        nc.addObserver(c, selector: #selector(Coord.changed), name: .PDFViewPageChanged, object: v)
        nc.addObserver(c, selector: #selector(Coord.picked), name: .PDFViewSelectionChanged, object: v)
        let t = UITapGestureRecognizer(target: c, action: #selector(Coord.tapped)); t.delegate = c; v.addGestureRecognizer(t)
        c.paint(marks); let s = start
        DispatchQueue.main.async { count = v.document?.pageCount ?? 1; c.parent.deck.i = s.0; c.go(s.0, .first); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { c.go(s.0, s.1); DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { c.ready = true } } }       // again once it has its size, or it opens a little further on each time
        return v
    }
    func updateUIView(_ v: PDFView, context: Context) { let c = context.coordinator; c.parent = self; if c.shown != marks { c.paint(marks) }; v.backgroundColor = dark ? UIColor(white: 0.1, alpha: 1) : UIColor(white: 0.94, alpha: 1) }
    @MainActor final class Coord: NSObject, UIGestureRecognizerDelegate {
        var parent: PDFPages, ready = false, shown: [BookMark] = []
        weak var v: PDFView?
        private var drawn: [(PDFPage, PDFAnnotation)] = [], wait: Task<Void, Never>?
        init(_ p: PDFPages) { parent = p }
        /// The buttons and keys work this view.
        func join() {
            guard let v else { return }
            func scroller(_ x: UIView) -> UIScrollView? { (x as? UIScrollView) ?? x.subviews.lazy.compactMap { scroller($0) }.first }
            parent.pager.view = scroller(v)
            parent.deck.other = Deck.Other(who: self, turn: { [weak v] d in if d > 0 { v?.goToNextPage(nil) } else { v?.goToPreviousPage(nil) } }, go: { [weak self] i, l in self?.go(i, l) }, clear: { [weak v] in v?.clearSelection() })
        }
        func go(_ i: Int, _ l: Landing) {
            guard let v, let pg = v.document?.page(at: i) else { return }
            v.go(to: pg)
            if case .words(let b, let h, let a) = l, let s = pg.string {
                var t: [UInt8] = [], at: [Int] = []; for (k, u) in s.utf16.enumerated() { let c = u > 64 && u < 91 ? u + 32 : u; if (c > 96 && c < 123) || (c > 47 && c < 58) { t.append(UInt8(c)); at.append(k) } }
                let hay = Data(t); func find(_ x: String, _ skip: Int) -> Int? { x.isEmpty ? nil : hay.range(of: Data(x.utf8)).map { $0.lowerBound + skip } }
                if !h.isEmpty, let k = find(b + h + a, b.utf8.count) ?? find(b + h, b.utf8.count) ?? find(h + a, 0) ?? find(h, 0), let sel = pg.selection(for: NSRange(location: at[k], length: at[k + h.utf8.count - 1] + 1 - at[k])) {
                    sel.color = UIColor.systemBlue.withAlphaComponent(0.3); v.highlightedSelections = [sel]; DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak v] in v?.highlightedSelections = nil }
                }
            }
        }
        func paint(_ l: [BookMark]) {
            shown = l; for (p, a) in drawn { p.removeAnnotation(a) }; drawn = []
            guard let d = v?.document else { return }
            for x in l { guard let pg = d.page(at: x.i), let s = pg.selection(for: NSRange(location: x.s, length: x.e - x.s)) else { continue }
                for line in s.selectionsByLine() { let a = PDFAnnotation(bounds: line.bounds(for: pg), forType: .highlight, withProperties: nil); a.color = UIColor(Highlights.of(x.color)?.swatch ?? .gray).withAlphaComponent(0.4); a.userName = x.id; pg.addAnnotation(a); drawn.append((pg, a)) } }
        }
        @objc func changed() { guard ready, let v, let pg = v.currentPage, let i = v.document?.index(for: pg), parent.deck.i != i else { return }; parent.deck.i = i; parent.deck.hit = nil; parent.moved() }
        @objc func picked() {
            wait?.cancel(); wait = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(220)); guard let self, !Task.isCancelled, let v else { return }
                guard let s = v.currentSelection, let pg = s.pages.first, let i = v.document?.index(for: pg), let q = s.string?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty, s.numberOfTextRanges(on: pg) > 0 else { if parent.deck.sel != nil { parent.deck.sel = nil }; return }
                let a = s.range(at: 0, on: pg), z = s.range(at: s.numberOfTextRanges(on: pg) - 1, on: pg), e = z.location + z.length
                let r = v.convert(s.bounds(for: pg), from: pg), h = max(1, v.bounds.height); parent.deck.see(r.minY / h, r.maxY / h)
                parent.deck.hit = nil; parent.deck.sel = BookSel(i: i, s: a.location, e: e, q: (pg.string as NSString?)?.substring(with: NSRange(location: a.location, length: e - a.location)).replacingOccurrences(of: "-\n", with: "").replacingOccurrences(of: "\n", with: " ") ?? q)
            }
        }
        private var swept = false
        @objc func swiped(_ g: UIPanGestureRecognizer) {
            if g.state == .began { swept = false }
            let t = g.translation(in: g.view); if !swept, abs(t.x) > 40, abs(t.x) > abs(t.y) * 1.5 { swept = true; parent.deck.turn(t.x < 0 ? 1 : -1) }
        }
        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let v else { return }; let pt = g.location(in: v)
            if parent.deck.sel == nil, let pg = v.page(for: pt, nearest: false) { let q = v.convert(pt, to: pg); if let a = drawn.first(where: { $0.0 == pg && $0.1.bounds.insetBy(dx: -3, dy: -3).contains(q) }), let id = a.1.userName { let y = pt.y / max(1, v.bounds.height); parent.deck.see(y - 0.05, y + 0.05); parent.deck.hit = id; return } }
            parent.tap(pt.x / max(1, v.bounds.width))
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }
    }
}
