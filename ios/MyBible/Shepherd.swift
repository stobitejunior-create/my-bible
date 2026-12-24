// Shepherding: keeping track of the people you care for (and your own walk): who to reach out to, visit and pray for,
// when each one comes to church, and a page for each with a photo and everything about them. Screens: ShepherdViews.swift.
// Saved like highlights (device, iCloud Drive folder, Sync), one small document each so two devices never clash:
//   s-p-<id>  person, see Person.dict                                           id "me" is you
//   s-i-<id>  that person's photo {d: 640×800 JPEG in base64, t}
//   s-q-<id>  prayer request {pid,text,made,answered,how,t}
//   s-l-<id>  log entry {pid,kind,text,at,t}                                    times are in milliseconds
// Church is a log entry too: "church" came, "missed" absent, "excused" a good reason (the reason is its text); the register gives it the id c<yyyymmdd><person> (one a day each).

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
    var every = 7, visit = 30, pray = 7          // their own follow up, visit and prayer days, used only for what is in `own` (0 = only when you choose)
    var own: Set<String> = []                    // Duty ids with a frequency of their own; the rest go by what you set for everyone
    var defs = [7, 30, 7]                        // on "me" only: what you set for everyone, in the order of Duty
    var next = 0.0                               // a day you set to reach out (0 = none)
    var visitOn = 0.0                            // a visit you've planned (0 = none)
    var prayAt = 0.0                             // a set day and time to pray for them, which then repeats (0 = none)
    var prayRep = 0                              // how it repeats: days, 30/90/180 = months, 365 = a year
    var visitAt = 0.0                            // a set day and time to visit, which then repeats (0 = none)
    var visitRep = 0
    var away = false                             // put away (kept, but off the lists)
    var made = Date().timeIntervalSince1970 * 1000, t = 0.0
    var isMe: Bool { id == "me" }
    var first: String { name.split(separator: " ").first.map(String.init) ?? name }
    var initials: String { name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased() }
    var looked: Bool { !care.isDisjoint(with: ["follow", "grow"]) }      // someone to reach out to and visit
    /// A set day and time that repeats, for praying or visiting.
    func plan(_ d: Duty) -> Repeat? { d == .pray && prayAt > 0 && prayRep > 0 ? Repeat(at: prayAt, every: prayRep) : d == .visit && visitAt > 0 && visitRep > 0 && !isMe ? Repeat(at: visitAt, every: visitRep) : nil }

    init(id: String = AppModel.newID(), name: String = "") { self.id = id; self.name = name; if id == "me" { care = ["pray"]; every = 0; visit = 0; pray = 1 } }
    init(_ id: String, _ d: [String: Any]) {
        let n = { (k: String, or: Double) in (d[k] as? NSNumber)?.doubleValue ?? or }, s = { (k: String) in d[k] as? String ?? "" }
        self.init(id: id, name: s("name"))
        phone = s("phone"); about = s("about"); email = s("email"); address = s("address"); birthday = s("birthday"); work = s("work"); family = s("family"); group = s("group"); met = s("met")
        if id != "me" { care = Set(d["care"] as? [String] ?? []); every = Int(n("every", 7)); visit = Int(n("visit", 30)); pray = Int(n("pray", 7)) }
        prayAt = n("prayAt", 0); prayRep = Int(n("prayRep", 0)); visitAt = n("visitAt", 0); visitRep = Int(n("visitRep", 0))
        steps = Set(d["steps"] as? [String] ?? []); next = n("next", 0); visitOn = n("visitOn", 0); away = d["away"] as? Bool ?? false; made = n("made", 0); t = n("t", 0)
        if id == "me" { pray = Int(n("pray", 1)) }
        if let d = d["defs"] as? [NSNumber], d.count == 3 { defs = d.map(\.intValue) }
        // before there was one setting for everyone, each person had all three: keep the ones that were changed
        own = (d["own"] as? [String]).map(Set.init) ?? Set([every != 7 ? "reach" : "", visit != 30 ? "visit" : "", pray != 7 ? "pray" : ""].filter { !$0.isEmpty })
    }
    var dict: [String: Any] {
        ["name": name, "phone": phone, "about": about, "email": email, "address": address, "birthday": birthday, "work": work, "family": family, "group": group, "met": met,
         "care": care.sorted(), "steps": steps.sorted(), "every": every, "visit": visit, "pray": pray, "own": own.sorted(), "defs": defs, "next": next, "visitOn": visitOn, "prayAt": prayAt, "prayRep": prayRep, "visitAt": visitAt, "visitRep": visitRep, "away": away, "made": made, "t": t]
    }
}
/// A day and time that comes round again: every so many days, or months (30, 90, 180), or a year (365).
struct Repeat: Equatable { let at: Double, every: Int
    static let choices = [1, 2, 7, 14, 30, 90, 365]
    /// The k-th time, counting the first as 0.
    func time(_ k: Int) -> Date? {
        let c = Calendar.current, s = Date(ms: at)
        return every == 365 ? c.date(byAdding: .year, value: k, to: s) : every % 30 == 0 ? c.date(byAdding: .month, value: k * every / 30, to: s) : c.date(byAdding: .day, value: k * every, to: s)
    }
    /// The first time on or after a day.
    func next(_ day: Date) -> Date? {
        let c = Calendar.current, first = c.startOfDay(for: Date(ms: at))
        guard day > first else { return time(0) }
        let days = c.dateComponents([.day], from: first, to: day).day ?? 0
        var k = max(0, days / max(1, every == 365 ? 365 : every % 30 == 0 ? every / 30 * 31 : every) - 1)
        while k < 100_000, let t = time(k) { if c.startOfDay(for: t) >= day { return t }; k += 1 }
        return nil
    }
    /// The time on this day, if it comes round that day.
    func on(_ day: Date) -> Date? { next(day).flatMap { Calendar.current.isDate($0, inSameDayAs: day) ? $0 : nil } }
    /// "Every week, Monday 7:00 pm"
    var words: String {
        let d = Date(ms: at), t = d.formatted(date: .omitted, time: .shortened)
        switch every {
        case 1: return "Every day at \(t)"
        case 2: return "Every 2 days at \(t)"
        case 7, 14: return "\(Every.name(every)), \(d.formatted(.dateTime.weekday(.wide))) \(t)"
        case 365: return "Every year, \(d.formatted(.dateTime.day().month(.wide))) \(t)"
        default: let o = NumberFormatter(); o.numberStyle = .ordinal; return "\(Every.name(every)), on the \(o.string(from: NSNumber(value: Calendar.current.component(.day, from: d))) ?? "") at \(t)"
        }
    }
}
struct Photo { var pid: String, d: String, t = 0.0 }
struct PrayerRequest: Identifiable, Equatable { var id = AppModel.newID(); var pid: String; var text = "", made = Date().timeIntervalSince1970 * 1000, answered = 0.0, how = "", t = 0.0 }
struct LogItem: Identifiable, Equatable { var id = AppModel.newID(); var pid: String; var kind = "note", text = "", at = Date().timeIntervalSince1970 * 1000, t = 0.0
    var wasNext = 0.0, wasVisit = 0.0 }          // days this tick settled, so taking the tick back puts them back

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
        case "s-l-": self = .log(LogItem(id: id, pid: s("pid"), kind: s("kind"), text: s("text"), at: n("at"), t: n("t"), wasNext: n("wasNext"), wasVisit: n("wasVisit")))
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
        case .log(let x): ["pid": x.pid, "kind": x.kind, "text": x.text, "at": x.at, "t": x.t, "wasNext": x.wasNext, "wasVisit": x.wasVisit]
        }
    }
}

