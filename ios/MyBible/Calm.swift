// Calm reading: the whole screen for the Bible, one verse at a time. The verse you are on is clear and in the middle; the ones
// before and after are faint, and fainter the further away they are. Swipe, tap a faint verse, use the keys, let it move by
// itself, or have it read to you. It goes on from chapter to chapter, and your place (and your schedule's) goes with it.

import SwiftUI

/// A verse, or the name of a chapter (verse 0) that stands before its first one.
struct CalmLine: Hashable, Identifiable { let b: Int, c: Int, v: Int; var id: Self { self }
    func same(_ x: CalmLine) -> Bool { b == x.b && c == x.c }
    static func < (l: Self, r: Self) -> Bool { (l.b, l.c, l.v) < (r.b, r.c, r.v) }
}

/// Where you are, and how far the page is from resting there. The line in focus is always laid out in the middle; `pull` moves
/// the page away from that. Going to another line changes both at once, so nothing jumps: the page then glides to rest.
@MainActor @Observable final class CalmPage {
    private(set) var at: CalmLine
    let ver: String, pull = Pull()
    @ObservationIgnored var tall: [CalmLine: CGFloat] = [:]
    @ObservationIgnored var gap: CGFloat = 30
    @ObservationIgnored private var from: CalmLine
    @ObservationIgnored private var moved: CGFloat = 0
    static let reach = 10       // lines made on each side
    init(_ ver: String, _ l: CalmLine) { self.ver = ver; at = l; from = l; if !has(l) { at = step(l, 1) ?? step(l, -1) ?? l; from = at } }

    private func has(_ l: CalmLine) -> Bool { l.v == 0 ? !Bible.chapter(ver, l.b, l.c).isEmpty : !Finder.plain(Bible.verse(ver, l.b, l.c, l.v)).isEmpty }
    /// The next line, or the one before. Verses this version leaves out are passed over, and so are chapters it doesn't have.
    func step(_ l: CalmLine, _ d: Int) -> CalmLine? {
        var v = l.v + d; let n = Bible.chapter(ver, l.b, l.c).count
        while v >= 0, v <= n { let x = CalmLine(b: l.b, c: l.c, v: v); if has(x) { return x }; v += d }
        var b = l.b, c = l.c
        while let (nb, nc) = AppModel.shared.next(d, b, c) {
            let n = Bible.chapter(ver, nb, nc).count
            if n > 0 { return d > 0 ? CalmLine(b: nb, c: nc, v: 0) : (0...n).reversed().lazy.map { CalmLine(b: nb, c: nc, v: $0) }.first { self.has($0) } }
            b = nb; c = nc
        }
        return nil
    }
    /// The chapter's name, `d` chapters on. Back goes to the start of this chapter first, unless you are there already.
    func chapter(_ d: Int) -> CalmLine? {
        if d < 0, at.v > 1 { return CalmLine(b: at.b, c: at.c, v: 0) }
        var b = at.b, c = at.c
        while let (nb, nc) = AppModel.shared.next(d, b, c) { let l = CalmLine(b: nb, c: nc, v: 0); if has(l) { return l }; b = nb; c = nc }
        return nil
    }
    var lines: [CalmLine] {
        var up: [CalmLine] = [], down: [CalmLine] = [], l = at
        while up.count < Self.reach, let x = step(l, -1) { up.append(x); l = x }
        l = at; while down.count < Self.reach, let x = step(l, 1) { down.append(x); l = x }
        return up.reversed() + [at] + down
    }
    private func span(_ a: CalmLine, _ b: CalmLine) -> CGFloat { ((tall[a] ?? 60) + (tall[b] ?? 60)) / 2 + gap }
    /// The same picture, counted from another line.
    private func count(from l: CalmLine, _ x: CGFloat) { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { at = l; pull.x = x } }

    /// Glide to a line. False when it is too far away for that.
    @discardableResult func glide(to l: CalmLine) -> Bool {
        if l == at { pull.glide(6); return true }
        let d = at < l ? 1 : -1; var x = pull.x, p = at
        for _ in 0..<Self.reach { guard let n = step(p, d) else { return false }; x += CGFloat(d) * span(p, n); p = n; if n == l { pull.hold(); count(from: l, x); pull.glide(6); return true } }
        return false
    }
    func place(_ l: CalmLine) { pull.hold(); count(from: l, 0); pull.glide(6) }

