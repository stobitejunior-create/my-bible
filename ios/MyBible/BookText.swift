// Searching inside every book. The Mac reads each book once and keeps just its words, packed small, in a folder called
// "Book search" beside your books in iCloud Drive; the iPhone and iPad search those. Nothing here is ever published.
// The words sit in 32 files, so a new book only changes one of them. Each file: 4 bytes (how long the list is), the list
// {"book key": {s: the book file's size, o/c: where its words are, u: how long they are unpacked, n: each chapter's length,
// t: each chapter's name}}, then the words.

import Foundation
import PDFKit
import Compression

enum BookText {
    /// Letters and numbers only, for finding the same words on the book's page.
    static func bare(_ s: some StringProtocol) -> String { String(decoding: s.utf8.compactMap { $0 > 64 && $0 < 91 ? $0 + 32 : ($0 > 96 && $0 < 123) || ($0 > 47 && $0 < 58) ? $0 : nil }, as: UTF8.self) }

    private static let blocks: Set<String> = ["p", "div", "br", "li", "ul", "ol", "h1", "h2", "h3", "h4", "h5", "h6", "tr", "td", "th", "table", "section", "article", "blockquote", "hr", "img", "dt", "dd", "dl", "pre", "figure", "body"]
    static let names: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "rsquo": "'", "lsquo": "'", "ldquo": "“", "rdquo": "”", "mdash": "—", "ndash": "–", "hellip": "…", "eacute": "é", "egrave": "è", "shy": "", "copy": "©", "bull": "•", "middot": "·", "ensp": " ", "emsp": " ", "thinsp": " "]
    /// A page's words: no tags, one space between words, plain apostrophes.
    static func plain(_ d: Data) -> Data {
        d.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Data in
            let a = raw.bindMemory(to: UInt8.self), n = a.count; var o: [UInt8] = [], i = 0; o.reserveCapacity(n / 2)
            func space() { if let l = o.last, l != 32 { o.append(32) } }
            func put(_ s: String) { for b in s.utf8 { if b == 32 { space() } else { o.append(b) } } }
            while i < n {
                let c = a[i]
                if c == 60 {       // <
                    if i + 3 < n, a[i + 1] == 33, a[i + 2] == 45, a[i + 3] == 45 { i += 4; while i + 2 < n, !(a[i] == 45 && a[i + 1] == 45 && a[i + 2] == 62) { i += 1 }; i += 3; continue }
                    var j = i + 1; let closing = j < n && a[j] == 47; if closing { j += 1 }
                    var t: [UInt8] = []; while j < n, t.count < 12, (a[j] | 32 > 96 && a[j] | 32 < 123) || (a[j] > 47 && a[j] < 58) { t.append(a[j] | (a[j] > 64 ? 32 : 0)); j += 1 }
                    let tag = String(decoding: t, as: UTF8.self)
                    var q: UInt8 = 0; while j < n, q != 0 || a[j] != 62 { if q != 0 { if a[j] == q { q = 0 } } else if a[j] == 34 || (a[j] == 39) { q = a[j] }; j += 1 }
                    let selfClosed = j > 0 && j < n && a[j - 1] == 47
                    i = j + 1
                    if !closing, !selfClosed, tag == "head" || tag == "script" || tag == "style" {
                        let end = Array("</\(tag)".utf8)
                        while i + end.count < n { if a[i] == 60, (0..<end.count).allSatisfy({ (a[i + $0] > 64 && a[i + $0] < 91 ? a[i + $0] + 32 : a[i + $0]) == end[$0] }) { break }; i += 1 }
                    } else if blocks.contains(tag) { space() }
                    continue
                }
                if c == 38 {       // &
                    var j = i + 1; while j < n, j - i < 11, a[j] != 59, a[j] != 32, a[j] != 60 { j += 1 }
                    if j < n, a[j] == 59 {
                        let e = String(decoding: a[(i + 1)..<j], as: UTF8.self)
                        let v: UInt32? = e.hasPrefix("#x") || e.hasPrefix("#X") ? UInt32(e.dropFirst(2), radix: 16) : e.hasPrefix("#") ? UInt32(e.dropFirst()) : nil
                        if let v, let u = Unicode.Scalar(v) { put(v == 160 || (v > 0x1fff && v < 0x200b) ? " " : v == 0x2018 || v == 0x2019 ? "'" : v == 173 ? "" : String(Character(u))); i = j + 1; continue }
                        if let s = names[e] { put(s); i = j + 1; continue }
                    }
                }
                if c <= 32 { space(); i += 1; continue }
                if c == 0xE2, i + 2 < n, a[i + 1] == 0x80 { if a[i + 2] == 0x98 || a[i + 2] == 0x99 { o.append(39); i += 3; continue }; if a[i + 2] < 0x8B { space(); i += 3; continue } }
                if c == 0xC2, i + 1 < n { if a[i + 1] == 0xA0 { space(); i += 2; continue }; if a[i + 1] == 0xAD { i += 2; continue } }
                o.append(c); i += 1
            }
            if o.first == 32 { o.removeFirst() }
            return Data(o)
        }
    }
    /// Every chapter's words (every page's, in a PDF), and the chapters' names.
    static func read(_ b: Book, _ s: any BookSource) -> (text: [Data], names: [String])? {
        if let p = s as? PDFSource {
            guard let d = PDFDocument(data: p.d) else { return nil }
            return ((0..<d.pageCount).map { i in autoreleasepool { plain(Data((d.page(at: i)?.string ?? "").replacingOccurrences(of: "-\n", with: "").replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").utf8)) } }, [])
        }
        return Epub(s).map { read($0) }
    }
    static func read(_ e: Epub) -> (text: [Data], names: [String]) { (e.spine.map { p in autoreleasepool { e.src.data(p).map(plain) ?? Data() } }, e.spine.indices.map { e.title(at: $0) ?? "" }) }
    static func pack(_ d: Data) -> Data? { code(d, COMPRESSION_STREAM_ENCODE, d.count + 4096) }
    static func unpack(_ d: Data, _ size: Int) -> [UInt8] {
        guard size > 0 else { return [] }
        return [UInt8](unsafeUninitializedCapacity: size) { o, n in n = d.withUnsafeBytes { compression_decode_buffer(o.baseAddress!, size, $0.bindMemory(to: UInt8.self).baseAddress!, d.count, nil, COMPRESSION_LZFSE) } }
    }
    private static func code(_ d: Data, _ op: compression_stream_operation, _ room: Int) -> Data? {
        guard !d.isEmpty else { return Data() }
        var o = Data(count: room)
        let n = o.withUnsafeMutableBytes { x in d.withUnsafeBytes { compression_encode_buffer(x.bindMemory(to: UInt8.self).baseAddress!, room, $0.bindMemory(to: UInt8.self).baseAddress!, d.count, nil, COMPRESSION_LZFSE) } }
        return n > 0 ? o.prefix(n) : nil
    }
}

/// What to look for.
enum BookQuery: Equatable, Sendable {
    case words([[UInt8]])             // near each other, in any order
    case phrase([[UInt8]])            // just these words, one after the other
    case verse(names: [[UInt8]], plain: Bool, c: Int, v: Int)       // plain: "John", which must not match inside "1 John"
    /// Words, or a verse such as John 15:5. Words "in quotes" are looked for exactly.
    init?(_ q: String, exact: Bool = false) {
        let q = q.trimmingCharacters(in: .whitespaces), quoted = q.count > 2 && "\"“”".contains(q.first!) && "\"“”".contains(q.last!)
        if let r = Bible.parse(q), let v = r.2, q.contains(":") || q.contains(".") { self = Self.verse(r.0, r.1, v); return }
        let s = q.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "‘", with: "'")
        let w = s.split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == ":") }.map { Array($0.utf8) }
        if exact || quoted { guard (w.map(\.count).max() ?? 0) > 2 || w.count > 1 else { return nil }; self = .phrase(w); return }
        guard (w.map(\.count).max() ?? 0) > 2 else { return nil }
        self = .words(w)
    }
    /// `c` is 0-based.
    static func verse(_ b: Int, _ c: Int, _ v: Int) -> BookQuery {
        let full = Bible.names[b].lowercased(), n = full.first.flatMap { $0.isNumber ? String($0) : nil }, name = n == nil ? full : String(full.dropFirst(2))
        var l = [name] + (short[name] ?? [])
        if name == "psalms" { l.append("psalm") }
        if name.count > 5 { l += [String(name.prefix(3)), String(name.prefix(4))] }
        if let n { let r = ["1": ["1 ", "1", "i ", "first "], "2": ["2 ", "2", "ii ", "second "], "3": ["3 ", "3", "iii ", "third "]][n] ?? []; l = l.flatMap { x in r.map { $0 + x } } }
        return .verse(names: Set(l).sorted { $0.count > $1.count }.map { Array($0.utf8) }, plain: n == nil, c: c + 1, v: v)
    }
    private static let short: [String: [String]] = ["genesis": ["gen", "gn"], "exodus": ["ex", "exod"], "leviticus": ["lev", "lv"], "numbers": ["num", "nu"], "deuteronomy": ["deut", "dt"], "joshua": ["josh", "jos"], "judges": ["judg", "jdg"], "samuel": ["sam", "sa"], "kings": ["kgs", "ki"], "chronicles": ["chron", "chr", "ch"], "nehemiah": ["neh"], "esther": ["est"], "psalms": ["ps", "psa"], "proverbs": ["prov", "pr"], "ecclesiastes": ["eccl", "ecc"], "song of solomon": ["song of songs", "song"], "isaiah": ["isa", "is"], "jeremiah": ["jer"], "lamentations": ["lam"], "ezekiel": ["ezek", "eze"], "daniel": ["dan", "da"], "hosea": ["hos"], "amos": ["am"], "obadiah": ["obad"], "micah": ["mic"], "nahum": ["nah"], "habakkuk": ["hab"], "zephaniah": ["zeph"], "haggai": ["hag"], "zechariah": ["zech", "zec"], "malachi": ["mal"], "matthew": ["matt", "mt"], "mark": ["mk", "mr"], "luke": ["lk", "lu"], "john": ["jn", "jhn", "joh"], "romans": ["rom", "ro"], "corinthians": ["cor", "co"], "galatians": ["gal"], "ephesians": ["eph"], "philippians": ["phil", "php"], "colossians": ["col"], "thessalonians": ["thess", "thes"], "timothy": ["tim", "ti"], "titus": ["tit"], "philemon": ["philem", "phm"], "hebrews": ["heb"], "james": ["jas", "jam"], "peter": ["pet", "pt", "pe"], "revelation": ["rev", "revelations"]]
}
struct BookHit: Identifiable, Sendable { let id: Int, i: Int, name: String, before: String, hit: String, after: String; var part = 0.0
    var landing: Landing { .words(before: String(BookText.bare(before).suffix(40)), hit: BookText.bare(hit), after: String(BookText.bare(after).prefix(40))) } }
struct BookHits: Identifiable, Sendable { let key: String, total: Int, exact: Int, hits: [BookHit], main: Int; var id: String { key }
    /// The first two past the title page and contents.
    var two: [BookHit] { Array((hits.filter { $0.id >= main } + hits.filter { $0.id < main }).prefix(2)) } }

enum BookFinder {
    private static func alnum(_ b: UInt8) -> Bool { (b > 96 && b < 123) || (b > 47 && b < 58) || b > 127 }
    /// Look through one book's words. `ends` is where each chapter ends.
    static func look(_ key: String, _ text: [UInt8], _ lens: [Int], _ names: [String], _ q: BookQuery, most: Int) -> BookHits? {
        // the same length, so a place in one is the same place in the other
        let low = [UInt8](unsafeUninitializedCapacity: text.count) { o, n in text.withUnsafeBufferPointer { t in for i in 0..<t.count { let b = t[i]; o[i] = b &+ ((b &- 65) < 26 ? 32 : 0) } }; n = text.count }
        var found: [(at: Int, len: Int)] = [], early: [(at: Int, len: Int)] = [], total = 0, exact = 0, good = 0       // early: the title page and contents, shown only if there is room
        low.withUnsafeBufferPointer { h in
            let base = h.baseAddress!, n = h.count
            func next(_ w: [UInt8], _ from: Int, _ to: Int) -> Int? {       // the start of a word
                var f = from
                while f < to, let r = w.withUnsafeBufferPointer({ memmem(base + f, to - f, $0.baseAddress!, w.count) }) { let p = UnsafeRawPointer(r) - UnsafeRawPointer(base); if p == 0 || !alnum(base[p - 1]) { return p }; f = p + 1 }
                return nil
            }
            switch q {
            case .words(let ws):
                let main = ws.max { $0.count < $1.count }!, rest = ws.filter { $0 != main }, phrase = Array(ws.joined(separator: [32])), lead = ws.prefix { $0 != main }.reduce(0) { $0 + $1.count + 1 }
                var at = 0, last = -1000
                while let p = next(main, at, n) {
                    at = p + main.count
                    let s = p - lead, whole = !rest.isEmpty && s >= 0 && s + phrase.count <= n && phrase.withUnsafeBufferPointer { memcmp(base + s, $0.baseAddress!, phrase.count) == 0 }
                    if !whole, !rest.isEmpty { let a = max(0, p - 140), z = min(n, p + 160); if !rest.allSatisfy({ next($0, a, z) != nil }) { continue } }
                    if p - last < 90, !whole { continue }
                    total += 1; last = p
                    let word = whole ? (s, phrase.count) : (p, main.count), full = whole || (rest.isEmpty && (at >= n || !alnum(base[at])))
                    var e = word.0 + word.1; while e < n, alnum(base[e]) { e += 1 }
                    if full { exact += 1; if word.0 < n / 25 { early.append((word.0, e - word.0)) } else if found.count < most * 3 { found.insert((word.0, e - word.0), at: min(good, found.count)); good += 1 } } else if found.count < most { found.append((word.0, e - word.0)) }
                }
            case .phrase(let ws):
                var at = 0
                while let p = next(ws[0], at, n) {
                    at = p + ws[0].count; var j = at, ok = j >= n || !alnum(base[j])
                    for w in ws.dropFirst() where ok {       // commas and the like may stand between
                        let from = j; while j < n, !alnum(base[j]), j - from < 6 { j += 1 }
                        ok = j > from && j + w.count <= n && w.withUnsafeBufferPointer { memcmp(base + j, $0.baseAddress!, w.count) == 0 }; j += w.count; ok = ok && (j >= n || !alnum(base[j]))
                    }
                    guard ok else { continue }
                    at = j; total += 1; exact += 1
                    if p < n / 25 { early.append((p, j - p)) } else if found.count < most { found.append((p, j - p)); good += 1 }
                }
            case .verse(let names, let plain, let c, let v):
                let key = Array("\(c):".utf8); var at = 0
                while let p = next(key, at, n) {
                    at = p + key.count
                    // the verses after the colon: 5, 1-8 or 3,5,7
                    var j = at, from = 0, hit = false
                    while j < n { var x = 0, d = 0; while j < n, base[j] == 32, d == 0, from > 0 { j += 1 }; while j < n, base[j] > 47, base[j] < 58, d < 3 { x = x * 10 + Int(base[j] - 48); j += 1; d += 1 }
                        if d == 0 { break }
                        if x == v || (from < 0 && v >= -from && v <= x) { hit = true }
                        if j < n, base[j] == 45 { from = -x; j += 1 } else if j + 2 < n, base[j] == 0xE2, base[j + 1] == 0x80 { from = -x; j += 3 } else if j < n, base[j] == 44 { from = x; j += 1 } else { break } }
                    guard hit else { continue }
                    var e = p; while e > 0, base[e - 1] == 32 || base[e - 1] == 46 { e -= 1 }
                    guard let w = names.first(where: { w in e >= w.count && w.withUnsafeBufferPointer { memcmp(base + e - w.count, $0.baseAddress!, w.count) == 0 } && (e == w.count || !alnum(base[e - w.count - 1])) }) else { continue }
                    let s = e - w.count
                    if plain, s > 1, base[s - 1] == 32 { let b = base[s - 2]; if (b > 48 && b < 52 && (s < 3 || !alnum(base[s - 3]))) || (b == 105 && (s < 3 || !alnum(base[s - 3]) || base[s - 3] == 105)) { continue } }
                    total += 1; exact += 1; while j > at, base[j - 1] == 44 || base[j - 1] == 45 || base[j - 1] == 32 { j -= 1 }
                    if found.count < most { found.append((s, j - s)) }
                }
            }
        }
        guard total > 0 else { return nil }
        found.insert(contentsOf: early.prefix(most), at: good < most ? good : found.count)
        var starts = [0]; for l in lens { starts.append(starts.last! + l) }
        func say(_ a: Int, _ z: Int) -> String { var a = a, z = z; while a < z, text[a] & 0xC0 == 0x80 { a += 1 }; while z > a, z < text.count, text[z] & 0xC0 == 0x80 { z -= 1 }; return String(decoding: text[a..<z], as: UTF8.self) }
        let hits = found.prefix(most).sorted { $0.at < $1.at }.map { f -> BookHit in
            let i = max(0, (starts.firstIndex { $0 > f.at } ?? starts.count) - 1), lo = starts[i], hi = min(text.count, starts[min(i + 1, starts.count - 1)])
            var a = max(lo, f.at - 90), z = min(hi, f.at + f.len + 130)
            while a > lo, a < f.at, text[a - 1] != 32 { a += 1 }; while z < hi, z > f.at + f.len, text[z] != 32 { z -= 1 }
            let end = min(hi, f.at + f.len)
            return BookHit(id: f.at, i: min(i, max(0, lens.count - 1)), name: names[safe: i] ?? "", before: say(a, f.at), hit: say(f.at, end), after: say(end, max(end, z)), part: hi > lo ? Double(f.at - lo) / Double(hi - lo) : 0)
        }
        return BookHits(key: key, total: total, exact: exact, hits: hits, main: text.count / 25)
    }
    /// One open book.
    static func look(_ key: String, _ t: (text: [Data], names: [String]), _ q: BookQuery) -> BookHits? { look(key, t.text.flatMap { [UInt8]($0) }, t.text.map(\.count), t.names, q, most: 400) }
}

/// The packed words of every book.
@MainActor @Observable final class BookIndex {
    static let shared = BookIndex()
    nonisolated static let parts = 32, folder = "Book search"
    struct Entry: Codable, Sendable { var s: Int, o: Int, c: Int, u: Int, n: [Int], t: [String] }
    struct Part: Sendable { let list: [String: Entry], data: Data, from: Int }
    var making: (done: Int, of: Int)?            // the Mac is reading the books
    @ObservationIgnored private var held: [Int: (part: Part, stamp: Date?)] = [:]
    nonisolated static func part(_ key: String) -> Int { Int(key.utf8.reduce(UInt32(7)) { ($0 &* 31) &+ UInt32($1) } % UInt32(parts)) }
    nonisolated private static func file(_ root: URL, _ n: Int) -> URL { root.appendingPathComponent(folder).appendingPathComponent(String(format: "words-%02d.pack", n)) }
    nonisolated private static func stamp(_ u: URL) -> Date? { (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date }
    nonisolated static func load(_ u: URL) -> Part? {
        var out: Part?, err: NSError?
        try? FileManager.default.startDownloadingUbiquitousItem(at: u)
        NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &err) { u in
            guard let d = try? Data(contentsOf: u, options: .mappedIfSafe), d.count > 4 else { return }
            let n = d.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            guard d.count >= 4 + n, let l = try? JSONDecoder().decode([String: Entry].self, from: d.subdata(in: 4..<(4 + n))) else { return }
            out = Part(list: l, data: d, from: 4 + n)
        }
        return out
    }
    /// Is there anything to search yet?
    func exists() -> Bool { guard let r = Shelf.shared.folder else { return false }; return FileManager.default.fileExists(atPath: r.appendingPathComponent(Self.folder).path) }

    /// Look through every book. Books come in as they are found, a file at a time.
    func search(_ q: BookQuery, _ got: @escaping @MainActor ([BookHits], Int) -> Void) async {
        guard let root = Shelf.shared.folder else { return }
        let have = held
        await withTaskGroup(of: (Int, Part?, Date?, [BookHits]).self) { g in
            var n = 0, done = 0
            func add() { guard n < Self.parts else { return }; let k = n; n += 1
                g.addTask(priority: .userInitiated) {
                    let u = Self.file(root, k), st = Self.stamp(u); var p = have[k].flatMap { $0.stamp == st ? $0.part : nil }
                    if p == nil { p = Self.load(u) }
                    guard let p else { return (k, nil, nil, []) }
                    var out: [BookHits] = []
                    for (key, e) in p.list { if Task.isCancelled { break }; guard e.u > 0, p.from + e.o + e.c <= p.data.count else { continue }
                        autoreleasepool { let t = BookText.unpack(p.data.subdata(in: (p.from + e.o)..<(p.from + e.o + e.c)), e.u); if t.count == e.u, let h = BookFinder.look(key, t, e.n, e.t, q, most: 12) { out.append(h) } } }
                    return (k, p, Self.stamp(u), out)
                } }
            for _ in 0..<max(2, ProcessInfo.processInfo.activeProcessorCount - 1) { add() }
            for await r in g { if Task.isCancelled { g.cancelAll(); return }; done += 1; if let p = r.1 { held[r.0] = (p, r.2) }; got(r.3, done); add() }
        }
    }
    /// Everything about one query in one book.
    func all(_ key: String, _ q: BookQuery) async -> BookHits? {
        guard let p = held[Self.part(key)]?.part, let e = p.list[key] else { return nil }
        return await Task.detached(priority: .userInitiated) { BookFinder.look(key, BookText.unpack(p.data.subdata(in: (p.from + e.o)..<(p.from + e.o + e.c)), e.u), e.n, e.t, q, most: 400) }.value
    }

    // MARK: reading the books (the Mac only)
    /// Read whatever isn't in the packed words yet, and take out books that have gone.
    func refresh() async {
        let shelf = Shelf.shared
        guard Mac.on, making == nil, let root = shelf.folder, !shelf.byTitle.isEmpty else { return }
        let books = shelf.toSearch, all = Set(shelf.books.map(\.key)); making = (0, 0); defer { making = nil }
        let plan: [(n: Int, old: Part?, todo: [(Book, Int)], keep: [String])] = await Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: root.appendingPathComponent(Self.folder), withIntermediateDirectories: true)
            let groups = Dictionary(grouping: books, by: { Self.part($0.key) })
            return (0..<Self.parts).compactMap { n in
                let old = Self.file(root, n), p = FileManager.default.fileExists(atPath: old.path) ? Self.load(old) : nil
                let want = (groups[n] ?? []).map { b in (b, b.dir ? 1 : ((try? FileManager.default.attributesOfItem(atPath: root.appendingPathComponent(b.rel).path))?[.size] as? Int) ?? 0) }
                let todo = want.filter { b, s in p?.list[b.key]?.s != s }, keep = (p?.list.keys.filter { k in all.contains(k) && !todo.contains { $0.0.key == k } && want.contains { $0.0.key == k } }) ?? []
                return todo.isEmpty && keep.count == p?.list.count ?? 0 ? nil : (n, p, todo, keep)
            }
        }.value
        let total = plan.reduce(0) { $0 + $1.todo.count }; var done = 0; making = total > 0 ? (0, total) : nil
        for x in plan {
            var fresh: [(String, Entry, Data)] = []
            await withTaskGroup(of: (String, Entry, Data)?.self) { g in
                var it = x.todo.makeIterator()
                func add() { if let (b, s) = it.next() { g.addTask(priority: .utility) {
                    guard let src = await shelf.open(b) else { return nil }        // not here yet: next time
                    guard let t = autoreleasepool(invoking: { BookText.read(b, src) }) else { return (b.key, Entry(s: s, o: 0, c: 0, u: 0, n: [], t: []), Data()) }
                    var joined = Data(); for d in t.text { joined.append(d) }
                    guard let z = BookText.pack(joined) else { return nil }
                    return (b.key, Entry(s: s, o: 0, c: z.count, u: joined.count, n: t.text.map(\.count), t: t.names), z) } } }
                for _ in 0..<4 { add() }
                for await r in g { if let r { fresh.append(r) }; done += 1; making = (done, total); add() }
            }
            let got = fresh
            await Task.detached(priority: .utility) {
                var list: [String: Entry] = [:], body = Data()
                for k in x.keep { if let p = x.old, var e = p.list[k] { let d = p.data.subdata(in: (p.from + e.o)..<(p.from + e.o + e.c)); e.o = body.count; list[k] = e; body.append(d) } }
                for (k, e0, d) in got { var e = e0; e.o = body.count; list[k] = e; body.append(d) }
                guard let j = try? JSONEncoder().encode(list) else { return }
                var out = Data(withUnsafeBytes(of: UInt32(j.count).bigEndian) { Array($0) }); out.append(j); out.append(body)
                var err: NSError?; NSFileCoordinator().coordinate(writingItemAt: Self.file(root, x.n), options: .forReplacing, error: &err) { try? out.write(to: $0, options: .atomic) }
            }.value
            held[x.n] = nil
        }
    }
}
