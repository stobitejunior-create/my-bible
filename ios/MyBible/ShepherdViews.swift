// The Shepherding tab's screens: the dashboard (who to reach out to, visit, pray for, and who has been missing), the people,
// the church register, and each person's own page. What is kept, and what counts as due, is in Shepherd.swift.

import SwiftUI
import PhotosUI
import ContactsUI
import UserNotifications

/// Pages that open over the tabs need the app's data and colours handed to them.
extension View { func carry(_ m: AppModel, _ p: Palette) -> some View { environment(m).environment(\.palette, p).preferredColorScheme(p.dark ? .dark : .light) } }
extension String { func ifEmpty(_ s: String) -> String { isEmpty ? s : self } }

struct ShepherdView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @State private var part = "dash"
    @State private var filter = "all"
    @State private var q = ""
    @State private var path: [String] = []
    @State private var adding: Person? = nil
    @State private var logging: LogItem? = nil
    @State private var praying = false
    @State private var reminders = false
    @State private var open: Set<String> = []       // dashboard lists shown in full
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
                    .pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 8)
                switch part {
                case "people": people(f)
                case "church": church(f)
                default: dashboard(f)
                }
            }
            .background(GlassBack())
            .navigationTitle("Shepherding").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { reminders = true } label: { Image(systemName: "bell") }.accessibilityLabel("Reminders") }
                ToolbarItem(placement: .primaryAction) { Button { adding = Person() } label: { Image(systemName: "plus") }.accessibilityLabel("Add someone") }
            }
            .navigationDestination(for: String.self) { id in PersonView(id: id) }
            .sheet(item: $adding) { x in PersonForm(x: x, isNew: true).carry(m, p) }
            .sheet(item: $logging) { l in LogForm(l: l).carry(m, p) }
            .sheet(isPresented: $reminders) { ReminderSheet().presentationDetents([.medium]).carry(m, p) }
            .fullScreenCover(isPresented: $praying) { PrayerTime(list: m.flock.toPray).carry(m, p) }
        }
        .tint(p.accent)
    }

    // MARK: dashboard
    private func dashboard(_ f: Flock) -> some View {
        let reach = f.toReach, visit = f.toVisit, pray = f.toPray, missing = f.missing
        return ScrollViewReader { proxy in
            List {
                Section {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                        tile("Reach out", reach.count, "phone") { jump(proxy, "reach") }
                        tile("Visit", visit.count, "house") { jump(proxy, "visit") }
                        tile("Pray for", pray.count, "heart") { jump(proxy, "pray") }
                        tile("Missing church", missing.count, "building.columns") { jump(proxy, "missing") }
                    }
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                if f.here.isEmpty { Section { welcome }.listRowBackground(p.pane) }
                list("reach", "Reach out", reach, "You’re in touch with everyone.", f) { x in
                    f.contacted(x.id).map { "Last in touch " + Date(ms: $0).ago } ?? "Not contacted yet"
                } button: { x in small("Log") { logging = LogItem(pid: x.id, kind: "called") } }
                list("visit", "Visit or meet up", visit, "No visits due.", f) { x in
                    x.visitOn > 0 ? "Planned for " + Date(ms: x.visitOn).when : f.visited(x.id).map { "Last met " + Date(ms: $0).ago } ?? "Not visited yet"
                } button: { x in small("Log") { logging = LogItem(pid: x.id, kind: "visited") } }
                list("pray", "Prayer due", pray, "You’ve prayed for everyone who’s due.", f, top: pray.isEmpty ? nil : AnyView(
                    Button { praying = true } label: { Text("Start praying").frame(maxWidth: .infinity) }.buttonStyle(PillStyle(p: p, primary: true)).listRowSeparator(.hidden))) { x in
                    f.prayed(x.id).map { "Last prayed " + Date(ms: $0).ago } ?? "Not prayed for yet"
                } button: { x in prayButton(f, x) }
                list("missing", "Missing church", missing, "Nobody has missed two weeks in a row.", f) { x in
                    "Missed \(f.church(x).missed) weeks"
                } button: { x in small("Log") { logging = LogItem(pid: x.id, kind: "called") } }
                let soon = coming(f)
                if !soon.isEmpty {
                    Section("Coming up") {
                        ForEach(soon, id: \.key) { s in
                            Button { path.append(s.x.id) } label: { HStack(spacing: 12) { Avatar(x: s.x, size: 36); VStack(alignment: .leading, spacing: 2) { Text(s.text).font(.system(size: 15, weight: .medium)).foregroundStyle(p.ink); Text(s.when).font(.system(size: 12.5)).foregroundStyle(p.muted) }; Spacer(minLength: 0); Image(systemName: s.icon).font(.system(size: 14)).foregroundStyle(p.faint) } }
                        }
                    }.listRowBackground(p.pane)
                }
            }
            .scrollContentBackground(.hidden).navRoom().contentMargins(.top, 6, for: .scrollContent).listSectionSpacing(14)
        }
    }
    private func jump(_ proxy: ScrollViewProxy, _ id: String) { withAnimation { proxy.scrollTo("top-" + id, anchor: .top) } }
    private func tile(_ t: String, _ n: Int, _ icon: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(alignment: .leading, spacing: 8) {
                HStack { Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(n > 0 ? p.accent : p.faint); Spacer(); Text("\(n)").font(.system(size: 26, weight: .semibold)).monospacedDigit().foregroundStyle(n > 0 ? p.ink : p.faint).contentTransition(.numericText()) }
                Text(t).font(.system(size: 13.5, weight: .medium)).foregroundStyle(p.muted)
            }
            .padding(14).pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(.borderless).accessibilityLabel("\(t): \(n)")
    }
    @ViewBuilder private func list(_ id: String, _ title: String, _ l: [Person], _ none: String, _ f: Flock, top: AnyView? = nil, line: @escaping (Person) -> String, @ViewBuilder button: @escaping (Person) -> some View) -> some View {
        if !f.here.isEmpty || !l.isEmpty {
            let all = open.contains(id) || l.count <= 5
            Section {
                if let top { top }
                if l.isEmpty { Label(none, systemImage: "checkmark").font(.system(size: 14)).foregroundStyle(p.muted) }
                ForEach(all ? l : Array(l.prefix(4))) { x in row(x, line(x)) { button(x) } }
                if !all { Button("Show all \(l.count)") { withAnimation { _ = open.insert(id) } }.font(.system(size: 14, weight: .medium)) }
            } header: { Text(title).id("top-" + id) }.listRowBackground(p.pane)
        }
    }
    private func row(_ x: Person, _ line: String, @ViewBuilder _ end: () -> some View) -> some View {
        Button { path.append(x.id) } label: {
            HStack(spacing: 12) {
                Avatar(x: x)
                VStack(alignment: .leading, spacing: 2) {
                    Text(x.isMe ? "Me" : x.name).font(.system(size: 16, weight: .medium)).foregroundStyle(p.ink).lineLimit(1)
                    Text(line).font(.system(size: 12.5)).foregroundStyle(p.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                end()
            }.contentShape(Rectangle())
        }
    }
    private func small(_ t: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(t).font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).frame(height: 32).background(Capsule().fill(p.accent.opacity(0.12))).foregroundStyle(p.accent) }.buttonStyle(.borderless)
    }
    private func prayButton(_ f: Flock, _ x: Person) -> some View {
        let on = f.prayedToday(x.id)
        return Button { withAnimation(.snappy) { m.togglePrayed(x.id) } } label: {
            Image(systemName: on ? "checkmark" : "heart").font(.system(size: 14, weight: .semibold)).foregroundStyle(on ? .white : p.accent).frame(width: 36, height: 36).background(Circle().fill(on ? p.accent : p.accent.opacity(0.12)))
        }.buttonStyle(.borderless).accessibilityLabel(on ? "Prayed for \(x.name) today" : "Mark \(x.name) as prayed for today")
    }
    /// Planned visits and calls, and birthdays, in the next two weeks.
    private func coming(_ f: Flock) -> [(key: String, x: Person, text: String, when: String, icon: String)] {
        let now = Date(), end = now.addingTimeInterval(14 * 86400), cal = Calendar.current
        var out: [(Date, (key: String, x: Person, text: String, when: String, icon: String))] = []
        for x in f.here {
            if x.visitOn > 0 { let d = Date(ms: x.visitOn); if d < end, cal.startOfDay(for: d) > now { out.append((d, ("v" + x.id, x, "Visit \(x.name)", d.when, "house"))) } }
            if x.next > 0 { let d = Date(ms: x.next); if d < end, cal.startOfDay(for: d) > now { out.append((d, ("r" + x.id, x, "Reach out to \(x.name)", d.day, "phone"))) } }
            if let b = Birthday.next(x.birthday), b < end { out.append((b, ("b" + x.id, x, "\(x.name)’s birthday", cal.isDateInToday(b) ? "Today" : b.day, "gift"))) }
        }
        return out.sorted { $0.0 < $1.0 }.map(\.1)
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add the people you care for. The dashboard then shows who to reach out to, who to visit, who to pray for and who has been missing from church.").font(.system(size: 14)).foregroundStyle(p.muted)
            Button { adding = Person() } label: { Label("Add someone", systemImage: "person.badge.plus") }.buttonStyle(PillStyle(p: p, primary: true))
        }.padding(.vertical, 6)
    }

    // MARK: people
    private func people(_ f: Flock) -> some View {
        let words = q.lowercased().split(separator: " ").map(String.init)
        let l = (filter == "away" ? f.people.filter(\.away) : f.here.filter { filter == "all" || $0.care.contains(filter) })
            .filter { x in let h = [x.name, x.group, x.work, x.address].joined(separator: " ").lowercased(); return words.allSatisfy { h.contains($0) } }
        return List {
            Section {
                HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(p.faint); TextField("Name, group or place", text: $q).autocorrectionDisabled(); if !q.isEmpty { Button { q = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(p.faint) }.buttonStyle(.borderless).accessibilityLabel("Clear") } }.listRowBackground(p.pane)
            }
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Chip(name: "All", on: filter == "all") { filter = "all" }
                        ForEach(Care.all, id: \.id) { c in Chip(name: c.name, on: filter == c.id) { filter = c.id } }
                        if f.people.contains(where: \.away) { Chip(name: "Put away", on: filter == "away") { filter = "away" } }
                    }.padding(.vertical, 1)
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 1, bottom: 0, trailing: 0)).listRowSeparator(.hidden)
            }
            if q.isEmpty && filter == "all" { Section { row(f.me, "My own walk") { prayButton(f, f.me) } }.listRowBackground(p.pane) }
            Section {
                if f.people.isEmpty { welcome } else if l.isEmpty { Text("Nobody here.").font(.system(size: 14)).foregroundStyle(p.muted) }
                ForEach(l) { x in
                    let c = f.church(x)
                    row(x, [x.group, c.last == nil ? "" : c.often].filter { !$0.isEmpty }.joined(separator: " · ").ifEmpty(Care.all.filter { x.care.contains($0.id) }.map(\.name).joined(separator: " · "))) { Dots(c: c, n: 6, size: 7) }
                }
            } header: { if !l.isEmpty { Text(l.count == 1 ? "1 person" : "\(l.count) people") } }.listRowBackground(p.pane)
        }
        .scrollContentBackground(.hidden).navRoom().contentMargins(.top, 6, for: .scrollContent).listSectionSpacing(14).scrollDismissesKeyboard(.immediately)
    }

    // MARK: the church register
    private func church(_ f: Flock) -> some View {
        let all = f.here + [f.me], came = all.filter { f.cameOn($0.id, day) }.count
        let weeks = Flock.weeks(12), counts = weeks.map { w in all.filter { x in (f.logs[x.id] ?? []).contains { $0.kind == "church" && Flock.week(Date(ms: $0.at)) == w } }.count }, top = max(1, counts.max() ?? 1)
        return List {
            Section {
                DatePicker("Service on", selection: $day, in: ...Date(), displayedComponents: .date)
                HStack { Text("Came").foregroundStyle(p.ink); Spacer(); Text("\(came) of \(all.count)").font(.system(size: 17, weight: .semibold)).monospacedDigit().foregroundStyle(p.accent).contentTransition(.numericText()) }
            }.listRowBackground(p.pane)
            Section("Tap everyone who came") {
                ForEach(all) { x in
                    let on = f.cameOn(x.id, day), c = f.church(x)
                    Button { withAnimation(.snappy) { m.toggleChurch(x.id, day) } } label: {
                        HStack(spacing: 12) {
                            Avatar(x: x, size: 38)
                            VStack(alignment: .leading, spacing: 2) { Text(x.isMe ? "Me" : x.name).font(.system(size: 16, weight: .medium)).foregroundStyle(p.ink).lineLimit(1); Text(c.often).font(.system(size: 12.5)).foregroundStyle(p.muted) }
                            Spacer(minLength: 0)
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 25)).foregroundStyle(on ? p.accent : p.faint)
                        }.contentShape(Rectangle())
                    }.accessibilityAddTraits(on ? .isSelected : [])
                }
            }.listRowBackground(p.pane)
            Section("People at church, last 12 weeks") {
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(weeks.indices, id: \.self) { i in
                        VStack(spacing: 4) {
                            Text(counts[i] > 0 ? "\(counts[i])" : " ").font(.system(size: 10.5, weight: .medium)).foregroundStyle(p.muted)
                            RoundedRectangle(cornerRadius: 4).fill(counts[i] > 0 ? p.accent : p.ink.opacity(0.08)).frame(height: max(4, 80 * CGFloat(counts[i]) / CGFloat(top)))
                            Text((Flock.cal.date(byAdding: .day, value: 6, to: weeks[i]) ?? weeks[i]).formatted(.dateTime.day())).font(.system(size: 10)).foregroundStyle(p.faint)
                        }.frame(maxWidth: .infinity)
                    }
                }.frame(height: 120, alignment: .bottom).padding(.vertical, 6)
            }.listRowBackground(p.pane)
        }
        .scrollContentBackground(.hidden).navRoom().contentMargins(.top, 6, for: .scrollContent).listSectionSpacing(14)
    }
}