    // a finger, a trackpad or a wheel
    func grab() { pull.hold(); from = at; moved = 0 }
    /// True when another line came into focus.
    func drag(_ dy: CGFloat) -> Bool {
        let was = at; moved += dy
        let end = (pull.x + dy > 0 && step(at, -1) == nil) || (pull.x + dy < 0 && step(at, 1) == nil)
        settle(pull.x + (end ? dy * 0.3 : dy)); return at != was
    }
    /// Whichever line is nearest the middle is the one in focus.
    private func settle(_ x0: CGFloat) {
        var x = x0, l = at
        while x < 0, let n = step(l, 1), -x > span(l, n) / 2 { x += span(l, n); l = n }
        while x > 0, let n = step(l, -1), x > span(l, n) / 2 { x -= span(l, n); l = n }
        count(from: l, x)
    }
    /// Let go: a short swipe is one verse, a longer one goes as far as you moved it.
    func drop(_ speed: CGFloat, least: CGFloat) {
        let v = max(-1600, min(1600, speed)), was = at, x = pull.x
        let to = x + v * 0.07; var l = at, y = to
        while y < 0, let n = step(l, 1), -y > span(l, n) / 2 { y += span(l, n); l = n }
        while y > 0, let n = step(l, -1), y > span(l, n) / 2 { y -= span(l, n); l = n }
        if l == from, was == from, abs(moved) > least || abs(v) > 250, let n = step(from, (abs(v) > 250 ? v : moved) < 0 ? 1 : -1) { l = n }
        if l != was { var y = x, p = was; let d = was < l ? 1 : -1; while p != l, let n = step(p, d) { y += CGFloat(d) * span(p, n); p = n }; count(from: l, y) }
        pull.glide(8, speed: v)
    }
}

