// Finds the copies of one book: an EPUB and a PDF, a second edition, a French or Chinese translation, a "Mini" edition. The
// Library shows them as one book, by its English copy, and the book's page lets you choose which to read.
// Copies are told by author and name. What a file name can't tell (a translated title, a name written another way) is in
// same.json: for each author, a name in small letters, and the English name it belongs with. The translations there were
// checked by the Bible verses each book quotes.

import Foundation

enum Copies {
    static let tongues = ["english": "English", "french": "French", "spanish": "Spanish", "chinese": "Chinese", "portuguese": "Portuguese", "german": "German", "italian": "Italian", "dutch": "Dutch", "russian": "Russian", "arabic": "Arabic", "swahili": "Swahili", "twi": "Twi", "korean": "Korean"]
    nonisolated(unsafe) static var same: [String: [String: String]] = Bundle.main.url(forResource: "same", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: [String: String]].self, from: $0) } ?? [:]

    /// A name in small letters without marks, accents or a first "the".
    static func plain(_ s: String) -> String {
        let w = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased().replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "")
        var l = w.split { !$0.isLetter && !$0.isNumber }
        if l.count > 1, ["the", "a", "an"].contains(l[0]) { l.removeFirst() }
        return l.joined(separator: " ")
    }
    private static let marks = try! NSRegularExpression(pattern: #"\s*\(([^()]*)\)"#)
    private static let ending = try! NSRegularExpression(pattern: #"[:\s]+((?:expanded|updated|revised|special|anniversary) edition\b.*)$"#, options: .caseInsensitive)
    /// The book's own name, and what its title says about this copy: "(3rd Edition, French)", "(2006)", "Expanded Edition".
    static func split(_ title: String, _ author: String) -> (name: String, notes: [String]) {
        var t = title, notes: [String] = []
        if t.contains("(") {
            for m in marks.matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() {
                guard let all = Range(m.range, in: t), let r = Range(m.range(at: 1), in: t) else { continue }
                let s = String(t[r]), l = plain(s), words = l.split(separator: " ").map(String.init)
                guard l.contains("edition") || l.hasPrefix("by ") || (l.count == 4 && Int(l) != nil) || (!words.isEmpty && words.allSatisfy { tongues[$0] != nil || ["updated", "annotated", "revised", "expanded", "apple", "and"].contains($0) }) else { continue }
                notes += s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }; t.removeSubrange(all)
            }
        }
        if let m = ending.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let all = Range(m.range, in: t), let r = Range(m.range(at: 1), in: t), all.lowerBound > t.startIndex { notes.append(String(t[r].prefix { $0 != " " }) + " edition"); t.removeSubrange(all) }
        if let r = t.range(of: " - ", options: .backwards), !author.isEmpty, plain(String(t[r.upperBound...])).filter({ $0 != " " }) == plain(author).filter({ $0 != " " }) { t = String(t[..<r.lowerBound]) }
        return (t.trimmingCharacters(in: .whitespaces), notes)
    }
    private static func folders(_ b: Book) -> [String] { b.rel.lowercased().split(separator: "/").dropLast().map(String.init) }
    static func tongue(_ b: Book) -> String {
        for f in folders(b) { if let t = tongues[f] { return t } }
        guard b.title.hasSuffix(")") else { return "English" }
        return split(b.title, b.author).notes.lazy.compactMap { tongues[plain($0)] }.first ?? "English"
    }
    /// "3rd edition", "Mini edition", "Annotated"; nothing for an ordinary copy.
    static func edition(_ b: Book) -> String {
        if mini(b) { return "Mini edition" }
        for n in split(b.title, b.author).notes { let l = plain(n)
            if l.contains("edition"), let d = l.first(where: \.isNumber).flatMap({ Int(String($0)) }) { return "\(d)\(d == 1 ? "st" : d == 2 ? "nd" : d == 3 ? "rd" : "th") edition" }
            if tongues[l] == nil, !l.hasPrefix("by "), l != "apple" { return l.prefix(1).uppercased() + l.dropFirst() } }
        return ""
    }
    private static func mini(_ b: Book) -> Bool { folders(b).contains { $0.contains(" mini") } }

    /// The books, each with all its copies, the one to show first: English, the full edition, an EPUB, the latest edition.
    static func together(_ books: [Book]) -> [[Book]] {
        var out: [[Book]] = [], groups: [String: [(sub: String, book: Book)]] = [:]
        // "Judging When Why How" is the same as "Judging: When? Why? How?"
        var cuts: [String: (main: String, sub: String)] = [:]
        for b in books where b.title.contains(": ") { let t = split(b.title, b.author).name; if let c = t.range(of: ": ") { cuts[b.author + "|" + plain(t)] = (plain(String(t[..<c.lowerBound])), plain(String(t[c.upperBound...]))) } }
        for b in books {
            let t = split(b.title, b.author).name, cut = t.range(of: ": "), names = same[b.author], whole = cut == nil ? cuts[b.author + "|" + plain(t)] : nil
            let main = whole?.main ?? plain(cut.map { String(t[..<$0.lowerBound]) } ?? t); if main.isEmpty { out.append([b]); continue }
            let known = names?[plain(t)] ?? names?[main], sub = known != nil || tongue(b) != "English" ? "" : whole?.sub ?? cut.map { plain(String(t[$0.upperBound...])) } ?? ""
            let papers = folders(b).filter { $0 == "old" || $0 == "new" }        // old and new question papers under the same name are different
            groups[([b.author, known ?? main] + papers).joined(separator: "|"), default: []].append((sub, b))
        }
        for g in groups.values {
            // a longer line under the title that starts with the shorter one is the same line, cut short
            let subs = Set(g.map(\.sub)).subtracting([""]), whole = subs.filter { s in !subs.contains { $0 != s && $0.hasPrefix(s) } }
            if whole.count < 2 { out.append(g.map(\.book)) } else { out += Dictionary(grouping: g) { x in x.sub.isEmpty ? "" : whole.first { $0.hasPrefix(x.sub) } ?? x.sub }.values.map { $0.map(\.book) } }
        }
        return out.map { g in
            if g.count < 2 { return g }
            func rank(_ b: Book) -> (String, Int, Int, Int, String) {
                let e = edition(b), t = tongue(b), again = b.title.hasSuffix(" 2") && g.contains { $0.title == b.title.dropLast(2) }       // "Name 2" is a second file of "Name"
                return (t == "English" ? "" : t, (e.hasPrefix("Mini") ? 2 : 0) + (b.kind == "epub" ? 0 : 1), -(e.first?.wholeNumberValue ?? 0), again ? 1 : -b.title.count, b.rel)
            }
            return g.map { ($0, rank($0)) }.sorted { $0.1 < $1.1 }.map(\.0)
        }
    }
    /// The folder a copy is in, to tell two alike ones apart; nothing if it is only the book's own or the author's.
    static func place(_ b: Book) -> String {
        let f = b.rel.split(separator: "/").dropLast().map(String.init), l = f.last ?? "", s = plain(l)
        return f.count < 2 || ["epub", "pdf", "english"].contains(s) || s == plain(b.author) || s.hasPrefix(String(plain(split(b.title, b.author).name).prefix(12))) ? "" : l
    }
    /// The same copies without files that are twins (as big, and called the same): "French · 2nd edition · EPUB".
    static func apart(_ l: [Book]) -> [Book] {
        var seen = Set<String>()
        return l.filter { $0.size == 0 || seen.insert("\($0.size) \($0.kind) \(tongue($0))").inserted }
    }
}

extension Book {
    var tongue: String { Copies.tongue(self) }
    /// What tells this copy from the others: its language and edition if they differ, and EPUB or PDF; with a number when that is still the same.
    func label(_ all: [Book]) -> String { parts(all).joined(separator: " · ") }
    func parts(_ all: [Book]) -> [String] {
        func say(_ b: Book) -> [String] { [many ? b.tongue : "", eds ? Copies.edition(b) : "", b.kind.uppercased()].filter { !$0.isEmpty } }
        let many = Set(all.map(\.tongue)).count > 1, eds = Set(all.map(Copies.edition)).count > 1
        var mine = say(self); let twins = all.filter { say($0) == mine }
        if twins.count > 1, let i = twins.firstIndex(of: self), i > 0 { mine[mine.count - 1] += " \(i + 1)" }
        return mine
    }
}
