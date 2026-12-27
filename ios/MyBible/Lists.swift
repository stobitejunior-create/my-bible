// Collections of books. One kind you fill by hand; the other ("smart") has rules and fills itself.
// They are kept with the reading places, as "list:<id>" (a collection) and "in:<id>:<book key>" (a book put in it or taken out),
// each with the time it last changed. So they go to your other devices like places do, and two devices can add books to the
// same collection without losing any. "in:finished:<book key>" is a book you marked as finished, or as not finished. A device on an older version of the app passes them on untouched.

import SwiftUI

struct Rule: Identifiable, Equatable {
    enum Field: String, CaseIterable { case author, title, progress, format, added, opened, marks, here, list }
    var id = UUID()
    var field = Field.author, no = false, value = ""
    var dict: [String: Any] { ["f": field.rawValue, "no": no, "v": value] }
    init(_ field: Field = .author, no: Bool = false, _ value: String? = nil) { self.field = field; self.no = no; self.value = value ?? field.start }
    init?(_ d: [String: Any]) { guard let f = (d["f"] as? String).flatMap(Field.init) else { return nil }; self.init(f, no: d["no"] as? Bool ?? false, d["v"] as? String ?? "") }
    var text: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Filled in enough to be used.
    var ready: Bool { [.author, .title].contains(field) ? !text.isEmpty : true }
}
extension Rule.Field {
    var name: String { switch self { case .author: "Author"; case .title: "Title"; case .progress: "Reading"; case .format: "Kind of file"; case .added: "Added"; case .opened: "Last opened"; case .marks: "Highlights"; case .here: "Downloaded"; case .list: "Collection" } }
    var start: String { switch self { case .progress: "reading"; case .format: "epub"; case .added, .opened: "30"; case .list: "want"; default: "" } }
    /// What the rule says, and its opposite.
    var says: (String, String) { switch self {
        case .author, .title: ("contains", "doesn’t contain"); case .progress, .format: ("is", "is not"); case .added, .opened: ("in the last", "not in the last")
        case .marks: ("has some", "has none"); case .here: ("yes", "no"); case .list: ("is in", "is not in") } }
    var choices: [(String, String)] { switch self {
        case .progress: [("new", "Not started"), ("reading", "Started"), ("finished", "Finished")]; case .format: [("epub", "EPUB"), ("pdf", "PDF")]
        case .added, .opened: [("7", "7 days"), ("30", "30 days"), ("90", "3 months"), ("180", "6 months"), ("365", "year")]; default: [] } }
}

struct BookList: Identifiable, Equatable {
    var id = AppModel.newID(), name = "", smart = false, any = false, rules: [Rule] = [], order = Date().timeIntervalSince1970 * 1000
    var dict: [String: Any] { ["name": name, "smart": smart, "any": any, "rules": rules.map(\.dict), "order": order] }
    init(smart: Bool = false) { self.smart = smart; if smart { rules = [Rule()] } }
    init(id: String, name: String, rules: [Rule] = []) { self.id = id; self.name = name; self.rules = rules; smart = !rules.isEmpty }
    init?(_ id: String, _ d: [String: Any]) {
        guard d["gone"] as? Bool != true, let n = d["name"] as? String else { return nil }
        self.id = id; name = n; smart = d["smart"] as? Bool ?? false; any = d["any"] as? Bool ?? false; order = ShepDoc.num(d["order"])
        rules = (d["rules"] as? [[String: Any]] ?? []).compactMap(Rule.init)
    }
    var icon: String { Self.icons[id] ?? (smart ? "gearshape" : "rectangle.stack") }
    private static let icons = ["want": "arrow.right.circle", "finished": "checkmark.circle", "epub": "book", "pdf": "doc.text", "here": "icloud.and.arrow.down"]
    /// Always there, and can't be changed. Only Want to Read is filled by hand.
    static let ready = [BookList(id: "want", name: "Want to Read"), BookList(id: "finished", name: "Finished", rules: [Rule(.progress, "finished")]), BookList(id: "epub", name: "EPUBs", rules: [Rule(.format, "epub")]),
                        BookList(id: "pdf", name: "PDFs", rules: [Rule(.format, "pdf")]), BookList(id: "here", name: "Downloaded", rules: [Rule(.here)])]
    var fixed: Bool { Self.ready.contains { $0.id == id } }
}

/// Every collection of your own, and what was put in each by hand. Worked out once for each change.
struct Lists {
    var own: [BookList] = [], inside: [String: [(key: String, file: String, t: Double)]] = [:]
    var plans: [Sched] = []       // reading schedules (Schedule.swift), the one read last first
    var ends: [(key: String, file: String, on: Bool, t: Double)] = []       // marked as finished or not finished by hand
    init(_ r: [String: [String: Any]]) {
        for (k, d) in r {
            if k.hasPrefix("list:") { if let l = BookList(String(k.dropFirst(5)), d) { own.append(l) } }
            else if k.hasPrefix("plan:") { let id = String(k.dropFirst(5)), p = r["planat:" + id]; if let s = Sched(id, d, p?["gone"] as? Bool == true ? nil : p) { plans.append(s) } }
            else if k.hasPrefix("in:finished:") { ends.append((String(k.dropFirst(12)), d["fn"] as? String ?? "", d["on"] as? Bool ?? false, ShepDoc.num(d["t"]))) }
            else if k.hasPrefix("in:"), d["on"] as? Bool == true {
                let p = k.split(separator: ":", maxSplits: 2).map(String.init); if p.count == 3 { inside[p[1], default: []].append((p[2], d["fn"] as? String ?? "", ShepDoc.num(d["t"]))) }
            }
        }
        own.sort { ($0.order, $0.id) < ($1.order, $1.id) }
        plans.sort { (max($0.at.t, $0.made), $0.id) > (max($1.at.t, $1.made), $1.id) }
    }
}

