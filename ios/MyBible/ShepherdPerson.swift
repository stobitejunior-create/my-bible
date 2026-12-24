// One person's page in Shepherding: their photo across the top, then keeping up, prayer requests, church, their walk,
// about them, and a timeline of everything logged. Also prayer time, which goes through people one at a time.

import SwiftUI
import PhotosUI

extension Duty {
    /// Each thing has its own colour all through Shepherding.
    func color(_ p: Palette) -> Color {
        switch self { case .reach: p.accent; case .visit: p.dark ? Palette.hex(0x45cdbd) : Palette.hex(0x0b8f83); case .pray: p.dark ? Palette.hex(0xe48fdc) : Palette.hex(0x9a4fd8) }
    }
}
extension Attend {
    func color(_ p: Palette) -> Color { switch self { case .came: p.dark ? Palette.hex(0x35c66f) : Palette.hex(0x1f9a51); case .absent: p.dark ? Palette.hex(0xf0605c) : Palette.hex(0xd63a38); case .excused: .white } }
    var on: Color { self == .excused ? .black : .white }
}
/// One week as a square: green came, red absent, white a good reason, faint not marked.
struct Week: View {
    @Environment(\.palette) private var p
    let mark: Attend?; var r: CGFloat = 7; var icon = true
    var body: some View {
        let s = RoundedRectangle(cornerRadius: r, style: .continuous)
        s.fill(mark?.color(p) ?? p.ink.opacity(0.07)).overlay { if mark == .excused { s.strokeBorder(p.ink.opacity(0.28), lineWidth: 1) } }
            .overlay { if icon, let mark { Image(systemName: mark.icon).font(.system(size: 9, weight: .heavy)).foregroundStyle(mark.on) } }.aspectRatio(1, contentMode: .fit)
    }
}
/// Came, absent or a good reason, for one person on one day. Tap the one that's on to take it off.
struct MarkButtons: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let x: Person, day: Date, now: Attend?; var wide = false
    var body: some View {
        HStack(spacing: wide ? 8 : 6) {
            ForEach([Attend.came, .absent], id: \.self) { k in Button { set(now == k ? nil : k) } label: { face(k) }.buttonStyle(Press()).accessibilityLabel("\(x.name): \(k.name)").accessibilityAddTraits(now == k ? .isSelected : []) }
            Menu {
                ForEach(Attend.reasons, id: \.self) { t in Button(t) { set(.excused, t) } }
                if now == .excused { Divider(); Button("Take off", role: .destructive) { set(nil) } }
            } label: { face(.excused) }.accessibilityLabel("\(x.name): good reason").accessibilityAddTraits(now == .excused ? .isSelected : [])
        }
    }
    private func set(_ k: Attend?, _ why: String = "") { withAnimation(.snappy) { m.mark(x.id, day, k, why: why) } }
    private func face(_ k: Attend) -> some View {
        let on = now == k, c = k.color(p)
        return HStack(spacing: 6) { Image(systemName: k.icon).font(.system(size: 14, weight: .bold)); if wide { Text(k.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75) } }
            .foregroundStyle(on ? k.on : k == .excused ? p.muted : c).padding(.horizontal, wide ? 6 : 0).frame(maxWidth: wide ? .infinity : nil).frame(width: wide ? nil : 42, height: wide ? 46 : 42)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? c : k == .excused ? p.ink.opacity(0.06) : c.opacity(0.13)))
            .overlay { if on && k == .excused { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.ink.opacity(0.28), lineWidth: 1) } }.contentShape(Rectangle())
    }
}
/// Done or passed, for one visit or prayer on one day. Tap the one that's on to take it off.
struct PassButtons: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let x: Person, duty: Duty, day: Date, now: Bool?; var wide = false
    var body: some View {
        HStack(spacing: 6) { button(true, "checkmark", duty.past, Attend.came); button(false, "xmark", "Passed", .absent) }
    }
    private func button(_ v: Bool, _ icon: String, _ say: String, _ k: Attend) -> some View {
        let on = now == v, c = k.color(p)
        return Button { withAnimation(.snappy) { m.log(x.id, duty, day, on ? nil : v) } } label: {
            Image(systemName: icon).font(.system(size: 14, weight: .bold)).foregroundStyle(on ? k.on : c).frame(maxWidth: wide ? .infinity : nil).frame(width: wide ? nil : 42, height: wide ? 38 : 42)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? c : c.opacity(0.13))).contentShape(Rectangle())
        }.buttonStyle(Press()).accessibilityLabel("\(x.name): \(say)").accessibilityAddTraits(on ? .isSelected : [])
    }
}
/// The last so many times, the newest on the right: green done, red passed.
struct Times: View {
    let l: [Bool], n: Int; var r: CGFloat = 5
    var body: some View {
        let t = l.suffix(n), all = Array(repeating: Bool?.none, count: n - t.count) + t.map { Optional($0) }
        HStack(spacing: n > 8 ? 5 : 3) { ForEach(Array(all.enumerated()), id: \.offset) { Week(mark: $0.element.map { $0 ? .came : .absent }, r: r, icon: false) } }
            .accessibilityElement().accessibilityLabel("Last \(t.count) times: done \(t.filter { $0 }.count), passed \(t.filter { !$0 }.count)")
    }
}
/// A number with its name under it.
struct Fact: View {
    @Environment(\.palette) private var p
    let n: String, t: String; var color: Color? = nil
    var body: some View {
        VStack(spacing: 2) { Text(n).font(.system(size: 20, weight: .semibold)).monospacedDigit().foregroundStyle(color ?? p.ink).contentTransition(.numericText()); Text(t).font(.system(size: 12.5)).foregroundStyle(p.muted) }.lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity).frame(height: 60).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(p.ink.opacity(0.05))).accessibilityElement(children: .combine)
    }
}
extension LogKind {
    func color(_ p: Palette) -> Color { id == "prayed" ? Duty.pray.color(p) : visit ? Duty.visit.color(p) : contact ? Duty.reach.color(p) : id == "church" || id == "missed" ? Attend(rawValue: id)!.color(p) : p.muted }
}

