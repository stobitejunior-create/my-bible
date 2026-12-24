// Shepherding's notifications (made on the phone itself, from what is due) and what the widgets are given.

import SwiftUI
import UserNotifications
import WidgetKit
import BackgroundTasks

/// What you can be reminded of. Each is off until you turn it on; times are minutes after midnight.
enum Remind: String, CaseIterable, Identifiable {
    case morning = "remindFollow", evening = "remindLate", pray = "remindPray", visit = "remindVisit", birthday = "remindBirth", church = "remindChurch", badge = "remindBadge", read = "remindRead"
    var id: String { rawValue }
    var name: String { switch self { case .morning: "What’s due each morning"; case .evening: "What’s still not done"; case .pray: "Time to pray"; case .visit: "An hour before a planned visit"; case .birthday: "Birthdays"; case .church: "Mark who came to church"; case .badge: "Number on the app icon"; case .read: "Daily reading reminder" } }
    var icon: String { switch self { case .morning: "sun.max.fill"; case .evening: "moon.fill"; case .pray: "heart.fill"; case .visit: "house.fill"; case .birthday: "gift.fill"; case .church: "building.columns.fill"; case .badge: "app.badge.fill"; case .read: "book.fill" } }
    var note: String { switch self { case .morning: "Follow-ups and visits for today and past due"; case .evening: "Only if something is left"; case .pray: "Names who to pray for"; case .visit: ""; case .birthday: "In the morning, on the day"; case .church: "Every Sunday"; case .badge: "How many are due today or past due"; case .read: "For your reading schedules, unless you’ve done the day’s reading" } }
    /// When it comes, if you can choose.
    var usual: Int? { switch self { case .morning: 540; case .evening: 1200; case .pray: 360; case .church: 840; case .read: 1140; default: nil } }
    var on: Bool { get { UserDefaults.standard.bool(forKey: rawValue) } nonmutating set { UserDefaults.standard.set(newValue, forKey: rawValue) } }
    var at: Int { get { UserDefaults.standard.object(forKey: rawValue + "At") as? Int ?? usual ?? 540 } nonmutating set { UserDefaults.standard.set(newValue, forKey: rawValue + "At") } }
    /// Any of Shepherding's.
    static var any: Bool { allCases.contains { $0 != .read && $0.on } }
    static func allow() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) == true }
}

/// Now and then the phone wakes the app for a moment without showing it: take in what your other devices did, and set the reminders again.
enum Wake {
    static let id = "stobitephotography.MyBible.refresh"
    static func ask() {
        #if !targetEnvironment(macCatalyst)
        let r = BGAppRefreshTaskRequest(identifier: id); r.earliestBeginDate = Date().addingTimeInterval(8 * 3600); try? BGTaskScheduler.shared.submit(r)
        #endif
    }
    @MainActor static func run() async { ask(); let m = AppModel.shared; m.takeTicks(); await m.cloudSync(); await m.schedule(); m.flush() }
}

/// Hears about notifications you tap, or tick from the notification itself.
final class Notices: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notices()
    func start() {
        let c = UNUserNotificationCenter.current(); c.delegate = self
        let done = UNNotificationAction(identifier: "done", title: "Done", options: [], icon: UNNotificationActionIcon(systemImageName: "checkmark")), later = UNNotificationAction(identifier: "later", title: "Move to tomorrow", options: [], icon: UNNotificationActionIcon(systemImageName: "arrow.right"))
        c.setNotificationCategories([UNNotificationCategory(identifier: "job", actions: [done, later], intentIdentifiers: [])])
    }
    @MainActor func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions {
        let m = AppModel.shared
        if n.request.identifier.hasPrefix("plan-"), (m.tab == .bible && m.planFollowed) || m.plans.contains(where: { !$0.bible && $0.key == m.bookOpen }) { return [] }      // you are reading for it now
        return [.banner, .list, .sound]
    }
    @MainActor func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let m = AppModel.shared, i = r.notification.request.content.userInfo, pid = i["pid"] as? String ?? "", duty = (i["duty"] as? String).flatMap(Duty.init)
        switch r.actionIdentifier {
        case "done": if let duty, let x = m.flock.person(pid), m.flock.today(x, duty) == nil { m.tick(pid, duty) }; await m.schedule()
        case "later": if let duty { m.move(pid, duty, days: 1) }; await m.schedule()
        case UNNotificationDefaultActionIdentifier where i["plan"] != nil: m.openReminded(i["plan"] as? String ?? "")
        case UNNotificationDefaultActionIdentifier: m.openShepherd(i["go"] as? String ?? (pid.isEmpty ? "dash" : "person/" + pid))
        default: break
        }
    }
}

