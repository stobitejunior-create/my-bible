// Shepherding: the people you pray for, follow up and help in their walk with Christ, and your own walk too.
// Each person has prayer requests, a log (prayed, called, met…), steps in their walk, and when to follow up next.
// Saved like highlights (device, iCloud Drive folder, Sync), one small document each so two devices never clash:
//   s-p-<id>  person {name,phone,about,care,steps,every,next,away,made,t}      id "me" is you
//   s-q-<id>  prayer request {pid,text,made,answered,how,t}
//   s-l-<id>  log entry {pid,kind,text,at,t}                                    times are in milliseconds

import SwiftUI
import ContactsUI
import UserNotifications

// MARK: what is kept
struct Person: Identifiable, Equatable, Hashable {
    var id = AppModel.newID(), name = "", phone = "", about = ""
    var care: Set<String> = ["pray", "follow"]   // why they're here: see Care
    var steps: Set<String> = []                  // see Walk
    var every = 7                                // follow up every so many days (0 = only when you set a date)
    var next: Double = 0                         // a follow-up day you set yourself (0 = none)
    var away = false                             // put away (kept, but off the lists)
    var made = Date().timeIntervalSince1970 * 1000, t = 0.0
    var isMe: Bool { id == "me" }
    var first: String { name.split(separator: " ").first.map(String.init) ?? name }
    var initials: String { name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased() }
}
struct PrayerRequest: Identifiable, Equatable { var id = AppModel.newID(); var pid: String; var text = "", made = Date().timeIntervalSince1970 * 1000, answered = 0.0, how = "", t = 0.0 }
struct LogItem: Identifiable, Equatable { var id = AppModel.newID(); var pid: String; var kind = "note", text = "", at = Date().timeIntervalSince1970 * 1000, t = 0.0 }

enum ShepDoc {
    case person(Person), request(PrayerRequest), log(LogItem)
    static func num(_ x: Any?) -> Double { (x as? NSNumber)?.doubleValue ?? 0 }
    init?(_ key: String, _ d: [String: Any]) {
        let id = String(key.dropFirst(4)), n = { (k: String) in Self.num(d[k]) }, s = { (k: String) in d[k] as? String ?? "" }
        guard !id.isEmpty, n("t") > 0 else { return nil }
        switch key.prefix(4) {
        case "s-p-": self = .person(Person(id: id, name: s("name"), phone: s("phone"), about: s("about"), care: Set(d["care"] as? [String] ?? []), steps: Set(d["steps"] as? [String] ?? []),
                                           every: Int(n("every")), next: n("next"), away: d["away"] as? Bool ?? false, made: n("made"), t: n("t")))
        case "s-q-": self = .request(PrayerRequest(id: id, pid: s("pid"), text: s("text"), made: n("made"), answered: n("answered"), how: s("how"), t: n("t")))
        case "s-l-": self = .log(LogItem(id: id, pid: s("pid"), kind: s("kind"), text: s("text"), at: n("at"), t: n("t")))
        default: return nil
        }
    }
    var key: String { switch self { case .person(let x): "s-p-" + x.id; case .request(let x): "s-q-" + x.id; case .log(let x): "s-l-" + x.id } }
    var pid: String { switch self { case .person(let x): x.id; case .request(let x): x.pid; case .log(let x): x.pid } }
    var t: Double { switch self { case .person(let x): x.t; case .request(let x): x.t; case .log(let x): x.t } }
    var dict: [String: Any] {
        switch self {
        case .person(let x): ["name": x.name, "phone": x.phone, "about": x.about, "care": x.care.sorted(), "steps": x.steps.sorted(), "every": x.every, "next": x.next, "away": x.away, "made": x.made, "t": x.t]
        case .request(let x): ["pid": x.pid, "text": x.text, "made": x.made, "answered": x.answered, "how": x.how, "t": x.t]
        case .log(let x): ["pid": x.pid, "kind": x.kind, "text": x.text, "at": x.at, "t": x.t]
        }
    }
}

