// Reading schedules: read from here to here, in the Bible or in a book, and always carry on where you stopped.
// Kept with the reading places (like collections, see Lists.swift): "plan:<id>" is the schedule and "planat:<id>" how far you are.
// They are apart so that changing a schedule on one device can't undo reading done on another.
//
// How far you are is one number, `pos`: chapters from Genesis 1 in the Bible, letters in an EPUB, pages in a PDF. A schedule runs from
// `start` up to, but not including, `end`.

import SwiftUI

/// Somewhere in a book: chapter file (or PDF page) `i`, and how far through it, 0 to 1.
struct BookSpot: Equatable { var i = 0, f = 0.0 }

struct Sched: Identifiable, Equatable {
    enum Pace: String, CaseIterable { case free, daily, by }
    /// Where you will carry on. In the Bible, chapter `i` counted from Genesis 1 = 0 and verse `v`; in a book, `i`, `f` and the letter `o`.
    struct At: Equatable {
        var i = 0, v = 1, f = 0.0, o = 0, name = ""
        var day = "", from = 0.0       // where you were when you started reading on that day
        var t = 0.0
        func same(_ x: At) -> Bool { i == x.i && v == x.v && o == x.o && f == x.f }
    }
    var id = AppModel.newID(), name = "", made = Date().timeIntervalSince1970 * 1000
    var bible = true
    var a = 0, z = 1                  // Bible: the first chapter, and the one after the last
    var key = "", file = "", title = "", author = "", pdf = false
    var lens: [Int] = [], pages = 0   // how long each chapter file is; how many pages a PDF has
    var from = BookSpot(), to = BookSpot(), anchor = "", fromName = "", toName = ""
    var pace = Pace.free, per = 3, by = 0.0
    var at = At()
}

extension Sched {
    init?(_ id: String, _ d: [String: Any], _ p: [String: Any]?) {
        guard d["gone"] as? Bool != true, let kind = d["kind"] as? String else { return nil }
        func n(_ k: String) -> Int { Int(ShepDoc.num(d[k])) }; func s(_ k: String) -> String { d[k] as? String ?? "" }
        self.id = id; name = s("name"); made = ShepDoc.num(d["made"]); bible = kind == "bible"
        a = n("a"); z = max(n("z"), n("a") + 1); key = s("key"); file = s("fn"); title = s("title"); author = s("author"); pdf = kind == "pdf"
        lens = d["lens"] as? [Int] ?? []; pages = n("pages"); from = BookSpot(i: n("i0"), f: ShepDoc.num(d["f0"])); to = BookSpot(i: n("i1"), f: ShepDoc.num(d["f1"]))
        anchor = s("anchor"); fromName = s("from"); toName = s("to"); pace = Pace(rawValue: s("pace")) ?? .free; per = max(1, n("per")); by = ShepDoc.num(d["by"])
        at = first
        if let p { at = At(i: Int(ShepDoc.num(p["i"])), v: max(1, Int(ShepDoc.num(p["v"]))), f: ShepDoc.num(p["f"]), o: Int(ShepDoc.num(p["o"])), name: p["name"] as? String ?? "", day: p["day"] as? String ?? "", from: ShepDoc.num(p["from"]), t: ShepDoc.num(p["t"])) }
    }
    var dict: [String: Any] {
        var d: [String: Any] = ["kind": bible ? "bible" : pdf ? "pdf" : "epub", "name": name, "made": made, "pace": pace.rawValue, "per": per, "by": by]
        if bible { d["a"] = a; d["z"] = z } else {
            for (k, v) in ["key": key, "fn": file, "title": title, "author": author, "anchor": anchor, "from": fromName, "to": toName] { d[k] = v }
            d["lens"] = lens; d["pages"] = pages; d["i0"] = from.i; d["f0"] = from.f; d["i1"] = to.i; d["f1"] = to.f
        }
        return d
    }
    static func dict(_ p: At) -> [String: Any] { ["i": p.i, "v": p.v, "f": p.f, "o": p.o, "name": p.name, "day": p.day, "from": p.from] }

