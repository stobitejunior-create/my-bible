// The reading screen: one chapter, the toolbar on top (hides while you read down, returns when you scroll up),
// swipe sideways for the next or previous chapter, tap verses (one or several) for the highlight bar; More opens the
// verse view. Also: listening, full screen, and a second version under each verse.

import SwiftUI

struct ReaderView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @State private var selected: Set<Int> = []        // verses picked (the highlight bar is open while any are)
    @State private var speaker = Speaker()
    @State private var auto = AutoScroll()
    @State private var slides = false
    @State private var wordMenu: WordSpot? = nil     // the word being held, or the one whose Strong's is open
    @State private var wordSel: WordSel? = nil       // words picked for highlighting (handles showing)
    @State private var map = WordMap()
    @State private var anchor: (s: WordSpot, at: CGPoint, moved: Bool)? = nil   // the word first held
    @State private var grab: CGSize? = nil           // from the finger to the word the handle is on
    @GestureState private var dragging = false
    @State private var pressedAt = Date.distantPast
    @State private var holding = false               // a finger is picking words: the page must not scroll or turn
    @State private var showExit = false
    @State private var exitTask: Task<Void, Never>?
    @Environment(\.horizontalSizeClass) private var hsize
    @State private var sheet: Sheet? = nil
    @State private var side: (word: String, id: String)? = nil       // the Mac shows Strong's beside the page
    @State private var pager = Pager()
    @AppStorage("readWidth") private var readWidth = Mac.readWidth
    @State private var barHidden = false
    @State private var lastY: CGFloat = 0
    @State private var pull = Pull()
    @State private var turnDir = 1
    @State private var flash: Int? = nil
    @State private var scrollTo: Int? = nil
    @State private var tapTask: Task<Void, Never>?
    @State private var said: String? = nil           // a few words shown for a moment after a double tap
    @State private var sayTask: Task<Void, Never>?

    enum Sheet: Identifiable { case verse(Int), books, versions, settings, search, menu, marks, bookmarks, history, sync, strongs(String, String), image(String, String), icloud, slides
        var id: String { "\(self)" } }

    var body: some View {
        ZStack(alignment: .bottom) {
            GlassBack(quiet: true)
            chapterScroll
                .id("\(m.book).\(m.chapter).\(m.version)")
                .transition(.asymmetric(insertion: .move(edge: turnDir > 0 ? .trailing : .leading), removal: .move(edge: turnDir > 0 ? .leading : .trailing)))
                .modifier(Pulled(pull: pull))
            if let ws = wordSel {
                if !holding {    // out of the way while a finger is picking words
                    WordBar(sel: ws, close: { withAnimation(.snappy) { wordSel = nil } }).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            } else if !selected.isEmpty {
                HighlightBar(verses: selected.sorted(), close: { withAnimation(.snappy) { selected = [] } }, more: { v in sheet = .verse(v); selected = [] })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if speaker.on {
                ListenBar(speaker: speaker).padding(.bottom, hideNav ? 0 : NavBar.room).transition(.move(edge: .bottom).combined(with: .opacity))
            } else if auto.on {
                AutoBar(auto: auto).padding(.bottom, hideNav ? 0 : NavBar.room).transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let said {
                Text(said).font(.system(size: 14, weight: .semibold)).foregroundStyle(p.ink).padding(.horizontal, 18).frame(height: 38).glass(p, tint: p.card.opacity(0.5))
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, 14).transition(.opacity.combined(with: .move(edge: .top))).allowsHitTesting(false)
            }
            if m.fullScreen && showExit {
                Button { withAnimation(.snappy) { m.fullScreen = false; showExit = false } } label: {
                    Label("Exit full screen", systemImage: "arrow.down.right.and.arrow.up.left").font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14).frame(height: 34).foregroundStyle(p.ink).glass(p, touch: true)
                }
                .frame(maxHeight: .infinity, alignment: .top).padding(.top, 10)
                .transition(.opacity)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if !barHidden && !m.fullScreen { topBar.transition(.move(edge: .top).combined(with: .opacity)) } }
        .safeAreaInset(edge: .trailing, spacing: 0) {
            if let side {
                StrongsView(word: side.word, id: side.id, highlight: wordMenu == nil ? nil : { self.side = nil; highlightHeld() }, close: closeSide) { b, c, v in open(b, c, verse: v) }
                    .id(side.word + side.id).frame(width: 400).overlay(alignment: .leading) { Rectangle().fill(p.line).frame(width: 1).ignoresSafeArea() }.transition(.move(edge: .trailing))
            }
        }
        .clipped()
        .keys(key)
        .task(id: "\(m.book).\(m.chapter).\(m.version).\(m.godOn).\(p.dark)") { await ready() }
        .animation(.snappy(duration: 0.25), value: barHidden)
        .animation(.snappy(duration: 0.25), value: holding)
        .animation(.snappy(duration: 0.25), value: m.fullScreen)
        .animation(.snappy(duration: 0.25), value: speaker.on)
        .animation(.snappy(duration: 0.25), value: auto.on)
        .statusBarHidden(m.fullScreen && m.tab == .bible)
        .persistentSystemOverlays(m.fullScreen && m.tab == .bible ? .hidden : .automatic)
        .onChange(of: hideNav, initial: true) { _, h in withAnimation(.snappy(duration: 0.25)) { m.navHidden = h } }
        .onChange(of: m.jump) { _, j in if let j { m.jump = nil; open(j.b, j.c, verse: j.v > 0 ? j.v : nil) } }
        .onChange(of: m.tab) { _, t in if t == .bible { barHidden = false } else { selected = []; wordMenu = nil; wordSel = nil } }
        .onChange(of: m.fontSize) { wordMenu = nil; wordSel = nil }
        .onChange(of: m.paragraphs) { wordMenu = nil; wordSel = nil; selected = [] }
        .onChange(of: m.autoStart) { _, go in if go { m.autoStart = false; sheet = nil; speaker.stop(); selected = []; wordSel = nil; withAnimation(.snappy) { auto.start() } } }
        .onChange(of: m.ask) { _, a in
            guard let a else { return }; m.ask = nil
            switch a { case .search: sheet = .search; case .books: sheet = .books; case .versions: sheet = .versions; case .settings: sheet = .settings
            case .next: if sheet == nil { turn(1) }; case .back: if sheet == nil { turn(-1) }; case .listen: if speaker.on { speaker.stop() } else { auto.stop(); listen() }
            case .marks: sheet = .marks; case .bookmarks: sheet = .bookmarks; case .history: sheet = .history }
        }
        .onChange(of: !selected.isEmpty || picking || sheet != nil || m.tab != .bible, initial: true) { _, h in auto.hold = h }
        .onChange(of: dragging) { _, d in holding = d; if !d { grab = nil; pressedAt = Date() } }
        .fullScreenCover(isPresented: $slides) { SlideshowView { b, c, v in open(b, c, verse: v) }.carry(m, p) }
        .onAppear { if let x = UserDefaults.standard.string(forKey: "openStrongs") { if Mac.on { side = ("word", x) } else { sheet = .strongs("word", x) } } }      // a launch argument only, like openTab
        .sheet(item: $sheet, onDismiss: { if sheet == nil, wordSel == nil, !holding { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if sheet == nil, !holding { withAnimation { wordMenu = nil } } } } }) { s in sheetView(s).carry(m, p) }
        .onChange(of: m.book) { selected = []; wordMenu = nil; wordSel = nil; holding = false }
        .onChange(of: m.chapter) { selected = []; wordMenu = nil; wordSel = nil; holding = false }
        .onChange(of: m.version) { wordMenu = nil; wordSel = nil; holding = false }
        .onAppear {
            auto.speed = { 14 * m.autoSpeed * m.fontSize / 20 }
            auto.onEnd = { guard m.next(1) != nil else { return false }; turn(1); return true }
            speaker.onChapterEnd = { [self] in
            guard m.next(1) != nil else { return }
            turn(1)
            Task { try? await Task.sleep(for: .milliseconds(700)); listen() }
        } }
    }

    private func closeSide() { withAnimation(.snappy) { side = nil; wordMenu = nil } }
    /// Left and right turn the chapter; space goes down a screen, then on to the next chapter.
    private func key(_ k: Key) -> Bool {
        guard m.tab == .bible, sheet == nil, !slides else { return false }
        switch k {
        case .left: turn(-1); case .right: turn(1)
        case .space, .pageDown: if !pager.page(1) { turn(1) }
        case .spaceBack, .pageUp: if !pager.page(-1) { turn(-1) }
        case .esc:
            if side != nil { closeSide() } else if wordSel != nil || !selected.isEmpty { withAnimation(.snappy) { wordSel = nil; selected = [] } } else if m.fullScreen { withAnimation(.snappy) { m.fullScreen = false } } else { return false }
        default: return pager.scroll(k) }
        return true
    }
    private var hideNav: Bool { barHidden || m.fullScreen || wordSel != nil || !selected.isEmpty }

    private func listen(from: Int = 1) {
        let verses = Bible.chapter(m.version, m.book, m.chapter).enumerated().map { ($0.offset + 1, VerseText.plain($0.element)) }
        speaker.play(verses, from: from, rate: m.speechRate)
    }
    // MARK: words
    /// The Strong's numbers for a word on the page. Versions without numbers of their own use the KJV's word in the same verse.
    private func strongsFor(_ v: Int, _ w: Int) -> (word: String, ids: [String])? {
        let raw = Bible.verse(m.version, m.book, m.chapter, v)
        guard let k = VerseText.fullIndex(raw, godOnly: m.godOn)[safe: w], k >= 0 else { return nil }
        let t = VerseText.shown(raw), ws = VerseText.words(t)
        guard let r = ws[safe: k] else { return nil }
        let word = String(t[r]).trimmingCharacters(in: .punctuationCharacters.union(.symbols))
        if m.ver.strongs { let ids = VerseText.wordStrongs(raw)[safe: k] ?? []; return ids.isEmpty ? nil : (word, ids) }
        guard let x = VerseText.borrowed(word, at: Double(k) / Double(max(1, ws.count)), kjv: Bible.verse("kjv", m.book, m.chapter, v)) else { return nil }
        return (x.word.lowercased() == word.lowercased() ? word : "\(word)” · KJV “\(x.word)", x.ids)
    }
    /// Hold a word and its Strong's opens; slide instead to highlight more words (into other verses too).
    private func press(_ v: Int, _ state: UIGestureRecognizer.State, _ local: CGPoint) {
        guard let f = map.frame(v) else { return }
        let pt = CGPoint(x: local.x + f.minX, y: local.y + f.minY)
        switch state {
        case .began:
            guard let s = map.spot(pt) else { return }
            anchor = (s, pt, false); holding = true
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(.snappy(duration: 0.2)) {
                selected = []
                if strongsFor(s.v, s.w) == nil { wordMenu = nil; wordSel = WordSel(a: s, b: s) } else { wordSel = nil; wordMenu = s }
            }
            // still on the word a moment later: open it without waiting for the finger to lift
            Task { try? await Task.sleep(for: .milliseconds(350)); if let a = anchor, a.s == s, !a.moved, wordMenu == s { anchor = nil; holding = false; pressedAt = Date(); openStrongs(s) } }
        case .changed:
            guard let a = anchor, a.moved || hypot(pt.x - a.at.x, pt.y - a.at.y) > 12, let s = map.spot(pt) else { return }
            if !a.moved { if s == a.s { return }; anchor?.moved = true }
            select(min(a.s, s), max(a.s, s))
        case .ended, .cancelled, .failed:
            if let a = anchor { anchor = nil; holding = false; pressedAt = Date(); if !a.moved, wordMenu == a.s { if state == .ended { openStrongs(a.s) } else { wordMenu = nil } } }
        default: break
        }
    }
    private func select(_ a: WordSpot, _ b: WordSpot) {
        let ns = WordSel(a: a, b: b)
        if wordSel != ns { wordMenu = nil; wordSel = ns; UISelectionFeedbackGenerator().selectionChanged() }
    }
    /// The highlight handles. They sit over the whole chapter, so a handle can go from verse to verse.
    private var wordOverlay: some View {
        GeometryReader { g in
            if let s = wordSel, let a = map.rect(s.a), let b = map.rect(s.b) {
                handle(top: true).highPriorityGesture(drag(start: true)).position(x: a.minX - 1, y: a.midY - 6)
                handle(top: false).highPriorityGesture(drag(start: false)).position(x: b.maxX + 1, y: b.midY + 6)
            }
        }
    }
    private func handle(top: Bool) -> some View {
        let h = m.fontSize * 1.3
        return VStack(spacing: 0) {
            if top { Circle().fill(p.accent).frame(width: 12, height: 12) }
            Capsule().fill(p.accent).frame(width: 2.5, height: h)
            if !top { Circle().fill(p.accent).frame(width: 12, height: 12) }
        }
        .frame(width: 40, height: h + 36).contentShape(Rectangle())
    }
    private func drag(start: Bool) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("chapter"))
            .updating($dragging) { _, d, _ in d = true }
            .onChanged { g in
                guard let s = wordSel else { return }
                if grab == nil, let r = map.rect(start ? s.a : s.b) { grab = CGSize(width: (start ? r.minX + 2 : r.maxX - 2) - g.startLocation.x, height: r.midY - g.startLocation.y) }
                let o = grab ?? .zero
                guard let w = map.spot(CGPoint(x: g.location.x + o.width, y: g.location.y + o.height)) else { return }
                if start { select(min(w, s.b), s.b) } else { select(s.a, max(w, s.a)) }
            }
    }
    private func openStrongs(_ s: WordSpot) { if let x = strongsFor(s.v, s.w) { let ids = x.ids.joined(separator: " "); if Mac.on { withAnimation(.snappy) { side = (x.word, ids) } } else { sheet = .strongs(x.word, ids) } } else { wordMenu = nil } }
    /// From the Strong's page: highlight the word instead.
    private func highlightHeld() { guard let w = wordMenu else { return }; sheet = nil; Task { try? await Task.sleep(for: .milliseconds(350)); withAnimation(.snappy) { wordMenu = nil; wordSel = WordSel(a: w, b: w) } } }

    private func startSlides() {
        sheet = nil
        if speaker.on { speaker.stop() }
        Task { try? await Task.sleep(for: .milliseconds(450)); slides = true }
    }
    private func peekExit() {
        guard m.fullScreen else { return }
        withAnimation { showExit = true }
        exitTask?.cancel()
        exitTask = Task { try? await Task.sleep(for: .seconds(2.5)); if !Task.isCancelled { withAnimation { showExit = false } } }
    }

    // MARK: top bar
    private var topBar: some View {
        HStack(spacing: 6) {
            if Mac.on {
                HStack(spacing: 0) {
                    Button { withAnimation(.snappy) { m.sideOff.toggle() } } label: { Image(systemName: "sidebar.left").font(.system(size: 16)).frame(width: 42, height: 44) }.accessibilityLabel("Sidebar")
                    Button { turn(-1) } label: { Image(systemName: "chevron.left").font(.system(size: 16, weight: .medium)).frame(width: 38, height: 44) }.disabled(m.next(-1) == nil).accessibilityLabel("Previous chapter")
                    Button { turn(1) } label: { Image(systemName: "chevron.right").font(.system(size: 16, weight: .medium)).frame(width: 38, height: 44) }.disabled(m.next(1) == nil).accessibilityLabel("Next chapter")
                }.padding(.horizontal, 5).glass(p, touch: true)
            }
            Button { sheet = .menu } label: { Image(systemName: Mac.on ? "ellipsis" : "line.3.horizontal").font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44).contentShape(Circle()) }.glass(p, Circle(), touch: true)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                Button { sheet = .books } label: { Text(Bible.ref(m.book, m.chapter)).font(.system(size: 15, weight: .semibold)).padding(.leading, 16).padding(.trailing, 11).frame(height: 44).lineLimit(1).fixedSize(horizontal: Mac.on, vertical: false) }
                Rectangle().fill(p.line).frame(width: 1, height: 16)
                Button { sheet = .versions } label: { Text(m.ver.abbr).font(.system(size: 12, weight: .semibold)).tracking(0.6).foregroundStyle(p.muted).padding(.leading, 11).padding(.trailing, 16).frame(height: 44).lineLimit(1).fixedSize() }
            }
            .glass(p, touch: true)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
            Button { sheet = .search } label: { Image(systemName: "magnifyingglass").font(.system(size: 16)).frame(width: 34, height: 44) }
            Button { if speaker.on { speaker.stop() } else { auto.stop(); listen() } } label: { Image(systemName: speaker.on ? "speaker.wave.2.fill" : "headphones").font(.system(size: 16)).frame(width: 34, height: 44) }
            Button { sheet = .settings } label: { Text("Aa").font(.system(size: 15, weight: .medium)).frame(width: 36, height: 44) }
            }.padding(.horizontal, 5).glass(p, touch: true)
        }
        .foregroundStyle(p.ink)
        .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 8)
        .background { LinearGradient(stops: [.init(color: p.bg, location: 0), .init(color: p.bg.opacity(0.85), location: 0.55), .init(color: p.bg.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom).padding(.bottom, -14).ignoresSafeArea(edges: .top).allowsHitTesting(false) }
    }

    // MARK: the chapter
    private var chapterScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if m.godOn { Text("God’s words only").font(.system(size: 13, weight: .medium)).foregroundStyle(p.muted).padding(.leading, m.paragraphs ? 0 : 34).padding(.bottom, 12) }
                    let verses = Pages.get(m.version, m.book, m.chapter, style)
                    let cmp = m.compare.isEmpty || m.compare == m.version ? nil : Bible.version(m.compare)
                    let cmpVerses = cmp.map { Pages.get($0.id, m.book, m.chapter, VerseText.Style(red: p.red.opacity(0.8), ink: p.muted, faint: p.faint, underline: .clear, showRed: m.redLetters && $0.marked, strongs: false, godOnly: false), words: false) } ?? []
                    let shown = verses.filter { !m.godOn || VerseText.hasGod($0.raw) }
                    if m.godOn && shown.isEmpty {
                        Text("No words spoken directly by God are recorded in this chapter.").font(.system(size: 15)).foregroundStyle(p.muted).padding(.top, 10)
                    }
                    if m.paragraphs && cmp == nil {
                        ForEach(flow(shown), id: \.first!.i) { part in
                            if !m.godOn, let t = part[0].title { Text(t).font(Fonts.font(m.font, m.fontSize * 0.86).italic()).foregroundStyle(p.muted).padding(.bottom, 10) }
                            FlowRow(verses: part.map { x in
                                let n = x.i + 1, mk = m.mark(m.book, m.chapter, n)
                                return FlowVerse(n: n, text: x.text, whole: mk.flatMap { Highlights.of($0.color)?.fill(p) }, fills: wordFills(x.raw, mk), sel: shownSel?.range(n, x.count),
                                                 tint: selected.contains(n) ? p.accent.opacity(0.2) : flash == n || speaker.verse == n ? p.accent.opacity(0.12) : nil, note: !(mk?.note ?? "").isEmpty)
                            }, map: map, onPress: press, onTap: tap).id(part[0].i + 1)
                        }
                    } else {
                        ForEach(shown, id: \.i) { x in
                            let i = x.i
                            if !m.godOn, let t = x.title { Text(t).font(Fonts.font(m.font, m.fontSize * 0.86).italic()).foregroundStyle(p.muted).padding(.bottom, 10).padding(.leading, 34) }
                            let mk = m.mark(m.book, m.chapter, i + 1)
                            VerseRow(v: x, fills: wordFills(x.raw, mk), sel: shownSel?.range(i + 1, x.count), map: map, onPress: { st, pt in press(i + 1, st, pt) },
                                     second: cmpVerses[safe: i], secondLabel: cmp?.abbr ?? "", wide: hsize == .regular, mark: mk,
                                     selected: selected.contains(i + 1), flash: flash == i + 1 || speaker.verse == i + 1)
                                .equatable()
                                .id(i + 1)
                                .onTapGesture { tap(i + 1) }
                        }
                    }
                    footer.padding(.top, 40)
                }
                .frame(maxWidth: readWidth, alignment: .leading)
                .overlay { wordOverlay }
                .coordinateSpace(.named("chapter"))
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in wordMenu = nil; wordSel = nil }
                .background(alignment: .top) { PageFinder { auto.page = $0; pager.view = $0 }.frame(width: 1, height: 1) }
                .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, wordSel != nil || !selected.isEmpty ? 240 : 140)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(holding)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in onScroll(y) }
            .simultaneousGesture(swipe)
            .onTapGesture(count: 2) { toggleGod(at: nil) }       // beside or below the verses
            .onAppear { if let v = scrollTo { proxy.scrollTo(row(v), anchor: .center); flashVerse(v); scrollTo = nil } }
            .onChange(of: scrollTo) { _, v in if let v { withAnimation { proxy.scrollTo(row(v), anchor: .center) }; flashVerse(v); scrollTo = nil } }
            .onChange(of: speaker.verse) { _, v in if let v { withAnimation(.easeInOut(duration: 0.5)) { proxy.scrollTo(row(v), anchor: UnitPoint(x: 0.5, y: 0.35)) } } }
        }
    }
    /// The words picked, or the one word being held.
    private var shownSel: WordSel? { wordSel ?? wordMenu.map { WordSel(a: $0, b: $0) } }
    private func tap(_ v: Int) {
        if holding || Date().timeIntervalSince(pressedAt) < 0.4 { return }
        if wordMenu != nil || wordSel != nil { withAnimation(.snappy) { wordMenu = nil; wordSel = nil }; return }
        // the first tap waits a moment, in case it is a double tap; once a verse is picked the rest are picked at once
        if let t = tapTask { t.cancel(); tapTask = nil; toggleGod(at: v); return }
        if selected.isEmpty { tapTask = Task { @MainActor in try? await Task.sleep(for: .milliseconds(260)); if !Task.isCancelled { tapTask = nil; pick(v) } } } else { pick(v) }
    }
    private func pick(_ v: Int) { withAnimation(.snappy(duration: 0.22)) { if selected.contains(v) { selected.remove(v) } else { selected.insert(v) } } }
    /// Double tap: God's words only, or the whole chapter again, staying at the verse you tapped.
    private func toggleGod(at v: Int?) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard m.ver.marked else { say("God’s words aren’t marked in the \(m.ver.abbr)"); return }
        wordMenu = nil; wordSel = nil; selected = []
        m.godOnly.toggle(); say(m.godOnly ? "God’s words only" : "Whole chapter")
        guard let v else { return }
        let near = m.godOnly ? Bible.chapter(m.version, m.book, m.chapter).enumerated().filter { VerseText.hasGod($0.element) }.map { $0.offset + 1 }.min { abs($0 - v) < abs($1 - v) } : v
        if let near { Task { @MainActor in try? await Task.sleep(for: .milliseconds(60)); scrollTo = near } }
    }
    private func say(_ s: String) {
        sayTask?.cancel(); withAnimation(.snappy) { said = s }
        sayTask = Task { @MainActor in try? await Task.sleep(for: .seconds(1.4)); if !Task.isCancelled { withAnimation(.easeOut(duration: 0.4)) { said = nil } } }
    }
    /// The chapter as paragraphs.
    private func flow(_ l: [PageVerse]) -> [[PageVerse]] {
        FlowRow.split(l, ends: { x in String(x.body.characters).last { !" ”’\"')]".contains($0) }.map { ".?!".contains($0) } ?? false }, starts: { !m.godOn && $0.title != nil })
    }
    /// Where to scroll for a verse: itself, or the paragraph it is in (the last one that starts at or before it).
    private func row(_ v: Int) -> Int {
        guard m.paragraphs, m.compare.isEmpty || m.compare == m.version else { return v }
        return flow(Pages.get(m.version, m.book, m.chapter, style).filter { !m.godOn || VerseText.hasGod($0.raw) }).last { $0[0].i < v }.map { $0[0].i + 1 } ?? v
    }
    private var style: VerseText.Style { VerseText.Style(red: p.red, ink: p.ink, faint: p.faint, underline: p.faint.opacity(0.7), showRed: m.redLetters && m.ver.marked, strongs: m.strongs && m.ver.strongs, godOnly: m.godOn) }
    /// Make the chapters on either side ready, once this one has settled.
    private func ready() async {
        try? await Task.sleep(for: .milliseconds(450)); if Task.isCancelled { return }
        let v = m.version, st = style, near = [m.next(1), m.next(-1)].compactMap { $0 }
        await Task.detached(priority: .utility) { for (b, c) in near { _ = Pages.get(v, b, c, st) } }.value
    }
    private func wordFills(_ raw: String, _ mk: Mark?) -> [Int: Color] {
        guard let ws = mk?.words, !ws.isEmpty else { return [:] }
        let t = VerseText.shown(raw), cols = VerseText.wordColors(t, VerseText.words(t), ws)
        var out: [Int: Color] = [:]
        for (k, f) in VerseText.fullIndex(raw, godOnly: m.godOn).enumerated() { if f >= 0, let c = cols[safe: f] ?? nil, let h = Highlights.of(c) { out[k] = h.fill(p) } }
        return out
    }
    private func flashVerse(_ v: Int) { flash = v; Task { try? await Task.sleep(for: .seconds(1.4)); withAnimation(.easeOut(duration: 0.8)) { flash = nil } } }

    private var footer: some View {
        HStack(spacing: 10) {
            if let (b, c) = m.next(-1) { Button { turn(-1) } label: { Text("‹ \(Bible.ref(b, c))") }.buttonStyle(PillStyle(p: p)) }
            if let (b, c) = m.next(1) { Button { turn(1) } label: { Text("\(Bible.ref(b, c)) ›") }.buttonStyle(PillStyle(p: p, primary: true)) }
        }
        .padding(.leading, 34)
        .contentShape(Rectangle()).onTapGesture { peekExit() }
    }

    // MARK: moving
    private func onScroll(_ y: CGFloat) {
        let d = y - lastY
        if y < -40 { peekExit() }      // pulled down at the top: the way out of full screen
        if y < 60 { if barHidden { barHidden = false }; lastY = y; return }
        if Mac.on { lastY = y; if d < -14 { peekExit() }; return }      // there is room for the bar to stay
        if d > 8 { if !barHidden { barHidden = true }; lastY = y } else if d < -14 { if barHidden { barHidden = false }; lastY = y; peekExit() }
    }
    /// Words are being picked, so a sideways drag belongs to the highlight, not the page.
    private var picking: Bool { holding || wordSel != nil || wordMenu != nil }
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { g in
                let dx = g.translation.width, dy = g.translation.height
                guard !picking else { if pull.x != 0 { pull.x = 0 }; return }
                guard abs(dx) > abs(dy) * 1.6 else { return }
                pull.x = m.next(dx < 0 ? 1 : -1) == nil ? dx / 4 : dx
            }
            .onEnded { g in
                let dx = g.translation.width, dy = g.translation.height, v = g.predictedEndTranslation.width
                if !picking, abs(dx) > abs(dy) * 1.6, abs(dx) > 70 || abs(v) > 260, m.next(dx < 0 ? 1 : -1) != nil { turn(dx < 0 ? 1 : -1) }
                else { withAnimation(.snappy) { pull.x = 0 } }
            }
    }
    func turn(_ d: Int) {
        guard let (b, c) = m.next(d) else { return }
        turnDir = d; selected = []
        withAnimation(.snappy(duration: 0.32)) { pull.x = 0; m.go(b, c) }
    }
    func open(_ b: Int, _ c: Int, verse: Int? = nil) {
        sheet = nil; selected = []; m.tab = .bible
        if speaker.on { speaker.stop() }
        auto.stop()
        turnDir = (b, c) > (m.book, m.chapter) ? 1 : -1
        withAnimation(.snappy(duration: 0.3)) { m.go(b, c) }
        if let verse { Task { try? await Task.sleep(for: .milliseconds(450)); scrollTo = verse } }
    }

    // MARK: sheets
    @ViewBuilder private func sheetView(_ s: Sheet) -> some View {
        switch s {
        case .verse(let v): VerseSheet(verse: v, open: { b, c, v in open(b, c, verse: v) }, strongs: { w, id in if Mac.on { sheet = nil; withAnimation(.snappy) { side = (w, id) } } else { sheet = .strongs(w, id) } },
                                       image: { t, r in sheet = .image(t, r) }, listen: { v in sheet = nil; listen(from: v) })
        case .books: BookPicker { b, c in open(b, c) }
        case .versions: VersionPicker()
        case .settings: SettingsSheet().presentationDetents([.medium, .large])
        case .search: SearchView { b, c, v in open(b, c, verse: v) }
        case .menu: MenuSheet(go: { next in if case .slides = next { startSlides() } else { sheet = next } }, open: { b, c, v in open(b, c, verse: v) })
        case .slides: EmptyView()
        case .marks: MarksView { b, c, v in open(b, c, verse: v) }
        case .bookmarks: SpotsView(title: "Bookmarks", bookmarks: true) { b, c, v in open(b, c, verse: v) }
        case .history: SpotsView(title: "History", bookmarks: false) { b, c, v in open(b, c, verse: v) }
        case .sync: SyncView()
        case .icloud: CloudView()
        case .strongs(let w, let id): StrongsView(word: w, id: id, highlight: wordMenu == nil ? nil : highlightHeld) { b, c, v in open(b, c, verse: v) }.presentationDetents(UIDevice.current.userInterfaceIdiom == .phone ? [.fraction(0.7), .large] : [.large])
        case .image(let t, let r): VerseImageSheet(text: t, ref: r)
        }
    }
}