enum Care {
    static let all: [(id: String, name: String, icon: String)] = [("pray", "Praying for", "heart"), ("follow", "Following up", "phone"), ("grow", "Helping grow", "leaf")]
}
enum Walk {
    static let steps: [(id: String, name: String)] = [("saved", "Gave their life to Christ"), ("water", "Baptised in water"), ("spirit", "Filled with the Holy Spirit"), ("church", "Settled in a church"),
        ("word", "Reading the Bible regularly"), ("prayer", "Praying regularly"), ("serve", "Serving in church"), ("win", "Leading others to Christ")]
    static func name(_ i: Int, me: Bool) -> String { me ? steps[i].name.replacingOccurrences(of: "their", with: "my") : steps[i].name }
}
struct LogKind { let id: String, name: String, icon: String
    var contact: Bool { ["called", "messaged", "met", "church", "study"].contains(id) }
    static let all = [LogKind(id: "prayed", name: "Prayed", icon: "heart"), LogKind(id: "called", name: "Called", icon: "phone"), LogKind(id: "messaged", name: "Messaged", icon: "message"),
        LogKind(id: "met", name: "Met up", icon: "person.2"), LogKind(id: "church", name: "At church", icon: "building.columns"), LogKind(id: "study", name: "Bible study", icon: "book"),
        LogKind(id: "read", name: "Read the Bible", icon: "book"), LogKind(id: "fasted", name: "Fasted", icon: "sun.horizon"), LogKind(id: "note", name: "Note", icon: "square.and.pencil")]
    static func of(_ id: String) -> LogKind { all.first { $0.id == id } ?? all[all.count - 1] }
    static func list(me: Bool) -> [LogKind] { all.filter { me ? ["prayed", "read", "fasted", "church", "note"].contains($0.id) : !["read", "fasted"].contains($0.id) } }
}

/// Everything about the people, sorted out once for a screen.
struct Flock {
    var people: [Person] = [], me = Person(id: "me", name: "Me", care: [], every: 0)
    var logs: [String: [LogItem]] = [:], requests: [String: [PrayerRequest]] = [:]     // by person, newest first
    init(_ docs: [String: ShepDoc]) {
        for d in docs.values {
            switch d {
            case .person(let x): if x.isMe { me = x; me.name = "Me" } else { people.append(x) }
            case .request(let x): requests[x.pid, default: []].append(x)
            case .log(let x): logs[x.pid, default: []].append(x)
            }
        }
        people.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        for k in logs.keys { logs[k]!.sort { $0.at > $1.at } }
        for k in requests.keys { requests[k]!.sort { $0.made > $1.made } }
    }
    func person(_ id: String) -> Person? { id == "me" ? me : people.first { $0.id == id } }
    func last(_ id: String, _ ok: (LogItem) -> Bool) -> Double? { logs[id]?.first(where: ok)?.at }
    func prayed(_ id: String) -> Double? { last(id) { $0.kind == "prayed" } }
    func contacted(_ id: String) -> Double? { last(id) { LogKind.of($0.kind).contact } }
    func prayedToday(_ id: String) -> Bool { prayed(id).map { Calendar.current.isDateInToday(Date(ms: $0)) } ?? false }
    func open(_ id: String) -> [PrayerRequest] { (requests[id] ?? []).filter { $0.answered == 0 } }
    /// The day to follow someone up: the day you set, or so many days after you were last in touch.
    func due(_ x: Person) -> Date? {
        guard !x.isMe, !x.away else { return nil }
        if x.next > 0 { return Calendar.current.startOfDay(for: Date(ms: x.next)) }
        guard x.every > 0, !x.care.isDisjoint(with: ["follow", "grow"]) else { return nil }
        guard let c = contacted(x.id) else { return Calendar.current.startOfDay(for: Date(ms: x.made)) }
        return Calendar.current.date(byAdding: .day, value: x.every, to: Calendar.current.startOfDay(for: Date(ms: c)))
    }
    func isDue(_ x: Person) -> Bool { due(x).map { $0 <= Date() } ?? false }
    /// Who to pray for, the longest wait first, you last.
    var prayList: [Person] { people.filter { !$0.away && $0.care.contains("pray") }.sorted { (prayed($0.id) ?? 0) < (prayed($1.id) ?? 0) } + [me] }
}

extension Date {
    init(ms: Double) { self.init(timeIntervalSince1970: ms / 1000) }
    var ms: Double { timeIntervalSince1970 * 1000 }
    /// "today", "yesterday", "3 days ago", "in 2 weeks"
    var ago: String {
        let c = Calendar.current, n = c.dateComponents([.day], from: c.startOfDay(for: Date()), to: c.startOfDay(for: self)).day ?? 0
        switch n {
        case 0: return "today"
        case -1: return "yesterday"
        case 1: return "tomorrow"
        default:
            let a = abs(n), s = a < 14 ? "\(a) days" : a < 60 ? "\(a / 7) weeks" : a < 730 ? "\(a / 30) months" : "\(a / 365) years"
            return n < 0 ? "\(s) ago" : "in \(s)"
        }
    }
}

