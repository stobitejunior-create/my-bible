// The Today page: carry on reading, and who to pray for, visit and follow up, in one place. It is the first thing you see on
// your first visit each day; after that the app opens where you were. And Undo, for a moment after something is deleted.

import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.openURL) private var openURL
    @State private var praying = false
    @State private var allPrayer = false
    @State private var allWork = false
    @State private var ticking: Set<String> = []
    @State private var sheet: Sheet?
    @State private var width: CGFloat = 0
    @State private var shelf = Shelf.shared
    private enum Sheet: String, Identifiable { case plans, cloud; var id: String { rawValue } }

    var body: some View {
        let f = m.flock, now = Calendar.current.startOfDay(for: Date()), due = f.jobs.filter { $0.due <= now }, pray = due.filter { $0.duty == .pray }, work = due.filter { $0.duty != .pray }
        let wide = Mac.on && width > 860
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 15)).foregroundStyle(p.muted)
                    Text("Today").font(.system(size: 32, weight: .bold)).foregroundStyle(p.ink)
                }.padding(.leading, 4).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                if let t = m.cloudTrouble { trouble(t) }
                if wide {
                    HStack(alignment: .top, spacing: 26) { reading.frame(maxWidth: .infinity); people(f, pray, work).frame(maxWidth: .infinity) }
                } else { reading; people(f, pray, work) }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 24).frame(maxWidth: wide ? 1240 : 680).frame(maxWidth: .infinity)
        }
        .navRoom().background(GlassBack())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .sheet(item: $sheet) { s in Group { switch s { case .plans: PlansView(); case .cloud: CloudView() } }.carry(m, p) }
        .fullScreenCover(isPresented: $praying) { PrayerTime(list: m.flock.toPray).carry(m, p) }
        .tint(p.accent)
    }

    private let card = RoundedRectangle(cornerRadius: 22, style: .continuous)
    private func group(_ t: String, _ n: Int = 0, end: (String, String, () -> Void)? = nil, glow: [Color] = [], @ViewBuilder _ c: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(t).font(.system(size: 20, weight: .semibold)).foregroundStyle(p.ink).accessibilityAddTraits(.isHeader)
                if n > 0 { Text("\(n)").font(.system(size: 13, weight: .semibold)).monospacedDigit().contentTransition(.numericText()).foregroundStyle(p.muted).padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(p.ink.opacity(0.07))) }
                Spacer(minLength: 0)
                if let end { Button(action: end.2) { Label(end.0, systemImage: end.1).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(p.accent).frame(height: 32).contentShape(Rectangle()) }.buttonStyle(.plain) }
            }.padding(.horizontal, 6)
            VStack(spacing: 0) { c() }.frame(maxWidth: .infinity, alignment: .leading).pane(p, card, glow: glow)
        }
    }
    private var line: some View { Rectangle().fill(p.line).frame(height: Mac.on ? 1 : 0.7).padding(.leading, 16) }

    // MARK: reading
    /// Your schedules, what is left for today first; then where you are in the Bible; then the book you had open last.
    private var reading: some View {
        let plans = m.plans.filter { !$0.done && ($0.bible || m.bookNow($0.key, $0.file) != nil) }.sorted { a, b in a.todayDone() != b.todayDone() ? !a.todayDone() : a.at.t > b.at.t }
        let book = lastBook(plans), here = Bible.ref(m.book, m.chapter)
        return group("Reading", end: (plans.isEmpty ? "New schedule" : "Schedules", "calendar", { sheet = .plans })) {
            ForEach(plans) { s in
                let b = s.bible ? nil : m.bookNow(s.key, s.file)
                row(s.called, s.late() ? "The date has passed" : s.today() ?? (s.begun ? "\(Int(s.part * 100))% read" : "Not started"), part: s.part, done: s.todayDone(), go: s.begun ? "Continue" : "Start", say: s.say(s.at), book: b) { m.openPlan(s) }
                line
            }
            row("Bible", here, part: nil, go: "Open", say: here, book: nil) { m.tab = .bible }
            if let book {
                let pct = m.rpos[shelf.last(book, m).key]?["pct"] as? Double ?? 0
                line
                row(book.title, book.author.isEmpty ? "\(Int(pct * 100))% read" : book.author, part: pct, go: "Continue", say: "\(Int(pct * 100))%", book: book) { m.tab = .library; m.libRead = shelf.last(book, m) }
            }
        }
    }
    /// The book you read last and haven't finished, unless a schedule above is for it.
    private func lastBook(_ plans: [Sched]) -> Book? {
        let mine = Set(plans.compactMap { $0.bible ? nil : m.bookNow($0.key, $0.file)?.id })
        for (k, d) in m.rpos.sorted(by: { ShepDoc.num($0.value["t"]) > ShepDoc.num($1.value["t"]) }) where d["pct"] is Double {
            if let b = shelf.byKey[k].map(shelf.front), !mine.contains(b.id), !m.finished(b) { return b }
        }
        return nil
    }
    private func row(_ t: String, _ sub: String, part: Double?, done: Bool = false, go: String, say: String, book: Book?, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 14) {
                if let book { BookCover(book: book, words: false, corner: 3).frame(width: 40) }
                else { Image(systemName: "book.closed").font(.system(size: 18)).foregroundStyle(p.ink).frame(width: 40, height: 40).background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(p.ink.opacity(0.06))) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(t).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(p.ink).lineLimit(1)
                    HStack(spacing: 5) { if done { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }; Text(sub).lineLimit(1) }.font(.system(size: 13.5)).foregroundStyle(p.muted)
                    if let part { GeometryReader { g in Capsule().fill(p.ink.opacity(0.08)).overlay(alignment: .leading) { Capsule().fill(p.accent).frame(width: part > 0 ? max(4, g.size.width * min(1, part)) : 0) } }.frame(height: 4).padding(.top, 2).accessibilityHidden(true) }
                }
                Spacer(minLength: 0)
                Text(go).font(.system(size: 14, weight: .semibold)).foregroundStyle(done ? p.ink : p.accent).padding(.horizontal, 14).frame(height: 34).background(Capsule().fill(done ? p.ink.opacity(0.06) : p.accent.opacity(0.11))).fixedSize()
            }.padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("\(go) \(t), \(say)")
    }

    // MARK: people
    @ViewBuilder private func people(_ f: Flock, _ pray: [Job], _ work: [Job]) -> some View {
        let c = Calendar.current, cake = f.here.filter { x in Birthday.next(x.birthday).map { c.isDateInToday($0) } ?? false }
        VStack(alignment: .leading, spacing: 26) {
            if f.here.isEmpty {
                group("Shepherding") {
                    Button { m.openShepherd("people") } label: { HStack { Text("Add the people you pray for and look after").font(.system(size: 15.5)).foregroundStyle(p.ink); Spacer(); Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint) }.padding(16).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            } else {
                if !cake.isEmpty { group("Birthday today") { ForEach(cake) { x in if x.id != cake[0].id { line }; HStack(spacing: 0) { who(x, "Send a message", p.muted, lead: 16); if !x.digits.isEmpty { round("message.fill", "Message \(x.name)") { open("sms:", x) } } }.padding(.trailing, 12) } } }
                if !pray.isEmpty {
                    let shown = allPrayer || pray.count <= 5 ? pray : Array(pray.prefix(4))
                    group("Pray for", pray.count, end: ("Start praying", "play.fill", { praying = true }), glow: [Duty.pray.color(p)]) {
                        ForEach(shown) { j in if j.id != shown[0].id { line }; job(j, f.open(j.x.id).first?.text ?? "") }
                        if shown.count < pray.count { all(pray.count) { allPrayer = true } }
                    }
                }
                if !work.isEmpty {
                    let shown = allWork || work.count <= 6 ? work : Array(work.prefix(5))
                    group("To do", work.count, end: ("Dashboard", "square.grid.2x2", { m.openShepherd("dash") })) {
                        ForEach(shown) { j in if j.id != shown[0].id { line }; job(j, j.duty == .visit ? j.x.address : "") }
                        if shown.count < work.count { all(work.count) { allWork = true } }
                    }
                }
                if pray.isEmpty && work.isEmpty {
                    group("Shepherding") {
                        Button { m.openShepherd("dash") } label: { HStack(spacing: 12) { Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(p.accent); Text("Nothing left to do today").font(.system(size: 16)).foregroundStyle(p.ink); Spacer(); Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint) }.padding(16).contentShape(Rectangle()) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
    private func all(_ n: Int, _ show: @escaping () -> Void) -> some View {
        VStack(spacing: 0) { line; Button { withAnimation(.snappy) { show() } } label: { Text("Show all \(n)").font(.system(size: 15, weight: .medium)).foregroundStyle(p.accent).frame(maxWidth: .infinity).frame(height: 46).contentShape(Rectangle()) }.buttonStyle(.plain) }
    }
    /// Tick it on the left, who and what in the middle, and the way to do it on the right.
    private func job(_ j: Job, _ more: String) -> some View {
        let x = j.x, clock = m.flock.clock(j), when = j.late > 0 ? j.lateText.capitalizedFirst : clock.map { "Today, " + $0.formatted(date: .omitted, time: .shortened) } ?? (j.duty == .pray ? "" : "Today")
        let words = ([j.duty == .pray ? "" : j.duty.name, when, more].filter { !$0.isEmpty }).joined(separator: " · ")
        return HStack(spacing: 0) {
            Button { tick(j) } label: { Tick(on: ticking.contains(j.id), color: p.accent) }.buttonStyle(.plain).accessibilityLabel("\(j.duty.done) \(x.name)")
            who(x, words.isEmpty ? "Today" : words, j.late > 0 && j.duty != .pray ? p.red : p.muted, lead: 4)
            if j.duty == .reach, !x.digits.isEmpty { round("phone.fill", "Call \(x.name)") { open("tel:", x) } }
            if j.duty == .visit, !x.address.isEmpty { round("location.fill", "Directions to \(x.name)") { directions(x) } }
        }.padding(.leading, 6).padding(.trailing, 12)
    }
    private func who(_ x: Person, _ t: String, _ c: Color, lead: CGFloat) -> some View {
        Button { m.openShepherd("person/" + x.id) } label: {
            HStack(spacing: 12) {
                Avatar(x: x, size: 40)
                VStack(alignment: .leading, spacing: 2) { Text(x.isMe ? "Myself" : x.name).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(p.ink); Text(t).font(.system(size: 13.5)).foregroundStyle(c) }.lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.leading, lead).frame(minHeight: 62).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func round(_ icon: String, _ say: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: icon).font(.system(size: 14)).foregroundStyle(p.ink).frame(width: 36, height: 36).background(Circle().fill(p.ink.opacity(0.06))).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(say)
    }
    private func open(_ scheme: String, _ x: Person) { if let u = URL(string: scheme + x.digits) { openURL(u) } }
    private func directions(_ x: Person) {
        var u = URLComponents(string: "https://maps.apple.com/")!; u.queryItems = [URLQueryItem(name: "daddr", value: x.address)]
        if let u = u.url { openURL(u) }
    }
    private func tick(_ j: Job) {
        guard !ticking.contains(j.id) else { return }
        withAnimation(.snappy(duration: 0.2)) { _ = ticking.insert(j.id) }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(380))
            withAnimation(.snappy) { m.tick(j.x.id, j.duty); ticking.remove(j.id) }
        }
    }

    // MARK: iCloud
    private func trouble(_ t: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("iCloud isn’t working", systemImage: "exclamationmark.icloud").font(.system(size: 17, weight: .semibold)).foregroundStyle(p.red)
            Text(t + " What you write is still saved on this device.").font(.system(size: 14.5)).foregroundStyle(p.ink)
            Button(m.cloudLost ? "Choose the folder again" : "Have a look") { sheet = .cloud }.buttonStyle(PillStyle(p: p, primary: true))
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).pane(p, card)
    }
}

extension AppModel {
    /// The first visit of the day opens on Today, unless you are in the middle of something or a link brought you here.
    @MainActor func newDay() {
        let d = Sched.day(Date()), old = UserDefaults.standard.string(forKey: "todaySeen")
        guard d != old, Date().timeIntervalSince(sentAt) > 3, leftAt.map({ Date().timeIntervalSince($0) > 1800 }) ?? true, UserDefaults.standard.string(forKey: "openTab") == nil else { return }
        let busy = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).contains { $0.rootViewController?.presentedViewController != nil }
        if busy { return }
        UserDefaults.standard.set(d, forKey: "todaySeen"); tab = .today
    }
}

// MARK: undo
struct Undo: Identifiable { let id = UUID(); let text: String; let back: () -> Void }
/// What was just deleted, and Undo, for a few seconds.
struct UndoBar: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let u: Undo
    var body: some View {
        HStack(spacing: 14) {
            Text(u.text).font(.system(size: 15)).foregroundStyle(p.ink).lineLimit(1)
            Button { withAnimation(.snappy) { u.back(); m.undo = nil } } label: { Text("Undo").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.accent).padding(.horizontal, 6).frame(height: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
        }.padding(.leading, 20).padding(.trailing, 12).glass(p, tint: p.card.opacity(0.5), touch: true).padding(.horizontal, 16)
            .task { try? await Task.sleep(for: .seconds(7)); if !Task.isCancelled, m.undo?.id == u.id { withAnimation(.snappy) { m.undo = nil } } }
    }
}