struct CalmView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    let speaker: Speaker
    /// You reached another chapter (true: you went there on purpose, not by reading on).
    let went: (CalmLine, Bool) -> Void
    let listen: (Int) -> Void, done: (CalmLine) -> Void
    @State private var page: CalmPage
    @AppStorage("calmLook") private var look = "app"
    @AppStorage("calmScale") private var scale = 1.0
    @AppStorage("calmFaint") private var faint = 0.24
    @AppStorage("calmPace") private var pace = 135.0
    @State private var playing = false
    @State private var held = false
    @State private var sideways = false
    @State private var lastY: CGFloat = 0
    @State private var bars = true
    @State private var hide: Task<Void, Never>?
    @State private var shown = 1.0          // 0 for a moment while it goes somewhere far away
    @State private var picking = false
    @State private var byHand = false       // you moved it, so the voice comes to you and not the other way round

    init(_ ver: String, _ at: CalmLine, speaker: Speaker, went: @escaping (CalmLine, Bool) -> Void, listen: @escaping (Int) -> Void, done: @escaping (CalmLine) -> Void) {
        self.speaker = speaker; self.went = went; self.listen = listen; self.done = done; _page = State(initialValue: CalmPage(ver, at))
    }
    private static let soft = ProcessInfo.processInfo.physicalMemory > 3_300_000_000        // an older iPad only fades them, so it stays smooth
    static let paces: [(String, Double)] = [("Slow", 100), ("Steady", 135), ("Quick", 185)]
    static let faints: [(String, Double)] = [("Soft", 0.42), ("Faint", 0.24), ("Barely there", 0.1), ("Hidden", 0)]

    var body: some View {
        let p = Palette.of(look == "app" ? m.theme : look, scheme), at = page.at
        GeometryReader { g in
            let wide = min(g.size.width - (g.size.width > 600 ? 120 : 34), 860), base = m.fontSize * (g.size.width > 600 ? 1.55 : 1.3) * scale
            ZStack {
                p.bg.ignoresSafeArea()
                lines(p, g.size, wide, base).opacity(shown)
                controls(p).opacity(bars ? 1 : 0).allowsHitTesting(bars)
            }
            .contentShape(Rectangle())
            .onTapGesture { bar(!bars) }
            .gesture(CalmDrag(moved: dragged))
        }
        .environment(\.palette, p).environment(\.colorScheme, p.dark ? .dark : .light)
        .statusBarHidden().persistentSystemOverlays(.hidden)
        .keys(key)
        .sheet(isPresented: $picking) { BookPicker { b, c in picking = false; go(CalmLine(b: b, c: c, v: 0), chosen: true) }.carry(m, p) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true; bar(true) }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .task(id: at) { await arrived(at) }
        .task(id: "\(at) \(playing) \(pace) \(held) \(phase == .active) \(picking)") { await moveOn(at) }
        .onChange(of: speaker.verse) { _, v in if let v, !byHand { go(CalmLine(b: m.book, c: m.chapter, v: v), voice: true) } }
        .onChange(of: Sched.abs(m.book, m.chapter)) { if speaker.on, !byHand, m.book != page.at.b || m.chapter != page.at.c { go(CalmLine(b: m.book, c: m.chapter, v: 0), voice: true) } }      // the voice went on to the next chapter
        .onChange(of: speaker.on) { _, on in if on { playing = false } }
    }

    // MARK: the verses
    private func lines(_ p: Palette, _ size: CGSize, _ wide: CGFloat, _ base: CGFloat) -> some View {
        let l = page.lines, st = VerseText.Style(red: p.red, ink: p.ink, faint: p.faint, underline: .clear, showRed: m.redLetters && m.ver.marked, strongs: false, godOnly: false)
        let gap = base * 1.05, mid = size.height / 2, low = faint, page = page, soft = Self.soft
        return CalmLayout(focus: l.firstIndex(of: page.at) ?? 0, gap: gap) {
            ForEach(l) { x in
                CalmRow(x: x, v: x.v == 0 ? nil : Pages.get(page.ver, x.b, x.c, st)[safe: x.v - 1], size: base, wide: wide, most: size.height * 0.64)
                    .frame(width: wide, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { page.tall[x] = $0 }
                    .contentShape(Rectangle())
                    .onTapGesture { if x == page.at { bar(!bars) } else { go(x) } }
                    .accessibilityAddTraits(x == page.at ? .isSelected : []).accessibilityHidden(low == 0 && x != page.at)
                    .visualEffect { c, g in
                        let f = g.frame(in: .named("calm")), d = max(0, abs(f.midY - mid) - f.height / 2)      // how far the middle of the screen is outside this verse
                        let t = min(1, d / gap), near = t * t * (3 - 2 * t), far = min(1, max(0, d - gap) / max(1, mid * 0.85))
                        return c.opacity((1 - near) + near * low * (1 - far * 0.85)).blur(radius: soft ? far * 2.2 : 0).scaleEffect(1 - near * 0.035, anchor: .leading)
                    }
                    .frame(maxWidth: .infinity)
            }
        }
        .modifier(CalmShift(pull: page.pull))
        .frame(width: size.width, height: size.height)
        .coordinateSpace(.named("calm"))
        .onChange(of: gap, initial: true) { _, g in page.gap = g }
        .accessibilityScrollAction { e in if e == .bottom { step(-1) } else if e == .top { step(1) } }
    }

    // MARK: moving
    private func go(_ l: CalmLine, voice: Bool = false, chosen: Bool = false) {
        if !voice { byHand = speaker.on }
        let far = chosen || !page.glide(to: l)
        guard far else { return }
        withAnimation(.easeOut(duration: 0.25)) { shown = 0 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260)); page.place(l); if chosen { went(l, true) }
            withAnimation(.easeInOut(duration: 0.7)) { shown = 1 }
        }
    }
    private func step(_ d: Int) { if let l = page.step(page.at, d) { go(l) } }
    private func chapter(_ d: Int) { if let l = page.chapter(d) { go(l) } }
    private func dragged(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: nil), v = g.velocity(in: nil)
        switch g.state {
        case .began:
            sideways = abs(v.x) > abs(v.y) * 1.3; lastY = 0; if sideways { return }
            held = true; page.grab(); if bars, !playing { bar(false) }
            fallthrough
        case .changed:
            if sideways { return }
            let dy = t.y - lastY; lastY = t.y
            if page.drag(dy) { Self.tick.selectionChanged() }
        case .ended:
            if sideways { if abs(t.x) > 60 || abs(v.x) > 300 { chapter(t.x < 0 ? 1 : -1) }; return }
            let dy = t.y - lastY; if dy != 0 { _ = page.drag(dy) }
            byHand = speaker.on; page.drop(v.y, least: g.numberOfTouches == 0 && g.allowedScrollTypesMask == .all && Mac.on ? 8 : 40); held = false
        default: if !sideways { page.drop(0, least: 40) }; held = false
        }
    }
    private static let tick = UISelectionFeedbackGenerator()
    private func key(_ k: Key) -> Bool {
        guard !picking else { return false }
        switch k {
        case .down, .space, .pageDown: step(1)
        case .up, .spaceBack, .pageUp: step(-1)
        case .right: chapter(1); case .left: chapter(-1)
        case .home: go(CalmLine(b: page.at.b, c: page.at.c, v: 0)); case .end: go(CalmLine(b: page.at.b, c: page.at.c, v: Bible.chapter(page.ver, page.at.b, page.at.c).count))
        case .esc: close() }
        return true
    }
    /// Move on by itself, after about as long as the verse takes to read.
    private func moveOn(_ l: CalmLine) async {
        guard playing, !held, !picking, phase == .active else { return }
        let words = l.v == 0 ? 0 : Finder.plain(Bible.verse(page.ver, l.b, l.c, l.v)).split(separator: " ").count
        try? await Task.sleep(for: .seconds(l.v == 0 ? 2.6 : max(2.8, 1.4 + Double(words) * 60 / pace))); if Task.isCancelled { return }
        if let n = page.step(l, 1) { go(n) } else { playing = false; bar(true) }
    }
    /// You have come to rest on a line: the Bible page goes to that chapter, the schedule notes the verse, and the voice starts from here.
    private func arrived(_ l: CalmLine) async {
        try? await Task.sleep(for: .milliseconds(700)); if Task.isCancelled { return }
        if l.b != m.book || l.c != m.chapter { went(l, false) }
        if byHand { byHand = false; if speaker.on, speaker.verse != max(1, l.v) || !l.same(CalmLine(b: m.book, c: m.chapter, v: 0)) { listen(max(1, l.v)) } }
        guard m.planFollowed, let s = m.planNow else { return }
        let i = Sched.abs(l.b, l.c); guard i >= s.a, i < s.z else { return }
        m.reached(s.id, Sched.At(i: i, v: max(1, l.v)))
        guard page.step(l, 1).map({ !$0.same(l) }) ?? true else { return }
        try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { m.reached(s.id, Sched.At(i: i + 1)) }        // the last verse, read
    }
    private func close() { done(page.at); dismiss() }

    // MARK: the buttons
    private func bar(_ on: Bool) {
        hide?.cancel(); withAnimation(.easeInOut(duration: on ? 0.25 : 0.6)) { bars = on }
        if on, !UIAccessibility.isVoiceOverRunning { hide = Task { @MainActor in try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.8)) { bars = false } } } }
    }
    private func round(_ icon: String, _ name: String, _ p: Palette, big: Bool = false, _ f: @escaping () -> Void) -> some View {
        Button { f(); bar(true) } label: { Image(systemName: icon).font(.system(size: big ? 20 : 16, weight: .semibold)).frame(width: big ? 58 : 46, height: big ? 58 : 46).glass(p, Circle(), touch: true) }.accessibilityLabel(name)
    }
    private func controls(_ p: Palette) -> some View {
        let at = page.at
        return VStack {
            HStack(spacing: 10) {
                Button { close() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 44, height: 44).glass(p, Circle(), touch: true) }.accessibilityLabel("Close")
                Spacer(minLength: 0)
                Button { playing = false; picking = true } label: {
                    HStack(spacing: 8) { Text(Bible.ref(at.b, at.c, at.v == 0 ? nil : at.v)).font(.system(size: 15, weight: .semibold)).monospacedDigit(); Text(m.ver.abbr).font(.system(size: 12, weight: .semibold)).tracking(0.6).foregroundStyle(p.muted) }
                        .lineLimit(1).padding(.horizontal, 18).frame(height: 44).glass(p, touch: true)
                }
                Spacer(minLength: 0)
                Menu {
                    Section { Button { scale = min(1.8, scale + 0.1) } label: { Label("Bigger text", systemImage: "textformat.size.larger") }
                        Button { scale = max(0.6, scale - 0.1) } label: { Label("Smaller text", systemImage: "textformat.size.smaller") } }.menuActionDismissBehavior(.disabled)
                    Picker("Verses around it", selection: $faint) { ForEach(Self.faints, id: \.1) { Text($0.0).tag($0.1) } }.pickerStyle(.menu)
                    Picker("Colours", selection: $look) { Text("Same as the app").tag("app"); ForEach(Themes.all.filter { $0.id != "auto" }, id: \.id) { Text($0.name).tag($0.id) } }.pickerStyle(.menu)
                    Picker("Speed when it moves by itself", selection: $pace) { ForEach(Self.paces, id: \.1) { Text($0.0).tag($0.1) } }.pickerStyle(.menu)
                } label: { Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).glass(p, Circle(), touch: true) }.accessibilityLabel("Options")
            }
            Spacer()
            HStack(spacing: 14) {
                round("chevron.up", "Verse before", p) { step(-1) }
                if speaker.on { round(speaker.paused ? "play.fill" : "pause.fill", speaker.paused ? "Carry on listening" : "Pause", p, big: true) { speaker.toggle() } }
                else { round(playing ? "pause.fill" : "play.fill", playing ? "Pause" : "Move by itself", p, big: true) { playing.toggle() } }
                round("chevron.down", "Next verse", p) { step(1) }
                round(speaker.on ? "speaker.wave.2.fill" : "headphones", speaker.on ? "Stop listening" : "Listen", p) { if speaker.on { speaker.stop() } else { playing = false; if !page.at.same(CalmLine(b: m.book, c: m.chapter, v: 0)) { went(page.at, false) }; listen(max(1, page.at.v)) } }
            }.padding(.bottom, 10)
        }
        .foregroundStyle(p.ink).padding(16)
    }
}