extension AppModel {
    static func newID() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased() }
    var flock: Flock { Flock(shep) }
    private func keepDoc(_ d: ShepDoc) { shep[d.key] = d; tomb[d.key] = nil; put(d.key, d.dict); persist(); remind() }
    func save(_ x: Person) { var x = x; x.t = now; keepDoc(.person(x)) }
    func save(_ x: PrayerRequest) { var x = x; x.t = now; keepDoc(.request(x)) }
    func save(_ x: LogItem) {
        var x = x; x.t = now; keepDoc(.log(x))
        // being in touch settles a follow-up day that has come
        if LogKind.of(x.kind).contact, case .person(var who)? = shep["s-p-" + x.pid], who.next > 0, Date(ms: who.next) <= Date(), x.at >= Calendar.current.startOfDay(for: Date(ms: who.next)).ms { who.next = 0; save(who) }
    }
    func removeDoc(_ key: String) { guard shep[key] != nil else { return }; shep[key] = nil; tomb[key] = now; put(key, nil); persist(); remind() }
    /// Delete a person and everything kept about them.
    func removePerson(_ id: String) { for k in shep.filter({ $0.value.pid == id }).keys { removeDoc(k) } }
    /// Log a prayer for today, or take today's back.
    func togglePrayed(_ id: String) {
        if let l = flock.logs[id]?.first(where: { $0.kind == "prayed" && Calendar.current.isDateInToday(Date(ms: $0.at)) }) { if l.text.isEmpty { removeDoc("s-l-" + l.id) } }
        else { save(LogItem(pid: id, kind: "prayed")) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: reminders (made on the phone itself)
    /// Set the phone's reminders again from what is due. Does nothing until you turn reminders on.
    func remind() {
        remindTask?.cancel()
        remindTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500)); if Task.isCancelled { return }
            let c = UNUserNotificationCenter.current(), ud = UserDefaults.standard, cal = Calendar.current
            let old = await c.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("shep-") }
            c.removePendingNotificationRequests(withIdentifiers: old)
            if ud.bool(forKey: "remindPray") {
                let n = UNMutableNotificationContent(); n.title = "Time to pray"; n.body = "Open Shepherding to pray through your list."; n.sound = .default
                let mins = ud.object(forKey: "remindPrayAt") as? Int ?? 360
                try? await c.add(UNNotificationRequest(identifier: "shep-pray", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: mins / 60, minute: mins % 60), repeats: true)))
            }
            if ud.bool(forKey: "remindFollow") {
                let f = flock
                var days: [Date: [String]] = [:]
                for x in f.people {
                    guard let d = f.due(x), var at = cal.date(bySettingHour: 9, minute: 0, second: 0, of: max(d, cal.startOfDay(for: Date()))) else { continue }
                    if at <= Date() { at = cal.date(byAdding: .day, value: 1, to: at) ?? at }
                    days[at, default: []].append(x.first)
                }
                for (at, names) in days.sorted(by: { $0.key < $1.key }).prefix(50) {
                    let n = UNMutableNotificationContent(); n.title = "Follow up"; n.body = names.sorted().formatted(.list(type: .and)); n.sound = .default
                    let dc = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                    try? await c.add(UNNotificationRequest(identifier: "shep-\(Int(at.timeIntervalSince1970))", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: false)))
                }
            }
        }
    }
}

