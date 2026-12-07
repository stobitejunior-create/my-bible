// The reading screen: one chapter, the toolbar on top (hides while you read down, returns when you scroll up),
// swipe sideways for the next or previous chapter, tap verses (one or several) for the highlight bar; More opens the
// verse view. Also: listening, full screen, and a second version under each verse.

import SwiftUI

struct ReaderView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @State private var selected: Set<Int> = []        // verses picked (the highlight bar is open while any are)
    @State private var speaker = Speaker()
    @State private var slides = false
    @State private var wordMenu: WordSpot? = nil     // long-pressed word with its little pop-up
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
    @State private var barHidden = false
    @State private var lastY: CGFloat = 0
    @State private var dragX: CGFloat = 0
    @State private var turnDir = 1
    @State private var flash: Int? = nil
    @State private var scrollTo: Int? = nil

    enum Sheet: Identifiable { case verse(Int), books, versions, settings, search, menu, marks, bookmarks, history, sync, strongs(String, String), image(String, String), icloud, slides
        var id: String { "\(self)" } }

    var body: some View {
        ZStack(alignment: .bottom) {
            p.bg.ignoresSafeArea()
            chapterScroll
                .id("\(m.book).\(m.chapter).\(m.version)")
                .transition(.asymmetric(insertion: .move(edge: turnDir > 0 ? .trailing : .leading), removal: .move(edge: turnDir > 0 ? .leading : .trailing)))
                .offset(x: dragX)
            if let ws = wordSel {
                if !holding {    // out of the way while a finger is picking words
                    WordBar(sel: ws, close: { withAnimation(.snappy) { wordSel = nil } }).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            } else if !selected.isEmpty {
                HighlightBar(verses: selected.sorted(), close: { withAnimation(.snappy) { selected = [] } }, more: { v in sheet = .verse(v); selected = [] })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if speaker.on {
                ListenBar(speaker: speaker).padding(.bottom, hideNav ? 0 : NavBar.room).transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if m.fullScreen && showExit {
                Button { withAnimation(.snappy) { m.fullScreen = false; showExit = false } } label: {
                    Label("Exit full screen", systemImage: "arrow.down.right.and.arrow.up.left").font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14).frame(height: 34).background(Capsule().fill(.ultraThinMaterial)).foregroundStyle(p.ink)
                }
                .frame(maxHeight: .infinity, alignment: .top).padding(.top, 10)
                .transition(.opacity)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if !barHidden && !m.fullScreen { topBar.transition(.move(edge: .top).combined(with: .opacity)) } }
        .animation(.snappy(duration: 0.25), value: barHidden)
        .animation(.snappy(duration: 0.25), value: holding)
        .animation(.snappy(duration: 0.25), value: m.fullScreen)
        .animation(.snappy(duration: 0.25), value: speaker.on)
        .statusBarHidden(m.fullScreen && m.tab == .bible)
        .persistentSystemOverlays(m.fullScreen && m.tab == .bible ? .hidden : .automatic)
        .onChange(of: hideNav, initial: true) { _, h in withAnimation(.snappy(duration: 0.25)) { m.navHidden = h } }
        .onChange(of: m.jump) { _, j in if let j { m.jump = nil; open(j.b, j.c, verse: j.v > 0 ? j.v : nil) } }
        .onChange(of: m.tab) { _, t in if t == .bible { barHidden = false } else { selected = []; wordMenu = nil; wordSel = nil } }
        .onChange(of: m.fontSize) { wordMenu = nil; wordSel = nil }
        .onChange(of: dragging) { _, d in holding = d; if !d { grab = nil; pressedAt = Date() } }
        .fullScreenCover(isPresented: $slides) { SlideshowView { b, c, v in open(b, c, verse: v) }.environment(m) }
        .sheet(item: $sheet) { s in sheetView(s).environment(\.palette, p).preferredColorScheme(p.dark ? .dark : .light) }
        .onChange(of: m.book) { selected = []; wordMenu = nil; wordSel = nil; holding = false }
        .onChange(of: m.chapter) { selected = []; wordMenu = nil; wordSel = nil; holding = false }
        .onChange(of: m.version) { wordMenu = nil; wordSel = nil; holding = false }
        .onAppear { speaker.onChapterEnd = { [self] in
            guard m.next(1) != nil else { return }
            turn(1)
            Task { try? await Task.sleep(for: .milliseconds(700)); listen() }
        } }
    }

    private var hideNav: Bool { barHidden || m.fullScreen || wordSel != nil || !selected.isEmpty }

    private func listen(from: Int = 1) {
        let verses = Bible.chapter(m.version, m.book, m.chapter).enumerated().map { ($0.offset + 1, VerseText.plain($0.element)) }
        speaker.play(verses, from: from, rate: m.speechRate)
    }
    // MARK: words
    private func strongsFor(_ v: Int, _ w: Int) -> [String] {
        guard m.ver.strongs, !m.godOn else { return [] }
        return VerseText.wordStrongs(Bible.verse(m.version, m.book, m.chapter, v))[safe: w] ?? []
    }
    /// Hold a word, then lift for the pop-up, or slide on to take in more words (into other verses too).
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
                if strongsFor(s.v, s.w).isEmpty { wordMenu = nil; wordSel = WordSel(a: s, b: s) } else { wordSel = nil; wordMenu = s }
            }
        case .changed:
            guard let a = anchor, a.moved || hypot(pt.x - a.at.x, pt.y - a.at.y) > 12, let s = map.spot(pt) else { return }
            if !a.moved { if s == a.s { return }; anchor?.moved = true }
            select(min(a.s, s), max(a.s, s))
        case .ended, .cancelled, .failed:
            if anchor != nil { anchor = nil; holding = false; pressedAt = Date() }
        default: break
        }
    }
    private func select(_ a: WordSpot, _ b: WordSpot) {
        let ns = WordSel(a: a, b: b)
        if wordSel != ns { wordMenu = nil; wordSel = ns; UISelectionFeedbackGenerator().selectionChanged() }
    }
    /// The Strong's / Highlight pop-up and the handles. They sit over the whole chapter, so a handle can go from verse to verse.
    private var wordOverlay: some View {
        GeometryReader { g in
            if let w = wordMenu, let r = map.rect(w) {
                HStack(spacing: 0) {
                    Button { openStrongs(w.v, w.w) } label: { Label("Strong’s", systemImage: "character.book.closed").padding(.horizontal, 14).frame(height: 38) }
                    Rectangle().fill(.white.opacity(0.25)).frame(width: 0.5, height: 22)
                    Button { withAnimation(.snappy) { wordMenu = nil; wordSel = WordSel(a: w, b: w) } } label: { Label("Highlight", systemImage: "highlighter").padding(.horizontal, 14).frame(height: 38) }
                }
                .font(.system(size: 14, weight: .semibold)).labelStyle(.titleAndIcon).foregroundStyle(.white)
                .background(Capsule().fill(Color(white: 0.14)).shadow(color: .black.opacity(0.3), radius: 10, y: 4))
                .fixedSize()
                .position(x: min(max(r.midX, 122), max(122, g.size.width - 122)), y: r.minY - 26)
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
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
    private func openStrongs(_ v: Int, _ w: Int) {
        let ids = strongsFor(v, w)
        let text = VerseText.shown(Bible.verse(m.version, m.book, m.chapter, v)), ws = VerseText.words(text)
        let word = ws[safe: w].map { String(text[$0]).trimmingCharacters(in: .punctuationCharacters.union(.symbols)) } ?? ""
        wordMenu = nil
        if let id = ids.first { sheet = .strongs(word, id) }
    }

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
            Button { sheet = .menu } label: { Image(systemName: "line.3.horizontal").font(.system(size: 18, weight: .regular)).frame(width: 40, height: 36) }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                Button { sheet = .books } label: { Text(Bible.ref(m.book, m.chapter)).font(.system(size: 15, weight: .semibold)).padding(.horizontal, 12).frame(height: 32) }
                Rectangle().fill(p.line).frame(width: 1, height: 16)
                Button { sheet = .versions } label: { Text(m.ver.abbr).font(.system(size: 12, weight: .semibold)).tracking(0.6).foregroundStyle(p.muted).padding(.horizontal, 11).frame(height: 32) }
            }
            .background(Capsule().fill(p.ink.opacity(0.05))).overlay(Capsule().stroke(p.line, lineWidth: 0.5))
            Spacer(minLength: 0)
            Button { sheet = .search } label: { Image(systemName: "magnifyingglass").font(.system(size: 16)).frame(width: 34, height: 36) }
            Button { if speaker.on { speaker.stop() } else { listen() } } label: { Image(systemName: speaker.on ? "speaker.wave.2.fill" : "headphones").font(.system(size: 16)).frame(width: 34, height: 36) }
            Button { sheet = .settings } label: { Text("Aa").font(.system(size: 15, weight: .medium)).frame(width: 36, height: 36) }
        }
        .foregroundStyle(p.ink)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(.bar.opacity(0.0001)).background(p.bg.opacity(0.86)).background(.ultraThinMaterial)
        .overlay(alignment: .bottom) { Rectangle().fill(p.line).frame(height: 0.5) }
    }

    // MARK: the chapter
    private var chapterScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header.padding(.bottom, 26)
                    let verses = Bible.chapter(m.version, m.book, m.chapter)
                    let style = VerseText.Style(red: p.red, ink: p.ink, faint: p.faint, underline: p.faint.opacity(0.7), showRed: m.redLetters && m.ver.marked, strongs: m.strongs && m.ver.strongs, godOnly: m.godOn)
                    let cmp = m.compare.isEmpty || m.compare == m.version ? nil : Bible.version(m.compare)
                    let cmpVerses = cmp.map { Bible.chapter($0.id, m.book, m.chapter) } ?? []
                    let cmpStyle = VerseText.Style(red: p.red.opacity(0.8), ink: p.muted, faint: p.faint, underline: .clear, showRed: m.redLetters && (cmp?.marked ?? false), strongs: false, godOnly: false)
                    let shown = verses.enumerated().filter { !m.godOn || VerseText.hasGod($0.element) }
                    if m.godOn && shown.isEmpty {
                        Text("No words spoken directly by God are recorded in this chapter.").font(.system(size: 15)).foregroundStyle(p.muted).padding(.top, 10)
                    }
                    ForEach(shown, id: \.offset) { i, s in
                        if !m.godOn, let t = VerseText.title(s) { Text(t).font(Fonts.font(m.font, m.fontSize * 0.86).italic()).foregroundStyle(p.muted).padding(.bottom, 10).padding(.leading, 34) }
                        let mk = m.mark(m.book, m.chapter, i + 1)
                        let body = VerseText.body(s, style)
                        let second = cmp.flatMap { c in cmpVerses[safe: i].map { VerseText.body($0, cmpStyle) } }
                        let count = VerseText.words(String(body.characters)).count
                        let fills = wordFills(s, mk)
                        VerseRow(n: i + 1, text: body, fills: fills, sel: wordSel?.range(i + 1, count), map: map, onPress: { st, pt in press(i + 1, st, pt) },
                                 second: second, secondLabel: cmp?.abbr ?? "", wide: hsize == .regular, mark: mk,
                                 selected: selected.contains(i + 1), flash: flash == i + 1 || speaker.verse == i + 1)
                            .id(i + 1)
                            .onTapGesture {
                                if holding || Date().timeIntervalSince(pressedAt) < 0.4 { return }
                                if wordMenu != nil || wordSel != nil { withAnimation(.snappy) { wordMenu = nil; wordSel = nil }; return }
                                withAnimation(.snappy(duration: 0.22)) { if selected.contains(i + 1) { selected.remove(i + 1) } else { selected.insert(i + 1) } }
                            }
                    }
                    footer.padding(.top, 40)
                }
                .frame(maxWidth: 680, alignment: .leading)
                .overlay { wordOverlay }
                .coordinateSpace(.named("chapter"))
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in wordMenu = nil; wordSel = nil }
                .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, wordSel != nil || !selected.isEmpty ? 240 : 140)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(holding)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in onScroll(y) }
            .simultaneousGesture(swipe)
            .onAppear { if let v = scrollTo { proxy.scrollTo(v, anchor: .center); flashVerse(v); scrollTo = nil } }
            .onChange(of: scrollTo) { _, v in if let v { withAnimation { proxy.scrollTo(v, anchor: .center) }; flashVerse(v); scrollTo = nil } }
            .onChange(of: speaker.verse) { _, v in if let v { withAnimation(.easeInOut(duration: 0.5)) { proxy.scrollTo(v, anchor: UnitPoint(x: 0.5, y: 0.35)) } } }
        }
    }
    private func wordFills(_ raw: String, _ mk: Mark?) -> [Int: Color] {
        guard let ws = mk?.words, !ws.isEmpty else { return [:] }
        let t = VerseText.shown(raw), cols = VerseText.wordColors(t, VerseText.words(t), ws)
        var out: [Int: Color] = [:]
        for (k, f) in VerseText.fullIndex(raw, godOnly: m.godOn).enumerated() { if f >= 0, let c = cols[safe: f] ?? nil, let h = Highlights.of(c) { out[k] = h.fill(p) } }
        return out
    }
    private func flashVerse(_ v: Int) { flash = v; Task { try? await Task.sleep(for: .seconds(1.4)); withAnimation(.easeOut(duration: 0.8)) { flash = nil } } }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Bible.names[m.book]).font(Fonts.font(m.font, 30).weight(.medium)).foregroundStyle(p.ink)
            Text("\(m.chapter + 1)").font(Fonts.font(m.font, 72).weight(.light)).foregroundStyle(p.ink).padding(.top, -4)
            Rectangle().fill(p.line).frame(width: 140, height: 0.5).padding(.top, 10)
            Text(m.godOn ? "\(m.ver.abbr) · GOD’S WORDS ONLY" : m.ver.name.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.9).foregroundStyle(p.faint).padding(.top, 8)
        }
        .padding(.leading, 34)
        .contentShape(Rectangle()).onTapGesture { selected = []; peekExit() }
    }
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
        if y < 60 { if barHidden { barHidden = false }; lastY = y; return }
        if d > 8 { if !barHidden { barHidden = true }; lastY = y } else if d < -14 { if barHidden { barHidden = false }; lastY = y; peekExit() }
    }
    /// Words are being picked, so a sideways drag belongs to the highlight, not the page.
    private var picking: Bool { holding || wordSel != nil || wordMenu != nil }
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { g in
                let dx = g.translation.width, dy = g.translation.height
                guard !picking else { if dragX != 0 { dragX = 0 }; return }
                guard abs(dx) > abs(dy) * 1.6 else { return }
                dragX = m.next(dx < 0 ? 1 : -1) == nil ? dx / 4 : dx
            }
            .onEnded { g in
                let dx = g.translation.width, dy = g.translation.height, v = g.predictedEndTranslation.width
                if !picking, abs(dx) > abs(dy) * 1.6, abs(dx) > 70 || abs(v) > 260, m.next(dx < 0 ? 1 : -1) != nil { turn(dx < 0 ? 1 : -1) }
                else { withAnimation(.snappy) { dragX = 0 } }
            }
    }
    func turn(_ d: Int) {
        guard let (b, c) = m.next(d) else { return }
        turnDir = d; selected = []
        withAnimation(.snappy(duration: 0.32)) { dragX = 0; m.go(b, c) }
    }
    func open(_ b: Int, _ c: Int, verse: Int? = nil) {
        sheet = nil; selected = []; m.tab = .bible
        if speaker.on { speaker.stop() }
        turnDir = (b, c) > (m.book, m.chapter) ? 1 : -1
        withAnimation(.snappy(duration: 0.3)) { m.go(b, c) }
        if let verse { Task { try? await Task.sleep(for: .milliseconds(450)); scrollTo = verse } }
    }

    // MARK: sheets
    @ViewBuilder private func sheetView(_ s: Sheet) -> some View {
        switch s {
        case .verse(let v): VerseSheet(verse: v, open: { b, c, v in open(b, c, verse: v) }, strongs: { w, id in sheet = .strongs(w, id) },
                                       image: { t, r in sheet = .image(t, r) }, listen: { v in sheet = nil; listen(from: v) })
        case .books: BookPicker { b, c, v in open(b, c, verse: v) }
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
        case .strongs(let w, let id): StrongsView(word: w, id: id).presentationDetents([.medium, .large])
        case .image(let t, let r): VerseImageSheet(text: t, ref: r)
        }
    }
}