extension Date {
    var day: String { formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
    var when: String { formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()) }
}

// MARK: small pieces
struct Chip: View {
    @Environment(\.palette) private var p
    let name: String; let on: Bool; let go: () -> Void
    var body: some View {
        Button(action: go) {
            Text(name).font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 7).foregroundStyle(on ? p.accent : p.ink)
                .pane(p, Capsule(), on: on)
        }.buttonStyle(.borderless).accessibilityAddTraits(on ? .isSelected : [])
    }
}
/// The last weeks at church: filled = came, ring = missed, faint = before you knew them or still to come.
struct Dots: View {
    @Environment(\.palette) private var p
    let c: Flock.Church; var n = 12; var size: CGFloat = 13
    var body: some View {
        HStack(spacing: size * 0.55) {
            ForEach(c.dots.suffix(n), id: \.week) { d in
                Circle().fill(d.came == true ? p.accent : d.came == nil ? p.ink.opacity(0.07) : .clear)
                    .overlay { if d.came == false { Circle().strokeBorder(p.faint, lineWidth: 1.2) } }.frame(width: size, height: size)
            }
        }.accessibilityElement().accessibilityLabel(c.of == 0 ? "No church weeks yet" : "Came \(c.came) of the last \(c.of) weeks")
    }
}
struct Avatar: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let x: Person; var size: CGFloat = 42
    static func color(_ x: Person, _ p: Palette) -> Color {
        x.isMe ? p.accent : Color(hue: Double(x.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff } % 360) / 360, saturation: 0.42, brightness: 0.62)
    }
    var body: some View {
        Group {
            if let i = m.photo(x.id) { Image(uiImage: i).resizable().scaledToFill().frame(width: size, height: size, alignment: .top) }
            else {
                Self.color(x, p)
                    .overlay { if x.isMe || x.initials.isEmpty { Image(systemName: "person.fill").font(.system(size: size * 0.42)) } else { Text(x.initials).font(.system(size: size * 0.36, weight: .semibold)) } }.foregroundStyle(.white)
            }
        }.frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
    }
}