// MARK: the Shepherding tab
struct ShepherdView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @State private var filter = "all"
    @State private var path: [String] = []
    @State private var adding: Person? = nil
    @State private var logging: LogItem? = nil
    @State private var praying = false
    @State private var reminders = false

    var body: some View {
        let f = m.flock, here = f.people.filter { !$0.away }
        let due = here.filter(f.isDue).sorted { f.due($0)! < f.due($1)! }
        let list = filter == "away" ? f.people.filter(\.away) : here.filter { filter == "all" || $0.care.contains(filter) }
        NavigationStack(path: $path) {
            List {
                Section { prayCard(f) }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                if !due.isEmpty {
                    Section("Follow up now") { ForEach(due) { x in row(f, x, dueRow: true) } }
                }
                Section {
                    Button { path.append("me") } label: { meRow(f) }.listRowBackground(p.card)
                } header: { Text("My own walk") }
                Section {
                    if here.isEmpty && filter == "all" {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Add the people you’re praying for, following up or helping grow in Christ.").font(.system(size: 14)).foregroundStyle(p.muted)
                            Button { adding = Person() } label: { Label("Add someone", systemImage: "person.badge.plus") }.buttonStyle(PillStyle(p: p, primary: true))
                        }.padding(.vertical, 6).listRowBackground(p.card)
                    } else if list.isEmpty { Text("Nobody here yet.").font(.system(size: 14)).foregroundStyle(p.muted).listRowBackground(p.card) }
                    ForEach(list) { x in row(f, x) }
                } header: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("People")
                        if !f.people.isEmpty { chips(f) }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(p.side).navRoom()
            .navigationTitle("Shepherding").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { reminders = true } label: { Image(systemName: "bell") }.accessibilityLabel("Reminders") }
                ToolbarItem(placement: .primaryAction) { Button { adding = Person() } label: { Image(systemName: "plus") }.accessibilityLabel("Add someone") }
            }
            .navigationDestination(for: String.self) { id in PersonView(id: id) }
            .sheet(item: $adding) { x in PersonForm(x: x, isNew: true).carry(m, p) }
            .sheet(item: $logging) { l in LogForm(l: l).carry(m, p) }
            .sheet(isPresented: $reminders) { ReminderSheet().presentationDetents([.medium]).carry(m, p) }
            .fullScreenCover(isPresented: $praying) { PrayerTime(list: m.flock.prayList.filter { !m.flock.prayedToday($0.id) }).carry(m, p) }
        }
        .tint(p.accent)
    }

    private func prayCard(_ f: Flock) -> some View {
        let all = f.prayList, done = all.filter { f.prayedToday($0.id) }.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(p.accent.opacity(0.18), lineWidth: 5)
                    Circle().trim(from: 0, to: Double(done) / Double(max(1, all.count))).stroke(p.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                    Image(systemName: done == all.count ? "checkmark" : "heart").font(.system(size: 17, weight: .semibold)).foregroundStyle(p.accent)
                }.frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Prayer today").font(.system(size: 17, weight: .semibold)).foregroundStyle(p.ink)
                    Text(done == all.count ? "You’ve prayed through your whole list." : "\(done) of \(all.count) prayed for").font(.system(size: 13.5)).foregroundStyle(p.muted)
                }
                Spacer(minLength: 0)
            }
            if done < all.count { Button { praying = true } label: { Text(done == 0 ? "Start praying" : "Carry on praying").frame(maxWidth: .infinity) }.buttonStyle(PillStyle(p: p, primary: true)) }
        }
        .padding(16).background(RoundedRectangle(cornerRadius: 18).fill(p.card)).overlay(RoundedRectangle(cornerRadius: 18).stroke(p.line, lineWidth: 0.5))
    }
    private func meRow(_ f: Flock) -> some View {
        let cal = Calendar.current, days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: Date()) }
        let prayed = Set((f.logs["me"] ?? []).filter { $0.kind == "prayed" }.map { cal.startOfDay(for: Date(ms: $0.at)) })
        return HStack(spacing: 12) {
            Avatar(x: f.me)
            VStack(alignment: .leading, spacing: 6) {
                Text("Me").font(.system(size: 16, weight: .medium)).foregroundStyle(p.ink)
                HStack(spacing: 7) {
                    ForEach(days, id: \.self) { d in
                        let on = prayed.contains(cal.startOfDay(for: d))
                        VStack(spacing: 3) {
                            Circle().fill(on ? p.accent : p.ink.opacity(0.1)).frame(width: 9, height: 9)
                            Text(d.formatted(.dateTime.weekday(.narrow))).font(.system(size: 9.5)).foregroundStyle(p.faint)
                        }
                    }
                }.accessibilityElement().accessibilityLabel("Prayed on \(days.filter { prayed.contains(cal.startOfDay(for: $0)) }.count) of the last 7 days")
            }
            Spacer(minLength: 0)
            prayButton(f, f.me)
        }.contentShape(Rectangle())
    }
    private func row(_ f: Flock, _ x: Person, dueRow: Bool = false) -> some View {
        Button { path.append(x.id) } label: {
            HStack(spacing: 12) {
                Avatar(x: x)
                VStack(alignment: .leading, spacing: 2) {
                    Text(x.name).font(.system(size: 16, weight: .medium)).foregroundStyle(p.ink).lineLimit(1)
                    Text(line(f, x, dueRow)).font(.system(size: 12.5)).foregroundStyle(p.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                if dueRow {
                    Button { logging = LogItem(pid: x.id, kind: "called") } label: { Text("Log").font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).frame(height: 32).background(Capsule().fill(p.accent.opacity(0.12))).foregroundStyle(p.accent) }.buttonStyle(.borderless)
                } else if !x.away { prayButton(f, x) }
            }.contentShape(Rectangle())
        }
        .listRowBackground(p.card)
    }
    private func line(_ f: Flock, _ x: Person, _ dueRow: Bool) -> String {
        let c = f.contacted(x.id).map { "In touch " + Date(ms: $0).ago } ?? "Not contacted yet"
        if dueRow { return c }
        let pr = f.prayed(x.id).map { "Prayed " + Date(ms: $0).ago }
        return [pr, x.care.isDisjoint(with: ["follow", "grow"]) ? nil : c].compactMap { $0 }.joined(separator: " · ").ifEmpty("Not prayed for yet")
    }
    private func prayButton(_ f: Flock, _ x: Person) -> some View {
        let on = f.prayedToday(x.id)
        return Button { withAnimation(.snappy) { m.togglePrayed(x.id) } } label: {
            Image(systemName: on ? "checkmark" : "heart").font(.system(size: 14, weight: .semibold)).foregroundStyle(on ? .white : p.accent)
                .frame(width: 36, height: 36).background(Circle().fill(on ? p.accent : p.accent.opacity(0.12)))
        }.buttonStyle(.borderless).accessibilityLabel(on ? "Prayed for \(x.name) today" : "Mark \(x.name) as prayed for today")
    }
    private func chips(_ f: Flock) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("all", "All")
                ForEach(Care.all, id: \.id) { chip($0.id, $0.name) }
                if f.people.contains(where: \.away) { chip("away", "Put away") }
            }.padding(.vertical, 1)
        }.textCase(nil)
    }
    private func chip(_ id: String, _ name: String) -> some View {
        Button { filter = id } label: {
            Text(name).font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 7).foregroundStyle(filter == id ? p.accent : p.ink)
                .background(Capsule().fill(p.card)).overlay(Capsule().stroke(filter == id ? p.accent : p.line, lineWidth: filter == id ? 1 : 0.5))
        }.buttonStyle(.plain)
    }
}