struct Ring: View {
    @Environment(\.palette) private var p
    let full: Double, color: Color; var width: CGFloat = 6
    var body: some View {
        ZStack { Circle().stroke(color.opacity(p.dark ? 0.2 : 0.15), lineWidth: width); Circle().trim(from: 0, to: full).stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90)) }.padding(width / 2).accessibilityHidden(true)
    }
}

/// A photo (or their colour and initials) that melts into a blur lower down.
struct Melt: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let x: Person
    var body: some View {
        if let i = m.photo(x.id) {
            ZStack { fill(i); fill(i).blur(radius: 9, opaque: true).mask { fade(0.5, 0.68) }; fill(i).blur(radius: 34, opaque: true).mask { fade(0.6, 0.82) } }
        } else {
            let c = Avatar.color(x, p)
            LinearGradient(colors: [c.opacity(0.65), c], startPoint: .topLeading, endPoint: .bottomTrailing).background(.white)
                .overlay { Group { if x.isMe || x.initials.isEmpty { Image(systemName: "person.fill").font(.system(size: 84)) } else { Text(x.initials).font(.system(size: 104, weight: .semibold)) } }.foregroundStyle(.white.opacity(0.9)).offset(y: -22) }
        }
    }
    private func fill(_ i: UIImage) -> some View { GeometryReader { g in Image(uiImage: i).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height, alignment: .top).clipped() } }
    private func fade(_ a: Double, _ b: Double) -> some View { LinearGradient(stops: [.init(color: .clear, location: a), .init(color: .black, location: b)], startPoint: .top, endPoint: .bottom) }
}

