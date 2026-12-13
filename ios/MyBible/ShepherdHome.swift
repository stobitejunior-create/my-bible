// The Shepherding tab itself: the dashboard (what is past due, what is for today, what is coming), the people, and the
// church register. Each person's page and the forms are in ShepherdViews.swift; what counts as due is in Shepherd.swift.

import SwiftUI

struct Plan: Identifiable { let x: Person, duty: Duty; var id: String { duty.rawValue + x.id } }
extension Person { var digits: String { phone.filter { $0.isNumber || $0 == "+" } } }

struct ShepherdView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.openURL) private var openURL
    private var part: String { m.shepPart }
    @State private var width: CGFloat = 0
    @State private var filter = "all"
    @State private var q = ""
    @State private var path: [String] = []
    @State private var adding: Person? = nil
    @State private var logging: LogItem? = nil
    @State private var planning: Plan? = nil
    @State private var praying = false
    @State private var rhythm = false
    @State private var notify = false
    @State private var quiet = !Remind.any      // no notifications turned on yet
    @State private var ticking: Set<String> = []     // just ticked: shown filled for a moment before it leaves the list
    @State private var pick: Date? = nil             // the day tapped in the week strip
    @State private var day = ShepherdView.lastSunday()

    static func lastSunday() -> Date {
        let c = Flock.cal, t = c.startOfDay(for: Date())
        return c.date(byAdding: .day, value: -(c.component(.weekday, from: t) - 1), to: t) ?? t
    }

    var body: some View {
        let f = m.flock
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                if !Mac.on { Picker("", selection: Binding(get: { m.shepPart }, set: { p in withAnimation(.snappy) { m.shepPart = p } })) { Text("Dashboard").tag("dash"); Text("People").tag("people"); Text("Church").tag("church") }
                    .pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: 680) }
                if Mac.on {
                    switch part {
                    case "people": people(f)
                    case "church": church(f)
                    default: dashboard(f)
                    }
                } else {
                    // swipe left and right between the three, as in the Library
                    TabView(selection: Binding(get: { ["people", "church"].contains(m.shepPart) ? m.shepPart : "dash" }, set: { m.shepPart = $0 })) {
                        dashboard(f).tag("dash"); people(f).tag("people"); church(f).tag("church")
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never)).ignoresSafeArea(edges: .bottom)
                }
            }
            .background(GlassBack())
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle(!Mac.on ? "Shepherding" : part == "people" ? "People" : part == "church" ? "Church" : "Dashboard").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { rhythm = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("How often") }
                ToolbarItem(placement: .topBarLeading) { Button { notify = true } label: { Image(systemName: quiet ? "bell" : "bell.fill") }.accessibilityLabel("Notifications") }
                ToolbarItem(placement: .primaryAction) { Button { adding = Person() } label: { Image(systemName: "plus") }.accessibilityLabel("Add someone") }
            }
            .navigationDestination(for: String.self) { id in PersonView(id: id) }
            .sheet(item: $adding) { x in PersonForm(x: x, isNew: true).carry(m, p) }
            .sheet(item: $logging) { l in LogForm(l: l).carry(m, p) }
            .sheet(item: $planning) { PlanDay(x: $0.x, duty: $0.duty).presentationDetents([.medium, .large]).carry(m, p) }
            .sheet(isPresented: $notify, onDismiss: { withAnimation { quiet = !Remind.any } }) { NotifySheet().carry(m, p) }
            .sheet(isPresented: $rhythm) { RhythmSheet().carry(m, p) }
            .fullScreenCover(isPresented: $praying) { PrayerTime(list: m.flock.toPray).carry(m, p) }
        }
        .tint(p.accent)
        .onChange(of: m.shepGo, initial: true) { _, g in
            guard let g else { return }
            m.shepGo = nil; praying = false; adding = nil; logging = nil; planning = nil; rhythm = false; notify = false
            if g.hasPrefix("person/") { path = [String(g.dropFirst(7))] } else { path = []; m.shepPart = ["church", "people"].contains(g) ? g : "dash"; if g == "church" { day = Self.lastSunday() }; if g == "pray", !m.flock.toPray.isEmpty { Task { try? await Task.sleep(for: .milliseconds(400)); praying = true } } }
        }
        .onAppear { if UserDefaults.standard.bool(forKey: "openPerson"), path.isEmpty, let x = m.flock.here.first { path = [x.id] } }      // a launch argument only, like openPart
    }
    /// How many columns the dashboard has (the Mac only; one everywhere else).
    private var columns: Int { !Mac.on || width < 780 ? 1 : width < 1300 ? 2 : 3 }
    private func page(_ wide: CGFloat = Mac.on ? 1500 : 680, @ViewBuilder _ c: () -> some View) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 22) { c() }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24).frame(maxWidth: wide).frame(maxWidth: .infinity) }
            .navRoom().scrollDismissesKeyboard(.immediately)
    }
    /// A titled group of rows in one pane.
    private func group(_ t: String, _ n: Int? = nil, late: Bool = false, @ViewBuilder _ c: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            heading(t, n, late: late)
            VStack(spacing: 0) { c() }.padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }
    private func heading(_ t: String, _ n: Int? = nil, late: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(t).font(.system(size: 20, weight: .semibold)).foregroundStyle(p.ink)
            if let n, n > 0 { Text("\(n)").font(.system(size: 13, weight: .semibold)).monospacedDigit().contentTransition(.numericText()).foregroundStyle(late ? p.red : p.muted).padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(late ? p.red.opacity(0.13) : p.ink.opacity(0.07))) }
        }.padding(.leading, 6).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    // MARK: dashboard
    private func dashboard(_ f: Flock) -> some View {
        let jobs = f.jobs, c = Calendar.current, now = c.startOfDay(for: Date()), week = c.date(byAdding: .day, value: 8, to: now) ?? now
        let late = jobs.filter { $0.due < now }, today = jobs.filter { $0.due == now }, work = { (l: [Job]) in l.filter { $0.duty != .pray } }
        let soon = work(jobs.filter { $0.due > now && $0.due < week }), births = f.here.compactMap { x in Birthday.next(x.birthday).map { (x, $0) } }.filter { $0.1 < week }.sorted { $0.1 < $1.1 }
        let cake = births.filter { c.isDateInToday($0.1) }, cakes = births.filter { !c.isDateInToday($0.1) }
        let prayed = f.here.filter { f.prayedToday($0.id) }
        let did = f.here.flatMap { f.logs[$0.id] ?? [] }.filter { LogKind.of($0.kind).contact && c.isDateInToday(Date(ms: $0.at)) }.sorted { $0.at > $1.at }
        let missing = f.missing, visits = did.filter { LogKind.of($0.kind).visit }.count
        let rings = Duty.allCases.map { d in (d: d, done: d == .pray ? prayed.count : d == .visit ? visits : did.count - visits, left: (late + today).filter { $0.duty == d }.count) }
        return ScrollViewReader { proxy in
            let first = Group {
                hero(rings: rings, late: late.count, today: today.count, soon: soon.count + cakes.count) { id in withAnimation { proxy.scrollTo(id, anchor: .top) } }
                if f.here.isEmpty { welcome } else if quiet { remindMe }
            }
            let due = Group {
                if !work(late).isEmpty { group("Past due", work(late).count, late: true) { rows(work(late), f) }.id("late") }
                if !f.here.isEmpty {
                    group("Today", work(today).count) {
                        ForEach(cake, id: \.0.id) { b in line(b.0, "Birthday today", "gift.fill", p.accent) { if !b.0.digits.isEmpty { round("message.fill", "Message \(b.0.name)") { open("sms:", b.0) } } } }
                        rows(work(today), f)
                        if work(today).isEmpty && cake.isEmpty { note(work(late).isEmpty ? "No one to follow up or visit today." : "Nothing new today. Catch up on what’s past due.") }
                    }.id("today")
                }
            }
            let pray = Group {
                prayer(f, late: late.filter { $0.duty == .pray }, today: today.filter { $0.duty == .pray }, prayed: prayed).id("pray")
            }
            let after = Group {
                if !did.isEmpty { group("Done today", did.count) { ForEach(did) { l in if let x = f.person(l.pid) { doneRow(l, x, f) } } } }
                if !missing.isEmpty {
                    group("Missing from church", missing.count) {
                        ForEach(missing) { x in
                            line(x, "Missed \(f.church(x).missed) weeks" + (f.contacted(x.id).map { " · in touch " + Date(ms: $0).ago } ?? ""), "building.columns.fill", p.muted) { if !x.digits.isEmpty { round("phone.fill", "Call \(x.name)") { open("tel:", x) } } }
                        }
                    }
                }
            }
            let soonest = Group { if !f.here.isEmpty { ahead(f, now, soon, cakes).id("soon") } }
            let often = Group { if !f.here.isEmpty { everyone(f) } }
            page(columns == 1 ? 680 : columns == 2 ? 1180 : 1640) {
                switch columns {
                case 3: HStack(alignment: .top, spacing: 28) { col { first; often }; col { due; after }; col { pray; soonest } }
                case 2: HStack(alignment: .top, spacing: 28) { col { first; pray; often }; col { due; soonest; after } }
                default: first; due; pray; after; soonest; often
                }
            }
        }
    }
    private func col(@ViewBuilder _ c: () -> some View) -> some View { VStack(alignment: .leading, spacing: 22) { c() }.frame(maxWidth: .infinity, alignment: .top) }
    /// Today at a glance: a ring each for following up, visiting and praying.
    private func hero(rings: [(d: Duty, done: Int, left: Int)], late: Int, today: Int, soon: Int, _ go: @escaping (String) -> Void) -> some View {
        let left = late + today, done = rings.reduce(0) { $0 + $1.done }
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 15)).foregroundStyle(p.muted)
                Text(left == 0 ? (done > 0 ? "All done for today" : "Nothing due today") : left == 1 ? "1 thing to do" : "\(left) things to do").font(.system(size: 30, weight: .bold)).foregroundStyle(p.ink).lineLimit(1).minimumScaleFactor(0.8).contentTransition(.numericText())
            }
            HStack(spacing: 22) {
                ZStack { ForEach(rings, id: \.d) { r in Ring(full: r.done + r.left == 0 ? 0 : Double(r.done) / Double(r.done + r.left), color: r.d.color(p), width: 11).padding(CGFloat(r.d.at) * 14) } }.frame(width: 118, height: 118)
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(rings, id: \.d) { r in
                        HStack(spacing: 9) { Image(systemName: r.d.icon).font(.system(size: 13)).foregroundStyle(r.d.color(p)).frame(width: 20); Text(r.d.name).font(.system(size: 15.5)).foregroundStyle(p.ink); Spacer(minLength: 4); Text(r.done + r.left == 0 ? "–" : "\(r.done) of \(r.done + r.left)").font(.system(size: 15.5, weight: .semibold)).monospacedDigit().foregroundStyle(r.done + r.left == 0 ? p.faint : p.ink).contentTransition(.numericText()) }.accessibilityElement(children: .combine)
                    }
                }
            }
            HStack(spacing: 8) {
                stat("Past due", late, late > 0 ? p.red : p.faint) { go(late > 0 ? "late" : "today") }
                stat("Today", today, today > 0 ? p.ink : p.faint) { go("today") }
                stat("Next 7 days", soon, soon > 0 ? p.ink : p.faint) { go("soon") }
            }
        }.padding(18).pane(p, RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
    private func stat(_ t: String, _ n: Int, _ c: Color, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(alignment: .leading, spacing: 1) { Text("\(n)").font(.system(size: 22, weight: .semibold)).monospacedDigit().foregroundStyle(c).contentTransition(.numericText()); Text(t).font(.system(size: 12.5, weight: .medium)).foregroundStyle(p.muted).lineLimit(1).minimumScaleFactor(0.8) }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 13).padding(.vertical, 10).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(c == p.red ? p.red.opacity(0.1) : p.ink.opacity(0.045))).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement(children: .combine)
    }
    /// Someone with two things due is shown once, with both under their name.
    private func rows(_ l: [Job], _ f: Flock) -> some View {
        var order: [String] = []; for j in l where !order.contains(j.x.id) { order.append(j.x.id) }
        let by = Dictionary(grouping: l, by: \.x.id), all = order.flatMap { by[$0] ?? [] }, first = Set(order.compactMap { by[$0]?.first?.id })
        return ForEach(all) { row($0, f, lead: first.contains($0.id)) }
    }
    private func row(_ j: Job, _ f: Flock, lead: Bool) -> some View {
        let x = j.x, on = ticking.contains(j.id), now = Calendar.current.startOfDay(for: Date()), at = f.clock(j)
        let when = j.due < now ? j.lateText : j.due == now ? (at.map { $0.formatted(date: .omitted, time: .shortened) } ?? f.last(x, j.duty).map { "last " + Date(ms: $0).ago } ?? "first time") : at?.when ?? j.due.day
        return line(x, "\(j.duty.name) · \(when)", j.duty.icon, j.due < now ? p.red : p.muted, tint: j.duty.color(p), lead: lead) {
            Menu { actions(j) } label: { Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.faint).frame(width: 34, height: 44).contentShape(Rectangle()) }.accessibilityLabel("More for \(x.name)")
            Button { tick(j) } label: { Tick(on: on, color: j.duty.color(p)) }.buttonStyle(.plain).accessibilityLabel("\(j.duty.done) \(x.name)")
        }
        .contextMenu { actions(j) }
        .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .trailing).combined(with: .opacity)))
    }
    @ViewBuilder private func actions(_ j: Job) -> some View {
        if !j.x.digits.isEmpty {
            Button { open("tel:", j.x) } label: { Label("Call", systemImage: "phone") }
            Button { open("sms:", j.x) } label: { Label("Message", systemImage: "message") }
        }
        if j.due <= Date() { Button { logging = LogItem(pid: j.x.id, kind: j.duty.kind) } label: { Label("Tick and write how it went", systemImage: "square.and.pencil") } }
        Divider()
        if j.due <= Date() { Button { withAnimation(.snappy) { m.move(j.x.id, j.duty, days: 1) } } label: { Label("Move to tomorrow", systemImage: "arrow.right") } }
        Button { withAnimation(.snappy) { m.move(j.x.id, j.duty, days: 7) } } label: { Label("Move to a week from today", systemImage: "calendar") }
        Button { planning = Plan(x: j.x, duty: j.duty) } label: { Label("Pick a day", systemImage: "calendar.badge.plus") }
    }
    private func tick(_ j: Job) {
        guard !ticking.contains(j.id) else { return }
        withAnimation(.snappy(duration: 0.2)) { _ = ticking.insert(j.id) }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(380))
            withAnimation(.snappy) { m.tick(j.x.id, j.duty); ticking.remove(j.id) }
        }
    }
    private func open(_ scheme: String, _ x: Person) { if let u = URL(string: scheme + x.digits) { openURL(u) } }
    /// One person in a list: photo with a small badge, name, a line, and what you can do.
    private func line(_ x: Person, _ t: String, _ icon: String, _ c: Color, tint: Color? = nil, lead: Bool = true, @ViewBuilder _ end: () -> some View) -> some View {
        HStack(spacing: 4) {
            Button { path.append(x.id) } label: {
                HStack(spacing: 12) {
                    if lead { Avatar(x: x, size: 50) } else { Color.clear.frame(width: 50, height: 20) }
                    VStack(alignment: .leading, spacing: 3) {
                        if lead { Text(x.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(p.ink).lineLimit(1) }
                        HStack(spacing: 6) { Image(systemName: icon).font(.system(size: 11)).foregroundStyle(tint ?? c); Text(t).font(.system(size: 13.5)).lineLimit(1).minimumScaleFactor(0.85) }.foregroundStyle(c)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            end()
        }.padding(.leading, 14).padding(.trailing, 12).padding(.top, lead ? 8 : 0).padding(.bottom, lead ? 8 : 6)
    }
    private func round(_ icon: String, _ say: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: icon).font(.system(size: 14)).foregroundStyle(p.accent).frame(width: 36, height: 36).background(Circle().fill(p.accent.opacity(0.13))) }.buttonStyle(.plain).accessibilityLabel(say)
    }
    private func note(_ t: String) -> some View { Text(t).font(.system(size: 14.5)).foregroundStyle(p.muted).padding(.horizontal, 16).padding(.vertical, 14) }
    private func doneRow(_ l: LogItem, _ x: Person, _ f: Flock) -> some View {
        let k = LogKind.of(l.kind), next = f.due(x, k.visit ? .visit : .reach)
        return line(x, k.name + (next.map { $0 > Date() ? " · next \($0.day)" : "" } ?? ""), k.icon, p.muted) {
            round("square.and.pencil", "Write about it") { logging = l }
            Button { withAnimation(.snappy) { m.untick(l) } } label: { Tick(on: true, color: k.color(p)) }.buttonStyle(.plain).accessibilityLabel("Take back: \(k.name) \(x.name)")
        }
    }
    /// Everyone to pray for now, as faces: tap one when you have prayed.
    @ViewBuilder private func prayer(_ f: Flock, late: [Job], today: [Job], prayed: [Person]) -> some View {
        let l = late + today
        if !l.isEmpty || !prayed.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) { heading("Prayer", l.count); if !late.isEmpty { Text("\(late.count) past due").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.red).padding(.horizontal, 9).padding(.vertical, 2).background(Capsule().fill(p.red.opacity(0.13))) } }
                VStack(alignment: .leading, spacing: 14) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(l) { j in face(j.x, j.late > 0 ? j.lateText : "Today", j.late > 0 ? p.red : p.muted, on: false) }
                            ForEach(prayed) { x in face(x, "Prayed", p.muted, on: true) }
                        }.padding(.horizontal, 16)
                    }
                    if l.isEmpty { Text("You’ve prayed for everyone who was due.").font(.system(size: 14)).foregroundStyle(p.muted).padding(.horizontal, 16) }
                    else { Button { praying = true } label: { Text("Start praying").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 50).background(Capsule().fill(Duty.pray.color(p))) }.buttonStyle(Press()).padding(.horizontal, 14) }
                }.padding(.top, 16).padding(.bottom, 14).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
        }
    }
    private func face(_ x: Person, _ t: String, _ c: Color, on: Bool) -> some View {
        Button { withAnimation(.snappy) { m.togglePrayed(x.id) } } label: {
            VStack(spacing: 5) {
                Avatar(x: x, size: 58).opacity(on ? 0.55 : 1).overlay(alignment: .bottomTrailing) { Image(systemName: on ? "checkmark" : "heart.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(on ? .white : Duty.pray.color(p)).frame(width: 22, height: 22).background(Circle().fill(on ? Duty.pray.color(p) : p.card)).offset(x: 3, y: 2) }
                Text(x.isMe ? "Me" : x.first).font(.system(size: 13, weight: .medium)).foregroundStyle(p.ink).lineLimit(1)
                Text(t).font(.system(size: 11)).foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(width: 72).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(on ? "Prayed for \(x.name) today" : "Mark \(x.name) as prayed for, \(t)")
    }
    /// The next 7 days: dots show what falls on each; tap a day to see only that one.
    private func ahead(_ f: Flock, _ now: Date, _ soon: [Job], _ cakes: [(Person, Date)]) -> some View {
        let c = Calendar.current, days = (1...7).compactMap { c.date(byAdding: .day, value: $0, to: now) }, at = pick.flatMap { d in days.first { $0 == d } }
        let jobs = soon.filter { at == nil || $0.due == at }, births = cakes.filter { b in at.map { c.isDate(b.1, inSameDayAs: $0) } ?? true }
        return group("Next 7 days", soon.count + cakes.count) {
            HStack(spacing: 4) {
                ForEach(days, id: \.self) { d in
                    let on = d == at, has = soon.filter { $0.due == d }, cake = cakes.contains { c.isDate($0.1, inSameDayAs: d) }
                    Button { withAnimation(.snappy) { pick = on ? nil : d } } label: {
                        VStack(spacing: 5) {
                            Text(d.formatted(.dateTime.weekday(.abbreviated))).font(.system(size: 11.5)).foregroundStyle(on ? .white : p.muted)
                            Text(d.formatted(.dateTime.day())).font(.system(size: 18, weight: .semibold)).monospacedDigit().foregroundStyle(on ? .white : has.isEmpty && !cake ? p.faint : p.ink)
                            HStack(spacing: 3) { ForEach(Duty.allCases.filter { k in has.contains { $0.duty == k } }) { k in Circle().fill(on ? .white : k.color(p)).frame(width: 6, height: 6) }; if cake { Image(systemName: "gift.fill").font(.system(size: 8)).foregroundStyle(on ? .white : p.muted) } }.frame(height: 8)
                        }.frame(maxWidth: .infinity).frame(height: 70).background { if on { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(p.accent) } }.contentShape(Rectangle())
                    }.buttonStyle(Press()).accessibilityLabel("\(d.day), \(has.count + (cake ? 1 : 0)) due").accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(.horizontal, 10).padding(.vertical, 6)
            rows(jobs, f)
            ForEach(births, id: \.0.id) { b in line(b.0, "Birthday \(b.1.day)", "gift.fill", p.muted) { EmptyView() } }
            if jobs.isEmpty && births.isEmpty { note(at == nil ? "Nothing coming up." : "Nothing on this day.") }
        }
    }
    /// What you set for everyone, one tap from changing it.
    private func everyone(_ f: Flock) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("How often")
            Button { rhythm = true } label: {
                HStack(spacing: 12) {
                    ForEach(Duty.allCases) { d in
                        VStack(alignment: .leading, spacing: 4) { HStack(spacing: 5) { Image(systemName: d.icon).font(.system(size: 11)).foregroundStyle(d.color(p)); Text(d.name).font(.system(size: 12.5)).foregroundStyle(p.muted) }; Text(Every.name(f.me.defs[d.at])).font(.system(size: 14.5, weight: .medium)).foregroundStyle(p.ink).lineLimit(1).minimumScaleFactor(0.7) }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint)
                }.padding(16).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous)).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
    private var remindMe: some View {
        HStack(spacing: 14) {
            Image(systemName: "bell.badge.fill").font(.system(size: 22)).foregroundStyle(p.accent)
            VStack(alignment: .leading, spacing: 2) { Text("Get reminded").font(.system(size: 16.5, weight: .semibold)).foregroundStyle(p.ink); Text("Each morning, see who’s due").font(.system(size: 13.5)).foregroundStyle(p.muted) }
            Spacer(minLength: 0)
            Button { Task { @MainActor in if await Remind.allow() { for r in [Remind.morning, .evening, .pray, .visit, .birthday, .badge] { r.on = true }; m.remind(); withAnimation { quiet = false } }; notify = true } } label: { Text("Turn on").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 18).frame(height: 40).background(Capsule().fill(p.accent)) }.buttonStyle(Press())
        }.padding(16).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
    @ViewBuilder private var welcome: some View {
        if !m.cloudOn { ConnectCard() }
        VStack(alignment: .leading, spacing: 12) {
            Text("Add the people you care for").font(.system(size: 18, weight: .semibold)).foregroundStyle(p.ink)
            Text("Choose how often to follow up, visit and pray. Each one shows here when it’s due. Tick it, and it comes round again.").font(.system(size: 14.5)).foregroundStyle(p.muted)
            HStack { Button { adding = Person() } label: { Label("Add someone", systemImage: "person.badge.plus") }.buttonStyle(PillStyle(p: p, primary: true)); Button("Set how often") { rhythm = true }.buttonStyle(PillStyle(p: p)) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    // MARK: people
    private func people(_ f: Flock) -> some View {
        let words = q.lowercased().split(separator: " ").map(String.init)
        let l = (filter == "away" ? f.people.filter(\.away) : f.here.filter { filter == "all" || $0.care.contains(filter) })
            .filter { x in let h = [x.name, x.group, x.work, x.address].joined(separator: " ").lowercased(); return words.allSatisfy { h.contains($0) } }
        let due = Dictionary(grouping: f.jobs.filter { $0.due <= Date() }, by: \.x.id)
        return page {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(p.faint); TextField("Name, group or place", text: $q).autocorrectionDisabled(); if !q.isEmpty { Button { q = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(p.faint) }.buttonStyle(.plain).accessibilityLabel("Clear") } }
                    .padding(.horizontal, 16).frame(height: 46).pane(p, Capsule())
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Chip(name: "All", on: filter == "all") { filter = "all" }
                        ForEach(Care.all, id: \.id) { c in Chip(name: c.name, on: filter == c.id) { filter = c.id } }
                        if f.people.contains(where: \.away) { Chip(name: "Put away", on: filter == "away") { filter = "away" } }
                    }.padding(1)
                }
            }
            if f.people.isEmpty { welcome } else if l.isEmpty { Text("Nobody here.").font(.system(size: 14.5)).foregroundStyle(p.muted).padding(.leading, 6) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(l) { x in
                    let j = due[x.id]?.first
                    Button { path.append(x.id) } label: { PersonTile(x: x, line: j.map { "\($0.duty.name) · " + ($0.late > 0 ? $0.lateText : "today") } ?? (f.church(x).of == 0 ? x.group : "Church · " + f.church(x).often.lowercased()), due: j != nil) }.buttonStyle(Press())
                }
            }
        }
    }

    // MARK: the church register
    private func church(_ f: Flock) -> some View {
        let all = f.here, cal = Flock.cal, now = Dictionary(uniqueKeysWithValues: all.map { ($0.id, f.mark($0.id, day)) }), left = all.filter { now[$0.id] == .some(nil) }
        let count = { (k: Attend) in all.filter { now[$0.id] == .some(k) }.count }, stats = Dictionary(uniqueKeysWithValues: all.map { ($0.id, f.church($0)) })
        let sundays = (0..<12).compactMap { cal.date(byAdding: .day, value: -7 * $0, to: Self.lastSunday()) }
        return page {
            if all.isEmpty { welcome } else {
                VStack(alignment: .leading, spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(sundays, id: \.self) { d in
                                let on = cal.isDate(d, inSameDayAs: day), n = all.filter { f.mark($0.id, d) == .came }.count, any = all.contains { f.mark($0.id, d) != nil }
                                Button { withAnimation(.snappy) { day = d } } label: {
                                    VStack(spacing: 1) { Text(d.formatted(.dateTime.month(.abbreviated))).font(.system(size: 12, weight: .medium)).opacity(0.8); Text(d.formatted(.dateTime.day())).font(.system(size: 22, weight: .semibold)).monospacedDigit(); Text(any ? "\(n) came" : "–").font(.system(size: 11.5)).opacity(0.8) }
                                        .foregroundStyle(on ? .white : p.ink).frame(width: 64, height: 78).background { if on { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(p.accent) } }.pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous))
                                }.buttonStyle(Press()).accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }.padding(.horizontal, 16).padding(.vertical, 1)
                    }.padding(.horizontal, -16)
                    DatePicker("Another day", selection: $day, in: ...Date(), displayedComponents: .date).font(.system(size: 15)).foregroundStyle(p.ink).padding(.leading, 18).padding(.trailing, 9).frame(height: 50).pane(p, Capsule())
                }
                VStack(spacing: 12) {
                    HStack(spacing: 8) { Fact(n: "\(count(.came))", t: "Came", color: Attend.came.color(p)); Fact(n: "\(count(.absent))", t: "Absent", color: Attend.absent.color(p)); Fact(n: "\(count(.excused))", t: "Good reason"); Fact(n: "\(left.count)", t: "Not marked", color: p.muted) }
                    if !left.isEmpty && left.count < all.count { Button { withAnimation(.snappy) { for x in left { m.mark(x.id, day, .absent) } } } label: { Text(left.count == 1 ? "Mark the last one absent" : "Mark the other \(left.count) absent").font(.system(size: 15, weight: .semibold)).foregroundStyle(Attend.absent.color(p)).frame(maxWidth: .infinity).frame(height: 44).background(Capsule().fill(Attend.absent.color(p).opacity(0.12))) }.buttonStyle(Press()) }
                }.padding(14).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous))
                VStack(spacing: 10) {
                    ForEach(all) { x in
                        let c = stats[x.id] ?? Flock.Church(), k = now[x.id] ?? nil
                        VStack(spacing: 12) {
                            HStack(spacing: 12) {
                                Button { path.append(x.id) } label: {
                                    HStack(spacing: 12) {
                                        Avatar(x: x, size: 48)
                                        VStack(alignment: .leading, spacing: 2) { Text(x.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(p.ink).lineLimit(1).minimumScaleFactor(0.85); Text(k == .excused ? (f.marked(x.id, day).first?.text ?? "").ifEmpty("Good reason") : c.often + (c.of >= 3 ? " · \(c.rate ?? 0)%" : "")).font(.system(size: 13.5)).foregroundStyle(p.muted).lineLimit(1).minimumScaleFactor(0.8) }
                                        Spacer(minLength: 0)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                MarkButtons(x: x, day: day, now: k)
                            }
                            HStack(spacing: 5) { ForEach(c.weeks.suffix(16), id: \.week) { Week(mark: $0.mark, r: 5, icon: false) } }.accessibilityElement().accessibilityLabel("Came \(c.came), absent \(c.absent), good reason \(c.excused)")
                        }.padding(14).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous))
                    }
                    HStack(spacing: 14) { ForEach(Attend.allCases, id: \.self) { k in HStack(spacing: 5) { Week(mark: k, r: 3, icon: false).frame(width: 12, height: 12); Text(k.name) } }; Spacer(); Text("Last 16 weeks") }.font(.system(size: 12.5)).foregroundStyle(p.muted).padding(.horizontal, 8).padding(.top, 2)
                }
            }
        }
    }
}