/// Pages that open over the tabs need the app's data and colours handed to them.
extension View { func carry(_ m: AppModel, _ p: Palette) -> some View { environment(m).environment(\.palette, p).preferredColorScheme(p.dark ? .dark : .light) } }
extension String { func ifEmpty(_ s: String) -> String { isEmpty ? s : self } }

struct Avatar: View {
    @Environment(\.palette) private var p
    let x: Person; var size: CGFloat = 42
    var body: some View {
        let hue = Double(x.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff } % 360) / 360
        Circle().fill(x.isMe ? p.accent : Color(hue: hue, saturation: 0.42, brightness: 0.62)).frame(width: size, height: size)
            .overlay { if x.isMe { Image(systemName: "person.fill").font(.system(size: size * 0.42)) } else { Text(x.initials).font(.system(size: size * 0.36, weight: .semibold)) } }
            .foregroundStyle(.white).accessibilityHidden(true)
    }
}

// MARK: one person
struct PersonView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let id: String
    @State private var editing: Person? = nil
    @State private var logging: LogItem? = nil
    @State private var asking = ""
    @State private var answering: PrayerRequest? = nil
    @State private var how = ""
    @State private var allLogs = false
    @FocusState private var typing: Bool

    var body: some View {
        let f = m.flock
        if let x = f.person(id) { page(f, x) } else { Color.clear.onAppear { dismiss() } }
    }
    private func page(_ f: Flock, _ x: Person) -> some View {
        let logs = f.logs[id] ?? [], open = f.open(id), answered = (f.requests[id] ?? []).filter { $0.answered > 0 }
        return List {
            Section { head(f, x) }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
            if !x.about.isEmpty { Section(x.isMe ? "What I’m working on" : "About") { Text(x.about).font(.system(size: 15)).foregroundStyle(p.ink).listRowBackground(p.card) } }
            Section("Prayer requests") {
                ForEach(open) { r in
                    Button { how = ""; answering = r } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "circle").font(.system(size: 19)).foregroundStyle(p.faint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.text).font(.system(size: 15.5)).foregroundStyle(p.ink).multilineTextAlignment(.leading)
                                Text("Since \(Date(ms: r.made).ago)").font(.system(size: 12)).foregroundStyle(p.faint)
                            }
                        }
                    }
                }.onDelete { for i in $0 { m.removeDoc("s-q-" + open[i].id) } }
                HStack {
                    TextField("Add a prayer request", text: $asking, axis: .vertical).focused($typing).submitLabel(.done).onChange(of: asking) { _, v in if v.hasSuffix("\n") { add() } }
                    if !asking.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Button("Add") { add() }.fontWeight(.semibold).buttonStyle(.borderless) }
                }
            }.listRowBackground(p.card)
            if !answered.isEmpty {
                Section("Answered prayers") {
                    ForEach(answered) { r in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 19)).foregroundStyle(p.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.text).font(.system(size: 15.5)).foregroundStyle(p.ink)
                                if !r.how.isEmpty { Text(r.how).font(.system(size: 13.5)).foregroundStyle(p.muted) }
                                Text("Answered \(Date(ms: r.answered).ago)").font(.system(size: 12)).foregroundStyle(p.faint)
                            }
                        }
                        .swipeActions(edge: .leading) { Button("Still praying") { var r = r; r.answered = 0; m.save(r) }.tint(p.accent) }
                    }.onDelete { for i in $0 { m.removeDoc("s-q-" + answered[i].id) } }
                }.listRowBackground(p.card)
            }
            Section {
                DisclosureGroup {
                    ForEach(Walk.steps.indices, id: \.self) { i in
                        let s = Walk.steps[i].id, on = x.steps.contains(s)
                        Button { var y = x; if on { y.steps.remove(s) } else { y.steps.insert(s) }; withAnimation(.snappy) { m.save(y) } } label: {
                            HStack(spacing: 12) {
                                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 19)).foregroundStyle(on ? p.accent : p.faint)
                                Text(Walk.name(i, me: x.isMe)).font(.system(size: 15)).foregroundStyle(p.ink)
                            }
                        }.accessibilityAddTraits(on ? .isSelected : [])
                    }
                } label: { HStack { Text(x.isMe ? "My walk with Christ" : "Walk with Christ").foregroundStyle(p.ink); Spacer(); Text("\(x.steps.count) of \(Walk.steps.count)").foregroundStyle(p.muted) } }
            }.listRowBackground(p.card)
            Section("Log") {
                if logs.isEmpty { Text(x.isMe ? "Your prayers, reading, fasting and notes show here." : "Prayers, calls, visits and notes show here.").font(.system(size: 14)).foregroundStyle(p.muted) }
                let shown = Array(logs.prefix(allLogs ? logs.count : 30))
                ForEach(shown) { l in
                    let k = LogKind.of(l.kind)
                    Button { logging = l } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: k.icon).font(.system(size: 14, weight: .medium)).foregroundStyle(p.accent).frame(width: 22, height: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack { Text(k.name).font(.system(size: 15, weight: .medium)).foregroundStyle(p.ink); Spacer(); Text(Date(ms: l.at).formatted(.dateTime.day().month(.abbreviated).hour().minute())).font(.system(size: 12)).foregroundStyle(p.faint) }
                                if !l.text.isEmpty { Text(l.text).font(.system(size: 14)).foregroundStyle(p.muted).multilineTextAlignment(.leading) }
                            }
                        }
                    }
                }.onDelete { for i in $0 { m.removeDoc("s-l-" + shown[i].id) } }
                if logs.count > shown.count { Button("Show all \(logs.count)") { allLogs = true } }
            }.listRowBackground(p.card)
        }
        .scrollContentBackground(.hidden).background(p.side).navRoom()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(x.isMe ? "My own walk" : x.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = x } } }
        .sheet(item: $editing) { PersonForm(x: $0, isNew: false).carry(m, p) }
        .sheet(item: $logging) { LogForm(l: $0).carry(m, p) }
        .alert("Has God answered this?", isPresented: Binding(get: { answering != nil }, set: { if !$0 { answering = nil } }), presenting: answering) { r in
            TextField("How? (if you want to say)", text: $how)
            Button("Answered") { var r = r; r.answered = m.now; r.how = how.trimmingCharacters(in: .whitespacesAndNewlines); withAnimation { m.save(r) } }
            Button("Not yet", role: .cancel) {}
        } message: { Text($0.text) }
    }
    private func add() {
        let t = asking.trimmingCharacters(in: .whitespacesAndNewlines)
        asking = ""; typing = false
        if !t.isEmpty { withAnimation { m.save(PrayerRequest(pid: id, text: t)) } }
    }
    private func head(_ f: Flock, _ x: Person) -> some View {
        let digits = x.phone.filter { $0.isNumber || $0 == "+" }, on = f.prayedToday(id)
        return VStack(spacing: 12) {
            Avatar(x: x, size: 72)
            if !x.isMe {
                VStack(spacing: 3) {
                    Text(Care.all.filter { x.care.contains($0.id) }.map(\.name).joined(separator: " · ")).font(.system(size: 13, weight: .medium)).foregroundStyle(p.muted)
                    if let d = f.due(x) { Text(f.isDue(x) ? "Follow up now" : "Follow up \(d.ago)").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.accent) }
                }
            }
            HStack(spacing: 8) {
                big(on ? "checkmark" : "heart", on ? "Prayed" : "Pray", on) { withAnimation(.snappy) { m.togglePrayed(id) } }
                if !x.isMe && !digits.isEmpty {
                    big("phone", "Call") { reach("tel:\(digits)", "called") }
                    big("message", "Message") { reach("sms:\(digits)", "messaged") }
                    if digits.hasPrefix("+") { big("bubble.left.and.bubble.right", "WhatsApp") { reach("https://wa.me/\(digits.dropFirst())", "messaged") } }
                }
                big("plus", "Log") { logging = LogItem(pid: id, kind: x.isMe ? "read" : "met") }
            }
        }.frame(maxWidth: .infinity).padding(.vertical, 6)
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
                .background(RoundedRectangle(cornerRadius: 14).fill(on ? p.accent : p.card)).overlay(RoundedRectangle(cornerRadius: 14).stroke(p.line, lineWidth: 0.5))
        }.buttonStyle(.borderless)
    }
}

