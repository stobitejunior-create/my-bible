// The Shepherding tab itself: the dashboard (what is past due, what is for today, what is coming), the people, and the
// church register. Each person's page and the forms are in ShepherdViews.swift; what counts as due is in Shepherd.swift.

import SwiftUI

struct Plan: Identifiable { let x: Person, duty: Duty; var id: String { duty.rawValue + x.id } }
extension Person { var digits: String { phone.filter { $0.isNumber || $0 == "+" } } }

struct ShepherdView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.openURL) private var openURL
    @State private var part = UserDefaults.standard.string(forKey: "openPart") ?? "dash"
    @State private var filter = "all"
    @State private var q = ""
    @State private var path: [String] = []
    @State private var adding: Person? = nil
    @State private var logging: LogItem? = nil
    @State private var planning: Plan? = nil
    @State private var praying = false
    @State private var rhythm = false
    @State private var ticking: Set<String> = []     // just ticked: shown filled for a moment before it leaves the list
    @State private var day = ShepherdView.lastSunday()

    static func lastSunday() -> Date {
        let c = Flock.cal, t = c.startOfDay(for: Date())
        return c.date(byAdding: .day, value: -(c.component(.weekday, from: t) - 1), to: t) ?? t
    }

    var body: some View {
        let f = m.flock
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Picker("", selection: $part) { Text("Dashboard").tag("dash"); Text("People").tag("people"); Text("Church").tag("church") }
                    .pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: 680)
                switch part {
                case "people": people(f)
                case "church": church(f)
                default: dashboard(f)
                }
            }
            .background(GlassBack())
            .navigationTitle("Shepherding").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { rhythm = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("How often, and reminders") }
                ToolbarItem(placement: .primaryAction) { Button { adding = Person() } label: { Image(systemName: "plus") }.accessibilityLabel("Add someone") }
            }
            .navigationDestination(for: String.self) { id in PersonView(id: id) }
            .sheet(item: $adding) { x in PersonForm(x: x, isNew: true).carry(m, p) }
            .sheet(item: $logging) { l in LogForm(l: l).carry(m, p) }
            .sheet(item: $planning) { PlanDay(x: $0.x, duty: $0.duty).presentationDetents([.medium, .large]).carry(m, p) }
            .sheet(isPresented: $rhythm) { RhythmSheet().carry(m, p) }
            .fullScreenCover(isPresented: $praying) { PrayerTime(list: m.flock.toPray).carry(m, p) }
        }
        .tint(p.accent)
    }
    private func page(@ViewBuilder _ c: () -> some View) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 22) { c() }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24).frame(maxWidth: 680).frame(maxWidth: .infinity) }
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
        let prayed = (f.here + [f.me]).filter { f.prayedToday($0.id) }
        let did = f.here.flatMap { f.logs[$0.id] ?? [] }.filter { LogKind.of($0.kind).contact && c.isDateInToday(Date(ms: $0.at)) }.sorted { $0.at > $1.at }
        let missing = f.missing
        return ScrollViewReader { proxy in
            page {
                hero(done: did.count + prayed.count, late: late.count, today: today.count, soon: soon.count + cakes.count) { id in withAnimation { proxy.scrollTo(id, anchor: .top) } }
                if f.here.isEmpty { welcome }
                if !work(late).isEmpty { group("Past due", work(late).count, late: true) { rows(work(late)) { row($0, f) } }.id("late") }
                if !f.here.isEmpty {
                    group("Today", work(today).count) {
                        ForEach(cake, id: \.0.id) { b in line(b.0, "Birthday today", "gift.fill", p.accent) { if !b.0.digits.isEmpty { round("message.fill", "Message \(b.0.name)") { open("sms:", b.0) } } } }
                        rows(work(today)) { row($0, f) }
                        if work(today).isEmpty && cake.isEmpty { note(work(late).isEmpty ? "No one to follow up or visit today." : "Nothing new today. Catch up on what’s past due.") }
                    }.id("today")
                }
                prayer(f, late: late.filter { $0.duty == .pray }, today: today.filter { $0.duty == .pray }, prayed: prayed).id("pray")
                if !did.isEmpty { group("Done today", did.count) { ForEach(did) { l in if let x = f.person(l.pid) { doneRow(l, x, f) } } } }
                if !missing.isEmpty {
                    group("Missing from church", missing.count) {
                        ForEach(missing) { x in
                            line(x, "Missed \(f.church(x).missed) weeks" + (f.contacted(x.id).map { " · in touch " + Date(ms: $0).ago } ?? ""), "building.columns.fill", p.muted) { if !x.digits.isEmpty { round("phone.fill", "Call \(x.name)") { open("tel:", x) } } }
                        }
                    }
                }
                if !soon.isEmpty || !cakes.isEmpty {
                    group("Next 7 days", soon.count + cakes.count) {
                        rows(soon) { row($0, f) }
                        ForEach(cakes, id: \.0.id) { b in line(b.0, "Birthday \(b.1.day)", "gift.fill", p.muted) { EmptyView() } }
                    }.id("soon")
                }
                if !f.here.isEmpty { everyone(f) }
            }
        }
    }
    private func hero(done: Int, late: Int, today: Int, soon: Int, _ go: @escaping (String) -> Void) -> some View {
        let left = late + today, all = left + done
        return VStack(spacing: 18) {
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(p.ink.opacity(0.09), lineWidth: 9)
                    Circle().trim(from: 0, to: all == 0 ? 0 : CGFloat(done) / CGFloat(all)).stroke(p.accent.gradient, style: StrokeStyle(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(-90))
                    if left == 0 && all > 0 { Image(systemName: "checkmark").font(.system(size: 26, weight: .bold)).foregroundStyle(p.accent) }
                    else { VStack(spacing: -1) { Text("\(done)").font(.system(size: 24, weight: .semibold)).monospacedDigit().foregroundStyle(p.ink).contentTransition(.numericText()); Text("of \(all)").font(.system(size: 12)).foregroundStyle(p.muted).contentTransition(.numericText()) } }
                }.frame(width: 82, height: 82).accessibilityElement().accessibilityLabel("\(done) of \(all) done today")
                VStack(alignment: .leading, spacing: 4) {
                    Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 14)).foregroundStyle(p.muted)
                    Text(left == 0 ? (done > 0 ? "All done for today" : "Nothing due today") : left == 1 ? "1 thing to do" : "\(left) things to do").font(.system(size: 25, weight: .semibold)).foregroundStyle(p.ink).lineLimit(2).minimumScaleFactor(0.8).contentTransition(.numericText())
                }
                Spacer(minLength: 0)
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
    private func rows(_ l: [Job], @ViewBuilder _ r: @escaping (Job) -> some View) -> some View { ForEach(l) { r($0) } }
    private func row(_ j: Job, _ f: Flock) -> some View {
        let x = j.x, on = ticking.contains(j.id), now = Calendar.current.startOfDay(for: Date()), planned = j.duty == .visit && x.visitOn > 0
        let when = j.due < now ? j.lateText : j.due == now ? (planned ? Date(ms: x.visitOn).formatted(date: .omitted, time: .shortened) : f.last(x, j.duty).map { "last " + Date(ms: $0).ago } ?? "first time") : planned ? Date(ms: x.visitOn).when : j.due.day
        return line(x, "\(j.duty.name) · \(when)", j.duty.icon, j.due < now ? p.red : p.muted) {
            Menu { actions(j) } label: { Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.faint).frame(width: 34, height: 44).contentShape(Rectangle()) }.accessibilityLabel("More for \(x.name)")
            Button { tick(j) } label: { Tick(on: on) }.buttonStyle(.plain).accessibilityLabel("\(j.duty.done) \(x.name)")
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
    private func line(_ x: Person, _ t: String, _ icon: String, _ c: Color, @ViewBuilder _ end: () -> some View) -> some View {
        HStack(spacing: 4) {
            Button { path.append(x.id) } label: {
                HStack(spacing: 12) {
                    Avatar(x: x, size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(x.name).font(.system(size: 16.5, weight: .medium)).foregroundStyle(p.ink).lineLimit(1)
                        HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 10.5)); Text(t).font(.system(size: 13.5)).lineLimit(1).minimumScaleFactor(0.85) }.foregroundStyle(c)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            end()
        }.padding(.leading, 14).padding(.trailing, 12).padding(.vertical, 8)
    }
    private func round(_ icon: String, _ say: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: icon).font(.system(size: 14)).foregroundStyle(p.accent).frame(width: 36, height: 36).background(Circle().fill(p.accent.opacity(0.13))) }.buttonStyle(.plain).accessibilityLabel(say)
    }
    private func note(_ t: String) -> some View { Text(t).font(.system(size: 14.5)).foregroundStyle(p.muted).padding(.horizontal, 16).padding(.vertical, 14) }
    private func doneRow(_ l: LogItem, _ x: Person, _ f: Flock) -> some View {
        let k = LogKind.of(l.kind), next = f.due(x, k.visit ? .visit : .reach)
        return line(x, k.name + (next.map { $0 > Date() ? " · next \($0.day)" : "" } ?? ""), k.icon, p.muted) {
            round("square.and.pencil", "Write about it") { logging = l }
            Button { withAnimation(.snappy) { m.untick(l) } } label: { Tick(on: true) }.buttonStyle(.plain).accessibilityLabel("Take back: \(k.name) \(x.name)")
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
                    else { Button { praying = true } label: { Text("Start praying").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 48).background(Capsule().fill(p.accent)) }.buttonStyle(.plain).padding(.horizontal, 14) }
                }.padding(.top, 16).padding(.bottom, 14).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
        }
    }
    private func face(_ x: Person, _ t: String, _ c: Color, on: Bool) -> some View {
        Button { withAnimation(.snappy) { m.togglePrayed(x.id) } } label: {
            VStack(spacing: 5) {
                Avatar(x: x, size: 58).opacity(on ? 0.55 : 1).overlay(alignment: .bottomTrailing) { Image(systemName: on ? "checkmark" : "heart.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(on ? .white : p.accent).frame(width: 22, height: 22).background(Circle().fill(on ? p.accent : p.card)).offset(x: 3, y: 2) }
                Text(x.isMe ? "Me" : x.first).font(.system(size: 13, weight: .medium)).foregroundStyle(p.ink).lineLimit(1)
                Text(t).font(.system(size: 11)).foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(width: 72).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(on ? "Prayed for \(x.name) today" : "Mark \(x.name) as prayed for, \(t)")
    }
    /// What you set for everyone, one tap from changing it.
    private func everyone(_ f: Flock) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("How often")
            Button { rhythm = true } label: {
                HStack(spacing: 12) {
                    ForEach(Duty.allCases) { d in
                        VStack(alignment: .leading, spacing: 4) { Label(d.name, systemImage: d.icon).labelStyle(.titleAndIcon).font(.system(size: 12.5)).foregroundStyle(p.muted); Text(Every.name(f.me.defs[d.at])).font(.system(size: 14.5, weight: .medium)).foregroundStyle(p.ink).lineLimit(1).minimumScaleFactor(0.7) }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint)
                }.padding(16).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous)).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
    private var welcome: some View {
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
                    Button { path.append(x.id) } label: { PersonTile(x: x, line: j.map { "\($0.duty.name) · " + ($0.late > 0 ? $0.lateText : "today") } ?? (f.church(x).last == nil ? x.group : "Church · " + f.church(x).often.lowercased()), due: j != nil) }.buttonStyle(.plain)
                }
            }
            if q.isEmpty && filter == "all" { group("Myself") { line(f.me, "My own walk with Christ", "leaf.fill", p.muted) { Button { withAnimation(.snappy) { m.togglePrayed("me") } } label: { Tick(on: f.prayedToday("me"), icon: "heart") }.buttonStyle(.plain).accessibilityLabel("Prayed today") } } }
        }
    }

    // MARK: the church register
    private func church(_ f: Flock) -> some View {
        let all = f.here + [f.me], came = all.filter { f.cameOn($0.id, day) }.count, cal = Flock.cal
        let sundays = (0..<8).compactMap { cal.date(byAdding: .day, value: -7 * $0, to: Self.lastSunday()) }
        let weeks = Flock.weeks(12), counts = weeks.map { w in all.filter { x in (f.logs[x.id] ?? []).contains { $0.kind == "church" && Flock.week(Date(ms: $0.at)) == w } }.count }, top = max(1, counts.max() ?? 1)
        return page {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(sundays, id: \.self) { d in
                            let on = cal.isDate(d, inSameDayAs: day), n = all.filter { f.cameOn($0.id, d) }.count
                            Button { withAnimation(.snappy) { day = d } } label: {
                                VStack(spacing: 1) { Text(d.formatted(.dateTime.month(.abbreviated))).font(.system(size: 11.5, weight: .medium)).opacity(0.75); Text(d.formatted(.dateTime.day())).font(.system(size: 21, weight: .semibold)).monospacedDigit(); Text(n == 0 ? "–" : "\(n) came").font(.system(size: 11)).opacity(0.75) }
                                    .foregroundStyle(on ? .white : p.ink).frame(width: 62, height: 74).background { if on { RoundedRectangle(cornerRadius: 20, style: .continuous).fill(p.accent) } }.pane(p, RoundedRectangle(cornerRadius: 20, style: .continuous))
                            }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }.padding(1)
                }
                DatePicker("Another day", selection: $day, in: ...Date(), displayedComponents: .date).font(.system(size: 15)).foregroundStyle(p.ink).padding(.leading, 16).padding(.trailing, 8).frame(height: 50).pane(p, Capsule())
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack { heading("Who came?"); Spacer(); Text("\(came) of \(all.count)").font(.system(size: 16, weight: .semibold)).monospacedDigit().foregroundStyle(p.accent).contentTransition(.numericText()).padding(.trailing, 6) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 16) {
                    ForEach(all) { x in
                        let on = f.cameOn(x.id, day)
                        Button { withAnimation(.snappy) { m.toggleChurch(x.id, day) } } label: {
                            VStack(spacing: 6) {
                                Avatar(x: x, size: 62).opacity(on ? 1 : 0.5).padding(3).overlay { Circle().strokeBorder(on ? p.accent : .clear, lineWidth: 2.5) }
                                    .overlay(alignment: .bottomTrailing) { if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 23, height: 23).background(Circle().fill(p.accent)) } }
                                Text(x.isMe ? "Me" : x.first).font(.system(size: 13, weight: .medium)).foregroundStyle(on ? p.ink : p.muted).lineLimit(1)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(x.name).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }.padding(.vertical, 18).padding(.horizontal, 10).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 10) {
                heading("Last 12 weeks")
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(weeks.indices, id: \.self) { i in
                        VStack(spacing: 4) {
                            Text(counts[i] > 0 ? "\(counts[i])" : " ").font(.system(size: 11, weight: .medium)).foregroundStyle(p.muted)
                            RoundedRectangle(cornerRadius: 5).fill(counts[i] > 0 ? p.accent : p.ink.opacity(0.08)).frame(height: max(4, 80 * CGFloat(counts[i]) / CGFloat(top)))
                            Text((cal.date(byAdding: .day, value: 6, to: weeks[i]) ?? weeks[i]).formatted(.dateTime.day())).font(.system(size: 10.5)).foregroundStyle(p.faint)
                        }.frame(maxWidth: .infinity)
                    }
                }.frame(height: 120, alignment: .bottom).padding(16).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
        }
    }
}

/// The round tick used everywhere in Shepherding.
struct Tick: View {
    @Environment(\.palette) private var p
    let on: Bool; var icon = "checkmark"
    var body: some View {
        ZStack {
            Circle().fill(on ? p.accent : .clear)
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