    // MARK: Bible chapters counted from Genesis 1
    static let starts: [Int] = (0..<66).reduce(into: [0]) { $0.append($0.last! + Bible.chapters($1)) }
    static let all = starts[66]
    static func abs(_ b: Int, _ c: Int) -> Int { starts[b] + c }
    static func bc(_ i: Int) -> (b: Int, c: Int) { let i = min(max(0, i), all - 1), b = starts.lastIndex { $0 <= i }!; return (b, i - starts[b]) }
    static func verses(_ i: Int) -> Int { let x = bc(i); return max(1, Bible.loaded("kjv")?[safe: x.b]?[safe: x.c]?.count ?? 30) }
    /// "Genesis 4 to 6", "Matthew to John", from chapter `a` up to `z` (not included).
    static func range(_ a: Int, _ z: Int) -> String {
        let l = max(a, z - 1), x = bc(a), y = bc(l), whole = x.c == 0 && y.c == Bible.chapters(y.b) - 1
        if a == 0 && z >= all { return "The whole Bible" }
        if whole, a == starts[39], z >= all { return "New Testament" }; if whole, a == 0, z == starts[39] { return "Old Testament" }
        if whole { return x.b == y.b ? Bible.names[x.b] : "\(Bible.names[x.b]) to \(Bible.names[y.b])" }
        if x.b == y.b { return a == l ? Bible.ref(x.b, x.c) : "\(Bible.ref(x.b, x.c)) to \(y.c + 1)" }
        return "\(Bible.ref(x.b, x.c)) to \(Bible.ref(y.b, y.c))"
    }

    // MARK: how far
    /// Where it begins.
    var first: At { bible ? At(i: a) : At(i: from.i, f: from.f, name: fromName) }
    private func num(_ s: BookSpot) -> Double {
        if pdf { return Double(s.i) }
        return Double(lens.prefix(s.i).reduce(0, +)) + min(1, max(0, s.f)) * Double(lens[safe: s.i] ?? 0)
    }
    func pos(_ p: At) -> Double {
        guard bible else { return num(BookSpot(i: p.i, f: p.f)) }
        return Double(p.i) + (p.v > 1 ? Double(min(p.v, Self.verses(p.i)) - 1) / Double(Self.verses(p.i)) : 0)
    }
    var start: Double { bible ? Double(a) : num(from) }
    var end: Double { bible ? Double(z) : num(to) }
    var pos: Double { min(max(pos(at), start), end) }
    var size: Double { max(0.001, end - start) }
    var part: Double { min(1, (pos - start) / size) }
    var done: Bool { pos(at) >= end - 0.0001 * size }
    var begun: Bool { at.t > 0 && pos > start }
    func has(_ x: Double) -> Bool { x >= start - 0.0001 && x < end }
    /// The very end: everything is read.
    var last: At { bible ? At(i: z) : At(i: to.i, f: to.f, name: toName) }
    /// Letters on a page, roughly, for saying how many pages there are.
    static let page = 1500.0
    var unit: Double { bible || pdf ? 1 : Self.page }