/// The top of a person's page: their photo fills the card and melts into a blur behind their name, numbers and Log.
struct PersonCard: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let x: Person; let line: String; let stats: [(icon: String, n: String, say: String)]
    @Binding var picked: PhotosPickerItem?
    let log: () -> Void
    var body: some View {
        Color.clear.aspectRatio(x.isMe && m.photo(x.id) == nil ? 1.25 : 0.84, contentMode: .fit)
            .overlay { picture }
            .overlay { LinearGradient(stops: [.init(color: .clear, location: 0.42), .init(color: .black.opacity(0.3), location: 0.68), .init(color: .black.opacity(0.62), location: 1)], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .bottom) { words }
            .overlay(alignment: .topTrailing) {
                PhotosPicker(selection: $picked, matching: .images) {
                    Group { if m.photo(x.id) == nil { Label("Add photo", systemImage: "camera.fill").font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14) } else { Image(systemName: "camera.fill").font(.system(size: 14)).frame(width: 36) } }
                        .frame(height: 36).foregroundStyle(.white).glass(p, tint: .black.opacity(0.2), touch: true)
                }.buttonStyle(.borderless).padding(14).accessibilityLabel(m.photo(x.id) == nil ? "Add photo" : "Change photo")
            }
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1) }
            .padding(6).pane(p, RoundedRectangle(cornerRadius: 36, style: .continuous))
    }
    @ViewBuilder private var picture: some View {
        if let i = m.photo(x.id) {
            // sharp at the top, then two blurs that fade in one after the other so there is no visible edge
            ZStack {
                fill(i)
                fill(i).blur(radius: 9, opaque: true).mask { fade(0.46, 0.64) }
                fill(i).blur(radius: 34, opaque: true).mask { fade(0.56, 0.8) }
            }
        } else {
            let c = Avatar.color(x, p)
            LinearGradient(colors: [c.opacity(0.75), c], startPoint: .top, endPoint: .bottom).background(.white)
                .overlay { Group { if x.isMe || x.initials.isEmpty { Image(systemName: "person.fill").font(.system(size: 84)) } else { Text(x.initials).font(.system(size: 96, weight: .semibold)) } }.foregroundStyle(.white.opacity(0.9)).offset(y: -50) }
        }
    }
    private func fill(_ i: UIImage) -> some View { GeometryReader { g in Image(uiImage: i).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height, alignment: .top).clipped() } }
    private func fade(_ a: Double, _ b: Double) -> some View { LinearGradient(stops: [.init(color: .clear, location: a), .init(color: .black, location: b)], startPoint: .top, endPoint: .bottom) }
    private var words: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(x.isMe ? "Me" : x.name).font(.system(size: 27, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
            Text(line).font(.system(size: 15.5)).opacity(0.88).lineLimit(2)
            HStack(spacing: 16) {
                ForEach(stats, id: \.icon) { s in HStack(spacing: 6) { Image(systemName: s.icon).font(.system(size: 14, weight: .medium)); Text(s.n).font(.system(size: 16, weight: .medium)).monospacedDigit() }.accessibilityElement().accessibilityLabel("\(s.say): \(s.n)") }
                Spacer(minLength: 0)
                Button(action: log) { HStack(spacing: 7) { Text("Log"); Image(systemName: "plus").font(.system(size: 14, weight: .semibold)) }.font(.system(size: 16, weight: .semibold)).fixedSize().foregroundStyle(.black).padding(.horizontal, 22).frame(height: 44).background(Capsule().fill(.white.opacity(0.94))) }.buttonStyle(.borderless)
            }.padding(.top, 10)
        }
        .foregroundStyle(.white).shadow(color: .black.opacity(0.22), radius: 6).frame(maxWidth: .infinity, alignment: .leading).padding(20)
    }
}

