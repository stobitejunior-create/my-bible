// The reading screen: one chapter, the toolbar on top (hides while you read down, returns when you scroll up),
// swipe sideways for the next or previous chapter, tap verses (one or several) to pick them: dots under the words, and
// the panel in PickBar.swift. Also: listening, full screen, and a second version under each verse.

import SwiftUI

struct ReaderView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @State private var selected: Set<Int> = []        // verses picked (the highlight bar is open while any are)
    @State private var speaker = Speaker()
    @State private var auto = AutoScroll()
    @State private var slides = false
    @State private var calm: CalmLine? = nil         // calm reading (Calm.swift) is open, and began here
    @State private var wordMenu: WordSpot? = nil     // the word being held, or the one whose Strong's is open
    @State private var wordSel: WordSel? = nil       // words picked for highlighting (handles showing)
    @State private var desk = Desk()
    @State private var near: [Place] = []            // the pages made so far, besides the one being read
    @State private var cut: [Place: Int] = [:]       // pages with only their first verses so far: enough to fill the screen
    @State private var wide: CGFloat = 0
    @State private var pullFrom: CGFloat = 0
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
    @State private var flash: Int? = nil
    @State private var scrollTo: Int? = nil
    @State private var high = false                  // the verse to go to belongs at the top of the page, not the middle
    @State private var landed: CGFloat? = nil        // where the page came to rest; until you scroll from there, your place stays as it was
    @State private var since = Date()                // when this chapter came up
    @State private var noting: Task<Void, Never>?
    @State private var said: String? = nil           // a few words shown for a moment after a change
    @State private var sayTask: Task<Void, Never>?

    enum Sheet: Identifiable { case verse(Int), note(Int), books, versions, settings, search, menu, marks, bookmarks, history, plans, sync, strongs(String, String), image(String, String), icloud, backups, slides, calm
        var id: String { "\(self)" } }

    var body: some View {
        ZStack(alignment: .bottom) {
            GlassBack(quiet: true)
            ZStack {
                ForEach(places) { x in
                    let live = x == here
                    chapterPage(x, live).offset(x: CGFloat(x.at - here.at) * wide).allowsHitTesting(live).accessibilityHidden(!live).transition(.opacity)
                }
            }
            .modifier(Pulled(pull: pull))
            .contentShape(Rectangle())
            .gesture(SideSwipe(allowed: { !picking && m.tab == .bible }, moved: swiped))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { desk.size = $0; if wide != $0.width { wide = $0.width } }
            // Only this part is animated: the page itself changes at once.
            ZStack(alignment: .bottom) { bottom }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .animation(.snappy(duration: 0.2), value: selected.isEmpty).animation(.snappy(duration: 0.2), value: wordSel == nil)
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
        .safeAreaInset(edge: .top, spacing: 0) { if !barHidden && !m.fullScreen { topBar.opacity(!Mac.on && selectedRef != nil ? 0 : 1).transition(.move(edge: .top).combined(with: .opacity)) } }
        .safeAreaInset(edge: .trailing, spacing: 0) {
            if let side {
                StrongsView(word: side.word, id: side.id, highlight: wordMenu == nil ? nil : { self.side = nil; highlightHeld() }, close: closeSide) { b, c, v in open(b, c, verse: v) }
                    .id(side.word + side.id).frame(width: 400).overlay(alignment: .leading) { Rectangle().fill(p.line).frame(width: 1).ignoresSafeArea() }.transition(.move(edge: .trailing))
            }
        }
        .overlay(alignment: .top) { if !Mac.on, let s = selectedRef { pickedTitle(s) } }
        .clipShape(SidesOnly())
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
        .onChange(of: m.planGo, initial: true) { _, a in if let a { m.planGo = nil; resume(a) } }
        .onAppear {       // the app was closed while reading for a schedule: back to the same verse
            if m.jump == nil, !m.planFollow, let s = m.planNow, !s.done, s.at.i == Sched.abs(m.book, m.chapter) { m.planFollow = true; m.planMine = s.at; m.planGo = s.at }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in noteNow() }
        .onChange(of: m.tab) { was, _ in if was == .bible { noteNow() } }
        .onChange(of: m.tab) { _, t in if t == .bible { barHidden = false } else { selected = []; wordMenu = nil; wordSel = nil } }
        .onChange(of: m.fontSize) { wordMenu = nil; wordSel = nil }
        .onChange(of: m.paragraphs) { wordMenu = nil; wordSel = nil; selected = [] }
        .onChange(of: m.autoStart) { _, go in if go { m.autoStart = false; sheet = nil; speaker.stop(); selected = []; wordSel = nil; withAnimation(.snappy) { auto.start() } } }
        .onChange(of: m.ask) { _, a in
            guard let a else { return }; m.ask = nil
            switch a { case .search: sheet = .search; case .books: sheet = .books; case .versions: sheet = .versions; case .settings: sheet = .settings
            case .next: if sheet == nil { turn(1) }; case .back: if sheet == nil { turn(-1) }; case .listen: if speaker.on { speaker.stop() } else { auto.stop(); listen() }
            case .marks: sheet = .marks; case .bookmarks: sheet = .bookmarks; case .history: sheet = .history; case .plans: sheet = .plans; case .god: toggleGod(at: topVerse); case .calm: if sheet == nil, calm == nil { startCalm() } }
        }
        .onChange(of: !selected.isEmpty || picking || sheet != nil || m.tab != .bible, initial: true) { _, h in auto.hold = h }
        .onChange(of: dragging) { _, d in holding = d; if !d { grab = nil; pressedAt = Date() } }
        .fullScreenCover(item: $calm) { l in CalmView(m.version, l, speaker: speaker, went: calmWent, listen: { listen(from: $0) }, done: { calmDone($0, l) }).carry(m, p) }
        .fullScreenCover(isPresented: $slides) { SlideshowView { b, c, v in open(b, c, verse: v) }.carry(m, p) }
        .onAppear { if let x = UserDefaults.standard.string(forKey: "pickVerses") { Task { try? await Task.sleep(for: .seconds(1.5)); for v in x.split(separator: " ").compactMap({ Int($0) }) { pick(v) }; if let v = Int(UserDefaults.standard.string(forKey: "openVerse") ?? "") { selected = []; sheet = .verse(v) } } } }      // a launch argument only
        .onAppear { if let x = UserDefaults.standard.string(forKey: "openStrongs") { if Mac.on { side = ("word", x) } else { sheet = .strongs("word", x) } } }      // a launch argument only, like openTab
        .sheet(item: $sheet, onDismiss: { if sheet == nil, wordSel == nil, !holding { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if sheet == nil, !holding { withAnimation { wordMenu = nil } } } } }) { s in sheetView(s).carry(m, p) }
        .onChange(of: m.book) { selected = []; wordMenu = nil; wordSel = nil; holding = false }
        .onChange(of: m.chapter) { selected = []; wordMenu = nil; wordSel = nil; holding = false }
        .onChange(of: m.version) { wordMenu = nil; wordSel = nil; holding = false }
        .onAppear {
            auto.speed = { 14 * m.autoSpeed * m.fontSize / 20 }
            auto.onEnd = { guard m.next(1) != nil else { return false }; turn(1); return true }
            speaker.onChapterEnd = { [self] in
            guard m.next(1) != nil else { return false }
            if UIApplication.shared.applicationState == .background { turnUnseen(); listen(); return true }        // no pause: the phone may put the app to sleep in the quiet
            turn(1)
            Task { @MainActor in try? await Task.sleep(for: .milliseconds(700)); if speaker.on { listen() } }      // you may have stopped it meanwhile
            return true
        } }
    }

    // MARK: the pages
    private var here: Place { Place(ver: m.version, b: m.book, c: m.chapter) }
    /// The one being read, and those beside it.
    private var places: [Place] { let h = here; return ([h] + near.filter { $0 != h && $0.ver == h.ver && abs($0.at - h.at) <= 2 }).sorted { $0.at < $1.at } }
    private var map: WordMap { desk.page(here).map }
    private func beside(_ d: Int) -> Place? { m.next(d).map { Place(ver: m.version, b: $0.0, c: $0.1) } }
    /// Put a page on the desk, with just enough verses to fill the screen.
    private func add(_ x: Place) {
        guard !near.contains(x), x != here else { return }
        let w = max(200, min(desk.size.width, readWidth) - 80), f = m.fontSize
        var h = 0.0, n = 0
        for v in Pages.get(x.ver, x.b, x.c, style) where !m.godOn || VerseText.hasGod(v.raw) { if h > desk.size.height + 60 { break }; n += 1; h += (Double(v.body.characters.count) * f * 0.42 / w).rounded(.up) * f * 1.4 + 10 }
        cut[x] = max(1, n); near.append(x)
    }
    /// The page being read changed: keys, auto-scroll and the bar follow it.
    private func took(top: Bool) {
        let s = desk.page(here).scroll
        if top, let s { s.setContentOffset(CGPoint(x: 0, y: Pager.top(s)), animated: false) }
        pager.view = s; auto.page = s; lastY = s?.contentOffset.y ?? 0
    }

    @ViewBuilder private var bottom: some View {
        if let ws = wordSel {
            if !holding {    // out of the way while a finger is picking words
                WordBar(sel: ws, close: { withAnimation(.snappy) { wordSel = nil } }, copied: { withAnimation(.snappy) { wordSel = nil }; copied() }).transition(rise)
            }
        } else if !selected.isEmpty {
            HighlightBar(verses: selected.sorted(), close: { selected = [] }, more: { v in sheet = .verse(v); selected = [] }, note: { v in sheet = .note(v); selected = [] },
                         image: { t, r in sheet = .image(t, r); selected = [] }, listen: { v in selected = []; auto.stop(); listen(from: v) }, copied: { selected = []; copied() }, stopped: { s, v in selected = []; stopped(s, after: v) })
                .transition(rise)
        } else if speaker.on {
            ListenBar(speaker: speaker).padding(.bottom, hideNav ? 0 : NavBar.room).transition(.move(edge: .bottom).combined(with: .opacity))
        } else if auto.on {
            AutoBar(auto: auto).padding(.bottom, hideNav ? 0 : NavBar.room).transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let s = m.planNow, !hideNav {
            PlanStrip(s: s, list: { noteNow(); sheet = .plans }) { stopHere() }.padding(.bottom, Mac.on ? 0 : NavBar.room).transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
    private var rise: AnyTransition { .offset(y: 190).combined(with: .opacity) }

    private func closeSide() { withAnimation(.snappy) { side = nil; wordMenu = nil } }
    /// Left and right turn the chapter; space goes down a screen, then on to the next chapter.
    private func key(_ k: Key) -> Bool {
        guard m.tab == .bible, sheet == nil, !slides, calm == nil else { return false }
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
        speaker.play(verses, from: from, rate: m.speechRate, title: Bible.ref(m.book, m.chapter), version: m.ver.name)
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
    // MARK: calm reading
    /// From the verse picked, the one being read aloud, or the one at the top of the page.
    private func startCalm() {
        let l = CalmLine(b: m.book, c: m.chapter, v: selected.min() ?? speaker.verse ?? topVerse ?? 1), wait = sheet != nil
        noteNow(); noting?.cancel(); sheet = nil; auto.stop(); wordMenu = nil; wordSel = nil; selected = []
        if wait { Task { try? await Task.sleep(for: .milliseconds(450)); calm = l } } else { calm = l }
    }
    /// It went on to another chapter: this page goes along underneath.
    private func calmWent(_ l: CalmLine, _ chosen: Bool) {
        let voice = speaker.on; if chosen { m.planFollow = false; if voice { speaker.stop() } }
        near = []; cut = [:]; selected = []; m.go(l.b, l.c); took(top: true)
        if m.planFollow, let s = m.planNow, Sched.abs(l.b, l.c) < s.a { m.planFollow = false }
    }
    /// Back on the page, at the verse you stopped on.
    private func calmDone(_ l: CalmLine, _ from: CalmLine) {
        if l.b != m.book || l.c != m.chapter { calmWent(l, false) }
        if m.planFollowed, let s = m.planNow, case let i = Sched.abs(l.b, l.c), i >= s.a, i < s.z, s.at.i <= i { m.reached(s.id, Sched.At(i: i, v: max(1, l.v))) }
        landed = nil; calm = nil
        if l.v < 2 { took(top: true) } else if l != from { Task { @MainActor in try? await Task.sleep(for: .milliseconds(350)); high = true; scrollTo = l.v } }
        if m.planFollow { settle(1.8) }
        if m.planNow?.done == true { withAnimation(.snappy) { m.planOn = nil } }
    }
    private func peekExit() {
        guard m.fullScreen else { return }
        withAnimation { showExit = true }
        exitTask?.cancel()
        exitTask = Task { try? await Task.sleep(for: .seconds(2.5)); if !Task.isCancelled { withAnimation { showExit = false } } }
    }

    // MARK: top bar
    /// "Deuteronomy 17:10 NKJV", while verses or words are picked.
    private var selectedRef: String? {
        let vs = wordSel.map { Array($0.a.v...$0.b.v) } ?? selected.sorted()
        return vs.isEmpty ? nil : "Selected: \(HighlightBar.ref(m.book, m.chapter, vs)) \(m.ver.abbr)"
    }
    private func pickedTitle(_ s: String) -> some View {
        Text(s).font(.system(size: 15, weight: .semibold)).foregroundStyle(p.ink).lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 20).frame(maxWidth: .infinity).frame(height: 44)
            .background { p.bg.ignoresSafeArea(edges: .top) }
            .overlay(alignment: .bottom) { Rectangle().fill(p.line).frame(height: 1) }
            .transition(.opacity)
    }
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
                .overlay(alignment: .topTrailing) { if m.cloudTrouble != nil { Circle().fill(p.red).frame(width: 10, height: 10).offset(x: -3, y: 3).accessibilityLabel("iCloud needs a look") } }
            Spacer(minLength: 0)
            if Mac.on, let s = selectedRef { Text(s).font(.system(size: 15, weight: .semibold)).lineLimit(1).padding(.horizontal, 16).frame(height: 44).glass(p) } else {
            HStack(spacing: 0) {
                Button { sheet = .books } label: { Text(Bible.ref(m.book, m.chapter)).font(.system(size: 15, weight: .semibold)).padding(.leading, 16).padding(.trailing, 11).frame(height: 44).lineLimit(1).fixedSize(horizontal: Mac.on, vertical: false) }
                Rectangle().fill(p.line).frame(width: 1, height: 16)
                Button { sheet = .versions } label: { Text(m.ver.abbr).font(.system(size: 12, weight: .semibold)).tracking(0.6).foregroundStyle(p.muted).padding(.leading, 11).padding(.trailing, 16).frame(height: 44).lineLimit(1).fixedSize() }
            }
            .glass(p, touch: true)
            }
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
    private func chapterPage(_ x: Place, _ live: Bool) -> some View {
        let most = cut[x] ?? .max, selected = live ? selected : [], shownSel = live ? shownSel : nil, flash = live ? flash : nil, saying = live ? speaker.verse : nil, map = desk.page(x).map
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if m.godOn { Text("God’s words only").font(.system(size: 13, weight: .medium)).foregroundStyle(p.muted).padding(.leading, m.paragraphs ? 0 : 34).padding(.bottom, 12) }
                    let verses = Pages.get(x.ver, x.b, x.c, style)
                    let cmp = m.compare.isEmpty || m.compare == m.version ? nil : Bible.version(m.compare)
                    let cmpVerses = cmp.map { Pages.get($0.id, x.b, x.c, VerseText.Style(red: p.red.opacity(0.8), ink: p.muted, faint: p.faint, underline: .clear, showRed: m.redLetters && $0.marked, strongs: false, godOnly: false), words: false) } ?? []
                    let shown = verses.filter { !m.godOn || VerseText.hasGod($0.raw) }
                    if m.godOn && shown.isEmpty {
                        Text("No words spoken directly by God are recorded in this chapter.").font(.system(size: 15)).foregroundStyle(p.muted).padding(.top, 10)
                    }
                    if m.paragraphs && cmp == nil {
                        ForEach(paragraphs(shown, most), id: \.first!.i) { part in
                            if !m.godOn, let t = part[0].title { Text(t).font(Fonts.font(m.font, m.fontSize * 0.86).italic()).foregroundStyle(p.muted).padding(.bottom, 10) }
                            FlowRow(verses: part.map { v in
                                let n = v.i + 1, mk = m.mark(x.b, x.c, n)
                                return FlowVerse(n: n, text: selected.contains(n) ? v.bare : v.text, whole: mk.flatMap { Highlights.of($0.color)?.fill(p) }, fills: wordFills(v.raw, mk), sel: shownSel?.range(n, v.count),
                                                 picked: selected.contains(n), tint: flash == n || saying == n ? p.accent.opacity(0.12) : nil, note: !(mk?.note ?? "").isEmpty)
                            }, map: map, onPress: press, onTap: tap).id(part[0].i + 1)
                        }
                    } else {
                        ForEach(shown.prefix(most), id: \.i) { v in
                            let i = v.i
                            if !m.godOn, let t = v.title { Text(t).font(Fonts.font(m.font, m.fontSize * 0.86).italic()).foregroundStyle(p.muted).padding(.bottom, 10).padding(.leading, 34) }
                            let mk = m.mark(x.b, x.c, i + 1)
                            VerseRow(v: v, fills: wordFills(v.raw, mk), sel: shownSel?.range(i + 1, v.count), map: map, onPress: { st, pt in press(i + 1, st, pt) },
                                     second: cmpVerses[safe: i], secondLabel: cmp?.abbr ?? "", wide: hsize == .regular, mark: mk,
                                     selected: selected.contains(i + 1), flash: flash == i + 1 || saying == i + 1)
                                .equatable()
                                .id(i + 1)
                                .onTapGesture { tap(i + 1) }
                        }
                    }
                    if most >= shown.count { footer(x).padding(.top, 40) }
                }
                .frame(maxWidth: readWidth, alignment: .leading)
                .overlay { if live { wordOverlay } }
                .coordinateSpace(.named("chapter"))
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in if x == here { wordMenu = nil; wordSel = nil } }
                .background(alignment: .top) { PageFinder { desk.page(x).scroll = $0; if x == here { auto.page = $0; pager.view = $0 } }.frame(width: 1, height: 1) }
                .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 200)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(holding)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in if x == here { onScroll(y) } }
            .onAppear { if x == here, let v = scrollTo { proxy.scrollTo(row(v), anchor: .center); flashVerse(v); scrollTo = nil } }
            .onChange(of: scrollTo) { _, v in if x == here, let v { withAnimation { proxy.scrollTo(row(v), anchor: high ? UnitPoint(x: 0.5, y: 0.1) : .center) }; high = false; flashVerse(v); scrollTo = nil } }
            .onChange(of: speaker.verse) { _, v in if x == here, let v { withAnimation(.easeInOut(duration: 0.5)) { proxy.scrollTo(row(v), anchor: UnitPoint(x: 0.5, y: 0.35)) } } }
        }
    }
    /// The words picked, or the one word being held.
    private var shownSel: WordSel? { wordSel ?? wordMenu.map { WordSel(a: $0, b: $0) } }
    private func tap(_ v: Int) {
        if holding || Date().timeIntervalSince(pressedAt) < 0.4 { return }
        if wordMenu != nil || wordSel != nil { withAnimation(.snappy) { wordMenu = nil; wordSel = nil }; return }
        pick(v)
    }
    private static let tick = UISelectionFeedbackGenerator()
    private func pick(_ v: Int) {
        if selected.contains(v) { selected.remove(v); return }
        selected.insert(v); Self.tick.selectionChanged()
        let k = Extras.Key(ver: m.version, b: m.book, c: m.chapter, v: selected.min() ?? v)
        Task { await Extras.get(k) }
        Task { @MainActor in try? await Task.sleep(for: .milliseconds(60)); clear(v) }
    }
    /// Move the page up if the panel would cover the verse just picked.
    private func clear(_ v: Int) {
        guard selected.contains(v), let s = pager.view, let r = map.bounds(v) else { return }
        let top = r.minY + 14, over = r.maxY + 14 - (s.contentOffset.y + s.bounds.height - 185)
        let room = top - (s.contentOffset.y + s.adjustedContentInset.top + 50)       // never push its first line off the top
        let d = min(over, room); if d > 0 { s.setContentOffset(CGPoint(x: 0, y: s.contentOffset.y + d), animated: true) }
    }
    /// The verse being read: the one near the top of the page (none at the very start).
    private var topVerse: Int? { pager.view.flatMap { s in s.contentOffset.y + s.adjustedContentInset.top < 40 ? nil : map.spot(CGPoint(x: 60, y: s.contentOffset.y + s.adjustedContentInset.top + 60))?.v } }
    /// God's words only, or the whole chapter again, staying near the same verse.
    private func toggleGod(at v: Int?) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard m.ver.marked else { say("God’s words aren’t marked in the \(m.ver.abbr)"); return }
        wordMenu = nil; wordSel = nil; selected = []
        m.godOnly.toggle(); say(m.godOnly ? "God’s words only" : "Whole chapter")
        guard let v else { return }
        let near = m.godOnly ? Bible.chapter(m.version, m.book, m.chapter).enumerated().filter { VerseText.hasGod($0.element) }.map { $0.offset + 1 }.min { abs($0 - v) < abs($1 - v) } : v
        if let near { Task { @MainActor in try? await Task.sleep(for: .milliseconds(60)); scrollTo = near } }
    }
    private func copied() { UINotificationFeedbackGenerator().notificationOccurred(.success); say("Copied") }
    private func say(_ s: String, _ secs: Double = 1.4) {
        sayTask?.cancel(); withAnimation(.snappy) { said = s }
        sayTask = Task { @MainActor in try? await Task.sleep(for: .seconds(secs)); if !Task.isCancelled { withAnimation(.easeOut(duration: 0.4)) { said = nil } } }
    }
    /// The chapter as paragraphs.
    private func flow(_ l: [PageVerse]) -> [[PageVerse]] {
        FlowRow.split(l, ends: { x in String(x.body.characters).last { !" ”’\"')]".contains($0) }.map { ".?!".contains($0) } ?? false }, starts: { !m.godOn && $0.title != nil })
    }
    private func paragraphs(_ l: [PageVerse], _ most: Int) -> [[PageVerse]] { var n = 0; return Array(flow(l).prefix(while: { x in defer { n += x.count }; return n < most })) }
    /// Where to scroll for a verse: itself, or the paragraph it is in (the last one that starts at or before it).
    private func row(_ v: Int) -> Int {
        guard m.paragraphs, m.compare.isEmpty || m.compare == m.version else { return v }
        return flow(Pages.get(m.version, m.book, m.chapter, style).filter { !m.godOn || VerseText.hasGod($0.raw) }).last { $0[0].i < v }.map { $0[0].i + 1 } ?? v
    }
    private var style: VerseText.Style { VerseText.Style(red: p.red, ink: p.ink, faint: p.faint, underline: p.faint.opacity(0.7), showRed: m.redLetters && m.ver.marked, strongs: m.strongs && m.ver.strongs, godOnly: m.godOn) }
    /// Once the page has stopped: the rest of this chapter, then the chapters on either side, a little at a time.
    private func ready() async {
        func quiet() async -> Bool { repeat { try? await Task.sleep(for: .milliseconds(20)) } while pull.busy && !Task.isCancelled; return !Task.isCancelled }
        let h = here, st = style
        while let n = cut[h] { guard await quiet() else { return }; cut[h] = n + 12 >= Bible.chapter(h.ver, h.b, h.c).count ? nil : n + 12 }
        let sides = [beside(1), beside(-1)].compactMap { $0 }
        await Task.detached(priority: .userInitiated) { for x in sides { _ = Pages.get(x.ver, x.b, x.c, st) } }.value
        while desk.size == .zero { guard await quiet() else { return } }
        for x in sides { guard await quiet() else { return }; add(x) }
        guard await quiet() else { return }
        let keep = [h] + sides
        near.removeAll { !keep.contains($0) }; for k in cut.keys where !keep.contains(k) { cut[k] = nil }; desk.keep(keep)
        await Task.detached(priority: .utility) { _ = Bible.xrefs.count }.value
        try? await Task.sleep(for: .milliseconds(900)); if Task.isCancelled { return }      // still here: get the other versions of this chapter too
        Extras.warm(m.book, m.chapter)
    }
    private func wordFills(_ raw: String, _ mk: Mark?) -> [Int: Color] { m.wordFills(raw, mk, p, god: m.godOn) }
    private func flashVerse(_ v: Int) { flash = v; Task { try? await Task.sleep(for: .seconds(1.4)); withAnimation(.easeOut(duration: 0.8)) { flash = nil } } }

    private func footer(_ x: Place) -> some View {
        HStack(spacing: 10) {
            if let (b, c) = m.next(-1, x.b, x.c) { Button { turn(-1) } label: { Text("‹ \(Bible.ref(b, c))") }.buttonStyle(PillStyle(p: p)) }
            if let (b, c) = m.next(1, x.b, x.c) { Button { turn(1) } label: { Text("\(Bible.ref(b, c)) ›") }.buttonStyle(PillStyle(p: p, primary: true)) }
        }
        .padding(.leading, 34)
        .contentShape(Rectangle()).onTapGesture { peekExit() }
    }

    // MARK: moving
    private func onScroll(_ y: CGFloat) {
        if m.planFollow { noteSoon() }
        let d = y - lastY
        if y < -40 { peekExit() }      // pulled down at the top: the way out of full screen
        if y < 60 { if barHidden { barHidden = false }; lastY = y; return }
        if Mac.on { lastY = y; if d < -14 { peekExit() }; return }      // there is room for the bar to stay
        if d > 8 { if !barHidden { barHidden = true }; lastY = y } else if d < -14 { if barHidden { barHidden = false }; lastY = y; peekExit() }
    }
    /// Words are being picked, so a sideways drag belongs to the highlight, not the page.
    private var picking: Bool { holding || wordSel != nil || wordMenu != nil }
    private func swiped(_ state: UIGestureRecognizer.State, _ dx: CGFloat, _ v: CGFloat) {
        switch state {
        case .began:
            pull.hold(); pullFrom = pull.x
            if barHidden { barHidden = false }
            for d in [1, -1] { if let x = beside(d) { add(x) } }       // nearly always there already
        case .changed:
            let x = pullFrom + dx
            pull.x = x != 0 && m.next(x < 0 ? 1 : -1) == nil ? x / 4 : max(-wide * 1.9, min(wide * 1.9, x))
        case .ended:
            let far = min(wide * 0.35, 180)
            let d = abs(v) > 250 ? (v * dx > 0 ? (v < 0 ? 1 : -1) : 0) : pull.x < -far ? 1 : pull.x > far ? -1 : 0       // a flick, or dragged far enough
            if d != 0, m.next(d) != nil { turn(d, speed: v, top: false) } else { pull.release(v) }
        default: pull.release(0)
        }
    }
    /// The next or previous chapter slides in. `top` is false for a swipe: a page you come back to is where you left it.
    func turn(_ d: Int, speed: CGFloat = 0, top: Bool = true) {
        guard let x = beside(d) else { return }
        pull.hold(); add(x)
        if !near.contains(here) { near.append(here) }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { selected = []; m.go(x.b, x.c); pull.x += CGFloat(d) * wide }      // the same picture, counted from the new page
        took(top: top); pull.release(speed); planTurned(d)
        if barHidden { Task { @MainActor in barHidden = false } }
    }
    /// On to the next chapter while the screen is off or another app is in front: nothing slides, as nothing would move.
    private func turnUnseen() {
        guard let (b, c) = m.next(1) else { return }
        near = []; cut = [:]; selected = []; m.go(b, c); took(top: true); planTurned(1)
    }
    func open(_ b: Int, _ c: Int, verse: Int? = nil, plan: Bool = false) {
        if !plan { noteNow() }
        sheet = nil; selected = []; m.tab = .bible
        if speaker.on { speaker.stop() }
        auto.stop()
        near = []; cut = [:]
        noting?.cancel(); if !plan { m.planFollow = false }      // gone to look at something: the schedule keeps its place
        withAnimation(.easeOut(duration: 0.2)) { m.go(b, c) }
        took(top: false)
        if let verse { Task { try? await Task.sleep(for: .milliseconds(450)); scrollTo = verse } }
    }

    // MARK: the reading schedule
    /// Open where you stopped, with that verse at the top.
    private func resume(_ a: Sched.At) {
        let x = Sched.bc(a.i); high = a.v > 1; landed = nil
        open(x.b, x.c, verse: a.v > 1 ? a.v : nil, plan: true); m.planFollow = true; settle(1.4)
        if a.v <= 1 { took(top: true) }
    }
    private func settle(_ secs: Double) {
        since = Date(); landed = nil; noting?.cancel()
        noting = Task { @MainActor in
            try? await Task.sleep(for: .seconds(secs)); if Task.isCancelled { return }
            landed = pager.view?.contentOffset.y ?? 0
            try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled { noteNow() }        // a chapter that fits on the screen is read without scrolling
        }
    }
    private func planTurned(_ d: Int) {
        guard m.planFollow, let s = m.planNow, m.planFollowed else { return }
        let i = Sched.abs(m.book, m.chapter)
        if i < s.a { m.planFollow = false; return }
        tell(m.reached(s.id, Sched.At(i: i, v: topVerse ?? 1))); settle(0.8)      // a page you come back to is where you left it
    }
    private func noteSoon() {
        guard landed != nil else { return }
        noting?.cancel(); noting = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1)); if Task.isCancelled { return }; noteNow()
            try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled { noteNow() }
        }
    }
    /// Your place: the verse at the top of the page, or the next chapter once the last verse has been on the screen for a few seconds.
    private func noteNow() {
        guard calm == nil, m.tab == .bible || noting != nil, let y0 = landed, m.planFollowed, let s = m.planNow, let v = pager.view else { return }
        let i = Sched.abs(m.book, m.chapter); guard i >= s.a, i < s.z else { return }
        let n = Bible.chapter(m.version, m.book, m.chapter).count, foot = v.contentOffset.y + v.bounds.height - v.adjustedContentInset.bottom
        if let r = map.bounds(n), r.maxY + 14 < foot, Date().timeIntervalSince(since) > 6 { tell(m.reached(s.id, Sched.At(i: i + 1))) }
        else if abs(v.contentOffset.y - y0) > 40 { tell(m.reached(s.id, Sched.At(i: i, v: topVerse ?? 1))) }
    }
    private func tell(_ s: String?) { if let s { UINotificationFeedbackGenerator().notificationOccurred(.success); say(s, 2.6) }; if m.planNow?.done == true { withAnimation(.snappy) { m.planOn = nil } } }
    private func stopHere() {
        noteNow(); guard let s = m.planNow else { return }
        noting?.cancel(); withAnimation(.snappy) { m.planOn = nil; m.planFollow = false }; say("Next time: \(s.say(s.at))", 2.6)
    }
    /// You picked the last verse you read.
    private func stopped(_ s: Sched, after v: Int) {
        noting?.cancel(); let x = m.reached(s.id, Sched.after(Sched.abs(m.book, m.chapter), v))
        withAnimation(.snappy) { m.planOn = nil; m.planFollow = false }
        UINotificationFeedbackGenerator().notificationOccurred(.success); say(x ?? "Next time: \(m.plan(s.id).map { $0.say($0.at) } ?? "")", 2.6)
    }

    // MARK: sheets
    @ViewBuilder private func sheetView(_ s: Sheet) -> some View {
        switch s {
        case .verse(let v): VerseSheet(verse: v, open: { b, c, v in open(b, c, verse: v) }, strongs: { w, id in if Mac.on { sheet = nil; withAnimation(.snappy) { side = (w, id) } } else { sheet = .strongs(w, id) } })
        case .note(let v): NoteSheet(b: m.book, c: m.chapter, verse: v).presentationDetents([.medium, .large])
        case .books: BookPicker { b, c in open(b, c) }
        case .versions: VersionPicker()
        case .settings: SettingsSheet().presentationDetents([.medium, .large])
        case .search: SearchView { b, c, v in open(b, c, verse: v) }
        case .menu: MenuSheet(go: { next in if case .slides = next { startSlides() } else if case .calm = next { startCalm() } else { sheet = next } }, open: { b, c, v in open(b, c, verse: v) })
        case .slides, .calm: EmptyView()
        case .marks: MarksView { b, c, v in open(b, c, verse: v) }
        case .bookmarks: SpotsView(title: "Bookmarks", bookmarks: true) { b, c, v in open(b, c, verse: v) }
        case .history: SpotsView(title: "History", bookmarks: false) { b, c, v in open(b, c, verse: v) }
        case .sync: SyncView()
        case .plans: PlansView()
        case .icloud: CloudView()
        case .backups: BackupsView()
        case .strongs(let w, let id): StrongsView(word: w, id: id, highlight: wordMenu == nil ? nil : highlightHeld) { b, c, v in open(b, c, verse: v) }.presentationDetents(UIDevice.current.userInterfaceIdiom == .phone ? [.fraction(0.7), .large] : [.large])
        case .image(let t, let r): VerseImageSheet(text: t, ref: r)
        }
    }
}