    // MARK: today
    static func day(_ d: Date = Date()) -> String { let c = Calendar.current.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0) }
    /// Days to read on, today and the last one too.
    func days(_ now: Date = Date()) -> Int {
        let c = Calendar.current; return max(1, (c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: Date(ms: by))).day ?? 0) + 1)
    }
    func late(_ now: Date = Date()) -> Bool { pace == .by && !done && Calendar.current.startOfDay(for: now) > Date(ms: by) }
    /// Where today's reading ends, counted from where you were this morning. Miss a day and it carries on from there; nothing piles up.
    func target(_ now: Date = Date()) -> Double? {
        let f = min(max(at.day == Self.day(now) ? at.from : pos, start), end)
        switch pace {
        case .free: return nil
        case .daily: return min(end, (bible ? (f + 0.5).rounded(.down) : f) + Double(per) * unit)
        case .by: let x = f + (end - f) / Double(days(now)); return min(end, bible || pdf ? max(f.rounded(.down) + 1, (x - 0.001).rounded(.up)) : x)
        }
    }
    func todayDone(_ now: Date = Date()) -> Bool { target(now).map { pos >= $0 - 0.0001 * size } ?? false }
    /// A new place, remembering where the day began.
    func moved(_ p: At, _ now: Date = Date()) -> At {
        var p = p; let d = Self.day(now)
        if at.day == d { p.day = d; p.from = at.from } else { p.day = d; p.from = pos }
        return p
    }
    /// The place after a verse: the next one, or the next chapter.
    static func after(_ i: Int, _ v: Int) -> At { v >= verses(i) ? At(i: i + 1) : At(i: i, v: v + 1) }

    // MARK: in words
    var label: String { bible ? Self.range(a, z) : fromName == toName ? fromName : "\(fromName) to \(toName)" }
    var called: String { name.isEmpty ? (bible ? label : title) : name }
    func say(_ p: At) -> String {
        if bible { if p.i >= Self.all { return "Revelation 22" }; let x = Self.bc(p.i); return Bible.ref(x.b, x.c, p.v > 1 ? p.v : nil) }
        return pdf ? "Page \(p.i + 1)" : p.name
    }
    /// Pages left between two places in a book.
    func sheets(_ x: Double, per: Double? = nil) -> Int { max(1, Int((x / (pdf ? 1 : per ?? Self.page) - 0.05).rounded(.up))) }
    /// "Today: Genesis 4 to 6"
    func today(_ now: Date = Date(), per: Double? = nil) -> String? {
        if done { return "Finished" }
        guard let t = target(now) else { return nil }
        if todayDone(now) { return "Done for today" }
        if bible { return "Today: " + Self.range(Int(pos), max(Int(pos) + 1, Int(t.rounded(.up)))) }
        let n = sheets(t - pos, per: per)
        return pdf ? "Today: up to page \(Int(t.rounded(.up)))" : "Today: about \(n) \(n == 1 ? "page" : "pages")"
    }
    /// Today's share is done or, if you read whenever you like or are past the date, you have read today.
    func readToday(_ now: Date = Date()) -> Bool { done || todayDone(now) || ((pace == .free || late(now)) && at.day == Self.day(now) && pos > at.from) }
    /// What a reminder on that day says: "Genesis 4 to 6", "Morning reading: Genesis 4 to 6", "The Holy Spirit: about 10 pages".
    func nudge(_ now: Date) -> String {
        var s = late(now) ? "" : (today(now) ?? "").replacingOccurrences(of: "Today: ", with: "")
        if s.isEmpty { let here = say(at); s = here.isEmpty ? (begun ? "carry on" : "start") : (begun ? "carry on from " : "start at ") + here }
        return bible && name.isEmpty ? s.capitalizedFirst : called + ": " + s
    }
    /// What the pace comes to: when it will be finished, or how much that is a day.
    func outlook(_ now: Date = Date()) -> String {
        let left = max(0, end - pos), what = bible ? "chapter" : "page"
        func many(_ n: Int) -> String { "\(n.formatted()) \(what)\(n == 1 ? "" : "s")" }
        let n = max(1, Int((left / unit - 0.001).rounded(.up)))
        switch pace {
        case .free: return "\(bible || pdf ? "" : "About ")\(many(n)). Read as much as you like, whenever you like."
        case .daily: let d = Int((Double(n) / Double(per)).rounded(.up)); return "\(bible || pdf ? "" : "About ")\(many(n)). Finished by \(Calendar.current.date(byAdding: .day, value: max(0, d - 1), to: now)!.formatted(.dateTime.day().month(.wide).year()))."
        case .by: let d = days(now); return "\(bible || pdf ? "" : "About ")\(many(n)): \(n % d == 0 ? "" : "up to ")\(many(Int((Double(n) / Double(d)).rounded(.up)))) a day."
        }
    }
}

// MARK: keeping them
extension AppModel {
    var plans: [Sched] { lists.plans }
    func plan(_ id: String?) -> Sched? { id.flatMap { i in lists.plans.first { $0.id == i } } }
    /// The one being read on the Bible page.
    var planNow: Sched? { plan(planOn) }
    /// The Bible page is at the schedule's own place. Not after you go off to look something up, or read further on another device.
    var planFollowed: Bool { planFollow && planNow?.at.same(planMine) == true }

    func save(_ s: Sched) {
        let old = plan(s.id); note("plan:" + s.id, s.dict)
        // a new one, or its range no longer holds your place
        if old == nil || !(s.pos(s.at) >= s.start - 0.001 && s.pos(s.at) <= s.end + 0.001) || old?.key != s.key || old?.bible != s.bible { put(s, at: old == nil ? s.at : s.first, fresh: true) }
    }
    func drop(_ s: Sched) { if planOn == s.id { planOn = nil }; note("plan:" + s.id, ["gone": true]); note("planat:" + s.id, ["gone": true]) }
    func restart(_ s: Sched) { put(s, at: s.first, fresh: true); if planOn == s.id { planFollow = false } }
    private func put(_ s: Sched, at p: Sched.At, fresh: Bool = false) {
        var p = p; if fresh { p.day = ""; p.from = 0 } else { p = s.moved(p) }
        note("planat:" + s.id, Sched.dict(p))
    }
    /// Note where you are. Gives back something worth saying: today's reading is done, or all of it.
    @discardableResult func reached(_ id: String, _ p: Sched.At) -> String? {
        guard let s = plan(id), !p.same(s.at) || s.at.t == 0 else { return nil }
        let was = s.todayDone(); var p = p
        if s.pos(p) >= s.end - 0.0001 * s.size { p = s.last }       // no further than the end
        put(s, at: p); if planOn == id { planMine = p }
        guard let n = plan(id) else { return nil }
        if n.done { return s.done ? nil : "You’ve finished \(n.called)" }
        return n.todayDone() && !was ? "That’s today’s reading done" : nil
    }