// MARK: forms
struct LogForm: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State var l: LogItem
    @State private var again = false
    @State private var day = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    var body: some View {
        let who = m.flock.person(l.pid), me = who?.isMe ?? false
        NavigationStack {
            Form {
                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: me ? 5 : 4), spacing: 8) {
                        ForEach(LogKind.list(me: me), id: \.id) { k in
                            let on = l.kind == k.id
                            Button { l.kind = k.id } label: {
                                VStack(spacing: 5) { Image(systemName: k.icon).font(.system(size: 16, weight: .medium)).frame(height: 20); Text(k.name).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7) }
                                    .padding(.horizontal, 3).foregroundStyle(on ? .white : p.ink).frame(maxWidth: .infinity).frame(height: 56).background(RoundedRectangle(cornerRadius: 12).fill(on ? p.accent : p.card))
                            }.buttonStyle(.borderless).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                Section {
                    TextField(me ? "What happened? What did God say?" : "How did it go?", text: $l.text, axis: .vertical).lineLimit(4...12)
                    DatePicker("When", selection: Binding(get: { Date(ms: l.at) }, set: { l.at = $0.ms }), in: ...Date())
                }.listRowBackground(p.card)
                if !me && who != nil {
                    Section {
                        Toggle("Set the next follow-up", isOn: $again.animation())
                        if again { DatePicker("Day", selection: $day, in: Date()..., displayedComponents: .date) }
                    } footer: { if !again, let e = who?.every, e > 0 { Text("Otherwise it’s \(FollowUp.name(e).lowercased()) after you’re in touch.") } }.listRowBackground(p.card)
                }
            }
            .scrollContentBackground(.hidden).background(p.side)
            .navigationTitle(who.map { $0.isMe ? "My walk" : $0.name } ?? "Log").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    l.text = l.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    m.save(l)
                    if again, var x = m.flock.person(l.pid) { x.next = day.ms; m.save(x) }
                    dismiss()
                } }
            }
        }.tint(p.accent)
    }
}

