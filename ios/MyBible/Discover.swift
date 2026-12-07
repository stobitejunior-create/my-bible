// The Shuffle tab (a random chapter, book, verse, or Dag Heward-Mills chapter), and the full-screen slideshow of verses that change by themselves.

import SwiftUI

enum Random {
    /// Every verse in the Bible as (book, chapter, verse), in order (from the KJV's layout).
    static let all: [(Int, Int, Int)] = {
        var out: [(Int, Int, Int)] = []
        for (b, book) in Bible.text("kjv").enumerated() { for (c, ch) in book.enumerated() { for v in 1...max(1, ch.count) { out.append((b, c, v)) } } }
        return out
    }()
    /// A random verse that has text in this version. `loved` = only the well-loved verses.
    static func verse(_ version: String, loved: Bool) -> (Int, Int, Int) {
        for _ in 0..<40 {
            let r: (Int, Int, Int)
            if loved, let p = Bible.parse(Loved.refs.randomElement()!), let v = p.2 { r = (p.0, p.1, v) } else { r = all.randomElement() ?? (42, 2, 16) }
            if !VerseText.plain(Bible.verse(version, r.0, r.1, r.2)).isEmpty { return r }
        }
        return (42, 2, 16)
    }
}

// MARK: Dag Heward-Mills
/// Your list of Dag Heward-Mills books and their chapters (Imported/makarios.json, made by ios/make_makarios.mjs from the
/// same list as the Mac app). `file` is the book in your library; `chapters` is empty when its contents page is no help.
struct Makarios {
    let title: String, count: Int, set: String, file: String, chapters: [(title: String, href: String)]
    static let sets: [(id: String, name: String)] = [("all", "All books"), ("makarios", "Makarios"), ("mini", "Mini books"), ("school", "Schools")]
    static let all: [Makarios] = {
        guard let u = Bundle.main.url(forResource: "makarios", withExtension: "json"), let d = try? Data(contentsOf: u), let l = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return [] }
        return l.map { x in
            Makarios(title: x["t"] as? String ?? "", count: x["n"] as? Int ?? 0, set: x["s"] as? String ?? "", file: ((x["f"] as? String ?? "") as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping,
                     chapters: (x["ch"] as? [[String]] ?? []).compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil })
        }
    }()
    /// The book in your library (the English one, if there are copies in other languages).
    func book(_ books: [Book]) -> Book? {
        guard !file.isEmpty else { return nil }
        let names = AppModel.shared.namesNow(file)       // it may have been renamed in the Library
        let same = books.filter { $0.kind == "epub" && names.contains($0.file.precomposedStringWithCanonicalMapping) }
        return same.first { $0.rel.contains("English") } ?? same.first
    }
}