// MARK: one person's page
struct PersonView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let id: String
    @State private var editing: Person? = nil
    @State private var logging: LogItem? = nil
    @State private var planning: Person? = nil
    @State private var asking = ""
    @State private var answering: PrayerRequest? = nil
    @State private var how = ""
    @State private var show = "all"
    @State private var allLogs = false
    @State private var picked: PhotosPickerItem? = nil
    @FocusState private var typing: Bool

    var body: some View {
        let f = m.flock
        if let x = f.person(id) { page(f, x) } else { Color.clear.onAppear { dismiss() } }
    }
    private func page(_ f: Flock, _ x: Person) -> some View {
        List {
            Section { head(f, x) }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
            churchSection(f, x)
            if !x.isMe { keepingUp(f, x) }
            details(x)
            requests(f)
            walk(x)
            log(f, x)
        }
        .scrollContentBackground(.hidden).background(GlassBack()).navRoom().contentMargins(.top, 4, for: .scrollContent).listSectionSpacing(14)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = x } } }
        .sheet(item: $editing) { PersonForm(x: $0, isNew: false).carry(m, p) }
        .sheet(item: $logging) { LogForm(l: $0).carry(m, p) }
        .sheet(item: $planning) { PlanVisit(x: $0).presentationDetents([.medium, .large]).carry(m, p) }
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

    private func head(_ f: Flock, _ x: Person) -> some View {
        let digits = x.phone.filter { $0.isNumber || $0 == "+" }, on = f.prayedToday(id), c = f.church(x), logs = f.logs[id] ?? []
        return VStack(spacing: 12) {
            PersonCard(x: x, line: x.isMe ? "My own walk with Christ" : ([x.group, x.work].filter { !$0.isEmpty }.joined(separator: " · ")).ifEmpty(Care.all.filter { x.care.contains($0.id) }.map(\.name).joined(separator: " · ")),
                       stats: [("building.columns", c.of > 0 ? "\(c.came)/\(c.of)" : "0", c.of > 0 ? "Came to church \(c.came) of \(c.of) weeks" : "Not at church yet"),
                               ("heart", "\(logs.filter { $0.kind == "prayed" }.count)", "Times prayed")]
                             + (x.isMe ? [] : [("house", "\(logs.filter { LogKind.of($0.kind).visit }.count)", "Visits")]),
                       picked: $picked) { logging = LogItem(pid: id, kind: x.isMe ? "read" : "visited") }
            HStack(spacing: 8) {
                if !x.isMe && !digits.isEmpty {
                    big("phone", "Call") { reach("tel:\(digits)", "called") }
                    big("message", "Message") { reach("sms:\(digits)", "messaged") }
                    if digits.hasPrefix("+") { big("bubble.left.and.bubble.right", "WhatsApp") { reach("https://wa.me/\(digits.dropFirst())", "messaged") } }
                }
                big(on ? "checkmark" : "heart", on ? "Prayed today" : "Pray", on) { withAnimation(.snappy) { m.togglePrayed(id) } }
            }
        }.frame(maxWidth: 440).frame(maxWidth: .infinity).padding(.bottom, 4)
    }
    /// Open the call or message, and have the log ready for when you come back.
    private func reach(_ url: String, _ kind: String) {
        guard let u = URL(string: url) else { return }
        openURL(u) { ok in if ok { logging = LogItem(pid: id, kind: kind) } }
    }
    private func big(_ icon: String, _ t: String, _ on: Bool = false, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(spacing: 5) { Image(systemName: icon).font(.system(size: 17, weight: .medium)).frame(height: 20); Text(t).font(.system(size: 11.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }
                .foregroundStyle(on ? .white : p.accent).frame(maxWidth: .infinity).frame(height: 58)
                .background { if on { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(p.accent) } }.pane(p, RoundedRectangle(cornerRadius: 18, style: .continuous))
        }.buttonStyle(.borderless)
    }

    private func churchSection(_ f: Flock, _ x: Person) -> some View {
        let c = f.church(x), sunday = ShepherdView.lastSunday(), on = f.cameOn(id, sunday), today = Calendar.current.isDateInToday(sunday)
        return Section("Church") {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .firstTextBaseline) { Text(c.often).font(.system(size: 18, weight: .semibold)).foregroundStyle(p.ink); Spacer(); if c.of > 0 { Text("\(c.came) of \(c.of) weeks").font(.system(size: 13.5)).foregroundStyle(p.muted).monospacedDigit() } }
                Dots(c: c)
                if let l = c.last { Text("Last came \(l.ago), \(l.day)" + (c.missed > 0 ? " · missed \(c.missed) \(c.missed == 1 ? "week" : "weeks")" : "") + " · \(c.total) \(c.total == 1 ? "time" : "times") in all").font(.system(size: 13)).foregroundStyle(p.muted) }
            }.padding(.vertical, 4)
            Button { withAnimation(.snappy) { m.toggleChurch(id, sunday) } } label: { HStack { Text(today ? "Came today" : "Came on \(sunday.day)").foregroundStyle(p.ink); Spacer(); Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 23)).foregroundStyle(on ? p.accent : p.faint) } }
            Button("Add another day") { logging = LogItem(pid: id, kind: "church") }
        }.listRowBackground(p.pane)
    }
    private func keepingUp(_ f: Flock, _ x: Person) -> some View {
        Section("Keeping up") {
            track("phone", "In touch", f.contacted(id), f.reachDue(x))
            track("house", "Visited or met", f.visited(id), x.visitOn > 0 ? nil : f.visitDue(x))
            track("heart", "Prayed", f.prayed(id), f.prayDue(x))
            Button { planning = x } label: { HStack { Label(x.visitOn > 0 ? "Visit planned" : "Plan a visit", systemImage: "calendar.badge.plus"); Spacer(); if x.visitOn > 0 { Text(Date(ms: x.visitOn).when).foregroundStyle(p.muted) } } }
        }.listRowBackground(p.pane)
    }
    private func track(_ icon: String, _ t: String, _ last: Double?, _ due: Date?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(p.accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 15.5)).foregroundStyle(p.ink); Text(last.map { Date(ms: $0).ago.capitalizedFirst } ?? "Not yet").font(.system(size: 12.5)).foregroundStyle(p.muted) }
            Spacer()
            if let due { let now = due <= Date(); Text(now ? "Due now" : "Due \(due.ago)").font(.system(size: 12.5, weight: .semibold)).padding(.horizontal, 10).padding(.vertical, 5).foregroundStyle(now ? .white : p.muted).background(Capsule().fill(now ? p.accent : p.ink.opacity(0.06))) }
        }
    }
    @ViewBuilder private func details(_ x: Person) -> some View {
        let rows: [(String, String, String?)] = [("Phone", x.phone, nil), ("Email", x.email, x.email.isEmpty ? nil : "mailto:" + x.email),
            ("Address", x.address, x.address.addingPercentEncoding(withAllowedCharacters: .alphanumerics).map { "maps://?q=" + $0 }), ("Birthday", Birthday.text(x.birthday), nil),
            ("Work or school", x.work, nil), ("Family", x.family, nil), ("How we met", x.met, nil), (x.isMe ? "What I’m working on" : "Notes", x.about, nil)].filter { !$0.1.isEmpty }
        Section("Details") {
            ForEach(rows, id: \.0) { r in
                let v = VStack(alignment: .leading, spacing: 3) { Text(r.0).font(.system(size: 12.5)).foregroundStyle(p.muted); Text(r.1).font(.system(size: 15.5)).foregroundStyle(r.2 == nil ? p.ink : p.accent).multilineTextAlignment(.leading) }
                if let u = r.2.flatMap({ URL(string: $0) }) { Button { openURL(u) } label: { v } } else { v.textSelection(.enabled) }
            }
            if rows.count < (x.isMe ? 1 : 4) { Button(x.isMe ? "Add what I’m working on" : "Add more about \(x.first)") { editing = x } }
        }.listRowBackground(p.pane)
    }
    @ViewBuilder private func requests(_ f: Flock) -> some View {
        let open = f.open(id), answered = (f.requests[id] ?? []).filter { $0.answered > 0 }
        Section("Prayer requests") {
            ForEach(open) { r in
                Button { how = ""; answering = r } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "circle").font(.system(size: 19)).foregroundStyle(p.faint)
                        VStack(alignment: .leading, spacing: 2) { Text(r.text).font(.system(size: 15.5)).foregroundStyle(p.ink).multilineTextAlignment(.leading); Text("Since \(Date(ms: r.made).ago)").font(.system(size: 12)).foregroundStyle(p.faint) }
                    }
                }
            }.onDelete { for i in $0 { m.removeDoc("s-q-" + open[i].id) } }
            HStack {
                TextField("Add a prayer request", text: $asking, axis: .vertical).focused($typing).submitLabel(.done).onChange(of: asking) { _, v in if v.hasSuffix("\n") { add() } }
                if !asking.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Button("Add") { add() }.fontWeight(.semibold).buttonStyle(.borderless) }
            }
        }.listRowBackground(p.pane)
        if !answered.isEmpty {
            Section("Answered prayers") {
                ForEach(answered) { r in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 19)).foregroundStyle(p.accent)
                        VStack(alignment: .leading, spacing: 2) { Text(r.text).font(.system(size: 15.5)).foregroundStyle(p.ink); if !r.how.isEmpty { Text(r.how).font(.system(size: 13.5)).foregroundStyle(p.muted) }; Text("Answered \(Date(ms: r.answered).ago)").font(.system(size: 12)).foregroundStyle(p.faint) }
                    }
                    .swipeActions(edge: .leading) { Button("Still praying") { var r = r; r.answered = 0; m.save(r) }.tint(p.accent) }
                }.onDelete { for i in $0 { m.removeDoc("s-q-" + answered[i].id) } }
            }.listRowBackground(p.pane)
        }
    }
    private func add() {
        let t = asking.trimmingCharacters(in: .whitespacesAndNewlines)
        asking = ""; typing = false
        if !t.isEmpty { withAnimation { m.save(PrayerRequest(pid: id, text: t)) } }
    }
    private func walk(_ x: Person) -> some View {
        Section {
            DisclosureGroup {
                ForEach(Walk.steps.indices, id: \.self) { i in
                    let s = Walk.steps[i].id, on = x.steps.contains(s)
                    Button { var y = x; if on { y.steps.remove(s) } else { y.steps.insert(s) }; withAnimation(.snappy) { m.save(y) } } label: {
                        HStack(spacing: 12) { Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 19)).foregroundStyle(on ? p.accent : p.faint); Text(Walk.name(i, me: x.isMe)).font(.system(size: 15)).foregroundStyle(p.ink) }
                    }.accessibilityAddTraits(on ? .isSelected : [])
                }
            } label: { HStack { Text(x.isMe ? "My walk with Christ" : "Walk with Christ").foregroundStyle(p.ink); Spacer(); Text("\(x.steps.count) of \(Walk.steps.count)").foregroundStyle(p.muted) } }
        }.listRowBackground(p.pane)
    }
    private func log(_ f: Flock, _ x: Person) -> some View {
        let logs = (f.logs[id] ?? []).filter { l in
            let k = LogKind.of(l.kind)
            switch show { case "church": return l.kind == "church"; case "contact": return k.contact && !k.visit; case "visit": return k.visit; case "prayed": return l.kind == "prayed"; case "note": return !l.text.isEmpty; default: return true }
        }
        let shown = Array(logs.prefix(allLogs ? logs.count : 25))
        return Section("History") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach([("all", "All"), ("church", "Church"), ("contact", "Calls and messages"), ("visit", "Visits"), ("prayed", "Prayer"), ("note", "With notes")].filter { !x.isMe || !["contact", "visit"].contains($0.0) }, id: \.0) { c in Chip(name: c.1, on: show == c.0) { show = c.0; allLogs = false } }
                }.padding(.vertical, 1)
            }
            if logs.isEmpty { Text(show == "all" ? "Everything you log shows here." : "Nothing here yet.").font(.system(size: 14)).foregroundStyle(p.muted) }
            ForEach(shown) { l in
                let k = LogKind.of(l.kind), d = Date(ms: l.at)
                Button { logging = l } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: k.icon).font(.system(size: 14, weight: .medium)).foregroundStyle(p.accent).frame(width: 22, height: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack { Text(k.name).font(.system(size: 15, weight: .medium)).foregroundStyle(p.ink); Spacer(); Text(l.kind == "church" ? d.day : d.when).font(.system(size: 12)).foregroundStyle(p.faint) }
                            if !l.text.isEmpty { Text(l.text).font(.system(size: 14)).foregroundStyle(p.muted).multilineTextAlignment(.leading) }
                        }
                    }
                }
            }.onDelete { for i in $0 { m.removeDoc("s-l-" + shown[i].id) } }
            if logs.count > shown.count { Button("Show all \(logs.count)") { allLogs = true } }
        }.listRowBackground(p.pane)
    }
}
extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

