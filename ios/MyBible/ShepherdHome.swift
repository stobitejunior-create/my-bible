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
    @State private var allPrayer = false             // the whole prayer list is open
    @State private var showDone = false
    @State private var book = "church"      // what the Log shows: church, visit or pray
    @State private var logDay = Calendar.current.startOfDay(for: Date())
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
                if !Mac.on { Picker("", selection: Binding(get: { m.shepPart }, set: { p in withAnimation(.snappy) { m.shepPart = p } })) { Text("Dashboard").tag("dash"); Text("People").tag("people"); Text("Log").tag("church") }
                    .pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: 680) }
                if Mac.on {
                    switch part {
                    case "people": people(f)
                    case "church": record(f)
                    default: dashboard(f)
                    }
                } else {
                    // swipe left and right between the three, as in the Library
                    TabView(selection: Binding(get: { ["people", "church"].contains(m.shepPart) ? m.shepPart : "dash" }, set: { m.shepPart = $0 })) {
                        dashboard(f).tag("dash"); people(f).tag("people"); record(f).tag("church")
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never)).ignoresSafeArea(edges: .bottom)
                }
            }
            .background(GlassBack())
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle(!Mac.on ? "Shepherding" : part == "people" ? "People" : part == "church" ? "Log" : "Dashboard").navigationBarTitleDisplayMode(.inline)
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
            if g.hasPrefix("person/") { path = [String(g.dropFirst(7))] } else { path = []; m.shepPart = ["church", "people"].contains(g) ? g : "dash"; if g == "church" { book = "church"; day = Self.lastSunday() }; if g == "pray", !m.flock.toPray.isEmpty { Task { try? await Task.sleep(for: .milliseconds(400)); praying = true } } }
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
            VStack(spacing: 0) { c() }.frame(maxWidth: .infinity, alignment: .leading).pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
    private func heading(_ t: String, _ n: Int? = nil, late: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(t).font(.system(size: 20, weight: .semibold)).foregroundStyle(p.ink)
            if let n, n > 0 { Text("\(n)").font(.system(size: 13, weight: .semibold)).monospacedDigit().contentTransition(.numericText()).foregroundStyle(late ? p.red : p.muted).padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(late ? p.red.opacity(0.13) : p.ink.opacity(0.07))) }
        }.padding(.leading, 6).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    // MARK: dashboard
    /// Today as one list to work down: follow up, then visit, then pray, the longest wait first in each.
    private func dashboard(_ f: Flock) -> some View {
        let jobs = f.jobs, c = Calendar.current, now = c.startOfDay(for: Date()), week = c.date(byAdding: .day, value: 8, to: now) ?? now
        let due = jobs.filter { $0.due <= now }, of = { (d: Duty) in due.filter { $0.duty == d } }
        let soon = jobs.filter { $0.due > now && $0.due < week && $0.duty != .pray }, births = f.here.compactMap { x in Birthday.next(x.birthday).map { (x, $0) } }.filter { $0.1 < week }.sorted { $0.1 < $1.1 }
        let cake = births.filter { c.isDateInToday($0.1) }, cakes = births.filter { !c.isDateInToday($0.1) }
        let did = f.here.flatMap { f.logs[$0.id] ?? [] }.filter { (LogKind.of($0.kind).contact || $0.kind == "prayed" || $0.kind.hasPrefix("pass")) && c.isDateInToday(Date(ms: $0.at)) }.sorted { $0.at > $1.at }
        let missing = f.missing
        return ScrollViewReader { proxy in
            let top = Group {
                header(due, done: did.filter { !$0.kind.hasPrefix("pass") }.count) { d in withAnimation { proxy.scrollTo(d.rawValue, anchor: .top) } }
                if f.here.isEmpty { welcome } else if quiet { remindMe }
            }
            let work = Group {
                if !cake.isEmpty { group("Birthday today") { divided(cake.map(\.0)) { x in line(x, "Send a message", p.muted) { if !x.digits.isEmpty { round("message.fill", "Message \(x.name)") { open("sms:", x) } } } } } }
                todo(.reach, of(.reach), f); todo(.visit, of(.visit), f)
            }
            let pray = todo(.pray, of(.pray), f)
            let later = Group { if !f.here.isEmpty { ahead(f, now, soon, cakes) } }
            let after = Group {
                if !missing.isEmpty {
                    group("Missing from church", missing.count) {
                        divided(missing) { x in line(x, "\(f.church(x).missed) weeks" + (f.contacted(x.id).map { " · in touch " + Date(ms: $0).ago } ?? ""), p.muted) { if !x.digits.isEmpty { round("phone.fill", "Call \(x.name)") { open("tel:", x) } } } }
                    }
                }
                if !did.isEmpty { doneToday(did, f) }
            }
            page(columns == 1 ? 680 : columns == 2 ? 1180 : 1560) {
                top
                switch columns {
                case 3: HStack(alignment: .top, spacing: 24) { col { work }; col { pray }; col { later; after } }
                case 2: HStack(alignment: .top, spacing: 24) { col { work; pray }; col { later; after } }
                default: work; pray; later; after
                }
            }
        }
    }
    private func col(@ViewBuilder _ c: () -> some View) -> some View { VStack(alignment: .leading, spacing: 22) { c() }.frame(maxWidth: .infinity, alignment: .top) }
    /// The day, how much is left, and how many of each: tap one to go to it.
    private func header(_ due: [Job], done: Int, _ go: @escaping (Duty) -> Void) -> some View {
        let n = due.count, late = due.filter { $0.late > 0 }.count
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 15)).foregroundStyle(p.muted)
                Text(n == 0 ? (done > 0 ? "All done for today" : "Nothing to do today") : "\(n) to do").font(.system(size: 32, weight: .bold)).foregroundStyle(p.ink).contentTransition(.numericText())
                if n > 0 && (late > 0 || done > 0) {
                    HStack(spacing: 12) {
                        if late > 0 { Text("\(late) past due").foregroundStyle(p.red) }
                        if done > 0 { Text("\(done) done").foregroundStyle(p.muted) }
                    }.font(.system(size: 15, weight: .medium))
                }
            }.accessibilityElement(children: .combine)
            if n > 0 {
                HStack(spacing: 8) {
                    ForEach(Duty.allCases) { d in
                        let k = due.filter { $0.duty == d }.count
                        Button { go(d) } label: {
                            HStack(spacing: 6) { Text("\(k)").font(.system(size: 15, weight: .bold)).monospacedDigit().contentTransition(.numericText()); Text(d.name).font(.system(size: 15, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }
                                .foregroundStyle(k > 0 ? p.ink : p.faint).padding(.horizontal, 14).frame(height: 40).frame(maxWidth: Mac.on ? nil : .infinity).pane(p, Capsule(), glow: k > 0 ? [d.color(p)] : []).contentShape(Capsule())
                        }.buttonStyle(Press()).disabled(k == 0)
                    }
                }
            }
        }.padding(.leading, 4).padding(.top, 4)
    }
    /// Rows with a hairline between them.
    private func divided<T: Identifiable>(_ l: [T], @ViewBuilder _ row: @escaping (T) -> some View) -> some View {
        ForEach(l) { i in
            VStack(spacing: 0) { if i.id != l.first?.id { Rectangle().fill(p.line).frame(height: 0.7).padding(.leading, 16) }; row(i) }
                .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .trailing).combined(with: .opacity)))
        }
    }
    /// Everything of one kind that is due. A long prayer list starts folded.
    @ViewBuilder private func todo(_ d: Duty, _ l: [Job], _ f: Flock) -> some View {
        if !l.isEmpty {
            let fold = d == .pray && l.count > 6 && !allPrayer, shown = fold ? Array(l.prefix(5)) : l
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    heading(d.name, l.count)
                    Spacer()
                    if d == .pray { Button { praying = true } label: { Label("Start praying", systemImage: "play.fill").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(p.accent).frame(height: 32).contentShape(Rectangle()) }.buttonStyle(.plain).padding(.trailing, 6) }
                }
                VStack(spacing: 0) {
                    divided(shown) { row($0, f) }
                    if fold { Rectangle().fill(p.line).frame(height: 0.7).padding(.leading, 16); Button { withAnimation(.snappy) { allPrayer = true } } label: { Text("Show all \(l.count)").font(.system(size: 15, weight: .medium)).foregroundStyle(p.accent).frame(maxWidth: .infinity).frame(height: 46).contentShape(Rectangle()) }.buttonStyle(.plain) }
                }.frame(maxWidth: .infinity, alignment: .leading).pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous), glow: [d.color(p)])
            }.id(d.rawValue)
        }
    }
    /// One thing to do: tick it on the left, who and when in the middle, and the way to do it on the right.
    private func row(_ j: Job, _ f: Flock) -> some View {
        let x = j.x, now = Calendar.current.startOfDay(for: Date()), clock = f.clock(j)
        let when = j.due < now ? j.lateText.capitalizedFirst : j.due == now ? clock.map { "Today, " + $0.formatted(date: .omitted, time: .shortened) } ?? "Today" : clock?.when ?? j.due.day
        let more = j.duty == .pray ? f.open(x.id).first?.text ?? "" : j.duty == .visit ? x.address : f.last(x, .reach).map { "last " + Date(ms: $0).ago } ?? ""
        return HStack(spacing: 0) {
            Button { tick(j) } label: { Tick(on: ticking.contains(j.id), color: p.accent) }.buttonStyle(.plain).accessibilityLabel("\(j.duty.done) \(x.name)")
            line(x, when, j.due < now ? p.red : p.muted, more: more, lead: 4) {
                if j.duty == .reach, !x.digits.isEmpty { round("phone.fill", "Call \(x.name)") { open("tel:", x) } }
                if j.duty == .visit, !x.address.isEmpty { round("location.fill", "Directions to \(x.name)") { directions(x) } }
                if j.duty.canPass { Button { withAnimation(.snappy) { m.log(x.id, j.duty, Date(), false) } } label: { Text("Pass").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(p.ink).padding(.horizontal, 12).frame(height: 36).background(Capsule().fill(p.ink.opacity(0.06))).contentShape(Capsule()) }.buttonStyle(Press()).accessibilityLabel("Pass this time: \(x.name)") }
                Menu { actions(j) } label: { Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.muted).frame(width: 34, height: 44).contentShape(Rectangle()) }.accessibilityLabel("More for \(x.name)")
            }
        }.padding(.leading, 6).contextMenu { actions(j) }
    }
    private func directions(_ x: Person) {
        var u = URLComponents(string: "https://maps.apple.com/")!; u.queryItems = [URLQueryItem(name: "daddr", value: x.address)]
        if let u = u.url { openURL(u) }
    }
    @ViewBuilder private func actions(_ j: Job) -> some View {
        if !j.x.digits.isEmpty {
            Button { open("tel:", j.x) } label: { Label("Call", systemImage: "phone") }
            Button { open("sms:", j.x) } label: { Label("Message", systemImage: "message") }
        }
        if j.due <= Date() { Button { logging = LogItem(pid: j.x.id, kind: j.duty.kind) } label: { Label("Tick and write how it went", systemImage: "square.and.pencil") } }
        Divider()
        if j.duty != .pray {
            if j.due <= Date() { Button { withAnimation(.snappy) { m.move(j.x.id, j.duty, days: 1) } } label: { Label("Move to tomorrow", systemImage: "arrow.right") } }
            Button { withAnimation(.snappy) { m.move(j.x.id, j.duty, days: 7) } } label: { Label("Move to a week from today", systemImage: "calendar") }
        }
        Button { planning = Plan(x: j.x, duty: j.duty) } label: { Label(j.duty == .reach ? "Pick a day" : "Set a day and time", systemImage: "calendar.badge.plus") }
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
    /// One person in a list: photo, name, a line, and what you can do.
    private func line(_ x: Person, _ t: String, _ c: Color, more: String = "", lead: CGFloat = 16, @ViewBuilder _ end: () -> some View) -> some View {
        HStack(spacing: 4) {
            Button { path.append(x.id) } label: {
                HStack(spacing: 12) {
                    Avatar(x: x, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(x.name).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(p.ink).lineLimit(1)
                        (Text(t).foregroundStyle(c) + Text(more.isEmpty ? "" : " · " + more).foregroundStyle(p.muted)).font(.system(size: 13.5)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            end()
        }.padding(.leading, lead).padding(.trailing, 10).frame(minHeight: 62)
    }
    private func round(_ icon: String, _ say: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: icon).font(.system(size: 14)).foregroundStyle(p.ink).frame(width: 36, height: 36).background(Circle().fill(p.ink.opacity(0.06))) }.buttonStyle(.plain).accessibilityLabel(say)
    }
    private func note(_ t: String) -> some View { Text(t).font(.system(size: 14.5)).foregroundStyle(p.muted).padding(.horizontal, 16).padding(.vertical, 14) }
    /// What you ticked today, folded away: open it to write something or take a tick back.
    private func doneToday(_ l: [LogItem], _ f: Flock) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.snappy) { showDone.toggle() } } label: {
                HStack { heading("Done today", l.count); Spacer(); Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.muted).rotationEffect(.degrees(showDone ? 180 : 0)).padding(.trailing, 10) }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if showDone {
                VStack(spacing: 0) {
                    divided(l) { i in
                        if let x = f.person(i.pid) {
                            let k = LogKind.of(i.kind), next = f.due(x, ["prayed", "passpray"].contains(i.kind) ? .pray : k.visit || i.kind == "passvisit" ? .visit : .reach)
                            HStack(spacing: 0) {
                                Button { withAnimation(.snappy) { m.untick(i) } } label: { Tick(on: true, color: p.faint) }.buttonStyle(.plain).accessibilityLabel("Take back: \(k.name) \(x.name)")
                                line(x, k.name, p.muted, more: next.map { $0 > Date() ? "next \($0.day)" : "" } ?? "", lead: 4) { round("square.and.pencil", "Write about it") { logging = i } }
                            }.padding(.leading, 6)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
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
            divided(jobs) { j in
                line(j.x, "\(j.duty.name) · \(f.clock(j)?.when ?? j.due.day)", p.muted) { Menu { actions(j) } label: { Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.muted).frame(width: 34, height: 44).contentShape(Rectangle()) }.accessibilityLabel("More for \(j.x.name)") }.contextMenu { actions(j) }
            }
            ForEach(births, id: \.0.id) { b in line(b.0, "Birthday \(b.1.day)", p.muted) { EmptyView() } }
            if jobs.isEmpty && births.isEmpty { note(at == nil ? "Nothing coming up." : "Nothing on this day.") }
        }
    }
    private var remindMe: some View {
        HStack(spacing: 14) {
            Image(systemName: "bell.badge.fill").font(.system(size: 22)).foregroundStyle(p.accent)
            VStack(alignment: .leading, spacing: 2) { Text("Get reminded").font(.system(size: 16.5, weight: .semibold)).foregroundStyle(p.ink); Text("Each morning, see who’s due").font(.system(size: 13.5)).foregroundStyle(p.muted) }
            Spacer(minLength: 0)
            Button { Task { @MainActor in if await Remind.allow() { for r in [Remind.morning, .evening, .pray, .visit, .birthday, .badge] { r.on = true }; m.remind(); withAnimation { quiet = false } }; notify = true } } label: { Text("Turn on").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 18).frame(height: 40).background(Capsule().fill(p.accent)) }.buttonStyle(Press())
        }.padding(16).pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    @ViewBuilder private var welcome: some View {
        if !m.cloudOn { ConnectCard() }
        VStack(alignment: .leading, spacing: 12) {
            Text("Add the people you care for").font(.system(size: 18, weight: .semibold)).foregroundStyle(p.ink)
            Text("Choose how often to follow up, visit and pray. Each one shows here when it’s due. Tick it, and it comes round again.").font(.system(size: 14.5)).foregroundStyle(p.muted)
            HStack { Button { adding = Person() } label: { Label("Add someone", systemImage: "person.badge.plus") }.buttonStyle(PillStyle(p: p, primary: true)); Button("Set how often") { rhythm = true }.buttonStyle(PillStyle(p: p)) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18).pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous))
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
                }.scrollClipDisabled()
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

    // MARK: the log
    /// Church, visits and prayer, each marked the same way: pick the day, then done or not for each person.
    @ViewBuilder private func record(_ f: Flock) -> some View {
        switch book {
        case "visit": register(f, .visit)
        case "pray": register(f, .pray)
        default: church(f)
        }
    }
    private var books: some View {
        Picker("", selection: Binding(get: { book }, set: { b in withAnimation(.snappy) { book = b } })) { Text("Church").tag("church"); Text("Visits").tag("visit"); Text("Prayer").tag("pray") }.pickerStyle(.segmented).frame(maxWidth: 420)
    }
    /// One day in the strip along the top.
    private func dayTile(_ d: Date, _ top: String, _ under: String, on: Bool, _ go: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { go() } } label: {
            VStack(spacing: 1) { Text(top).font(.system(size: 12, weight: .medium)).opacity(0.8); Text(d.formatted(.dateTime.day())).font(.system(size: 22, weight: .semibold)).monospacedDigit(); Text(under).font(.system(size: 11.5)).opacity(0.8).lineLimit(1).minimumScaleFactor(0.8) }
                .foregroundStyle(on ? .white : p.ink).frame(width: 64, height: 78).background { if on { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(p.accent) } }.pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous))
        }.buttonStyle(Press()).accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
    }
    /// Visits or prayer for a day: done or passed, with how each of the last times went.
    private func register(_ f: Flock, _ d: Duty) -> some View {
        let cal = Calendar.current, now = cal.startOfDay(for: Date()), all = f.here.filter { d.on($0) }, marks = Dictionary(uniqueKeysWithValues: all.map { ($0.id, f.state($0, d, logDay)) })
        let due = Dictionary(uniqueKeysWithValues: all.map { ($0.id, f.due($0, d)) }), left = all.filter { x in marks[x.id] == .some(nil) && (due[x.id] ?? nil).map { $0 <= logDay } ?? false }
        let n = { (v: Bool) in all.filter { marks[$0.id] == .some(v) }.count }, days = (0..<14).compactMap { cal.date(byAdding: .day, value: -$0, to: now) }
        return page {
            books
            if f.here.isEmpty { welcome } else if all.isEmpty { Text(d == .pray ? "Nobody is on your prayer list yet." : "Nobody to visit yet.").font(.system(size: 14.5)).foregroundStyle(p.muted).padding(.leading, 6) } else {
                VStack(alignment: .leading, spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(days, id: \.self) { x in
                                let k = all.filter { f.state($0, d, x) == true }.count
                                dayTile(x, x == now ? "Today" : x.formatted(.dateTime.weekday(.abbreviated)), k > 0 ? "\(k) \(d.past.lowercased())" : "–", on: cal.isDate(x, inSameDayAs: logDay)) { logDay = x }
                            }
                        }.padding(.horizontal, 16).padding(.vertical, 1)
                    }.scrollClipDisabled().padding(.horizontal, -16)
                    DatePicker("Another day", selection: Binding(get: { logDay }, set: { logDay = cal.startOfDay(for: $0) }), in: ...Date(), displayedComponents: .date).font(.system(size: 15)).foregroundStyle(p.ink).padding(.leading, 18).padding(.trailing, 9).frame(height: 50).pane(p, Capsule())
                }
                VStack(spacing: 12) {
                    HStack(spacing: 8) { Fact(n: "\(n(true))", t: d.past, color: Attend.came.color(p)); Fact(n: "\(n(false))", t: "Passed", color: Attend.absent.color(p)); Fact(n: "\(left.count)", t: "Still due", color: left.isEmpty ? p.muted : nil) }
                    if !left.isEmpty && n(true) + n(false) > 0 { Button { withAnimation(.snappy) { for x in left { m.log(x.id, d, logDay, false) } } } label: { Text(left.count == 1 ? "Pass the last one" : "Pass the other \(left.count)").font(.system(size: 15, weight: .semibold)).foregroundStyle(Attend.absent.color(p)).frame(maxWidth: .infinity).frame(height: 44).background(Capsule().fill(Attend.absent.color(p).opacity(0.12))) }.buttonStyle(Press()) }
                }.padding(14).pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous))
                VStack(spacing: 10) {
                    ForEach(all) { x in
                        let t = f.times(x, d), when = due[x.id] ?? nil, late = when.map { $0 < now } ?? false, v = marks[x.id] ?? nil
                        let a = when.map { late ? Job(x: x, duty: d, due: $0).lateText.capitalizedFirst : $0 == now ? "Due today" : "Next " + $0.day } ?? "No day set"
                        VStack(spacing: 12) {
                            HStack(spacing: 12) {
                                Button { path.append(x.id) } label: {
                                    HStack(spacing: 12) {
                                        Avatar(x: x, size: 48)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(x.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(p.ink).lineLimit(1).minimumScaleFactor(0.85)
                                            (Text(a).foregroundStyle(late ? p.red : p.muted) + Text(t.count >= 3 ? " · \(t.suffix(16).filter { $0 }.count) of last \(min(16, t.count))" : "").foregroundStyle(p.muted)).font(.system(size: 13.5)).lineLimit(1).minimumScaleFactor(0.8)
                                        }
                                        Spacer(minLength: 0)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                PassButtons(x: x, duty: d, day: logDay, now: v)
                            }
                            Times(l: t, n: 16)
                        }.padding(14).pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous), glow: [Avatar.color(x, p)])
                    }
                    HStack(spacing: 14) { ForEach([Attend.came, .absent], id: \.self) { k in HStack(spacing: 5) { Week(mark: k, r: 3, icon: false).frame(width: 12, height: 12); Text(k == .came ? d.past : "Passed") } }; Spacer(); Text("Last 16 times") }.font(.system(size: 12.5)).foregroundStyle(p.muted).padding(.horizontal, 8).padding(.top, 2)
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
            books
            if all.isEmpty { welcome } else {
                VStack(alignment: .leading, spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(sundays, id: \.self) { d in
                                let on = cal.isDate(d, inSameDayAs: day), n = all.filter { f.mark($0.id, d) == .came }.count, any = all.contains { f.mark($0.id, d) != nil }
                                dayTile(d, d.formatted(.dateTime.month(.abbreviated)), any ? "\(n) came" : "–", on: on) { day = d }
                            }
                        }.padding(.horizontal, 16).padding(.vertical, 1)
                    }.scrollClipDisabled().padding(.horizontal, -16)
                    DatePicker("Another day", selection: $day, in: ...Date(), displayedComponents: .date).font(.system(size: 15)).foregroundStyle(p.ink).padding(.leading, 18).padding(.trailing, 9).frame(height: 50).pane(p, Capsule())
                }
                VStack(spacing: 12) {
                    HStack(spacing: 8) { Fact(n: "\(count(.came))", t: "Came", color: Attend.came.color(p)); Fact(n: "\(count(.absent))", t: "Absent", color: Attend.absent.color(p)); Fact(n: "\(count(.excused))", t: "Good reason"); Fact(n: "\(left.count)", t: "Not marked", color: p.muted) }
                    if !left.isEmpty && left.count < all.count { Button { withAnimation(.snappy) { for x in left { m.mark(x.id, day, .absent) } } } label: { Text(left.count == 1 ? "Mark the last one absent" : "Mark the other \(left.count) absent").font(.system(size: 15, weight: .semibold)).foregroundStyle(Attend.absent.color(p)).frame(maxWidth: .infinity).frame(height: 44).background(Capsule().fill(Attend.absent.color(p).opacity(0.12))) }.buttonStyle(Press()) }
                }.padding(14).pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous))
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
                        }.padding(14).pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous), glow: [Avatar.color(x, p)])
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