/// The line in focus in the middle, the others above and below it.
struct CalmLayout: Layout {
    let focus: Int, gap: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
    func placeSubviews(in r: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.indices.contains(focus) else { return }
        let ask = ProposedViewSize(width: r.width, height: nil), h = subviews.map { $0.sizeThatFits(ask).height }
        func put(_ i: Int, _ y: CGFloat) { subviews[i].place(at: CGPoint(x: r.minX, y: y), proposal: ProposedViewSize(width: r.width, height: h[i])) }
        let top = r.midY - h[focus] / 2; var y = top
        for i in focus..<subviews.count { put(i, y); y += h[i] + gap }
        y = top; for i in (0..<focus).reversed() { y -= gap + h[i]; put(i, y) }
    }
}
struct CalmShift: ViewModifier { let pull: Pull; func body(content: Content) -> some View { content.offset(y: pull.x) } }

struct CalmRow: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let x: CalmLine, v: PageVerse?, size: CGFloat, wide: CGFloat, most: CGFloat
    @State private var box = WordBox()
    static let side: CGFloat = 36
    /// Smaller for a verse too long to fit.
    static func fit(_ n: Int, _ size: CGFloat, _ wide: CGFloat, _ most: CGFloat) -> CGFloat {
        var s = size; while s > 13, (CGFloat(n) * s * 0.47 / max(80, wide)).rounded(.up) * s * 1.5 > most { s -= 0.5 }; return s
    }
    var body: some View {
        if let v {
            let s = Self.fit(v.body.characters.count, size, wide - Self.side, most), mk = m.mark(x.b, x.c, x.v)
            VStack(alignment: .leading, spacing: s * 0.5) {
                if let t = v.title { Text(t).font(Fonts.font(m.font, s * 0.66).italic()).foregroundStyle(p.muted).padding(.leading, Self.side) }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(x.v)").font(.system(size: max(11, s * 0.5)).monospacedDigit()).foregroundStyle(p.faint).lineLimit(1).minimumScaleFactor(0.6).frame(width: Self.side - 10, alignment: .trailing)
                    v.text.font(Fonts.font(m.font, s)).foregroundStyle(p.ink).lineSpacing(s * 0.34)
                        .textRenderer(WordRenderer(box: box, whole: mk.flatMap { Highlights.of($0.color)?.fill(p) }, fills: m.wordFills(v.raw, mk, p), sel: nil, selColor: .clear, dots: nil)).id(p.ink)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            Text(Bible.ref(x.b, x.c)).font(Fonts.font(m.font, size * 1.35).weight(.medium)).foregroundStyle(p.ink).lineLimit(1).minimumScaleFactor(0.5).padding(.leading, Self.side).padding(.vertical, size * 0.6).accessibilityAddTraits(.isHeader)
        }
    }
}

/// One finger, two fingers on a trackpad, or a mouse wheel.
struct CalmDrag: UIGestureRecognizerRepresentable {
    let moved: (UIPanGestureRecognizer) -> Void
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer { let g = UIPanGestureRecognizer(); g.maximumNumberOfTouches = 1; g.allowedScrollTypesMask = .all; return g }
    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) { if g.state == .began { g.setTranslation(.zero, in: nil) }; moved(g) }
}