// MARK: forms
struct LogForm: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State var l: LogItem
    @State private var again = false
    @State private var day = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    var body: some View {
        let who = m.flock.person(l.pid), me = who?.isMe ?? false, visit = LogKind.of(l.kind).visit
        NavigationStack {
            Form {
                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: me ? 3 : 4), spacing: 8) {
                        ForEach(LogKind.list(me: me), id: \.id) { k in
                            let on = l.kind == k.id
                            Button { l.kind = k.id } label: {
                                VStack(spacing: 5) { Image(systemName: k.icon).font(.system(size: 16, weight: .medium)).frame(height: 20); Text(k.id == "church" ? "Church" : k.name).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7) }
                                    .padding(.horizontal, 3).foregroundStyle(on ? .white : p.ink).frame(maxWidth: .infinity).frame(height: 56).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? p.accent : p.pane))
                            }.buttonStyle(.borderless).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                Section {
                    TextField(me ? "What happened? What did God say?" : "How did it go?", text: $l.text, axis: .vertical).lineLimit(4...12)
                    DatePicker("When", selection: Binding(get: { Date(ms: l.at) }, set: { l.at = $0.ms }), in: ...Date(), displayedComponents: l.kind == "church" ? .date : [.date, .hourAndMinute])
                }.listRowBackground(p.pane)
                if !me && who != nil {
                    Section {
                        Toggle(visit ? "Plan the next visit" : "Set a day to reach out again", isOn: $again.animation())
                        if again { DatePicker("Day", selection: $day, in: Date()..., displayedComponents: visit ? [.date, .hourAndMinute] : .date) }
                    }.listRowBackground(p.pane)
                }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle(who.map { $0.isMe ? "My walk" : $0.name } ?? "Log").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    l.text = l.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    m.save(l)
                    if again, var x = m.flock.person(l.pid) { if visit { x.visitOn = day.ms } else { x.next = day.ms }; m.save(x) }
                    dismiss()
                } }
            }
        }.tint(p.accent)
    }
}