struct PersonView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let id: String
    @State private var editing: Person? = nil
    @State private var logging: LogItem? = nil
    @State private var planning: Plan? = nil
    @State private var asking = ""
    @State private var answering: PrayerRequest? = nil
    @State private var how = ""
    @State private var show = "all"
    @State private var allLogs = false
    @State private var steps = false
    @State private var service = ShepherdView.lastSunday()
    @State private var oldPrayers = false
    @State private var picked: PhotosPickerItem? = nil
    @FocusState private var typing: Bool

    var body: some View {
        let f = m.flock
        if let x = f.person(id) { page(f, x) } else { Color.clear.onAppear { dismiss() } }
    }
    private func page(_ f: Flock, _ x: Person) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                hero(f, x)
                VStack(alignment: .leading, spacing: 26) {
                    actions(f, x)
                    keepingUp(f, x)
                    requests(f, x)
                    church(f, x)
                    walk(x)
                    about(x)
                    history(f, x)
                }.padding(.horizontal, 16)
            }.padding(.bottom, 24).frame(maxWidth: Mac.on ? 900 : 680).frame(maxWidth: .infinity)
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(GlassBack()).navRoom().scrollDismissesKeyboard(.interactively)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline).toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                PhotosPicker(selection: $picked, matching: .images) { Image(systemName: "camera") }.accessibilityLabel(m.photo(id) == nil ? "Add photo" : "Change photo")
            }
            ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = x } }
        }
        .sheet(item: $editing) { PersonForm(x: $0, isNew: false).carry(m, p) }
        .sheet(item: $logging) { LogForm(l: $0).carry(m, p) }
        .sheet(item: $planning) { PlanDay(x: $0.x, duty: $0.duty).presentationDetents([.medium, .large]).carry(m, p) }
        .onChange(of: picked) { _, i in
            guard let i else { return }
            Task { @MainActor in if let d = try? await i.loadTransferable(type: Data.self), let u = UIImage(data: d) { m.setPhoto(id, u) }; picked = nil }
        }
        .alert("Has God answered this?", isPresented: Binding(get: { answering != nil }, set: { if !$0 { answering = nil } }), presenting: answering) { r in
            TextField("How? (if you want to say)", text: $how)
            Button("Answered") { var r = r; r.answered = m.now; r.how = how.trimmingCharacters(in: .whitespacesAndNewlines); withAnimation { m.save(r) } }
            Button("Not yet", role: .cancel) {}
        } message: { Text($0.text) }
    }
    private func card(_ t: String, _ end: String = "", @ViewBuilder _ c: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) { Text(t).font(.system(size: 20, weight: .semibold)).foregroundStyle(p.ink).accessibilityAddTraits(.isHeader); Spacer(); Text(end).font(.system(size: 14)).monospacedDigit().foregroundStyle(p.muted) }.padding(.horizontal, 6)
            VStack(alignment: .leading, spacing: 0) { c() }.padding(16).frame(maxWidth: .infinity, alignment: .leading).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }

    // MARK: the photo
    private func hero(_ f: Flock, _ x: Person) -> some View {
        let h: CGFloat = m.photo(id) == nil ? 360 : 500, shape = UnevenRoundedRectangle(bottomLeadingRadius: 38, bottomTrailingRadius: 38, style: .continuous)
        let line = x.isMe ? "My own walk with Christ" : [x.group, x.work].filter { !$0.isEmpty }.joined(separator: " · ").ifEmpty(Care.all.filter { x.care.contains($0.id) }.map(\.name).joined(separator: " · "))
        return Melt(x: x).overlay { LinearGradient(stops: [.init(color: .black.opacity(0.16), location: 0), .init(color: .clear, location: 0.25), .init(color: .clear, location: 0.45), .init(color: .black.opacity(0.6), location: 1)], startPoint: .top, endPoint: .bottom) }
            .frame(height: h).clipShape(shape)
            .visualEffect { c, g in let y = max(0, g.frame(in: .scrollView).minY); return c.scaleEffect(1 + y / h, anchor: .bottom) }      // grows when you pull down
            .overlay(alignment: .bottomLeading) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) { Text(x.isMe ? "Me" : x.name).font(.system(size: 34, weight: .bold)).lineLimit(2).minimumScaleFactor(0.7); Text(line).font(.system(size: 16)).opacity(0.9).lineLimit(2) }.shadow(color: .black.opacity(0.25), radius: 8)
                    Spacer(minLength: 12)
                    Button { logging = LogItem(pid: id, kind: x.isMe ? "read" : "visited") } label: { Label("Log", systemImage: "plus").font(.system(size: 16, weight: .semibold)).fixedSize().foregroundStyle(.black).padding(.horizontal, 20).frame(height: 46).background(Capsule().fill(.white.opacity(0.95))) }.buttonStyle(Press())
                }.foregroundStyle(.white).padding(22)
            }
    }
    @ViewBuilder private func actions(_ f: Flock, _ x: Person) -> some View {
        let maps = x.address.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        if !x.isMe && (!x.digits.isEmpty || !maps.isEmpty) {
            HStack(spacing: 8) {
                if !x.digits.isEmpty {
                    big("phone.fill", "Call") { reach("tel:\(x.digits)", "called") }
                    big("message.fill", "Message") { reach("sms:\(x.digits)", "messaged") }
                    if x.digits.hasPrefix("+") { big("bubble.left.and.bubble.right.fill", "WhatsApp") { reach("https://wa.me/\(x.digits.dropFirst())", "messaged") } }
                }
                if !maps.isEmpty { big("map.fill", "Directions") { if let u = URL(string: "maps://?q=" + maps) { openURL(u) } } }
            }
        }
    }
    /// Open the call or message, and have the log ready for when you come back.
    private func reach(_ url: String, _ kind: String) {
        guard let u = URL(string: url) else { return }
        openURL(u) { ok in if ok { logging = LogItem(pid: id, kind: kind) } }
    }
    private func big(_ icon: String, _ t: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(spacing: 6) { Image(systemName: icon).font(.system(size: 18)).frame(height: 21); Text(t).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }
                .foregroundStyle(p.accent).frame(maxWidth: .infinity).frame(height: 64).pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(Press())
    }

    // MARK: keeping up
    private func keepingUp(_ f: Flock, _ x: Person) -> some View {
        HStack(alignment: .top, spacing: 8) { ForEach(x.isMe ? [.pray] : Duty.allCases) { track(f, x, $0) } }
    }
    /// Follow up, visit or pray: a ring that fills until it's due, a tick, and how often.
    private func track(_ f: Flock, _ x: Person, _ d: Duty) -> some View {
        let last = f.last(x, d), due = f.due(x, d), now = Calendar.current.startOfDay(for: Date()), n = f.often(x, d), done = f.today(x, d)
        let plan = x.plan(d), at = due.flatMap { f.clock(Job(x: x, duty: d, due: $0)) }
        let set = d == .reach ? x.next > 0 : d == .visit && x.visitOn > 0 || plan != nil, late = due.map { $0 < now } ?? false, c = late ? p.red : d.color(p)
        let from = f.settled(x, d).map { Date(ms: $0) } ?? Date(ms: x.made), full = due.map { $0 <= now ? 1 : min(1, max(0.03, Date().timeIntervalSince(from) / max(1, $0.timeIntervalSince(from)))) } ?? 0
        let next = due.map { late ? Job(x: x, duty: d, due: $0).lateText : $0 == now ? (at.map { "Today " + $0.formatted(date: .omitted, time: .shortened) } ?? "Due today") : at.map { $0.formatted(.dateTime.weekday(.abbreviated).day().hour().minute()) } ?? $0.formatted(.dateTime.day().month(.abbreviated)) } ?? "No day set"
        let locked = d == .reach && done.map { LogKind.of($0.kind).visit } ?? false      // a visit counts as following up too: take it back on the visit
        return VStack(spacing: 10) {
            Ring(full: full, color: c, width: 6).frame(width: 66, height: 66).overlay { Image(systemName: d.icon).font(.system(size: 21)).foregroundStyle(c) }
            VStack(spacing: 2) {
                Text(d.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(p.ink)
                Text(next).font(.system(size: 13, weight: .medium)).foregroundStyle(late ? p.red : p.muted)
                Text(last.map { "Last \(Date(ms: $0).ago)" } ?? "Not yet").font(.system(size: 11.5)).foregroundStyle(p.muted)
            }.lineLimit(1).minimumScaleFactor(0.75)
            Times(l: f.times(x, d), n: 6, r: 3).frame(maxWidth: 110)
            if d.canPass { PassButtons(x: x, duty: d, day: Date(), now: f.state(x, d, Date()), wide: true).frame(maxWidth: 160) } else {
            Button { withAnimation(.snappy) { if let done { m.untick(done) } else { m.tick(id, d) } } } label: {
                HStack(spacing: 5) { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)); Text(done != nil ? "Done" : "Tick off").font(.system(size: 13.5, weight: .semibold)).lineLimit(1) }
                    .foregroundStyle(done != nil ? .white : c).frame(maxWidth: x.isMe ? 160 : .infinity).frame(height: 38).background(Capsule().fill(done != nil ? c : c.opacity(0.13))).contentShape(Capsule())
            }.buttonStyle(Press()).disabled(locked).accessibilityLabel(done != nil ? "\(d.done) today" : "Mark as \(d.done.lowercased()) today")
            }
            Menu {
                if !x.isMe { Button { withAnimation { m.often(id, d, nil) } } label: { let t = "Same as everyone (\(Every.name(f.me.defs[d.at]).lowercased()))"; if !x.own.contains(d.rawValue) && d.on(x) && plan == nil { Label(t, systemImage: "checkmark") } else { Text(t) } } }
                ForEach(d.choices, id: \.self) { c in Button { withAnimation { m.often(id, d, c) } } label: { if (x.isMe || x.own.contains(d.rawValue)) && n == c && d.on(x) && plan == nil { Label(Every.name(c), systemImage: "checkmark") } else { Text(Every.name(c)) } } }
                Divider()
                if let plan { Text(plan.words) }
                Button { planning = Plan(x: x, duty: d) } label: { Label(d == .reach ? (set ? "Change the day" : "Pick a day") : set ? "Change the day and time" : "Set a day and time", systemImage: "calendar.badge.clock") }
            } label: {
                HStack(spacing: 3) { Text(plan.map { Every.name($0.every) } ?? (d.on(x) ? Every.name(n) : "How often")).font(.system(size: 12.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75); Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)) }.foregroundStyle(p.muted).frame(maxWidth: .infinity).frame(height: 30).contentShape(Rectangle())
            }.accessibilityLabel("How often to \(d.name.lowercased()): \(d.on(x) ? Every.name(n) : "not set")")
        }.padding(.top, 16).padding(.bottom, 6).padding(.horizontal, 9).frame(maxWidth: .infinity).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous), glow: [d.color(p)])
    }

    // MARK: prayer requests
    private func requests(_ f: Flock, _ x: Person) -> some View {
        let open = f.open(id), answered = (f.requests[id] ?? []).filter { $0.answered > 0 }, c = Duty.pray.color(p)
        return card("Prayer requests", open.isEmpty ? "" : "\(open.count)") {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(open) { r in
                    HStack(alignment: .top, spacing: 12) {
                        Button { how = ""; answering = r } label: { Circle().strokeBorder(p.faint, lineWidth: 1.8).frame(width: 24, height: 24).contentShape(Rectangle().inset(by: -10)) }.buttonStyle(.plain).accessibilityLabel("Answered: \(r.text)")
                        VStack(alignment: .leading, spacing: 3) { Text(r.text).font(.system(size: 16.5)).foregroundStyle(p.ink); Text("Since \(Date(ms: r.made).ago)").font(.system(size: 12.5)).foregroundStyle(p.muted) }
                        Spacer(minLength: 0)
                        Menu { Button { how = ""; answering = r } label: { Label("Answered", systemImage: "checkmark") }; Button(role: .destructive) { m.delete("s-q-" + r.id, "Prayer request deleted") } label: { Label("Delete", systemImage: "trash") } } label: { Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).foregroundStyle(p.faint).frame(width: 36, height: 26).contentShape(Rectangle()) }.accessibilityLabel("More")
                    }
                }
                HStack(spacing: 10) {
                    TextField("Add a prayer request", text: $asking, axis: .vertical).font(.system(size: 16)).focused($typing).submitLabel(.done).onChange(of: asking) { _, v in if v.hasSuffix("\n") { add() } }
                    if !asking.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Button { add() } label: { Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)).foregroundStyle(.white).frame(width: 30, height: 30).background(Circle().fill(c)) }.buttonStyle(Press()).accessibilityLabel("Add") }
                }.padding(.horizontal, 15).padding(.vertical, 7).frame(minHeight: 46).background(RoundedRectangle(cornerRadius: 23, style: .continuous).fill(p.ink.opacity(0.055)))
                if !answered.isEmpty {
                    Button { withAnimation(.snappy) { oldPrayers.toggle() } } label: { HStack { Label(answered.count == 1 ? "1 answered prayer" : "\(answered.count) answered prayers", systemImage: "checkmark.seal.fill").foregroundStyle(c); Spacer(); Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.faint).rotationEffect(.degrees(oldPrayers ? 180 : 0)) }.font(.system(size: 15, weight: .medium)).contentShape(Rectangle()) }.buttonStyle(.plain)
                    if oldPrayers {
                        ForEach(answered) { r in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(c)
                                VStack(alignment: .leading, spacing: 3) { Text(r.text).font(.system(size: 16)).foregroundStyle(p.ink); if !r.how.isEmpty { Text(r.how).font(.system(size: 14)).foregroundStyle(p.muted) }; Text("Answered \(Date(ms: r.answered).ago)").font(.system(size: 12.5)).foregroundStyle(p.muted) }
                                Spacer(minLength: 0)
                                Menu { Button { var r = r; r.answered = 0; withAnimation { m.save(r) } } label: { Label("Still praying", systemImage: "arrow.uturn.backward") }; Button(role: .destructive) { m.delete("s-q-" + r.id, "Prayer request deleted") } label: { Label("Delete", systemImage: "trash") } } label: { Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).foregroundStyle(p.faint).frame(width: 36, height: 26).contentShape(Rectangle()) }.accessibilityLabel("More")
                            }
                        }
                    }
                }
            }
        }
    }
    private func add() {
        let t = asking.trimmingCharacters(in: .whitespacesAndNewlines)
        asking = ""; typing = false
        if !t.isEmpty { withAnimation { m.save(PrayerRequest(pid: id, text: t)) } }
    }

    // MARK: church
    private func church(_ f: Flock, _ x: Person) -> some View {
        let c = f.church(x), now = f.mark(id, service), why = f.marked(id, service).first?.text ?? ""
        return card("Church", c.often) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) { Fact(n: "\(c.came)", t: "Came"); Fact(n: c.rate.map { "\($0)%" } ?? "–", t: "Attendance"); Fact(n: "\(c.missed)", t: "Missed in a row", color: c.missed >= 2 ? Attend.absent.color(p) : nil) }
                VStack(alignment: .leading, spacing: 8) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 12), spacing: 5) { ForEach(c.weeks, id: \.week) { w in Week(mark: w.mark) } }
                    HStack { Text("24 weeks ago"); Spacer(); Text("Latest") }.font(.system(size: 12)).foregroundStyle(p.muted)
                }.accessibilityElement().accessibilityLabel("Last 24 weeks: came \(c.came), absent \(c.absent), good reason \(c.excused)")
                DatePicker("Service on", selection: $service, in: ...Date(), displayedComponents: .date).font(.system(size: 16)).foregroundStyle(p.ink)
                MarkButtons(x: x, day: service, now: now, wide: true)
                if now != nil && !why.isEmpty { Text(why).font(.system(size: 14.5)).foregroundStyle(p.muted) }
            }
        }
    }

    // MARK: walk with Christ
    private func walk(_ x: Person) -> some View {
        let next = Walk.steps.indices.first { !x.steps.contains(Walk.steps[$0].id) }
        return card(x.isMe ? "My walk with Christ" : "Walk with Christ", "\(x.steps.count) of \(Walk.steps.count)") {
            Button { withAnimation(.snappy) { steps.toggle() } } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 5) { ForEach(Walk.steps.indices, id: \.self) { i in Capsule().fill(x.steps.contains(Walk.steps[i].id) ? p.accent : p.ink.opacity(0.1)).frame(height: 8) } }
                    HStack { Text(next.map { "Next: " + Walk.name($0, me: x.isMe).prefix(1).lowercased() + Walk.name($0, me: x.isMe).dropFirst() } ?? "Every step taken").font(.system(size: 15)).foregroundStyle(p.muted).multilineTextAlignment(.leading); Spacer(); Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.faint).rotationEffect(.degrees(steps ? 180 : 0)) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if steps {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Walk.steps.indices, id: \.self) { i in
                        let s = Walk.steps[i].id, on = x.steps.contains(s)
                        Button { var y = x; if on { y.steps.remove(s) } else { y.steps.insert(s) }; withAnimation(.snappy) { m.save(y) } } label: {
                            HStack(spacing: 12) { Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 23)).foregroundStyle(on ? p.accent : p.faint); Text(Walk.name(i, me: x.isMe)).font(.system(size: 16)).foregroundStyle(p.ink); Spacer(minLength: 0) }.frame(minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }.padding(.top, 10)
            }
        }
    }

    // MARK: about
    private func about(_ x: Person) -> some View {
        let rows: [(String, String, String, String?)] = [("phone", "Phone", x.phone, nil), ("envelope", "Email", x.email, "mailto:" + x.email), ("mappin.and.ellipse", "Address", x.address, nil), ("gift", "Birthday", Birthday.text(x.birthday), nil),
            ("briefcase", "Work or school", x.work, nil), ("person.3", "Group", x.group, nil), ("figure.2.and.child.holdinghands", "Family", x.family, nil), ("hand.wave", "How we met", x.met, nil), ("note.text", x.isMe ? "What I’m working on" : "Notes", x.about, nil)].filter { !$0.2.isEmpty }
        return card("About") {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(rows, id: \.1) { r in
                    let v = HStack(alignment: .top, spacing: 14) {
                        Image(systemName: r.0).font(.system(size: 15)).foregroundStyle(p.muted).frame(width: 36, height: 36).background(Circle().fill(p.ink.opacity(0.055)))
                        VStack(alignment: .leading, spacing: 1) { Text(r.1).font(.system(size: 12.5)).foregroundStyle(p.muted); Text(r.2).font(.system(size: 16)).foregroundStyle(r.3 == nil ? p.ink : p.accent).multilineTextAlignment(.leading) }
                    }
                    if let u = r.3.flatMap({ URL(string: $0) }) { Button { openURL(u) } label: { v }.buttonStyle(.plain) } else { v.textSelection(.enabled) }
                }
                if rows.count < (x.isMe ? 1 : 5) { Button { editing = x } label: { Label(x.isMe ? "Add what I’m working on" : "Add more about \(x.first)", systemImage: "plus").font(.system(size: 15, weight: .medium)) } }
            }
        }
    }

    // MARK: history
    private func history(_ f: Flock, _ x: Person) -> some View {
        let logs = (f.logs[id] ?? []).filter { l in
            let k = LogKind.of(l.kind)
            switch show { case "church": return Attend(rawValue: l.kind) != nil; case "contact": return k.contact && !k.visit; case "visit": return k.visit || l.kind == "passvisit"; case "prayed": return l.kind == "prayed" || l.kind == "passpray"; case "note": return !l.text.isEmpty; default: return true }
        }
        let shown = Array(logs.prefix(allLogs ? logs.count : 20)), month = { (l: LogItem) in Date(ms: l.at).formatted(.dateTime.month(.wide).year()) }
        return card("History", logs.isEmpty ? "" : "\(logs.count)") {
            activity(f).padding(.bottom, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach([("all", "All"), ("visit", "Visits"), ("contact", "Follow-ups"), ("prayed", "Prayer"), ("church", "Church"), ("note", "With notes")].filter { !x.isMe || !["contact", "visit"].contains($0.0) }, id: \.0) { c in Chip(name: c.1, on: show == c.0) { withAnimation(.snappy) { show = c.0; allLogs = false } } }
                }.padding(.horizontal, 16).padding(.vertical, 1)
            }.padding(.horizontal, -16).padding(.bottom, 16)
            if logs.isEmpty { Text(show == "all" ? "Everything you tick or log shows here." : "Nothing here yet.").font(.system(size: 15)).foregroundStyle(p.muted) }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, l in
                    if i == 0 || month(shown[i - 1]) != month(l) { Text(month(l)).font(.system(size: 13, weight: .semibold)).foregroundStyle(p.muted).padding(.bottom, 12).padding(.top, i == 0 ? 0 : 4) }
                    moment(l, last: i == shown.count - 1 || month(shown[i + 1]) != month(l))
                }
            }
            if logs.count > shown.count { Button("Show all \(logs.count)") { withAnimation { allLogs = true } }.font(.system(size: 15, weight: .medium)).padding(.top, 4) }
        }
    }
    /// Every day of the last 16 weeks, coloured by what you did for them.
    private func activity(_ f: Flock) -> some View {
        let cal = Flock.cal, today = cal.startOfDay(for: Date())
        var by: [Date: Duty] = [:]
        for l in f.logs[id] ?? [] { let d = cal.startOfDay(for: Date(ms: l.at)); if let k = [Duty.visit, .reach, .pray].first(where: { $0.counts(l) }), by[d] == nil || k == .visit || (k == .reach && by[d] == .pray) { by[d] = k } }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 4) {
                VStack(spacing: 4) { ForEach(Array("MTWTFSS".enumerated()), id: \.offset) { _, c in Color.clear.aspectRatio(1, contentMode: .fit).overlay { Text(String(c)).font(.system(size: 10.5)).foregroundStyle(p.muted) } } }
                ForEach(Flock.weeks(16), id: \.self) { w in
                    VStack(spacing: 4) { ForEach(0..<7, id: \.self) { i in
                        let d = cal.date(byAdding: .day, value: i, to: w) ?? w
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(by[d]?.color(p) ?? p.ink.opacity(d > today ? 0.02 : 0.07)).aspectRatio(1, contentMode: .fit)
                    } }
                }
            }
            HStack(spacing: 14) { ForEach(Duty.allCases) { d in HStack(spacing: 5) { RoundedRectangle(cornerRadius: 3).fill(d.color(p)).frame(width: 10, height: 10); Text(d.done).font(.system(size: 12.5)).foregroundStyle(p.muted) } } }
        }.accessibilityElement().accessibilityLabel("Days you followed up, visited or prayed in the last 16 weeks: \(by.keys.filter { $0 >= (Flock.weeks(16).first ?? today) }.count)")
    }
    private func moment(_ l: LogItem, last: Bool) -> some View {
        let k = LogKind.of(l.kind), d = Date(ms: l.at), c = k.color(p)
        return Button { logging = l } label: {
            HStack(alignment: .top, spacing: 13) {
                Image(systemName: k.icon).font(.system(size: 14, weight: .medium)).foregroundStyle(c).frame(width: 36, height: 36).background(Circle().fill(c.opacity(0.14)))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) { Text(k.name).font(.system(size: 16, weight: .medium)).foregroundStyle(p.ink); Spacer(); Text(d.day).font(.system(size: 13)).foregroundStyle(p.muted) }
                    if !l.text.isEmpty { Text(l.text).font(.system(size: 15)).foregroundStyle(p.muted).multilineTextAlignment(.leading) }
                }.padding(.top, 8).padding(.bottom, last ? 12 : 20)
            }
            .background(alignment: .topLeading) { if !last { Rectangle().fill(p.ink.opacity(0.1)).frame(width: 1.5).padding(.top, 40).padding(.bottom, 4).offset(x: 17) } }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).contextMenu { Button(role: .destructive) { m.delete("s-l-" + l.id, "Deleted from the history") } label: { Label("Delete", systemImage: "trash") } }
    }
}