// MARK: the Shuffle tab
/// Let the app choose: a chapter, a whole book or a verse of the Bible, or a chapter of a Dag Heward-Mills book.
struct ShuffleView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @AppStorage("shufMode") private var mode = "chapter"
    @AppStorage("shufFrom") private var from = "all"       // all, ot, nt, or a book's number
    @AppStorage("shufLoved") private var loved = false
    @AppStorage("shufDag") private var dag = false
    @AppStorage("shufDagFrom") private var dagFrom = "all"     // a collection, or a book's title
    @State private var spot: (b: Int, c: Int, v: Int) = (42, 2, 16)
    @State private var pick: (book: Int, c: Int) = (0, 1)      // a place in Makarios.all, and the chapter (from 1; 0 = not known)
    @State private var reading: Reading? = nil
    @State private var spinning = false
    @State private var slides = false
    @State private var shelf = Shelf.shared
    struct Reading: Identifiable { let book: Book; let at: String?; var id: String { book.key + (at ?? "") } }
    private var mk: Makarios? { Makarios.all[safe: pick.book] }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("", selection: $dag) { Text("Bible").tag(false); Text("Dag Heward-Mills").tag(true) }.pickerStyle(.segmented).disabled(spinning)
                    if !dag { Picker("", selection: $mode) { Text("Chapter").tag("chapter"); Text("Book").tag("book"); Text("Verse").tag("verse") }.pickerStyle(.segmented).disabled(spinning) }
                    choice
                    card
                    Button { spin() } label: { Label("Shuffle", systemImage: "shuffle").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(p.accent)).foregroundStyle(.white) }
                        .buttonStyle(.plain).disabled(spinning)
                    HStack(spacing: 10) { actions }.disabled(spinning)
                    Button { slides = true } label: { Label("Full-screen verses", systemImage: "play.rectangle").frame(maxWidth: .infinity) }.buttonStyle(PillStyle(p: p)).padding(.top, 10)
                }
                .padding(20).frame(maxWidth: Mac.on ? 720 : 560).frame(maxWidth: .infinity)
            }
            .navRoom().background(GlassBack())
            .navigationTitle("Shuffle").navigationBarTitleDisplayMode(.inline)
            .onAppear { if !["chapter", "book", "verse"].contains(mode) { mode = "chapter" }; roll() }
            .task { if shelf.hasFolder && shelf.books.isEmpty { await shelf.scan() } }
            .onChange(of: mode) { roll() }.onChange(of: from) { roll() }.onChange(of: loved) { roll() }.onChange(of: dag) { roll() }.onChange(of: dagFrom) { roll() }
            .fullScreenCover(item: $reading) { r in BookReader(book: r.book, at: r.at).carry(m, p) }
            .fullScreenCover(isPresented: $slides) { SlideshowView { b, c, v in go(b, c, v ?? 0) }.carry(m, p) }
        }
        .tint(p.accent)
    }

    // where to choose from
    @ViewBuilder private var choice: some View {
        if dag {
            fromRow(Makarios.sets.first { $0.id == dagFrom }?.name ?? dagFrom) {
                Picker("From", selection: $dagFrom) { ForEach(Makarios.sets, id: \.id) { Text($0.name).tag($0.id) } }
                Menu("One book") { Picker("Book", selection: $dagFrom) { ForEach(Makarios.all, id: \.title) { Text($0.title).tag($0.title) } } }
            }
        } else if mode == "verse" {
            Toggle("Only well-loved verses", isOn: $loved).font(.system(size: 15)).foregroundStyle(p.ink).padding(.horizontal, 4)
        } else {
            fromRow(from == "ot" ? "Old Testament" : from == "nt" ? "New Testament" : Int(from).flatMap { mode == "chapter" ? Bible.names[safe: $0] : nil } ?? "Whole Bible") {
                Picker("From", selection: $from) { Text("Whole Bible").tag("all"); Text("Old Testament").tag("ot"); Text("New Testament").tag("nt") }
                if mode == "chapter" { Menu("One book") { Picker("Book", selection: $from) { ForEach(0..<66, id: \.self) { Text(Bible.names[$0]).tag("\($0)") } } } }
            }
        }
    }
    private func fromRow(_ now: String, @ViewBuilder _ menu: @escaping () -> some View) -> some View {
        HStack {
            Text("From").font(.system(size: 15)).foregroundStyle(p.ink)
            Spacer()
            Menu { menu() } label: { HStack(spacing: 5) { Text(now).lineLimit(1); Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)) }.font(.system(size: 15, weight: .medium)).foregroundStyle(p.accent) }.disabled(spinning)
        }.padding(.horizontal, 4).frame(minHeight: 31)
    }

    private var card: some View {
        VStack(spacing: 8) {
            if dag, let x = mk {
                Text("DAG HEWARD-MILLS").font(.system(size: 11, weight: .semibold)).tracking(1.2).foregroundStyle(p.faint)
                Text(x.title).font(Fonts.font(m.font, x.title.count > 34 ? 23 : 29).weight(.medium)).foregroundStyle(p.ink).multilineTextAlignment(.center).lineLimit(4).minimumScaleFactor(0.7)
                if pick.c > 0 {
                    Text("Chapter \(pick.c) of \(x.count)").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.accent).monospacedDigit().padding(.top, 4)
                    if let t = x.chapters[safe: pick.c - 1]?.title { Text(t).font(Fonts.font(m.font, 17)).foregroundStyle(p.muted).multilineTextAlignment(.center).lineLimit(3) }
                }
            } else if dag {
                Text("The book list isn’t in this copy of the app.").font(.system(size: 15)).foregroundStyle(p.muted)
            } else if mode == "verse" {
                Text(VerseText.plain(Bible.verse(m.version, spot.b, spot.c, spot.v))).font(Fonts.font(m.font, 21)).foregroundStyle(p.ink).multilineTextAlignment(.center).lineSpacing(5)
                Text("\(Bible.ref(spot.b, spot.c, spot.v)) · \(m.ver.abbr)").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.accent).padding(.top, 4)
            } else {
                Text(Bible.isNT(spot.b) ? "NEW TESTAMENT" : "OLD TESTAMENT").font(.system(size: 11, weight: .semibold)).tracking(1.2).foregroundStyle(p.faint)
                Text(mode == "book" ? Bible.names[spot.b] : Bible.ref(spot.b, spot.c)).font(Fonts.font(m.font, 38).weight(.medium)).foregroundStyle(p.ink).contentTransition(.numericText()).minimumScaleFactor(0.5).lineLimit(1)
                if mode == "book" { Text("\(Bible.chapters(spot.b)) \(Bible.chapters(spot.b) == 1 ? "chapter" : "chapters")").font(.system(size: 13)).foregroundStyle(p.muted) }
                else { Text(VerseText.plain(Bible.verse(m.version, spot.b, spot.c, 1))).font(Fonts.font(m.font, 15)).foregroundStyle(p.muted).multilineTextAlignment(.center).lineLimit(2).padding(.top, 2) }
            }
        }
        .padding(22).frame(maxWidth: .infinity, minHeight: 230)
        .pane(p, RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
    @ViewBuilder private var actions: some View {
        if dag { dagActions } else { bibleActions }
    }
    @ViewBuilder private var dagActions: some View {
        if let b = mk?.book(shelf.books) {
            if let ch = mk?.chapters[safe: pick.c - 1] { act("Read this chapter") { reading = Reading(book: b, at: ch.href) } }
            act("Open the book") { reading = Reading(book: b, at: nil) }
        } else if !shelf.hasFolder { act("Choose your books folder to read it here") { withAnimation(.snappy(duration: 0.25)) { m.tab = .library } } }
        else if mk != nil { Text(shelf.scanning ? "Looking for your books…" : "This book isn’t in your library folder.").font(.system(size: 13)).foregroundStyle(p.muted) }
    }
    @ViewBuilder private var bibleActions: some View {
        switch mode {
        case "book":
            act("Read chapter 1") { go(spot.b, 0, 0) }
            act("A random chapter") { go(spot.b, Int.random(in: 0..<Bible.chapters(spot.b)), 0) }
        case "verse": act("Read it in the Bible") { go(spot.b, spot.c, spot.v) }
        default: act("Read this chapter") { go(spot.b, spot.c, 0) }
        }
    }
    private func act(_ t: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Text(t).frame(maxWidth: .infinity) }.buttonStyle(PillStyle(p: p)) }
    private func go(_ b: Int, _ c: Int, _ v: Int) { withAnimation(.snappy(duration: 0.25)) { m.tab = .bible }; m.jump = Spot(b: b, c: c, v: v, t: m.now) }

    private func roll() {
        if dag {
            // a book first, then one of its chapters
            let pool = Makarios.all.indices.filter { dagFrom == "all" || Makarios.all[$0].set == dagFrom || Makarios.all[$0].title == dagFrom }
            if let i = pool.randomElement() { let n = Makarios.all[i].count; pick = (i, n > 0 ? Int.random(in: 1...n) : 0) }
            return
        }
        switch mode {
        case "verse": let r = Random.verse(m.version, loved: loved); spot = (r.0, r.1, r.2)
        default:
            let books = from == "ot" ? 0..<39 : from == "nt" ? 39..<66 : 0..<66
            if mode == "book" { spot = (books.randomElement()!, 0, 1) }
            else if let b = Int(from), b < 66 { spot = (b, Int.random(in: 0..<Bible.chapters(b)), 1) }
            else { // every chapter has the same chance
                let all = books.flatMap { b in (0..<Bible.chapters(b)).map { (b, $0) } }, r = all.randomElement()!
                spot = (r.0, r.1, 1)
            }
        }
    }
    /// Flick through, slowing down, and land on one.
    private func spin() {
        spinning = true
        Task { @MainActor in
            let steps = mode == "verse" && !dag ? 1 : 14
            for i in 0..<steps {
                if steps > 1 { try? await Task.sleep(for: .milliseconds(35 + i * i * 2)) }
                withAnimation(.snappy(duration: steps == 1 ? 0.3 : 0.12)) { roll() }
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            spinning = false
        }
    }
}