struct PlanVisit: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let x: Person
    @State private var day = Date()
    var body: some View {
        NavigationStack {
            Form {
                Section { DatePicker("When", selection: $day, in: Calendar.current.startOfDay(for: Date())...) } footer: { Text("It shows on the dashboard, and is settled when you log the visit.") }.listRowBackground(p.pane)
                if x.visitOn > 0 { Section { Button("Take this visit off", role: .destructive) { keep(0) } }.listRowBackground(p.pane) }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("Visit \(x.first)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Save") { keep(day.ms) } } }
            .onAppear { day = x.visitOn > 0 ? Date(ms: x.visitOn) : Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date().addingTimeInterval(86400)) ?? Date() }
        }.tint(p.accent)
    }
    private func keep(_ d: Double) { if var y = m.flock.person(x.id) { y.visitOn = d; m.save(y) }; dismiss() }
}

enum Every {
    static func name(_ n: Int) -> String { switch n { case 0: "Only when I choose"; case 1: "Every day"; case 7: "Every week"; case 14: "Every 2 weeks"; case 30: "Every month"; case 60: "Every 2 months"; case 90: "Every 3 months"; default: "Every \(n) days" } }
}

struct PersonForm: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State var x: Person
    let isNew: Bool
    @State private var request = ""
    @State private var sure = false
    @State private var picked: PhotosPickerItem? = nil
    @State private var photo: UIImage? = nil       // a new photo, kept when you save
    @State private var noPhoto = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Group { if let photo { Image(uiImage: photo).resizable().scaledToFill().frame(width: 92, height: 92, alignment: .top).clipShape(Circle()) } else if noPhoto { Circle().fill(p.ink.opacity(0.1)).frame(width: 92, height: 92).overlay { Image(systemName: "person.fill").font(.system(size: 36)).foregroundStyle(p.faint) } } else { Avatar(x: x, size: 92) } }
                        HStack(spacing: 18) {
                            PhotosPicker(photo != nil || (!noPhoto && m.photo(x.id) != nil) ? "Change photo" : "Add photo", selection: $picked, matching: .images)
                            if photo != nil || (!noPhoto && m.photo(x.id) != nil) { Button("Remove", role: .destructive) { photo = nil; noPhoto = true } }
                        }.font(.system(size: 14, weight: .medium)).buttonStyle(.borderless)
                    }.frame(maxWidth: .infinity)
                }.listRowBackground(Color.clear)
                if !x.isMe {
                    Section {
                        TextField("Name", text: $x.name).textContentType(.name).textInputAutocapitalization(.words)
                        TextField("Phone", text: $x.phone).keyboardType(.phonePad).textContentType(.telephoneNumber)
                        TextField("Email", text: $x.email).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        TextField("Address", text: $x.address, axis: .vertical).textContentType(.fullStreetAddress)
                        Button { ContactPicker.shared.pick(fill) } label: { Label("Fill in from Contacts", systemImage: "person.crop.circle") }
                    }.listRowBackground(p.pane)
                    Section("I’m") {
                        ForEach(Care.all, id: \.id) { c in
                            Toggle(isOn: Binding(get: { x.care.contains(c.id) }, set: { if $0 { x.care.insert(c.id) } else { x.care.remove(c.id) } })) { Label(c.id == "pray" ? "Praying for them" : c.id == "follow" ? "Following them up" : "Helping them grow in Christ", systemImage: c.icon) }
                        }
                    }.listRowBackground(p.pane)
                    Section {
                        if x.looked { every("Reach out", $x.every, [3, 7, 14, 30, 60, 90, 0]); every("Visit or meet", $x.visit, [7, 14, 30, 60, 90, 0]) }
                        if x.care.contains("pray") { every("Pray", $x.pray, [1, 3, 7, 14, 30, 0]) }
                        Toggle("Reach out on a day I choose", isOn: Binding(get: { x.next > 0 }, set: { x.next = $0 ? (Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()).ms : 0 }).animation())
                        if x.next > 0 { DatePicker("Day", selection: Binding(get: { Date(ms: x.next) }, set: { x.next = $0.ms }), displayedComponents: .date) }
                    } header: { Text("How often") } footer: { Text("This decides when they show on the dashboard.") }.listRowBackground(p.pane)
                    Section("About them") {
                        Toggle("Birthday", isOn: Binding(get: { !x.birthday.isEmpty }, set: { x.birthday = $0 ? "2000-01-01" : "" }).animation())
                        if let d = Birthday.date(x.birthday) { DatePicker("Born", selection: Binding(get: { d }, set: { x.birthday = Birthday.make($0) }), in: ...Date(), displayedComponents: .date) }
                        TextField("Group or ministry", text: $x.group)
                        TextField("Work or school", text: $x.work)
                        TextField("Family", text: $x.family, axis: .vertical)
                        TextField("How we met", text: $x.met, axis: .vertical)
                    }.listRowBackground(p.pane)
                }
                Section(x.isMe ? "What I’m working on" : "Notes") { TextField(x.isMe ? "Where I want to grow" : "Where they are with God, what they need", text: $x.about, axis: .vertical).lineLimit(3...10) }.listRowBackground(p.pane)
                if isNew { Section("First prayer request") { TextField("What to pray for (optional)", text: $request, axis: .vertical) }.listRowBackground(p.pane) }
                if !isNew && !x.isMe {
                    Section {
                        Button(x.away ? "Bring back to my list" : "Put away") { x.away.toggle(); keep() }
                        Button("Delete", role: .destructive) { sure = true }
                    } footer: { Text("Put away takes them off your lists but keeps everything.") }.listRowBackground(p.pane)
                }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle(isNew ? "Add someone" : x.isMe ? "My own walk" : "Edit").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { keep() }.disabled(x.name.trimmingCharacters(in: .whitespaces).isEmpty && !x.isMe) }
            }
            .onChange(of: picked) { _, i in guard let i else { return }; Task { @MainActor in if let d = try? await i.loadTransferable(type: Data.self), let u = UIImage(data: d) { photo = AppModel.portrait(u); noPhoto = false } } }
            .confirmationDialog("Delete \(x.name), with their prayer requests and history? This can’t be undone.", isPresented: $sure, titleVisibility: .visible) { Button("Delete", role: .destructive) { m.removePerson(x.id); dismiss() } }
        }.tint(p.accent)
    }
    private func every(_ t: String, _ v: Binding<Int>, _ l: [Int]) -> some View { Picker(t, selection: v) { ForEach(l, id: \.self) { Text(Every.name($0)).tag($0) } } }
    private func fill(_ c: CNContact) {
        func has(_ k: String) -> Bool { c.isKeyAvailable(k) }
        let name = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ").ifEmpty(has(CNContactOrganizationNameKey) ? c.organizationName : "")
        if !name.isEmpty { x.name = name }
        if has(CNContactPhoneNumbersKey), let n = c.phoneNumbers.first(where: { [CNLabelPhoneNumberMobile, CNLabelPhoneNumberiPhone].contains($0.label ?? "") }) ?? c.phoneNumbers.first { x.phone = n.value.stringValue }
        if has(CNContactEmailAddressesKey), let e = c.emailAddresses.first { x.email = e.value as String }
        if has(CNContactPostalAddressesKey), let a = c.postalAddresses.first { x.address = CNPostalAddressFormatter.string(from: a.value, style: .mailingAddress) }
        if has(CNContactBirthdayKey), let b = c.birthday, let mo = b.month, let d = b.day { x.birthday = String(format: "%04d-%02d-%02d", b.year ?? 0, mo, d) }
        if let d = (has(CNContactImageDataKey) ? c.imageData : nil) ?? (has(CNContactThumbnailImageDataKey) ? c.thumbnailImageData : nil), let u = UIImage(data: d) { photo = AppModel.portrait(u); noPhoto = false }
    }
    private func keep() {
        x.name = x.name.trimmingCharacters(in: .whitespaces)
        // steps ticked on the page behind stay
        if let cur = m.flock.person(x.id), !isNew { x.steps = cur.steps }
        m.save(x)
        if let photo { m.setPhoto(x.id, photo) } else if noPhoto { m.setPhoto(x.id, nil) }
        let r = request.trimmingCharacters(in: .whitespacesAndNewlines)
        if !r.isEmpty { m.save(PrayerRequest(pid: x.id, text: r)) }
        dismiss()
    }
}