extension AppModel {
    /// The colour of each highlighted word in a verse.
    func wordFills(_ raw: String, _ mk: Mark?, _ p: Palette, god: Bool = false) -> [Int: Color] {
        guard let ws = mk?.words, !ws.isEmpty else { return [:] }
        let t = VerseText.shown(raw), cols = VerseText.wordColors(t, VerseText.words(t), ws)
        var out: [Int: Color] = [:]
        for (k, f) in VerseText.fullIndex(raw, godOnly: god).enumerated() { if f >= 0, let c = cols[safe: f] ?? nil, let h = Highlights.of(c) { out[k] = h.fill(p) } }
        return out
    }
}

/// Cuts off what hangs out at the sides (a page sliding in), but not above or below: the panel goes right to the bottom edge.
struct SidesOnly: Shape { func path(in r: CGRect) -> Path { Path(r.insetBy(dx: 0, dy: -200)) } }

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
        .background(RoundedRectangle(cornerRadius: 9).fill(flash ? p.accent.opacity(0.12) : .clear).padding(.horizontal, -6))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contentShape(Rectangle())
    }
    private var main: some View {
        (selected ? v.bare : v.text)
            .font(Fonts.font(m.font, m.fontSize)).foregroundStyle(p.ink)
            .lineSpacing(Fonts.lineSpacing(m.spacing, m.fontSize))
            .textRenderer(WordRenderer(box: box, whole: mark.flatMap { Highlights.of($0.color)?.fill(p) }, fills: fills, sel: sel, selColor: p.accent.opacity(0.28), dots: selected ? p.ink.opacity(0.6) : nil)).id(p.ink)      // drawn afresh in a new theme: words kept from the old one stayed its colour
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

struct PillStyle: ButtonStyle {
    let p: Palette; var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).padding(.vertical, 9)
            .foregroundStyle(primary ? .white : p.ink)
            .glass(p, tint: primary ? p.accent : nil, touch: true)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