/// The three things that come round again: following up, visiting and praying.
enum Duty: String, CaseIterable, Identifiable {
    case reach, visit, pray
    var id: String { rawValue }
    var name: String { switch self { case .reach: "Follow up"; case .visit: "Visit"; case .pray: "Pray" } }
    var icon: String { switch self { case .reach: "phone.fill"; case .visit: "house.fill"; case .pray: "heart.fill" } }
    var done: String { switch self { case .reach: "Followed up"; case .visit: "Visited"; case .pray: "Prayed" } }
    var kind: String { switch self { case .reach: "reached"; case .visit: "visited"; case .pray: "prayed" } }      // what a tick logs
    var at: Int { switch self { case .reach: 0; case .visit: 1; case .pray: 2 } }
    var key: WritableKeyPath<Person, Int> { switch self { case .reach: \.every; case .visit: \.visit; case .pray: \.pray } }
    var choices: [Int] { switch self { case .reach: [1, 3, 7, 14, 30, 60, 90, 0]; case .visit: [7, 14, 30, 60, 90, 180, 0]; case .pray: [1, 2, 3, 7, 14, 30, 0] } }
    func counts(_ l: LogItem) -> Bool { let k = LogKind.of(l.kind); return switch self { case .reach: k.contact; case .visit: k.visit; case .pray: l.kind == "prayed" } }
    /// Passing: this time was let go. It settles what was due, so it comes round again at its next time, and is kept as a log of its own.
    var pass: String { "pass" + rawValue }
    var canPass: Bool { self != .reach }
    var past: String { switch self { case .reach: "Followed up"; case .visit: "Visited"; case .pray: "Prayed" } }
    func on(_ x: Person) -> Bool { self == .pray ? x.isMe || x.care.contains("pray") : x.looked }
}
/// One thing to do for one person, and the day it is due.
struct Job: Identifiable { let x: Person, duty: Duty, due: Date
    var id: String { duty.rawValue + x.id }
    var late: Int { max(0, Calendar.current.dateComponents([.day], from: due, to: Calendar.current.startOfDay(for: Date())).day ?? 0) }
    var lateText: String { let n = late, a = n < 14 ? (n, "day") : n < 60 ? (n / 7, "week") : (n / 30, "month"); return "\(a.0) \(a.1)\(a.0 == 1 ? "" : "s") late" }
}

