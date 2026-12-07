// Shepherding: keeping track of the people you care for (and your own walk): who to reach out to, visit and pray for,
// when each one comes to church, and a page for each with a photo and everything about them. Screens: ShepherdViews.swift.
// Saved like highlights (device, iCloud Drive folder, Sync), one small document each so two devices never clash:
//   s-p-<id>  person, see Person.dict                                           id "me" is you
//   s-i-<id>  that person's photo {d: 640×800 JPEG in base64, t}
//   s-q-<id>  prayer request {pid,text,made,answered,how,t}
//   s-l-<id>  log entry {pid,kind,text,at,t}                                    times are in milliseconds
// Coming to church is a log entry of kind "church"; the register gives it the id c<yyyymmdd><person> (one a day each).

import SwiftUI
import ContactsUI
import UserNotifications
import Vision

// MARK: what is kept
struct Person: Identifiable, Equatable, Hashable {
    var id = AppModel.newID(), name = "", phone = "", about = ""
    var email = "", address = "", birthday = "", work = "", family = "", group = "", met = ""   // birthday "yyyy-MM-dd" (year 0000 = not known)
    var care: Set<String> = ["pray", "follow"]   // why they're here: see Care
    var steps: Set<String> = []                  // see Walk
    var every = 7, visit = 30, pray = 7          // reach out, visit and pray every so many days (0 = only when you set a day)
    var next = 0.0                               // a day you set to reach out (0 = none)
    var visitOn = 0.0                            // a visit you've planned (0 = none)
    var away = false                             // put away (kept, but off the lists)
    var made = Date().timeIntervalSince1970 * 1000, t = 0.0
    var isMe: Bool { id == "me" }
    var first: String { name.split(separator: " ").first.map(String.init) ?? name }
    var initials: String { name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased() }
    var looked: Bool { !care.isDisjoint(with: ["follow", "grow"]) }      // someone to reach out to and visit

    init(id: String = AppModel.newID(), name: String = "") { self.id = id; self.name = name; if id == "me" { care = ["pray"]; every = 0; visit = 0; pray = 1 } }
    init(_ id: String, _ d: [String: Any]) {
        let n = { (k: String, or: Double) in (d[k] as? NSNumber)?.doubleValue ?? or }, s = { (k: String) in d[k] as? String ?? "" }
        self.init(id: id, name: s("name"))
        phone = s("phone"); about = s("about"); email = s("email"); address = s("address"); birthday = s("birthday"); work = s("work"); family = s("family"); group = s("group"); met = s("met")
        if id != "me" { care = Set(d["care"] as? [String] ?? []); every = Int(n("every", 7)); visit = Int(n("visit", 30)); pray = Int(n("pray", 7)) }
        steps = Set(d["steps"] as? [String] ?? []); next = n("next", 0); visitOn = n("visitOn", 0); away = d["away"] as? Bool ?? false; made = n("made", 0); t = n("t", 0)
    }
    var dict: [String: Any] {
        ["name": name, "phone": phone, "about": about, "email": email, "address": address, "birthday": birthday, "work": work, "family": family, "group": group, "met": met,
         "care": care.sorted(), "steps": steps.sorted(), "every": every, "visit": visit, "pray": pray, "next": next, "visitOn": visitOn, "away": away, "made": made, "t": t]
    }
}
struct Photo { var pid: String, d: String, t = 0.0 }
struct PrayerRequest: Identifiable, Equatable { var id = AppModel.newID(); var pid: String; var text = "", made = Date().timeIntervalSince1970 * 1000, answered = 0.0, how = "", t = 0.0 }
struct LogItem: Identifiable, Equatable { var id = AppModel.newID(); var pid: String; var kind = "note", text = "", at = Date().timeIntervalSince1970 * 1000, t = 0.0 }