/// Apple's own contact chooser: the app only sees the one person you pick.
final class ContactPicker: NSObject, CNContactPickerDelegate {
    static let shared = ContactPicker()
    private var done: ((CNContact) -> Void)?
    func pick(_ done: @escaping (CNContact) -> Void) {
        self.done = done
        let v = CNContactPickerViewController(); v.delegate = self
        var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let n = top?.presentedViewController { top = n }
        top?.present(v, animated: true)
    }
    func contactPicker(_ v: CNContactPickerViewController, didSelect c: CNContact) { done?(c); done = nil }
}

struct ReminderSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @AppStorage("remindPray") private var pray = false
    @AppStorage("remindPrayAt") private var at = 360
    @AppStorage("remindFollow") private var follow = false
    @State private var refused = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Remind me to pray every day", isOn: $pray.animation())
                    if pray {
                        DatePicker("At", selection: Binding(get: { Calendar.current.date(bySettingHour: at / 60, minute: at % 60, second: 0, of: Date()) ?? Date() },
                                                            set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); at = (c.hour ?? 6) * 60 + (c.minute ?? 0) }), displayedComponents: .hourAndMinute)
                    }
                    Toggle("Remind me who to reach out to", isOn: $follow)
                } footer: { Text(refused ? "Notifications are off for My Bible. Turn them on in the iPhone’s Settings › Apps › My Bible." : "Reach-out, visit and birthday reminders come at 9 in the morning on the day, with first names.") }.listRowBackground(p.pane)
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("Reminders").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onChange(of: pray) { _, on in changed(on) }.onChange(of: follow) { _, on in changed(on) }.onChange(of: at) { m.remind() }
        }.tint(p.accent)
    }
    private func changed(_ on: Bool) {
        guard on else { m.remind(); return }
        Task { @MainActor in
            if (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true { refused = false; m.remind() }
            else { refused = true; pray = false; follow = false }
        }
    }
}