/// The round tick used everywhere in Shepherding.
struct Tick: View {
    @Environment(\.palette) private var p
    let on: Bool; var icon = "checkmark"; var color: Color? = nil
    var body: some View {
        ZStack {
            Circle().fill(on ? color ?? p.accent : .clear)
            Circle().strokeBorder(on ? .clear : p.faint, lineWidth: 1.8)
            Image(systemName: on ? "checkmark" : icon).font(.system(size: 13, weight: .bold)).foregroundStyle(on ? .white : p.faint.opacity(icon == "checkmark" ? 0 : 1))
        }.frame(width: 30, height: 30).scaleEffect(on ? 1.06 : 1).frame(width: 44, height: 44).contentShape(Rectangle())
    }
}

/// A person in the People grid: their photo, melting into a blur behind the name.
struct PersonTile: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let x: Person, line: String, due: Bool
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        Color.clear.aspectRatio(0.84, contentMode: .fit)
            .overlay {
                if let i = m.photo(x.id) { ZStack { fill(i); fill(i).blur(radius: 16, opaque: true).mask { LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black, location: 0.78)], startPoint: .top, endPoint: .bottom) } } }
                else { let c = Avatar.color(x, p); LinearGradient(colors: [c.opacity(0.7), c], startPoint: .top, endPoint: .bottom).background(.white).overlay { Text(x.initials).font(.system(size: 50, weight: .semibold)).foregroundStyle(.white.opacity(0.9)).offset(y: -22) } }
            }
            .overlay { LinearGradient(stops: [.init(color: .clear, location: 0.45), .init(color: .black.opacity(0.55), location: 1)], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(x.name).font(.system(size: 16.5, weight: .semibold)).lineLimit(1)
                    HStack(spacing: 5) { if due { Circle().fill(Palette.hex(0xff8a7a)).frame(width: 7, height: 7) }; Text(line.ifEmpty(" ")).font(.system(size: 12.5)).opacity(0.9).lineLimit(1).minimumScaleFactor(0.85) }
                }.foregroundStyle(.white).padding(14)
            }
            .clipShape(shape).overlay { shape.strokeBorder(.white.opacity(0.22), lineWidth: 1) }.contentShape(shape).accessibilityElement(children: .combine)
    }
    private func fill(_ i: UIImage) -> some View { GeometryReader { g in Image(uiImage: i).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height, alignment: .top).clipped() } }
}