enum ShepDoc {
    case person(Person), request(PrayerRequest), log(LogItem), photo(Photo)
    static func num(_ x: Any?) -> Double { (x as? NSNumber)?.doubleValue ?? 0 }
    init?(_ key: String, _ d: [String: Any]) {
        let id = String(key.dropFirst(4)), n = { (k: String) in Self.num(d[k]) }, s = { (k: String) in d[k] as? String ?? "" }
        guard !id.isEmpty, n("t") > 0 else { return nil }
        switch key.prefix(4) {
        case "s-p-": self = .person(Person(id, d))
        case "s-i-": self = .photo(Photo(pid: id, d: s("d"), t: n("t")))
        case "s-q-": self = .request(PrayerRequest(id: id, pid: s("pid"), text: s("text"), made: n("made"), answered: n("answered"), how: s("how"), t: n("t")))
        case "s-l-": self = .log(LogItem(id: id, pid: s("pid"), kind: s("kind"), text: s("text"), at: n("at"), t: n("t")))
        default: return nil
        }
    }
    var key: String { switch self { case .person(let x): "s-p-" + x.id; case .request(let x): "s-q-" + x.id; case .log(let x): "s-l-" + x.id; case .photo(let x): "s-i-" + x.pid } }
    var pid: String { switch self { case .person(let x): x.id; case .request(let x): x.pid; case .log(let x): x.pid; case .photo(let x): x.pid } }
    var t: Double { switch self { case .person(let x): x.t; case .request(let x): x.t; case .log(let x): x.t; case .photo(let x): x.t } }
    var dict: [String: Any] {
        switch self {
        case .person(let x): x.dict
        case .photo(let x): ["d": x.d, "t": x.t]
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
    var contact: Bool { ["called", "messaged", "visited", "met", "study"].contains(id) }
    var visit: Bool { ["visited", "met", "study"].contains(id) }
    static let all = [LogKind(id: "prayed", name: "Prayed", icon: "heart"), LogKind(id: "called", name: "Called", icon: "phone"), LogKind(id: "messaged", name: "Messaged", icon: "message"),
        LogKind(id: "visited", name: "Visited", icon: "house"), LogKind(id: "met", name: "Met up", icon: "person.2"), LogKind(id: "church", name: "Came to church", icon: "building.columns"), LogKind(id: "study", name: "Bible study", icon: "book"),
        LogKind(id: "read", name: "Read the Bible", icon: "book"), LogKind(id: "fasted", name: "Fasted", icon: "sun.horizon"), LogKind(id: "note", name: "Note", icon: "square.and.pencil")]
    static func of(_ id: String) -> LogKind { all.first { $0.id == id } ?? all[all.count - 1] }
    static func list(me: Bool) -> [LogKind] { all.filter { me ? ["prayed", "read", "fasted", "church", "note"].contains($0.id) : !["read", "fasted"].contains($0.id) } }
}

/// Everything about the people, sorted out once for a screen.
struct Flock {
    var people: [Person] = [], me = Person(id: "me", name: "Me")
    var logs: [String: [LogItem]] = [:], requests: [String: [PrayerRequest]] = [:]     // by person, newest first
    init(_ docs: [String: ShepDoc]) {
        for d in docs.values {
            switch d {
            case .person(let x): if x.isMe { me = x; me.name = "Me" } else { people.append(x) }
            case .request(let x): requests[x.pid, default: []].append(x)
            case .log(let x): logs[x.pid, default: []].append(x)
            case .photo: break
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
    func visited(_ id: String) -> Double? { last(id) { LogKind.of($0.kind).visit } }
    var here: [Person] { people.filter { !$0.away } }

    // MARK: what is due
    private func after(_ days: Int, _ ms: Double) -> Date? { Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: Date(ms: ms))) }
    /// The day to reach out: the day you set, or so many days after you were last in touch.
    func reachDue(_ x: Person) -> Date? {
        guard !x.isMe, !x.away else { return nil }
        if x.next > 0 { return after(0, x.next) }
        guard x.every > 0, x.looked else { return nil }
        return contacted(x.id).map { after(x.every, $0) } ?? after(0, x.made)
    }
    /// The day to visit or meet up: the one you planned, or so many days after the last. Someone new gets a week first.
    func visitDue(_ x: Person) -> Date? {
        guard !x.isMe, !x.away else { return nil }
        if x.visitOn > 0 { return after(0, x.visitOn) }
        guard x.visit > 0, x.looked else { return nil }
        return visited(x.id).map { after(x.visit, $0) } ?? after(min(7, x.visit), x.made)
    }
    func prayDue(_ x: Person) -> Date? {
        guard !x.away, x.isMe || x.care.contains("pray"), x.pray > 0 else { return nil }
        return prayed(x.id).map { after(x.pray, $0) } ?? .distantPast
    }
    private func now(_ d: (Person) -> Date?, _ l: [Person]) -> [Person] { l.compactMap { x in d(x).map { (x, $0) } }.filter { $0.1 <= Date() }.sorted { $0.1 < $1.1 }.map(\.0) }
    var toReach: [Person] { now(reachDue, here) }
    var toVisit: [Person] { now(visitDue, here) }
    /// Who to pray for, the longest wait first, you last.
    var toPray: [Person] { now(prayDue, here) + now(prayDue, [me]) }
    /// People who used to come and have missed the last two weeks or more, the longest first.
    var missing: [Person] { here.map { ($0, church($0)) }.filter { $0.1.last != nil && $0.1.missed >= 2 }.sorted { $0.1.missed > $1.1.missed }.map(\.0) }

    // MARK: church
    /// Weeks run Monday to Sunday, so a week is judged once its Sunday has gone.
    static let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .current; c.firstWeekday = 2; c.minimumDaysInFirstWeek = 1; return c }()
    static func week(_ d: Date) -> Date { cal.dateInterval(of: .weekOfYear, for: d)?.start ?? cal.startOfDay(for: d) }
    static func weeks(_ n: Int) -> [Date] { let w = week(Date()); return (0..<n).reversed().compactMap { cal.date(byAdding: .day, value: -7 * $0, to: w) } }
    struct Church { var dots: [(week: Date, came: Bool?)] = []      // the last 12 weeks, oldest first; nil = before you knew them, or this week still to come
        var came = 0, of = 0, missed = 0, total = 0; var last: Date? = nil
        /// How often, in words.
        var often: String {
            guard last != nil else { return "Hasn’t come yet" }
            guard of >= 3 else { return came == 1 ? "Came once so far" : "Came \(came) times so far" }
            let r = Double(came) / Double(of)
            return r == 1 ? "Every week" : r >= 0.8 ? "Nearly every week" : r >= 0.5 ? "Most weeks" : r >= 0.25 ? "Some weeks" : r > 0 ? "Now and then" : "Not lately"
        }
    }
    func church(_ x: Person) -> Church {
        let days = Set((logs[x.id] ?? []).filter { $0.kind == "church" }.map { Self.cal.startOfDay(for: Date(ms: $0.at)) }), came = Set(days.map(Self.week))
        var c = Church(); c.total = days.count; c.last = days.max()
        let start = Self.week(min(Date(ms: x.made), days.min() ?? .distantFuture)), now = Self.week(Date())
        for w in Self.weeks(12) {
            let on: Bool? = came.contains(w) ? true : w < start || w == now ? nil : false
            c.dots.append((w, on)); if let on { c.of += 1; if on { c.came += 1 } }
        }
        if let l = c.last, !came.contains(now) { c.missed = max(0, (Self.cal.dateComponents([.day], from: Self.week(l), to: now).day ?? 0) / 7 - 1) }
        return c
    }
    func cameOn(_ id: String, _ day: Date) -> Bool { (logs[id] ?? []).contains { $0.kind == "church" && Self.cal.isDate(Date(ms: $0.at), inSameDayAs: day) } }
}

/// Birthdays are kept as "yyyy-MM-dd"; the year is 0000 when it isn't known.
enum Birthday {
    static func parts(_ s: String) -> (y: Int, m: Int, d: Int)? { let p = s.split(separator: "-").compactMap { Int($0) }; return p.count == 3 ? (p[0], p[1], p[2]) : nil }
    static func make(_ d: Date) -> String { let c = Flock.cal.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) }
    static func date(_ s: String) -> Date? { parts(s).flatMap { Flock.cal.date(from: DateComponents(year: $0.y == 0 ? 2000 : $0.y, month: $0.m, day: $0.d)) } }
    static func next(_ s: String) -> Date? {
        guard let p = parts(s) else { return nil }
        let today = Flock.cal.startOfDay(for: Date())
        if p.m == Flock.cal.component(.month, from: today), p.d == Flock.cal.component(.day, from: today) { return today }
        return Flock.cal.nextDate(after: today, matching: DateComponents(month: p.m, day: p.d), matchingPolicy: .nextTime)
    }
    static func text(_ s: String) -> String {
        guard let p = parts(s), let d = date(s) else { return "" }
        let t = d.formatted(.dateTime.day().month(.wide))
        guard p.y > 0, let a = Flock.cal.dateComponents([.year], from: d, to: Date()).year else { return t }
        return "\(t) (\(a) now)"
    }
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
        // being in touch, or a visit, settles a day you set once it has come
        let k = LogKind.of(x.kind), end = Calendar.current.startOfDay(for: Date()).addingTimeInterval(86400).ms
        guard k.contact, case .person(var who)? = shep["s-p-" + x.pid] else { return }
        let start = { (d: Double) in Calendar.current.startOfDay(for: Date(ms: d)).ms }, was = who
        if who.next > 0, who.next < end, x.at >= start(who.next) { who.next = 0 }
        if k.visit, who.visitOn > 0, who.visitOn < end, x.at >= start(who.visitOn) { who.visitOn = 0 }
        if who != was { save(who) }
    }
    /// Mark someone as at church on a day, or take it back. An entry you wrote something in becomes a note, so no words are lost.
    func toggleChurch(_ id: String, _ day: Date) {
        let had = (flock.logs[id] ?? []).filter { $0.kind == "church" && Flock.cal.isDate(Date(ms: $0.at), inSameDayAs: day) }
        if had.isEmpty {
            let noon = Flock.cal.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
            save(LogItem(id: "c" + Birthday.make(day).replacingOccurrences(of: "-", with: "") + id, pid: id, kind: "church", at: min(noon.ms, now)))
        } else { for var l in had { if l.text.isEmpty { removeDoc("s-l-" + l.id) } else { l.kind = "note"; save(l) } } }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    // MARK: photos
    // Kept in files of their own (Application Support/photos/<person>.jpg, with its time as the file's date), so saving
    // everything else stays quick.
    private static let photoDir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("photos")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d
    }()
    var shepPlain: [String: [String: Any]] { shep.filter { !$0.key.hasPrefix("s-i-") }.mapValues(\.dict) }
    var photoTimes: [String: Double] { var o: [String: Double] = [:]; for case .photo(let x) in shep.values { o[x.pid] = x.t }; return o }
    /// Write a photo's file, or remove it if the photo is gone.
    func storePhoto(_ id: String) {
        for u in (try? FileManager.default.contentsOfDirectory(at: Self.photoDir, includingPropertiesForKeys: nil)) ?? [] where u.lastPathComponent.hasPrefix(id + "@") { try? FileManager.default.removeItem(at: u) }
        if case .photo(let x)? = shep["s-i-" + id], let d = Data(base64Encoded: x.d) { try? d.write(to: Self.photoDir.appendingPathComponent("\(id)@\(Int(x.t)).jpg"), options: .atomic) }
    }
    func loadPhotos() {
        for u in (try? FileManager.default.contentsOfDirectory(at: Self.photoDir, includingPropertiesForKeys: nil)) ?? [] {
            let p = u.deletingPathExtension().lastPathComponent.split(separator: "@").map(String.init)
            if p.count == 2, let t = Double(p[1]), let d = try? Data(contentsOf: u) { shep["s-i-" + p[0]] = .photo(Photo(pid: p[0], d: d.base64EncodedString(), t: t)) }
        }
    }
    func photo(_ id: String) -> UIImage? {
        guard case .photo(let x)? = shep["s-i-" + id] else { return nil }
        let k = "\(id)\(x.t)" as NSString
        if let i = Self.photos.object(forKey: k) { return i }
        guard let d = Data(base64Encoded: x.d), let i = UIImage(data: d) else { return nil }
        Self.photos.setObject(i, forKey: k); return i
    }
    private static let photos = NSCache<NSString, UIImage>()
    func setPhoto(_ id: String, _ img: UIImage?) {
        guard let img else { removeDoc("s-i-" + id); storePhoto(id); return }
        let small = Self.portrait(img)
        var q = 0.75, d = small.jpegData(compressionQuality: q)
        while let x = d, x.count > 130_000, q > 0.3 { q -= 0.12; d = small.jpegData(compressionQuality: q) }     // Sync takes up to 256 KB each
        if let d { keepDoc(.photo(Photo(pid: id, d: d.base64EncodedString(), t: now.rounded()))); storePhoto(id) }
    }
    /// Crop to a 4 by 5 portrait with the face a little above the middle.
    static func portrait(_ img: UIImage) -> UIImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        func draw(_ size: CGSize, _ r: CGRect) -> UIImage { UIGraphicsImageRenderer(size: size, format: f).image { _ in img.draw(in: r) } }
        let k = min(1, 1200 / max(img.size.width, img.size.height)), s = CGSize(width: max(1, (img.size.width * k).rounded()), height: max(1, (img.size.height * k).rounded()))
        let look = VNDetectFaceRectanglesRequest()
        if let c = draw(s, CGRect(origin: .zero, size: s)).cgImage { try? VNImageRequestHandler(cgImage: c).perform([look]) }
        let face = look.results?.max { $0.boundingBox.width < $1.boundingBox.width }?.boundingBox        // 0…1, from the bottom
        let w = min(s.width, s.height * 0.8), h = w / 0.8
        let cx = (face?.midX ?? 0.5) * s.width, cy = face.map { (1 - $0.midY) * s.height + h * 0.12 } ?? s.height * 0.5
        let x = min(max(0, cx - w / 2), s.width - w), y = min(max(0, cy - h / 2), s.height - h), z = 640 / w
        return draw(CGSize(width: 640, height: 800), CGRect(x: -x * z, y: -y * z, width: s.width * z, height: s.height * z))
    }
    func removeDoc(_ key: String) { guard shep[key] != nil else { return }; shep[key] = nil; tomb[key] = now; put(key, nil); persist(); remind() }
    /// Delete a person and everything kept about them.
    func removePerson(_ id: String) { for k in shep.filter({ $0.value.pid == id }).keys { removeDoc(k) }; storePhoto(id) }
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
                func add(_ d: Date?, _ what: String) {
                    guard let d, var at = cal.date(bySettingHour: 9, minute: 0, second: 0, of: max(d, cal.startOfDay(for: Date()))) else { return }
                    if at <= Date() { at = cal.date(byAdding: .day, value: 1, to: at) ?? at }
                    days[at, default: []].append(what)
                }
                for x in f.here {
                    add(f.reachDue(x), "Reach out to \(x.first)"); add(f.visitDue(x), "Visit \(x.first)")
                    if let b = Birthday.next(x.birthday), !cal.isDateInToday(b) || cal.component(.hour, from: Date()) < 9 { add(b, "\(x.first)’s birthday") }
                }
                for (at, names) in days.sorted(by: { $0.key < $1.key }).prefix(50) {
                    let n = UNMutableNotificationContent(); n.title = "Shepherding today"; n.body = names.sorted().joined(separator: " · "); n.sound = .default
                    let dc = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                    try? await c.add(UNNotificationRequest(identifier: "shep-\(Int(at.timeIntervalSince1970))", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: false)))
                }
            }
        }
    }
}