enum FollowUp {
    static let all = [3, 7, 14, 30, 90, 0]
    static func name(_ n: Int) -> String { switch n { case 0: "Only when I set a day"; case 7: "A week"; case 14: "2 weeks"; case 30: "A month"; case 90: "3 months"; default: "\(n) days" } }
}

struct PersonForm: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State var x: Person
    let isNew: Bool
    @State private var request = ""
    @State private var sure = false
    var body: some View {
        NavigationStack {
            Form {
                if !x.isMe {
                    Section {
                        TextField("Name", text: $x.name).textContentType(.name).textInputAutocapitalization(.words)
                        TextField("Phone", text: $x.phone).keyboardType(.phonePad).textContentType(.telephoneNumber)
                        Button { ContactPicker.shared.pick { n, ph in x.name = n; if !ph.isEmpty { x.phone = ph } } } label: { Label("Choose from Contacts", systemImage: "person.crop.circle") }
                    }.listRowBackground(p.card)
                    Section("I’m") {
                        ForEach(Care.all, id: \.id) { c in
                            Toggle(isOn: Binding(get: { x.care.contains(c.id) }, set: { if $0 { x.care.insert(c.id) } else { x.care.remove(c.id) } })) { Label(c.id == "pray" ? "Praying for them" : c.id == "follow" ? "Following them up" : "Helping them grow in Christ", systemImage: c.icon) }
                        }
                    }.listRowBackground(p.card)
                    Section {
                        Picker("Follow up after", selection: $x.every) { ForEach(FollowUp.all, id: \.self) { Text(FollowUp.name($0)).tag($0) } }
                        Toggle("On a day I choose", isOn: Binding(get: { x.next > 0 }, set: { x.next = $0 ? (Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()).ms : 0 }).animation())
                        if x.next > 0 { DatePicker("Day", selection: Binding(get: { Date(ms: x.next) }, set: { x.next = $0.ms }), displayedComponents: .date) }
                    }.listRowBackground(p.card)
                }
                Section(x.isMe ? "What I’m working on" : "About") {
                    TextField(x.isMe ? "Where I want to grow" : "How you met, family, where they are with God", text: $x.about, axis: .vertical).lineLimit(3...10)
                }.listRowBackground(p.card)
                if isNew { Section("First prayer request") { TextField("What to pray for (optional)", text: $request, axis: .vertical) }.listRowBackground(p.card) }
                if !isNew && !x.isMe {
                    Section {
                        Button(x.away ? "Bring back to my list" : "Put away") { x.away.toggle(); keep() }
                        Button("Delete", role: .destructive) { sure = true }
                    } footer: { Text("Put away takes them off your lists but keeps everything.") }.listRowBackground(p.card)
                }
            }
            .scrollContentBackground(.hidden).background(p.side)
            .navigationTitle(isNew ? "Add someone" : x.isMe ? "My own walk" : "Edit").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { keep() }.disabled(x.name.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
            .confirmationDialog("Delete \(x.name), with their prayer requests and log? This can’t be undone.", isPresented: $sure, titleVisibility: .visible) { Button("Delete", role: .destructive) { m.removePerson(x.id); dismiss() } }
        }.tint(p.accent)
    }
    private func keep() {
        x.name = x.name.trimmingCharacters(in: .whitespaces)
        // anything changed on the page behind (steps in their walk) stays
        if let cur = m.flock.person(x.id), !isNew { x.steps = cur.steps }
        m.save(x)
        let r = request.trimmingCharacters(in: .whitespacesAndNewlines)
        if !r.isEmpty { m.save(PrayerRequest(pid: x.id, text: r)) }
        dismiss()
    }
}