/// Buttons sink a little under the finger.
struct Press: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.scaleEffect(c.isPressed ? 0.95 : 1).opacity(c.isPressed ? 0.85 : 1).animation(.snappy(duration: 0.18), value: c.isPressed) } }

// MARK: prayer time
/// Pray through the list one person at a time, their photo softly behind and their requests in front of you.
struct PrayerTime: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State var list: [Person]
    @State private var at = 0
    @State private var prayed = 0
    var body: some View {
        let f = m.flock
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 4) { ForEach(list.indices, id: \.self) { i in Capsule().fill(.white.opacity(i < at ? 1 : i == at ? 0.65 : 0.25)).frame(height: 4) } }.accessibilityElement().accessibilityLabel("\(min(at + 1, list.count)) of \(list.count)")
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 42, height: 42).background(Circle().fill(.white.opacity(0.16))) }.accessibilityLabel("Close")
            }.padding(.horizontal, 20).padding(.top, 10)
            if let x = list[safe: at] {
                ScrollView {
                    VStack(spacing: 12) {
                        Avatar(x: x, size: 136).overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 2) }.shadow(color: .black.opacity(0.3), radius: 24, y: 10).padding(.top, 40).padding(.bottom, 8)
                        Text(x.isMe ? "Myself" : x.name).font(.system(size: 34, weight: .bold)).multilineTextAlignment(.center)
                        Text(f.prayed(x.id).map { "Last prayed \(Date(ms: $0).ago)" } ?? "First time praying").font(.system(size: 15)).opacity(0.8)
                        if !x.about.isEmpty { Text(x.about).font(.system(size: 16)).opacity(0.9).multilineTextAlignment(.center).padding(.top, 4) }
                        VStack(spacing: 10) {
                            ForEach(f.open(x.id)) { r in
                                Text(r.text).font(Fonts.font(m.font, 20)).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading).padding(18).background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.white.opacity(0.13))).overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.8) }
                            }
                        }.padding(.top, 16)
                    }.padding(.horizontal, 22).padding(.bottom, 30).frame(maxWidth: 560).frame(maxWidth: .infinity)
                }
                .id(at).transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
                HStack(spacing: 10) {
                    Button { step() } label: { Text("Later").font(.system(size: 17, weight: .medium)).frame(maxWidth: .infinity).frame(height: 56).background(Capsule().fill(.white.opacity(0.16))) }.frame(maxWidth: 92)
                    Button { if !m.flock.prayedToday(x.id) { m.log(x.id, .pray, Date(), false) }; step() } label: { Text("Pass").font(.system(size: 17, weight: .medium)).frame(maxWidth: .infinity).frame(height: 56).background(Capsule().fill(.white.opacity(0.16))) }.frame(maxWidth: 92)
                    Button { if !m.flock.prayedToday(x.id) { m.log(x.id, .pray, Date(), true) }; prayed += 1; step() } label: { Label("Prayed", systemImage: "heart.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 56).background(Capsule().fill(.white)) }
                }.buttonStyle(Press()).padding(.horizontal, 20).padding(.bottom, 12).frame(maxWidth: 560)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark").font(.system(size: 38, weight: .bold)).frame(width: 96, height: 96).background(Circle().fill(.white.opacity(0.16))).padding(.bottom, 8)
                    Text("Amen").font(.system(size: 38, weight: .bold))
                    Text(prayed == 0 ? "Your list is here whenever you’re ready." : prayed == 1 ? "You prayed for 1 person." : "You prayed for \(prayed) people.").font(.system(size: 17)).opacity(0.85)
                    Button { dismiss() } label: { Text("Done").font(.system(size: 17, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 44).frame(height: 54).background(Capsule().fill(.white)) }.buttonStyle(Press()).padding(.top, 14)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(.white)
        .background { back.ignoresSafeArea().animation(.easeInOut(duration: 0.6), value: at) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }.onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
    private var back: some View {
        ZStack {
            Palette.hex(0x14121f)
            if let x = list[safe: at] {
                Group {
                    if let i = m.photo(x.id) { GeometryReader { g in Image(uiImage: i).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped().blur(radius: 60, opaque: true) } }
                    else { LinearGradient(colors: [Avatar.color(x, p), Palette.hex(0x14121f)], startPoint: .top, endPoint: .bottom) }
                }.id(at).transition(.opacity)
            } else { LinearGradient(colors: [Palette.hex(0x6a3fb0), Palette.hex(0x14121f)], startPoint: .top, endPoint: .bottom) }
            Color.black.opacity(0.42)
        }.accessibilityHidden(true)
    }
    private func step() { withAnimation(.snappy(duration: 0.35)) { at += 1 } }
}