extension AppModel {
    /// Open Shepherding at "dash", "church", "pray" or "person/<id>".
    func openShepherd(_ go: String) { sentAt = Date(); tab = .shepherd; shepGo = go }
    @MainActor func openLink(_ u: URL) {
        guard u.scheme == "mybible" else { return }
        sentAt = Date()
        if ["verse", "book", "bible", "library"].contains(u.host() ?? "") { return openReading(u) }
        switch u.host() { case "person": openShepherd("person/" + u.lastPathComponent); case "pray": openShepherd("pray"); case "church": openShepherd("church"); default: openShepherd("dash") }
    }
    /// Something changed: in a moment, set the reminders again and refresh the widgets.
    func remind() {
        remindTask?.cancel()
        remindTask = Task { @MainActor in try? await Task.sleep(for: .milliseconds(500)); if !Task.isCancelled { await schedule() } }
    }
    /// Make the coming weeks' notifications from what is due. Every change makes them again, so a tick takes its reminder away.
    @MainActor func schedule() async {
        share()
        let c = UNUserNotificationCenter.current(), l = notices()
        if Remind.badge.on { try? await c.setBadgeCount(flock.jobs.filter { $0.due <= Date() }.count) } else { try? await c.setBadgeCount(0) }
        c.removePendingNotificationRequests(withIdentifiers: await c.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("shep-") })
        for r in l { try? await c.add(r) }
        await setReading()
    }

    // MARK: the reading reminder
    /// Your place or a schedule changed: set the reading reminder again, once you have stopped for a moment.
    func remindReading() {
        guard Remind.read.on else { return }
        readTask?.cancel(); readTask = Task { @MainActor in try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { await setReading() } }
    }
    @MainActor func setReading() async {
        readRun += 1; let run = readRun, c = UNUserNotificationCenter.current(), l = readingNotices(), ids = Set(l.map(\.identifier))
        let old = await c.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("plan-") && !ids.contains($0) }
        guard run == readRun else { return }
        c.removePendingNotificationRequests(withIdentifiers: old)
        for r in l { guard run == readRun else { return }; try? await c.add(r) }
    }
    /// One for each day of the week, coming round every week, so they never run out. If today's reading is done, today's day of the
    /// week is set for next week instead. What it says is right until you read again, and then they are all set again.
    func readingNotices(_ now: Date = Date()) -> [UNNotificationRequest] {
        let cal = Calendar.current, l = plans.filter { !$0.done }, at = Remind.read.at
        guard Remind.read.on, !l.isEmpty else { return [] }
        return (0..<7).compactMap { i in
            guard var d = cal.date(byAdding: .day, value: i, to: cal.startOfDay(for: now)), var t = cal.date(bySettingHour: at / 60, minute: at % 60, second: 0, of: d) else { return nil }
            var left = l, once = false
            if i == 0 {
                left = l.filter { !$0.readToday(now) }; once = left.isEmpty && t > now
                if once || t <= now { d = cal.date(byAdding: .day, value: 7, to: d) ?? d; t = cal.date(bySettingHour: at / 60, minute: at % 60, second: 0, of: d) ?? t; left = l }
            }
            left.sort { ($0.at.t, $0.made) > ($1.at.t, $1.made) }
            let n = UNMutableNotificationContent(); n.title = "Time to read"; n.sound = .default; n.threadIdentifier = "reading"
            n.body = left.prefix(3).map { $0.nudge(d) }.joined(separator: "\n") + (left.count > 3 ? "\nand \(left.count - 3) more" : "")
            n.userInfo = ["plan": left.count == 1 ? left[0].id : ""]
            let when = once ? cal.dateComponents([.year, .month, .day, .hour, .minute], from: t) : DateComponents(hour: at / 60, minute: at % 60, weekday: cal.component(.weekday, from: d))
            return UNNotificationRequest(identifier: "plan-\(cal.component(.weekday, from: d))", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: !once))
        }
    }
    /// You tapped it: carry on reading, or choose which on the Today page.
    @MainActor func openReminded(_ id: String) {
        sentAt = Date()
        if let s = plan(id), !s.done, s.bible || bookNow(s.key, s.file) != nil { openPlan(s) } else { closeAll += 1; tab = .today }
    }

    // MARK: Shepherding's
    func notices(_ now: Date = Date()) -> [UNNotificationRequest] {
        let cal = Calendar.current, f = flock, today = cal.startOfDay(for: now), work = f.jobs.filter { $0.duty != .pray }, prayers = f.jobs.filter { $0.duty == .pray }
        let room = Remind.read.on ? 7 : 0            // kept for the reading reminder
        var out: [(Date, UNNotificationRequest)] = []
        func add(_ id: String, _ at: Date, _ title: String, _ body: String, badge: Int? = nil, job: Job? = nil, go: String? = nil) {
            guard at > now else { return }
            let n = UNMutableNotificationContent(); n.title = title; n.body = body; n.sound = .default; n.threadIdentifier = "shepherding"
            if let badge, Remind.badge.on { n.badge = NSNumber(value: badge) }
            if let job { n.categoryIdentifier = "job"; n.userInfo = ["pid": job.x.id, "duty": job.duty.rawValue] }
            if let go { n.userInfo["go"] = go }
            out.append((at, UNNotificationRequest(identifier: "shep-" + id, content: n, trigger: UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: at), repeats: false))))
        }
        func time(_ d: Date, _ mins: Int) -> Date { cal.date(bySettingHour: mins / 60, minute: mins % 60, second: 0, of: d) ?? d }
        func names(_ l: [String]) -> String { l.count <= 4 ? ListFormatter.localizedString(byJoining: l) : l.prefix(3).joined(separator: ", ") + " and \(l.count - 3) more" }
        func what(_ j: Job) -> String { j.duty == .visit ? "visit \(j.x.first)" : "follow up \(j.x.first)" }
        // An iPhone keeps only 64 waiting. So: every reminder for the coming days, until 38 are used, then one a day for as long
        // as they last, and a last one that asks you to open the app. Opening it, or the phone waking it now and then, makes them all again.
        var far = 0
        for i in 0..<60 {
            guard let d = cal.date(byAdding: .day, value: i, to: today), far < 16 else { break }
            if out.count >= 38 - room || i >= 10 {
                let due = work.filter { $0.due <= d }, pray = prayers.filter { $0.due <= d }
                guard let r = [Remind.morning, .evening, .pray].first(where: { $0.on && !($0 == .pray ? pray : due).isEmpty }) else { continue }
                let n = due.count; far += 1
                add("f-\(i)", time(d, r.at), r == .pray ? "Time to pray" : n == 1 ? "1 thing to do today" : "\(n) things to do today", r == .pray ? "Pray for " + names(pray.map(\.x.first)) : names(due.map(what)).capitalizedFirst, badge: n + pray.count, go: r == .pray ? "pray" : "dash")
                continue
            }
            let due = work.filter { $0.due <= d }, pray = prayers.filter { $0.due <= d }, k = "\(cal.component(.year, from: d))-\(cal.component(.month, from: d))-\(cal.component(.day, from: d))", n = due.count + pray.count
            if Remind.morning.on, !due.isEmpty {
                let at = time(d, Remind.morning.at)
                if due.count <= 2 {
                    for j in due {
                        let late = cal.dateComponents([.day], from: j.due, to: d).day ?? 0, planned = late == 0 ? f.clock(j) : nil
                        add("m-\(k)-\(j.id)", at, "\(j.duty.name) \(j.x.name)", late > 0 ? (late == 1 ? "1 day late" : "\(late) days late") : planned.map { "Today at " + $0.formatted(date: .omitted, time: .shortened) } ?? "Due today", badge: n, job: j)
                    }
                } else {
                    let late = due.filter { $0.due < d }.count
                    add("m-\(k)", at, "\(due.count) things to do today", names(due.map(what)).capitalizedFirst + (late > 0 ? ". \(late) past due." : "."), badge: n, go: "dash")
                }
            }
            if Remind.evening.on, !due.isEmpty { add("e-\(k)", time(d, Remind.evening.at), due.count == 1 ? "1 thing left today" : "\(due.count) things left today", names(due.map(what)).capitalizedFirst, badge: n, go: "dash") }
            // someone with a set time gets their own reminder at that time; the rest come together
            let timed = pray.filter { $0.x.plan(.pray)?.on(d) != nil }, rest = pray.filter { $0.x.plan(.pray)?.on(d) == nil }
            if Remind.pray.on, !rest.isEmpty { add("p-\(k)", time(d, Remind.pray.at), "Time to pray", "Pray for " + names(rest.map(\.x.first)), badge: n, go: "pray") }
            if Remind.pray.on { for j in timed { if let at = j.x.plan(.pray)?.on(d) { add("pt-\(k)-\(j.x.id)", at, "Pray for \(j.x.name)", f.open(j.x.id).first?.text ?? "It’s time to pray for \(j.x.first)", badge: n, go: "person/" + j.x.id) } } }
        }
        if Remind.visit.on { for j in work where j.duty == .visit && j.x.visitOn == 0 { if let r = j.x.plan(.visit) {      // a visit that repeats: each one in the next ten days
            for i in 0..<10 { if let d = cal.date(byAdding: .day, value: i, to: today), d >= j.due, let at = r.on(d) { add("vr-\(j.x.id)-\(i)", at.addingTimeInterval(-3600), "Visit \(j.x.name) at \(at.formatted(date: .omitted, time: .shortened))", j.x.address.ifEmpty("In an hour"), go: "person/" + j.x.id) } }
        } } }
        if Remind.visit.on { for x in f.here where x.visitOn > 0 { let at = Date(ms: x.visitOn); add("v-" + x.id, at.addingTimeInterval(-3600), "Visit \(x.name) at \(at.formatted(date: .omitted, time: .shortened))", x.address.ifEmpty("In an hour"), go: "person/" + x.id) } }
        if Remind.birthday.on {
            for (x, b) in f.here.compactMap({ x in Birthday.next(x.birthday).map { (x, $0) } }).sorted(by: { $0.1 < $1.1 }).prefix(8) { add("b-" + x.id, time(b, Remind.morning.at), "\(x.name)’s birthday", "Send \(x.first) a message today", go: "person/" + x.id) }
        }
        var kept = Array(out.sorted { $0.0 < $1.0 }.prefix(61 - room)); let daily = ["m", "e", "p", "pt", "f"].map { "shep-\($0)-" }
        if far > 0 || out.count > 61 - room, let d = kept.last(where: { x in daily.contains { x.1.identifier.hasPrefix($0) } })?.0, let next = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: d)) {
            out = []; add("z", time(next, Remind.morning.at), "Open Bible to keep your reminders coming", "They’re set a few weeks at a time.", go: "dash"); kept += out
        }
        var l = kept.map(\.1)
        if Remind.church.on {
            let n = UNMutableNotificationContent(); n.title = "Who came to church?"; n.body = "Mark who came, who was absent and who had a good reason."; n.sound = .default; n.userInfo = ["go": "church"]; n.threadIdentifier = "shepherding"
            l.append(UNNotificationRequest(identifier: "shep-church", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: Remind.church.at / 60, minute: Remind.church.at % 60, weekday: 1), repeats: true)))
        }
        return l
    }

    // MARK: widgets
    /// Give the widgets who is due, what was done today, and small photos.
    @MainActor func share() {
        guard Shared.dir != nil else { return }
        shareReading()
        let f = flock, cal = Calendar.current, ids = Set(f.here.map(\.id))
        var l = Shared.List(day: cal.startOfDay(for: Date()).ms)
        let logs = f.here.flatMap { f.logs[$0.id] ?? [] }.filter { cal.isDateInToday(Date(ms: $0.at)) }
        l.done = ["pray": Set(logs.filter { $0.kind == "prayed" }.map(\.pid)).count, "visit": logs.filter { LogKind.of($0.kind).visit }.count, "reach": logs.filter { LogKind.of($0.kind).contact && !LogKind.of($0.kind).visit }.count]
        l.items = f.jobs.map { j in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; UIColor(Avatar.color(j.x, .light)).getRed(&r, green: &g, blue: &b, alpha: &a)
            return Shared.Item(id: j.id, pid: j.x.id, name: j.x.name, first: j.x.first, duty: j.duty.rawValue, due: j.due.ms, rgb: [r, g, b].map { (Double($0) * 1000).rounded() / 1000 })
        }
        // photos, only the ones that changed
        var had = UserDefaults.standard.dictionary(forKey: "widgetFaces") as? [String: Double] ?? [:], fresh = false
        for (id, t) in photoTimes where ids.contains(id) && had[id] != t {
            guard let i = photo(id), let u = Shared.face(id) else { continue }
            let fm = UIGraphicsImageRendererFormat(); fm.scale = 1; fm.opaque = true
            let k = 180 / i.size.width, small = UIGraphicsImageRenderer(size: CGSize(width: 180, height: 180), format: fm).image { _ in i.draw(in: CGRect(x: 0, y: 0, width: 180, height: i.size.height * k)) }
            try? small.jpegData(compressionQuality: 0.8)?.write(to: u, options: .atomic); had[id] = t; fresh = true
        }
        for id in had.keys where !ids.contains(id) || photoTimes[id] == nil { if let u = Shared.face(id) { try? FileManager.default.removeItem(at: u) }; had[id] = nil; fresh = true }
        if fresh { UserDefaults.standard.set(had, forKey: "widgetFaces") }
        let old = Shared.read()
        if fresh || old.items != l.items || old.done != l.done || old.day != l.day { Shared.write(l); for k in ["today", "pray"] { WidgetCenter.shared.reloadTimelines(ofKind: k) } }
    }
    /// Take in what was ticked on a widget.
    @MainActor func takeTicks() {
        let l = Shared.waiting(); guard !l.isEmpty else { return }
        for (_, t) in l { if let d = Duty(rawValue: t.duty), let x = flock.person(t.pid), !(flock.logs[x.id] ?? []).contains(where: { d.counts($0) && Calendar.current.isDate(Date(ms: $0.at), inSameDayAs: Date(ms: t.at)) }) { tick(t.pid, d, at: t.at) } }
        share()
        for (u, _) in l { try? FileManager.default.removeItem(at: u) }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Which notifications you get, and when.
struct NotifySheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var refused = false
    @State private var sent = false
    var body: some View {
        NavigationStack {
            Form {
                if refused { Section { Text("Notifications are off for Bible in the iPhone’s Settings.").foregroundStyle(p.ink); Button("Open Settings") { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) } } }.listRowBackground(p.pane) }
                Section { ForEach([Remind.morning, .evening, .pray]) { RemindRow(r: $0, refused: $refused) } }.listRowBackground(p.pane)
                Section { ForEach([Remind.visit, .birthday, .church, .badge]) { RemindRow(r: $0, refused: $refused) } }.listRowBackground(p.pane)
                Section { RemindRow(r: .read, refused: $refused) }.listRowBackground(p.pane)
                Section { Button(sent ? "Coming in 5 seconds" : "Send me a test") { test() }.disabled(sent) } footer: { Text("Hold a notification about one person to tick it off or move it to tomorrow.") }.listRowBackground(p.pane)
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("Notifications").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { refused = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }
        }.tint(p.accent)
    }
    private func test() {
        Task { @MainActor in
            guard await Remind.allow() else { refused = true; return }
            let n = UNMutableNotificationContent(), j = m.flock.jobs.first { $0.due <= Date() }
            n.title = j.map { "\($0.duty.name) \($0.x.name)" } ?? "Shepherding"; n.body = j.map { $0.late > 0 ? $0.lateText.capitalizedFirst : "Due today" } ?? "Notifications are working."; n.sound = .default
            if let j { n.categoryIdentifier = "job"; n.userInfo = ["pid": j.x.id, "duty": j.duty.rawValue] }
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "test", content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
            sent = true; try? await Task.sleep(for: .seconds(6)); sent = false
        }
    }
}