/// Apple's own contact chooser: the app only sees the one person you pick.
final class ContactPicker: NSObject, CNContactPickerDelegate {
    static let shared = ContactPicker()
    private var done: ((String, String) -> Void)?
    func pick(_ done: @escaping (String, String) -> Void) {
        self.done = done
        let v = CNContactPickerViewController(); v.delegate = self
        var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let n = top?.presentedViewController { top = n }
        top?.present(v, animated: true)
    }
    func contactPicker(_ v: CNContactPickerViewController, didSelect c: CNContact) {
        let name = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
        let mobile = c.phoneNumbers.first { [CNLabelPhoneNumberMobile, CNLabelPhoneNumberiPhone].contains($0.label ?? "") } ?? c.phoneNumbers.first
        done?(name.ifEmpty(c.organizationName), mobile?.value.stringValue ?? ""); done = nil
    }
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
                    Toggle("Remind me who to follow up", isOn: $follow)
                } footer: { Text(refused ? "Notifications are off for My Bible. Turn them on in the iPhone’s Settings › Apps › My Bible." : "Follow-up reminders come at 9 in the morning on the day, with first names.") }.listRowBackground(p.card)
            }
            .scrollContentBackground(.hidden).background(p.side)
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
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40).background(Circle().fill(p.card)) }.accessibilityLabel("Close")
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
                    Button { step() } label: { Text("Skip").font(.system(size: 16, weight: .medium)).frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(p.card)).foregroundStyle(p.ink) }.frame(maxWidth: 110)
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
        .background(p.side.ignoresSafeArea())
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }.onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
    private func step() { withAnimation(.snappy(duration: 0.35)) { at += 1 } }
}