    // MARK: opening
    /// Carry on with a schedule.
    @MainActor func openPlan(_ s: Sched) {
        let s = s.done ? { restart(s); return plan(s.id) ?? s }() : s
        closeAll += 1
        if s.bible { tab = .bible; planOn = s.id; planFollow = true; planMine = s.at; planGo = s.at; return }
        guard let b = bookNow(s.key, s.file) else { return }
        let copy = Shelf.shared.byKey[s.key] ?? Shelf.shared.copies(b).first { ($0.kind == "pdf") == s.pdf } ?? b
        planBook = s.id
        Task { @MainActor in try? await Task.sleep(for: .milliseconds(600)); tab = .library; libRead = copy }
    }
    /// The schedule a book is being read for, when you open it from the Library: one whose place is the book's own place.
    func planFor(_ b: Book) -> Sched? {
        guard let d = rpos[b.key], let i = d["i"] as? Int else { return nil }
        return plans.first { s in !s.bible && !s.done && s.key == b.key && s.at.i == i && (s.pdf || Swift.abs(s.at.o - (d["o"] as? Int ?? 0)) < 2500) }
    }
    /// Bible schedules that a chapter belongs to, the one read last first.
    func plansHere(_ b: Int, _ c: Int) -> [Sched] { let i = Sched.abs(b, c); return plans.filter { $0.bible && i >= $0.a && i < $0.z }.sorted { ($0.id == planOn ? 1 : 0, $0.at.t) > ($1.id == planOn ? 1 : 0, $1.at.t) } }
}

// MARK: the parts of a book
/// A chapter to start from or stop at.
struct BookPart: Identifiable, Equatable, Sendable { let id: Int, name: String, i: Int, f: Double, anchor: String }
struct BookParts: Sendable {
    var parts: [BookPart] = [], lens: [Int] = [], pages = 0
    /// The chapters in the order they come, each with exactly where it begins: many books keep several in one file.
    static func read(_ b: Book, _ s: any BookSource) -> BookParts? {
        if s is PDFSource { return BookText.read(b, s).map { BookParts(pages: $0.text.count) } }
        guard let e = Epub(s) else { return nil }
        let data = e.spine.map { e.src.data($0) ?? Data() }, lens = data.map { d in autoreleasepool { BookText.plain(d).count } }
        var l: [(i: Int, f: Double, name: String, anchor: String)] = []
        for t in e.toc where !t.title.isEmpty {
            guard let i = e.spineIndex(t.href) else { continue }
            let a = t.href.contains("#") ? t.href.components(separatedBy: "#").last ?? "" : ""; var f = 0.0
            if !a.isEmpty, lens[i] > 0, let r = ["id=\"\(a)\"", "id='\(a)'", "name=\"\(a)\""].lazy.compactMap({ data[i].range(of: Data($0.utf8)) }).first {
                let head = data[i][..<r.lowerBound], cut = head.lastIndex(of: 60) ?? head.endIndex       // up to the tag it is in
                f = Double(BookText.plain(Data(head[..<cut])).count) / Double(lens[i])
            }
            l.append((i, f < 0.0005 ? 0 : f, t.title, f < 0.0005 ? "" : a))
        }
        l = l.enumerated().sorted { ($0.element.i, $0.element.f, $0.offset) < ($1.element.i, $1.element.f, $1.offset) }.map(\.element)
        var out: [BookPart] = []
        for x in l { if let p = out.last, p.i == x.i, Swift.abs(p.f - x.f) < 0.0005 { continue }; out.append(BookPart(id: out.count, name: x.name, i: x.i, f: x.f, anchor: x.anchor)) }
        if out.isEmpty { out = lens.indices.filter { lens[$0] > 0 }.enumerated().map { BookPart(id: $0.offset, name: "Part \($0.offset + 1)", i: $0.element, f: 0, anchor: "") } }
        return BookParts(parts: out, lens: lens)
    }
    /// Where part `k` ends: where the next one begins, or the end of the book.
    func end(_ k: Int) -> BookSpot { parts[safe: k + 1].map { BookSpot(i: $0.i, f: $0.f) } ?? BookSpot(i: max(0, lens.count - 1), f: 1) }
}