/// A person in the People grid: their photo melting into a blur behind the name, or a pane of glass with their letters.
struct PersonTile: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let x: Person, line: String, due: Bool
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous), c = Avatar.color(x, p)
        Group {
            if let i = m.photo(x.id) {
                Color.clear.aspectRatio(0.84, contentMode: .fit)
                    .overlay { ZStack { fill(i); fill(i).blur(radius: 16, opaque: true).mask { LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black, location: 0.78)], startPoint: .top, endPoint: .bottom) } } }
                    .overlay { LinearGradient(stops: [.init(color: .clear, location: 0.45), .init(color: .black.opacity(0.55), location: 1)], startPoint: .top, endPoint: .bottom) }
                    .overlay(alignment: .bottomLeading) { words(.white, .white.opacity(0.9), Palette.hex(0xff8a7a)) }
                    .clipShape(shape).overlay { shape.strokeBorder(p.edge, lineWidth: 0.8) }
                    .background { shape.fill(p.pane).shadow(color: .black.opacity(p.dark ? 0.22 : 0.055), radius: 12, y: 6) }
            } else {
                Color.clear.aspectRatio(0.84, contentMode: .fit)
                    .overlay { Text(x.initials).font(.system(size: 46, weight: .semibold)).foregroundStyle(c).offset(y: -20) }
                    .overlay(alignment: .bottomLeading) { words(p.ink, p.muted, p.red) }
                    .pane(p, shape, glow: [c])
            }
        }.contentShape(shape).accessibilityElement(children: .combine)
    }
    private func words(_ a: Color, _ b: Color, _ dot: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(x.name).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(a).lineLimit(1)
            HStack(spacing: 5) { if due { Circle().fill(dot).frame(width: 7, height: 7) }; Text(line.ifEmpty(" ")).font(.system(size: 12.5)).foregroundStyle(b).lineLimit(1).minimumScaleFactor(0.75) }
        }.padding(14)
    }
    private func fill(_ i: UIImage) -> some View { GeometryReader { g in Image(uiImage: i).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height, alignment: .top).clipped() } }
}