extension AppModel {
    func list(_ id: String) -> BookList? { BookList.ready.first { $0.id == id } ?? lists.own.first { $0.id == id } }
    /// The ones you fill by hand.
    var handLists: [BookList] { [BookList.ready[0]] + lists.own.filter { !$0.smart } }
    func note(_ k: String, _ d: [String: Any]) { var d = d; d["t"] = now; rpos[k] = d; put("r-" + k, d); persist(); if k.hasPrefix("plan") { remindReading() }; if k.hasPrefix("hid:") { tellShelf() } }
    func save(_ l: BookList) { note("list:" + l.id, l.dict) }
    func drop(_ l: BookList) { note("list:" + l.id, ["gone": true]) }
    func order(_ l: [BookList]) { for (i, x) in l.enumerated() where x.order != Double(i) { var x = x; x.order = Double(i); save(x) } }
    /// The book on the shelf for a key, also when it has been renamed since.
    func bookNow(_ key: String, _ file: String) -> Book? {
        let s = Shelf.shared
        if let b = s.byKey[key] { return s.front(b) }
        for n in namesNow(file) { for kind in ["book", "pdf"] { if let b = s.byKey[BookFiles.jsHash(BookFiles.normT(n) + "|" + kind)] { return s.front(b) } } }
        return nil
    }
    /// Books put in by hand, by id, and when.
    func inside(_ id: String) -> [String: Double] { (lists.inside[id] ?? []).reduce(into: [:]) { r, x in if let b = bookNow(x.key, x.file) { r[b.id] = max(r[b.id] ?? 0, x.t) } } }
    func isIn(_ b: Book, _ id: String) -> Bool { inside(id)[Shelf.shared.front(b).id] != nil }
    func put(_ b: Book, in id: String, _ on: Bool) {
        let b = Shelf.shared.front(b)
        if on { if !isIn(b, id) { note("in:\(id):\(b.key)", ["on": true, "fn": b.file.precomposedStringWithCanonicalMapping]) } }
        else { for x in lists.inside[id] ?? [] where bookNow(x.key, x.file)?.id == b.id { note("in:\(id):\(x.key)", ["on": false]) } }
    }
    /// Books marked by hand as finished or not finished, by id: the last thing you said about each.
    var ends: [String: (on: Bool, t: Double)] {
        lists.ends.reduce(into: [:]) { r, x in if let b = bookNow(x.key, x.file), x.t >= r[b.id]?.t ?? 0 { r[b.id] = (x.on, x.t) } }
    }
    /// Finished: you marked it, or you read to the end (after any time you marked it as not finished).
    func finished(_ b: Book) -> Bool { finished(b, ends) }
    private func finished(_ b: Book, _ ends: [String: (on: Bool, t: Double)]) -> Bool {
        let s = Shelf.shared, mark = ends[s.front(b).id], d = rpos[s.last(b, self).key]
        if mark?.on == true { return true }
        return (d?["pct"] as? Double ?? 0) > 0.995 && ShepDoc.num(d?["t"]) > mark?.t ?? -1
    }
    func finish(_ b: Book, _ on: Bool) {
        let b = Shelf.shared.front(b)
        note("in:finished:\(b.key)", ["on": on, "fn": b.file.precomposedStringWithCanonicalMapping])
    }
    /// What is in a collection now, by title.
    func books(_ l: BookList) -> [Book] {
        let s = Shelf.shared
        if !l.smart { let i = inside(l.id); return s.byTitle.filter { i[$0.id] != nil } }
        let rules = l.rules.filter(\.ready); if rules.isEmpty { return [] }
        let tests = rules.map(test)
        return s.byTitle.filter { b in l.any ? tests.contains { $0(b) } : tests.allSatisfy { $0(b) } }
    }
    private func test(_ r: Rule) -> (Book) -> Bool {
        let s = Shelf.shared, v = r.text, yes: (Book) -> Bool
        switch r.field {
        case .author: yes = { $0.author.localizedStandardContains(v) }
        case .title: yes = { b in s.copies(b).contains { $0.title.localizedStandardContains(v) } }
        case .progress: let e = ends; yes = { [rpos] b in v == (self.finished(b, e) ? "finished" : rpos[s.last(b, self).key]?["pct"] is Double ? "reading" : "new") }
        case .format: yes = { b in s.copies(b).contains { $0.kind == v } }
        case .added: let from = Date().timeIntervalSince1970 - (Double(v) ?? 30) * 86400; yes = { b in s.copies(b).contains { $0.added > from } }
        case .opened: let from = now - (Double(v) ?? 30) * 86_400_000; yes = { [rpos] b in s.copies(b).contains { ShepDoc.num(rpos[$0.key]?["t"]) > from } }
        case .marks: let ids = Set(hi.values.compactMap { bookNow($0.k, $0.fn)?.id }); yes = { ids.contains($0.id) }
        case .here: let here = s.here; yes = { b in s.copies(b).contains { here.contains($0.id) } }
        case .list: let i = inside(v); yes = { i[$0.id] != nil }
        }
        return r.no ? { !yes($0) } : yes
    }
}