/// A switch for one kind of notification, and when it comes.
struct RemindRow: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let r: Remind; @Binding var refused: Bool
    @State private var on: Bool
    @State private var at: Int
    init(r: Remind, refused: Binding<Bool>) { self.r = r; _refused = refused; _on = State(initialValue: r.on); _at = State(initialValue: r.at) }
    var body: some View {
        Toggle(isOn: Binding(get: { on }, set: { set($0) }).animation()) {
            HStack(spacing: 13) { Image(systemName: r.icon).font(.system(size: 15)).foregroundStyle(p.accent).frame(width: 24); VStack(alignment: .leading, spacing: 2) { Text(r.name).foregroundStyle(p.ink); if !r.note.isEmpty { Text(r.note).font(.system(size: 13)).foregroundStyle(p.muted) } } }
        }
        if r.usual != nil, on {
            DatePicker("At", selection: Binding(get: { Calendar.current.date(bySettingHour: at / 60, minute: at % 60, second: 0, of: Date()) ?? Date() },
                                                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); r.at = (c.hour ?? 9) * 60 + (c.minute ?? 0); at = r.at; m.remind() }), displayedComponents: .hourAndMinute).foregroundStyle(p.ink).padding(.leading, 37)
        }
    }
    private func set(_ v: Bool) {
        on = v; r.on = v
        guard v else { m.remind(); return }
        Task { @MainActor in if await Remind.allow() { refused = false; m.remind() } else { refused = true; withAnimation { on = false }; r.on = false } }
    }
}
