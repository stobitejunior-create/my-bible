// Random verse, random book, and the full-screen slideshow of verses that change by themselves.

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
            if loved, let p = Bible.parse(VerseOfDay.refs.randomElement()!), let v = p.2 { r = (p.0, p.1, v) } else { r = all.randomElement() ?? (42, 2, 16) }
            if !VerseText.plain(Bible.verse(version, r.0, r.1, r.2)).isEmpty { return r }
        }
        return (42, 2, 16)
    }
}

// MARK: random verse and book
struct RandomSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let open: (Int, Int, Int?) -> Void
    var slides: () -> Void = {}
    @State private var mode = 0                // 0 verse, 1 book
    @State private var loved = false
    @State private var pick: (Int, Int, Int) = (42, 2, 16)
    @State private var book = 0
    @State private var spinning = false
    @State private var turn = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Picker("", selection: $mode) { Text("Random verse").tag(0); Text("Random book").tag(1) }.pickerStyle(.segmented)
                    if mode == 0 { verseCard } else { bookCard }
                    Button { slides() } label: { Label("Full-screen verses", systemImage: "play.rectangle").frame(maxWidth: .infinity) }.buttonStyle(PillStyle(p: p))
                }
                .padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .background(p.side)
            .navigationTitle("Random").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { pick = Random.verse(m.version, loved: loved); book = Int.random(in: 0..<66) }
        }
        .tint(p.accent)
    }

    private var verseCard: some View {
        VStack(spacing: 16) {
            Toggle("Only well-loved verses", isOn: $loved).font(.system(size: 14)).foregroundStyle(p.ink)
            VStack(spacing: 12) {
                Text(VerseText.plain(Bible.verse(m.version, pick.0, pick.1, pick.2))).font(Fonts.font(m.font, 21)).foregroundStyle(p.ink).multilineTextAlignment(.center).lineSpacing(5)
                Text("\(Bible.ref(pick.0, pick.1, pick.2)) · \(m.ver.abbr)").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.accent)
            }
            .id("\(pick.0).\(pick.1).\(pick.2)").transition(.asymmetric(insertion: .scale(scale: 0.94).combined(with: .opacity), removal: .opacity))
            .padding(22).frame(maxWidth: .infinity, minHeight: 200)
            .background(RoundedRectangle(cornerRadius: 20).fill(p.card)).overlay(RoundedRectangle(cornerRadius: 20).stroke(p.line, lineWidth: 0.5))
            HStack(spacing: 10) {
                Button { withAnimation(.snappy) { pick = Random.verse(m.version, loved: loved) } } label: { Label("Another", systemImage: "dice").frame(maxWidth: .infinity) }.buttonStyle(PillStyle(p: p))
                Button { open(pick.0, pick.1, pick.2) } label: { Label("Read it", systemImage: "book").frame(maxWidth: .infinity) }.buttonStyle(PillStyle(p: p, primary: true))
            }
        }
    }

    private var bookCard: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text(Bible.isNT(book) ? "NEW TESTAMENT" : "OLD TESTAMENT").font(.system(size: 11, weight: .semibold)).tracking(1.2).foregroundStyle(p.faint)
                Text(Bible.names[book]).font(Fonts.font(m.font, 38).weight(.medium)).foregroundStyle(p.ink).contentTransition(.numericText()).minimumScaleFactor(0.6).lineLimit(1)
                Text("\(Bible.chapters(book)) \(Bible.chapters(book) == 1 ? "chapter" : "chapters")").font(.system(size: 13)).foregroundStyle(p.muted)
            }
            .padding(26).frame(maxWidth: .infinity, minHeight: 180)
            .background(RoundedRectangle(cornerRadius: 20).fill(p.card)).overlay(RoundedRectangle(cornerRadius: 20).stroke(p.line, lineWidth: 0.5))
            Button { spin() } label: { Label(spinning ? "Choosing…" : "Pick a book", systemImage: "shuffle").frame(maxWidth: .infinity) }.buttonStyle(PillStyle(p: p)).disabled(spinning)
            HStack(spacing: 10) {
                Button { open(book, 0, nil) } label: { Text("Read chapter 1").frame(maxWidth: .infinity) }.buttonStyle(PillStyle(p: p, primary: true))
                Button { open(book, Int.random(in: 0..<Bible.chapters(book)), nil) } label: { Text("A random chapter").frame(maxWidth: .infinity) }.buttonStyle(PillStyle(p: p, primary: true))
            }.disabled(spinning)
        }
    }
    /// Flick through the books, slowing down, and land on one.
    private func spin() {
        spinning = true
        let final = Int.random(in: 0..<66)
        Task {
            let steps = 16
            for i in 0..<steps {
                try? await Task.sleep(for: .milliseconds(40 + i * i * 2))
                withAnimation(.snappy(duration: 0.12)) { book = i == steps - 1 ? final : Int.random(in: 0..<66) }
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            spinning = false
        }
    }
}

// MARK: full-screen verses
struct SlideshowView: View {
    @Environment(AppModel.self) private var m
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
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40).background(Circle().fill(.ultraThinMaterial)) }
                Spacer()
                Menu {
                    Picker("Verses", selection: $source) { ForEach(Self.sources, id: \.id) { Text($0.name).tag($0.id) } }
                    Picker("Each verse for", selection: $seconds) { ForEach([6.0, 8, 12, 20, 30, 60], id: \.self) { Text("\(Int($0)) seconds").tag($0) } }
                    Picker("Background", selection: $back) {
                        Text("Changing").tag(-1)
                        ForEach(VerseImageSheet.backs.indices, id: \.self) { Text(VerseImageSheet.backs[$0].name).tag($0) }
                    }
                } label: { Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .semibold)).frame(width: 40, height: 40).background(Circle().fill(.ultraThinMaterial)) }
            }
            Spacer()
            HStack(spacing: 14) {
                Button { step(-1) } label: { Image(systemName: "backward.fill").frame(width: 46, height: 46).background(Circle().fill(.ultraThinMaterial)) }
                Button { paused.toggle(); autoHide() } label: { Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: 20)).frame(width: 58, height: 58).background(Circle().fill(.ultraThinMaterial)) }
                Button { step(1) } label: { Image(systemName: "forward.fill").frame(width: 46, height: 46).background(Circle().fill(.ultraThinMaterial)) }
                if let cur = list[safe: at] {
                    Button { dismiss(); open(cur.0, cur.1, cur.2) } label: { Image(systemName: "book").frame(width: 46, height: 46).background(Circle().fill(.ultraThinMaterial)) }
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
        default: l = VerseOfDay.refs.compactMap { Bible.parse($0) }.compactMap { p in p.2.map { (p.0, p.1, $0) } }.shuffled()
        }
        list = l.filter { !VerseText.plain(Bible.verse(v, $0.0, $0.1, $0.2)).isEmpty }
        at = 0; bg = Int.random(in: 0..<VerseImageSheet.backs.count)
    }
}