struct VerseRow: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let n: Int; let text: AttributedString
    var fills: [Int: Color] = [:]; var sel: ClosedRange<Int>? = nil
    let map: WordMap; let onPress: (UIGestureRecognizer.State, CGPoint) -> Void
    var second: AttributedString? = nil; var secondLabel = ""; var wide = false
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
                HStack(alignment: .top, spacing: 18) { main; other(second) }
            } else {
                VStack(alignment: .leading, spacing: 6) { main; if let second { other(second) } }
            }
        }
        .padding(.vertical, 5).padding(.trailing, 6)
        .background(RoundedRectangle(cornerRadius: 9).fill(selected ? p.sel : flash ? p.accent.opacity(0.12) : .clear).padding(.horizontal, -6))
        .overlay(alignment: .leading) { if selected { Capsule().fill(p.accent).frame(width: 3).padding(.vertical, 8).offset(x: -6) } }
        .contentShape(Rectangle())
    }
    private var main: some View {
        VerseText.wordText(text)
            .font(Fonts.font(m.font, m.fontSize)).foregroundStyle(p.ink)
            .lineSpacing(Fonts.lineSpacing(m.spacing, m.fontSize))
            .textRenderer(WordRenderer(box: box, fills: fills, sel: sel, selColor: p.accent.opacity(0.28)))
            .gesture(WordPress(action: onPress))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("chapter")) } action: { map.place(n, box, $0) }
            .onDisappear { map.remove(n, box) }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 3).padding(.horizontal, 7)
            .background(RoundedRectangle(cornerRadius: 7).fill(mark.flatMap { Highlights.of($0.color)?.fill(p) } ?? .clear))
            .padding(.horizontal, -7)
    }
    private func other(_ t: AttributedString) -> some View {
        (Text(secondLabel + "  ").font(.system(size: max(9, m.fontSize * 0.5), weight: .semibold)).foregroundColor(p.accent) + Text(t))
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
                Button { UIPasteboard.general.string = passage; copied = true } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 14)).frame(width: 34, height: 30) }
                ShareLink(item: passage) { Image(systemName: "square.and.arrow.up").font(.system(size: 14)).frame(width: 34, height: 30) }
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
        .background(RoundedRectangle(cornerRadius: 24).fill(p.card).shadow(color: .black.opacity(p.dark ? 0.45 : 0.16), radius: 20, y: 8))
        .padding(.horizontal, 12).padding(.bottom, 8)
        .onChange(of: verses) { copied = false }
    }
    private var passage: String {
        let text = verses.map { v in (verses.count > 1 ? "\(v) " : "") + VerseText.plain(Bible.verse(m.version, m.book, m.chapter, v)) }.joined(separator: " ")
        return "“\(text)” \(HighlightBar.ref(m.book, m.chapter, verses)) (\(m.ver.abbr))"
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
            .background(Capsule().fill(primary ? p.accent : p.card))
            .overlay(Capsule().stroke(primary ? .clear : p.line, lineWidth: 0.5))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