/// How someone is marked for a service.
enum Attend: String, CaseIterable { case came = "church", absent = "missed", excused = "excused"
    var name: String { switch self { case .came: "Came"; case .absent: "Absent"; case .excused: "Good reason" } }
    var icon: String { switch self { case .came: "checkmark"; case .absent: "xmark"; case .excused: "hand.raised.fill" } }
    static let reasons = ["Went to another church", "Away or travelling", "Sick", "Working", "Other good reason"]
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
    var contact: Bool { ["reached", "called", "messaged", "visited", "met", "study"].contains(id) }
    var visit: Bool { ["visited", "met", "study"].contains(id) }
    static let all = [LogKind(id: "prayed", name: "Prayed", icon: "heart"), LogKind(id: "reached", name: "Followed up", icon: "checkmark.message"), LogKind(id: "called", name: "Called", icon: "phone"), LogKind(id: "messaged", name: "Messaged", icon: "message"),
        LogKind(id: "visited", name: "Visited", icon: "house"), LogKind(id: "met", name: "Met up", icon: "person.2"), LogKind(id: "church", name: "Came to church", icon: "building.columns"), LogKind(id: "missed", name: "Didn’t come to church", icon: "xmark"), LogKind(id: "excused", name: "Good reason, no church", icon: "hand.raised"), LogKind(id: "study", name: "Bible study", icon: "book"),
        LogKind(id: "read", name: "Read the Bible", icon: "book"), LogKind(id: "fasted", name: "Fasted", icon: "sun.horizon"), LogKind(id: "passvisit", name: "Passed a visit", icon: "xmark"), LogKind(id: "passpray", name: "Passed on prayer", icon: "xmark"), LogKind(id: "note", name: "Note", icon: "square.and.pencil")]
    static func of(_ id: String) -> LogKind { all.first { $0.id == id } ?? all[all.count - 1] }
    static func list(me: Bool) -> [LogKind] { all.filter { me ? ["prayed", "read", "fasted", "church", "note"].contains($0.id) : !["read", "fasted", "missed", "excused", "passvisit", "passpray"].contains($0.id) } }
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
    /// So many days on from a moment, as a whole day. 30, 60, 90 and 180 are calendar months, so "every month" keeps its date.
    private func after(_ days: Int, _ ms: Double) -> Date? {
        let c = Calendar.current, d = c.startOfDay(for: Date(ms: ms))
        return days >= 30 && days % 30 == 0 ? c.date(byAdding: .month, value: days / 30, to: d) : c.date(byAdding: .day, value: days, to: d)
    }
    /// How often, in days: their own, or what you set for everyone.
    func often(_ x: Person, _ d: Duty) -> Int { x.isMe ? (d == .pray ? x.pray : 0) : x.own.contains(d.rawValue) ? x[keyPath: d.key] : me.defs[d.at] }
    func last(_ x: Person, _ d: Duty) -> Double? { last(x.id) { d.counts($0) } }
    /// The last time it was done or passed.
    func settled(_ x: Person, _ d: Duty) -> Double? { last(x.id) { d.counts($0) || $0.kind == d.pass } }
    /// Done (true), passed (false) or neither, on one day.
    func state(_ x: Person, _ d: Duty, _ day: Date) -> Bool? {
        let l = (logs[x.id] ?? []).filter { (d.counts($0) || $0.kind == d.pass) && Calendar.current.isDate(Date(ms: $0.at), inSameDayAs: day) }
        return l.isEmpty ? nil : l.contains { d.counts($0) }
    }
    /// Each time it was done or passed, the oldest first: one a day, and done wins.
    func times(_ x: Person, _ d: Duty) -> [Bool] {
        var out: [(day: Date, done: Bool)] = []
        for l in logs[x.id] ?? [] where d.counts(l) || l.kind == d.pass {
            let day = Calendar.current.startOfDay(for: Date(ms: l.at)), done = d.counts(l)
            if let e = out.last, e.day == day { if done { out[out.count - 1].done = true } } else { out.append((day, done)) }
        }
        return out.reversed().map(\.done)
    }
    func today(_ x: Person, _ d: Duty) -> LogItem? { logs[x.id]?.first { d.counts($0) && Calendar.current.isDateInToday(Date(ms: $0.at)) } }
    /// The day it is due: the day you set, or so long after the last time. Someone new is due the day you add them (a visit, within a week).
    func due(_ x: Person, _ d: Duty) -> Date? {
        guard !x.away, !x.isMe || d == .pray else { return nil }
        if d == .reach, x.next > 0 { return after(0, x.next) }
        if d == .visit, x.visitOn > 0 { return after(0, x.visitOn) }
        if let r = x.plan(d), d.on(x) {        // a set day and time: the first one since you last did it
            let c = Calendar.current, from = settled(x, d).flatMap { c.date(byAdding: .day, value: 1, to: c.startOfDay(for: Date(ms: $0))) } ?? .distantPast
            return r.next(from).map { c.startOfDay(for: $0) }
        }
        let n = often(x, d)
        guard n > 0, d.on(x) else { return nil }
        return settled(x, d).map { after(n, $0) } ?? after(d == .visit ? min(7, n) : 0, x.made)
    }
    /// The time of day it is set for, on the day it is due: a planned visit, or a set day and time.
    func clock(_ j: Job) -> Date? { j.duty == .visit && j.x.visitOn > 0 ? Date(ms: j.x.visitOn) : j.x.plan(j.duty)?.on(j.due) }
    /// Everything with a day, the longest wait first.
    var jobs: [Job] { here.flatMap { x in Duty.allCases.compactMap { d in due(x, d).map { Job(x: x, duty: d, due: $0) } } }.sorted { ($0.due, $0.x.name, $0.duty.at) < ($1.due, $1.x.name, $1.duty.at) } }
    /// Who to pray for now, the longest wait first.
    var toPray: [Person] { jobs.filter { $0.duty == .pray && $0.due <= Date() }.map(\.x) }
    /// People marked absent two weeks or more since they last came, the longest first.
    var missing: [Person] { here.map { ($0, church($0).missed) }.filter { $0.1 >= 2 }.sorted { $0.1 > $1.1 }.map(\.0) }