// MARK: full-screen verses
struct SlideshowView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let open: (Int, Int, Int?) -> Void
    @AppStorage("slideSource") private var source = "loved"
    @AppStorage("slideSeconds") private var seconds = 12.0
    @AppStorage("slideBack") private var back = -1      // -1 = change with each verse
    @State private var list: [(Int, Int, Int)] = []
    @State private var at = 0
    @State private var bg = 0
    @State private var paused = false
    @State private var controls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var progress: CGFloat = 0

    static let sources: [(id: String, name: String)] = [("loved", "Well-loved verses"), ("any", "Anywhere in the Bible"), ("marks", "My highlights"), ("chapter", "This chapter"), ("book", "This book")]

    var body: some View {
        let cur = list[safe: at]
        let b = VerseImageSheet.backs[back >= 0 ? back : bg]
        GeometryReader { g in
            let wide = g.size.width > g.size.height
            ZStack {
                LinearGradient(colors: b.colors, startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
                    .animation(.easeInOut(duration: 1.6), value: bg)
                if let cur {
                    let t = VerseText.plain(Bible.verse(m.version, cur.0, cur.1, cur.2))
                    let base: CGFloat = wide ? min(g.size.height / 9, 46) : min(g.size.width / 12, 40)
                    let size = base * (t.count > 420 ? 0.55 : t.count > 280 ? 0.66 : t.count > 160 ? 0.8 : 1)
                    VStack(spacing: size * 0.9) {
                        Text("“\(t)”").font(Fonts.font(m.font, size)).multilineTextAlignment(.center).lineSpacing(size * 0.28).minimumScaleFactor(0.4)
                        Text("\(Bible.ref(cur.0, cur.1, cur.2))  ·  \(m.ver.abbr)".uppercased()).font(.system(size: max(12, size * 0.42), weight: .semibold)).tracking(2).opacity(0.8)
                    }
                    .foregroundStyle(b.ink).shadow(color: .black.opacity(b.ink == .white ? 0.25 : 0), radius: 8)
                    .padding(.horizontal, wide ? g.size.width * 0.12 : 30).padding(.vertical, 40)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(at).transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else {
                    Text(source == "marks" ? "No highlights yet. Highlight some verses, or pick another set." : "No verses here.").foregroundStyle(b.ink).padding(40)
                }
                // progress line along the bottom
                VStack { Spacer(); GeometryReader { pg in Rectangle().fill(b.ink.opacity(0.35)).frame(width: pg.size.width * progress, height: 2) }.frame(height: 2) }.ignoresSafeArea()
                if controls { controlsView(b.ink).transition(.opacity) }
            }
            .contentShape(Rectangle())
            .onTapGesture { withAnimation { controls.toggle() }; if controls { autoHide() } }
            .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                if abs(v.translation.width) > abs(v.translation.height) { step(v.translation.width < 0 ? 1 : -1) }
                else if v.translation.height > 120 { dismiss() }
            })
        }
        .statusBarHidden().persistentSystemOverlays(.hidden)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true; build(); autoHide() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: source) { build() }
        .task(id: "\(at).\(paused).\(seconds)") {
            // count down, then move on
            progress = 0
            guard !paused, !list.isEmpty else { return }
            let ticks = Int(seconds * 20)
            for i in 0...ticks { try? await Task.sleep(for: .milliseconds(50)); if Task.isCancelled { return }; progress = CGFloat(i) / CGFloat(ticks) }
            step(1)
        }
    }

    private func controlsView(_ ink: Color) -> some View {
        VStack {
            HStack(spacing: 10) {
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40).glass(p, Circle(), touch: true) }
                Spacer()
                Menu {
                    Picker("Verses", selection: $source) { ForEach(Self.sources, id: \.id) { Text($0.name).tag($0.id) } }
                    Picker("Each verse for", selection: $seconds) { ForEach([6.0, 8, 12, 20, 30, 60], id: \.self) { Text("\(Int($0)) seconds").tag($0) } }
                    Picker("Background", selection: $back) {
                        Text("Changing").tag(-1)
                        ForEach(VerseImageSheet.backs.indices, id: \.self) { Text(VerseImageSheet.backs[$0].name).tag($0) }
                    }
                } label: { Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .semibold)).frame(width: 40, height: 40).glass(p, Circle(), touch: true) }
            }
            Spacer()
            HStack(spacing: 14) {
                Button { step(-1) } label: { Image(systemName: "backward.fill").frame(width: 46, height: 46).glass(p, Circle(), touch: true) }
                Button { paused.toggle(); autoHide() } label: { Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: 20)).frame(width: 58, height: 58).glass(p, Circle(), touch: true) }
                Button { step(1) } label: { Image(systemName: "forward.fill").frame(width: 46, height: 46).glass(p, Circle(), touch: true) }
                if let cur = list[safe: at] {
                    Button { dismiss(); open(cur.0, cur.1, cur.2) } label: { Image(systemName: "book").frame(width: 46, height: 46).glass(p, Circle(), touch: true) }
                }
            }
            .padding(.bottom, 10)
        }
        .foregroundStyle(.primary).padding(16)
    }
    private func autoHide() {
        hideTask?.cancel()
        hideTask = Task { try? await Task.sleep(for: .seconds(3)); if !Task.isCancelled && !paused { withAnimation { controls = false } } }
    }
    private func step(_ d: Int) {
        guard !list.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.9)) {
            at += d
            if at >= list.count { if source == "any" || source == "loved" { list.shuffle() }; at = 0 }
            if at < 0 { at = list.count - 1 }
            bg = (bg + 1) % VerseImageSheet.backs.count
        }
    }
    private func build() {
        let v = m.version
        var l: [(Int, Int, Int)]
        switch source {
        case "any": l = (0..<200).map { _ in Random.verse(v, loved: false) }
        case "marks": l = m.marks.values.filter { !$0.color.isEmpty || !$0.words.isEmpty }.map { ($0.b, $0.c - 1, $0.v) }.shuffled()
        case "chapter": l = Bible.chapter(v, m.book, m.chapter).indices.map { (m.book, m.chapter, $0 + 1) }
        case "book": l = (0..<Bible.chapters(m.book)).flatMap { c in Bible.chapter(v, m.book, c).indices.map { (m.book, c, $0 + 1) } }
        default: l = Loved.refs.compactMap { Bible.parse($0) }.compactMap { p in p.2.map { (p.0, p.1, $0) } }.shuffled()
        }
        list = l.filter { !VerseText.plain(Bible.verse(v, $0.0, $0.1, $0.2)).isEmpty }
        at = 0; bg = Int.random(in: 0..<VerseImageSheet.backs.count)
    }
}