struct VerseRow: View, Equatable {
    /// Drawn again only when something about this verse changes.
    static func == (a: Self, b: Self) -> Bool {
        a.v === b.v && a.second === b.second && a.sel == b.sel && a.selected == b.selected && a.flash == b.flash && a.mark == b.mark && a.fills == b.fills && a.wide == b.wide && a.secondLabel == b.secondLabel
    }
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let v: PageVerse; private var n: Int { v.i + 1 }
    var fills: [Int: Color] = [:]; var sel: ClosedRange<Int>? = nil
    let map: WordMap; let onPress: (UIGestureRecognizer.State, CGPoint) -> Void
    var second: PageVerse? = nil; var secondLabel = ""; var wide = false
    @State private var box = WordBox()
    let mark: Mark?; let selected: Bool; let flash: Bool
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                Text("\(n)").font(.system(size: max(10, m.fontSize * 0.6)).monospacedDigit()).foregroundStyle(p.faint)
                if let mk = mark, !mk.note.isEmpty { Circle().fill(p.accent.opacity(0.8)).frame(width: 6, height: 6).offset(x: 4, y: m.fontSize * 1.1) }
            }
            .frame(width: 24, alignment: .trailing)
            if let second, wide {
                HStack(alignment: .top, spacing: 18) { main; other(second.text) }
            } else {
                VStack(alignment: .leading, spacing: 6) { main; if let second { other(second.text) } }
            }
        }
        .padding(.vertical, 5).padding(.trailing, 6)
        .background(RoundedRectangle(cornerRadius: 9).fill(selected ? p.sel : flash ? p.accent.opacity(0.12) : .clear).padding(.horizontal, -6))
        .overlay(alignment: .leading) { if selected { Capsule().fill(p.accent).frame(width: 3).padding(.vertical, 8).offset(x: -6) } }
        .contentShape(Rectangle())
    }
    private var main: some View {
        v.text
            .font(Fonts.font(m.font, m.fontSize)).foregroundStyle(p.ink)
            .lineSpacing(Fonts.lineSpacing(m.spacing, m.fontSize))
            .textRenderer(WordRenderer(box: box, whole: mark.flatMap { Highlights.of($0.color)?.fill(p) }, fills: fills, sel: sel, selColor: p.accent.opacity(0.28)))
            .gesture(WordPress(action: onPress))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("chapter")) } action: { map.place(n, box, $0) }
            .onAppear { map.back(n, box) }.onDisappear { map.remove(n, box) }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 3)
    }
    private func other(_ t: Text) -> some View {
        (Text(secondLabel + "  ").font(.system(size: max(9, m.fontSize * 0.5), weight: .semibold)).foregroundColor(p.accent) + t)
            .font(Fonts.font(m.font, m.fontSize * 0.86)).foregroundStyle(p.muted)
            .lineSpacing(Fonts.lineSpacing(m.spacing, m.fontSize * 0.86))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The bar that rises when you tap verses: highlight colours, take it off, copy, share, and More for the full verse view.
struct HighlightBar: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let verses: [Int]; let close: () -> Void; let more: (Int) -> Void
    @State private var copied = false
    var body: some View {
        let colors = Set(verses.map { m.mark(m.book, m.chapter, $0)?.color ?? "" })
        let current = colors.count == 1 ? colors.first! : ""
        let anyColor = colors.contains { !$0.isEmpty }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(HighlightBar.ref(m.book, m.chapter, verses)).font(.system(size: 13, weight: .semibold)).foregroundStyle(p.muted).lineLimit(1)
                Spacer()
                Button { passage.copy(); copied = true } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 14)).frame(width: 34, height: 30) }
                ShareLink(item: passage.plain) { Image(systemName: "square.and.arrow.up").font(.system(size: 14)).frame(width: 34, height: 30) }
                Button { more(verses[0]) } label: { Text("More").font(.system(size: 14, weight: .semibold)).padding(.horizontal, 14).frame(height: 30).background(Capsule().fill(p.accent)).foregroundStyle(.white) }
            }
            .foregroundStyle(p.ink)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 10) {
                ForEach(Highlights.all) { h in
                    Button { for v in verses { m.setMark(m.book, m.chapter + 1, v, color: current == h.id ? "" : h.id) }; close() } label: {
                        Circle().fill(h.swatch).frame(width: 32, height: 32)
                            .overlay(Circle().stroke(p.accent, lineWidth: current == h.id ? 2.5 : 0).padding(-4))
                    }.accessibilityLabel(h.name)
                }
                Button { for v in verses { m.setMark(m.book, m.chapter + 1, v, color: "") }; close() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.muted).frame(width: 32, height: 32).background(Circle().fill(p.ink.opacity(0.07)))
                }.disabled(!anyColor).opacity(anyColor ? 1 : 0.35).accessibilityLabel("No highlight")
            }
        }
        .padding(16)
        .frame(maxWidth: 420)
        .glass(p, RoundedRectangle(cornerRadius: 30, style: .continuous), tint: p.card.opacity(0.45))
        .padding(.horizontal, 12).padding(.bottom, 8)
        .onChange(of: verses) { copied = false }
    }
    private var passage: Quote {
        let text = verses.map { v in (verses.count > 1 ? "\(v) " : "") + VerseText.plain(Bible.verse(m.version, m.book, m.chapter, v)) }.joined(separator: " ")
        return Quote(ref: "\(HighlightBar.ref(m.book, m.chapter, verses)) (\(m.ver.abbr))", text: text)
    }
    /// "John 3:16–18, 20"
    static func ref(_ b: Int, _ c: Int, _ vs: [Int]) -> String {
        var parts: [String] = [], i = 0
        while i < vs.count { var j = i; while j + 1 < vs.count, vs[j + 1] == vs[j] + 1 { j += 1 }; parts.append(i == j ? "\(vs[i])" : "\(vs[i])–\(vs[j])"); i = j + 1 }
        return "\(Bible.names[b]) \(c + 1):" + parts.joined(separator: ", ")
    }
}

struct PillStyle: ButtonStyle {
    let p: Palette; var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).padding(.vertical, 9)
            .foregroundStyle(primary ? .white : p.ink)
            .glass(p, tint: primary ? p.accent : nil, touch: true)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