    // MARK: church
    /// Weeks run Monday to Sunday. Only what you mark counts: a week with no mark is left out, and so is a good reason.
    static let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .current; c.firstWeekday = 2; c.minimumDaysInFirstWeek = 1; return c }()
    static func week(_ d: Date) -> Date { cal.dateInterval(of: .weekOfYear, for: d)?.start ?? cal.startOfDay(for: d) }
    static func weeks(_ n: Int) -> [Date] { let w = week(Date()); return (0..<n).reversed().compactMap { cal.date(byAdding: .day, value: -7 * $0, to: w) } }
    /// The last `n` weeks for church. This week joins in when its Sunday comes, or sooner if someone is marked for a service in it.
    func churchWeeks(_ n: Int, now: Date = Date()) -> [Date] {
        let this = Self.week(now), ready = Self.cal.component(.weekday, from: now) == 1 || logs.values.contains { $0.prefix { $0.at >= this.ms }.contains { Attend(rawValue: $0.kind) != nil } }
        return (0..<n).reversed().compactMap { Self.cal.date(byAdding: .day, value: -7 * ($0 + (ready ? 0 : 1)), to: this) }
    }
    struct Church { var weeks: [(week: Date, mark: Attend?)] = []      // the last 24 weeks, oldest first
        var came = 0, absent = 0, excused = 0, missed = 0             // missed = absent weeks since they last came
        var last: Date? = nil
        var of: Int { came + absent }
        var rate: Int? { of == 0 ? nil : Int((Double(came) / Double(of) * 100).rounded()) }
        /// How often, in words.
        var often: String {
            guard of >= 3 else { return came > 0 ? (came == 1 ? "Came once so far" : "Came \(came) times so far") : absent + excused > 0 ? "Hasn’t come yet" : "Not marked yet" }
            let r = Double(came) / Double(of)
            return r == 1 ? "Every week" : r >= 0.8 ? "Nearly every week" : r >= 0.5 ? "Most weeks" : r >= 0.25 ? "Some weeks" : r > 0 ? "Now and then" : "Not lately"
        }
    }
    func church(_ x: Person) -> Church {
        var by: [Date: Attend] = [:], c = Church()
        for l in logs[x.id] ?? [] { if let k = Attend(rawValue: l.kind) {      // two services in a week: coming to one is enough
            let d = Date(ms: l.at), w = Self.week(d), had = by[w]
            if had == nil || k == .came || (k == .excused && had == .absent) { by[w] = k }
            if k == .came { c.last = max(c.last ?? d, d) }
        } }
        for w in churchWeeks(24) { let k = by[w]; c.weeks.append((w, k)); if k == .came { c.came += 1 } else if k == .absent { c.absent += 1 } else if k == .excused { c.excused += 1 } }
        for (_, k) in by.sorted(by: { $0.key > $1.key }) { if k == .came { break }; if k == .absent { c.missed += 1 } }
        return c
    }
    private func marks(_ id: String, _ day: Date) -> [LogItem] { (logs[id] ?? []).filter { Attend(rawValue: $0.kind) != nil && Self.cal.isDate(Date(ms: $0.at), inSameDayAs: day) } }
    func marked(_ id: String, _ day: Date) -> [LogItem] { marks(id, day).sorted { a, _ in a.kind == "church" } }
    func mark(_ id: String, _ day: Date) -> Attend? { marked(id, day).first.flatMap { Attend(rawValue: $0.kind) } }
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
    /// Tick something off for today. It comes round again by itself, counted from today; a day you had set is settled.
    func tick(_ id: String, _ d: Duty, at: Double? = nil) {
        guard let was = flock.person(id) else { return }
        save(LogItem(pid: id, kind: d.kind, at: at ?? now, wasNext: d == .pray ? 0 : was.next, wasVisit: d == .visit ? was.visitOn : 0))
        if d != .pray, case .person(var x)? = shep["s-p-" + id], d == .reach ? x.next > 0 : x.visitOn > 0 { if d == .reach { x.next = 0 } else { x.visitOn = 0 }; save(x) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    /// Take a tick back. If you wrote something in it, the words stay as a note.
    func untick(_ l: LogItem) {
        if l.text.isEmpty { removeDoc("s-l-" + l.id) } else { var n = l; n.kind = "note"; save(n) }
        if case .person(let x)? = shep["s-p-" + l.pid] {
            var y = x
            if y.next == 0 { y.next = l.wasNext }
            if y.visitOn == 0 { y.visitOn = l.wasVisit }
            if y != x { save(y) }
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    /// Log a visit or prayer for a day: done, passed, or nil to take it off.
    func log(_ id: String, _ d: Duty, _ day: Date, _ done: Bool?) {
        let c = Calendar.current
        for l in flock.logs[id] ?? [] where (d.counts(l) || l.kind == d.pass) && c.isDate(Date(ms: l.at), inSameDayAs: day) { untick(l) }
        guard let done, let was = flock.person(id) else { return }
        let today = c.isDateInToday(day), at = today ? now : (c.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day).ms
        if today, done { tick(id, d); return }
        // a visit you had planned is settled too, once its day has come (or now, when you pass it)
        let settles = d == .visit && was.visitOn > 0 && (today || c.startOfDay(for: Date(ms: was.visitOn)) <= c.startOfDay(for: day))
        save(LogItem(pid: id, kind: done ? d.kind : d.pass, at: at, wasVisit: settles ? was.visitOn : 0))
        if settles, var x = flock.person(id), x.visitOn > 0 { x.visitOn = 0; save(x) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    /// Put something off to another day.
    func move(_ id: String, _ d: Duty, days: Int) {
        guard var x = flock.person(id), let day = Calendar.current.date(byAdding: .day, value: days, to: Date()) else { return }
        if d == .visit { let t = x.visitOn > 0 ? Date(ms: x.visitOn) : Date(), c = Calendar.current
            x.visitOn = (c.date(bySettingHour: x.visitOn > 0 ? c.component(.hour, from: t) : 18, minute: x.visitOn > 0 ? c.component(.minute, from: t) : 0, second: 0, of: day) ?? day).ms } else { x.next = day.ms }
        save(x)
    }
    /// How often for one person; nil goes back to what you set for everyone.
    func often(_ id: String, _ d: Duty, _ n: Int?) {
        guard var x = flock.person(id) else { return }
        if let n { x[keyPath: d.key] = n; x.own.insert(d.rawValue) } else { x.own.remove(d.rawValue) }
        if d == .pray { x.prayAt = 0; x.prayRep = 0 } else if d == .visit { x.visitAt = 0; x.visitRep = 0 }
        if !x.isMe, !d.on(x) { x.care.insert(d == .pray ? "pray" : "follow") }
        save(x)
    }
    /// Mark someone for a service: came, absent, or a good reason. nil takes the mark off. Words you wrote yourself are never lost.
    func mark(_ id: String, _ day: Date, _ k: Attend?, why: String = "") {
        let had = flock.marked(id, day), mine = { (t: String) in !t.isEmpty && !Attend.reasons.contains(t) }
        var l = had.first
        for x in had.dropFirst(k == nil ? 0 : 1) { if mine(x.text) { var n = x; n.kind = "note"; save(n) } else { removeDoc("s-l-" + x.id) } }
        if let k {
            if l == nil {
                let noon = Flock.cal.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day, key = "c" + Birthday.make(day).replacingOccurrences(of: "-", with: "") + id
                l = LogItem(id: shep["s-l-" + key] == nil ? key : Self.newID(), pid: id, at: min(noon.ms, now))
            }
            l!.kind = k.rawValue; if !mine(l!.text) { l!.text = why }
            save(l!)
        }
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
    /// Delete one thing at once, with Undo for a few seconds.
    func delete(_ key: String, _ say: String) {
        guard let was = shep[key] else { return }
        withAnimation(.snappy) {
            removeDoc(key)
            undo = Undo(text: say) { [weak self] in
                guard let self else { return }
                var d = was.dict; d["t"] = now; if let x = ShepDoc(key, d) { keepDoc(x) }
            }
        }
    }
    /// Delete a person and everything kept about them.
    func removePerson(_ id: String) { for k in shep.filter({ $0.value.pid == id }).keys { removeDoc(k) }; storePhoto(id) }
    /// Log a prayer for today, or take today's back.
    func togglePrayed(_ id: String) {
        if let x = flock.person(id), let l = flock.today(x, .pray) { untick(l) } else { tick(id, .pray) }
    }
}