// MARK: prayer time
/// Pray through the list one person at a time, with their requests in front of you.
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
            HStack(spacing: 14) {
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40).glass(p, Circle(), touch: true) }.accessibilityLabel("Close")
                GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(p.line); Capsule().fill(p.accent).frame(width: g.size.width * Double(at) / Double(max(1, list.count))) } }.frame(height: 4)
                Text("\(min(at + 1, list.count)) of \(list.count)").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(p.muted)
            }.foregroundStyle(p.ink).padding(.horizontal, 18).padding(.top, 10)
            if let x = list[safe: at] {
                ScrollView {
                    VStack(spacing: 16) {
                        Avatar(x: x, size: 84).padding(.top, 34)
                        Text(x.isMe ? "Myself" : x.name).font(Fonts.font(m.font, 32).weight(.medium)).foregroundStyle(p.ink).multilineTextAlignment(.center)
                        Text(f.prayed(x.id).map { "Last prayed \(Date(ms: $0).ago)" } ?? "First time praying").font(.system(size: 13)).foregroundStyle(p.muted)
                        if !x.about.isEmpty { Text(x.about).font(.system(size: 15)).foregroundStyle(p.muted).multilineTextAlignment(.center) }
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(f.open(x.id)) { r in
                                HStack(alignment: .firstTextBaseline, spacing: 12) { Circle().fill(p.accent).frame(width: 6, height: 6).offset(y: -3); Text(r.text).font(Fonts.font(m.font, 20)).foregroundStyle(p.ink).lineSpacing(4) }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
                    }.padding(.horizontal, 28).padding(.bottom, 30).frame(maxWidth: 560).frame(maxWidth: .infinity)
                }
                .id(at).transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
                HStack(spacing: 10) {
                    Button { step() } label: { Text("Skip").font(.system(size: 16, weight: .medium)).frame(maxWidth: .infinity).frame(height: 52).foregroundStyle(p.ink).glass(p, touch: true) }.frame(maxWidth: 110)
                    Button { if !m.flock.prayedToday(x.id) { m.togglePrayed(x.id) }; prayed += 1; step() } label: { Text("Prayed").font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(p.accent)).foregroundStyle(.white) }
                }.padding(.horizontal, 20).padding(.bottom, 12).frame(maxWidth: 560)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 54)).foregroundStyle(p.accent)
                    Text("Amen").font(Fonts.font(m.font, 34).weight(.medium)).foregroundStyle(p.ink)
                    Text(prayed == 0 ? "Your list is here whenever you’re ready." : prayed == 1 ? "You prayed for 1 person." : "You prayed for \(prayed) people.").font(.system(size: 15)).foregroundStyle(p.muted)
                    Button("Done") { dismiss() }.buttonStyle(PillStyle(p: p, primary: true)).padding(.top, 8)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(GlassBack())
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }.onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
    private func step() { withAnimation(.snappy(duration: 0.35)) { at += 1 } }
}
