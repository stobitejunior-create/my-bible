// What the verse page shows beside the verse, found away from the screen's own work so nothing waits for it. Started
// once a chapter has been open a moment, so it is ready before you swipe up.

import Foundation

extension Bible {
    /// One chapter of a version, without reading in the whole Bible when it isn't in use.
    static func peek(_ v: String, _ b: Int, _ c: Int) -> [String] {
        if let t = loaded(v) { return t[safe: b]?[safe: c] ?? [] }
        guard let d = raw(v) else { return [] }
        // walk the brackets to book b, chapter c ([book][chapter][verse]), stepping over the text in quotes
        let r: Range<Int>? = d.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            var depth = 0, book = 0, ch = 0, i = 0, from = -1; let n = p.count
            while i < n {
                switch p[i] {
                case 34: i += 1; while i < n, p[i] != 34 { i += p[i] == 92 ? 2 : 1 }
                case 91: depth += 1; if depth == 3, book == b, ch == c { from = i }
                case 93:
                    if depth == 3, from >= 0 { return from..<(i + 1) }
                    depth -= 1; if depth == 1, book == b { return nil }
                case 44: if depth == 1 { book += 1; ch = 0 } else if depth == 2 { ch += 1 }
                default: break
                }
                i += 1
            }
            return nil
        }
        return r.flatMap { (try? JSONSerialization.jsonObject(with: d.subdata(in: $0))) as? [String] } ?? []
    }
}

struct Extras {
    struct Other: Identifiable { let id: String, abbr: String, text: String }
    struct XRef { let b: Int, c: Int, v: Int, label: String, text: String }
    var words: [(word: String, ids: [String])] = [], others: [Other] = [], xrefs: [XRef] = []

    struct Key: Hashable { let ver: String, b: Int, c: Int, v: Int }
    private struct Chapter: Hashable { let b: Int, c: Int }
    @MainActor private static var ready: [Key: Extras] = [:]
    @MainActor private static var chapter: (key: Chapter, task: Task<[String: [String]], Never>)?
    @MainActor static func now(_ k: Key) -> Extras? { ready[k] }

    /// Fetch the chapter in every version, two at a time so the screen never has to share the processor with it.
    @discardableResult @MainActor static func warm(_ b: Int, _ c: Int) -> Task<[String: [String]], Never> {
        let key = Chapter(b: b, c: c)
        if let h = chapter, h.key == key { return h.task }
        let t = Task.detached(priority: .utility) {
            await withTaskGroup(of: (String, [String]).self) { g in
                var left = Bible.versions[...], out: [String: [String]] = [:]
                func next() { if let v = left.popFirst() { g.addTask { (v.id, Bible.peek(v.id, b, c)) } } }
                next(); next()
                for await (id, t) in g { out[id] = t; next() }
                return out
            }
        }
        chapter = (key, t); return t
    }
    @discardableResult @MainActor static func get(_ k: Key) async -> Extras {
        if let x = ready[k] { return x }
        let all = warm(k.b, k.c)
        let x = await Task.detached(priority: .userInitiated) {
            async let xr = refs(k)
            let t = await all.value, at = { (id: String) in t[id]?[safe: k.v - 1] ?? "" }
            var x = Extras()
            x.words = VerseText.strongsWords(at(Bible.version(k.ver).strongs ? k.ver : "kjv"))
            x.others = Bible.versions.filter { $0.id != k.ver }.compactMap { let s = VerseText.plain(at($0.id)); return s.isEmpty ? nil : Other(id: $0.id, abbr: $0.abbr, text: s) }
            x.xrefs = await xr
            return x
        }.value
        if ready.count > 40 { ready = [:] }
        ready[k] = x; return x
    }
    private static func refs(_ k: Key) async -> [XRef] {
        (Bible.xrefs[safe: k.b]?[safe: k.c]?[safe: k.v - 1] ?? "").split(separator: " ").compactMap { t in
            let g = t.split(separator: "-"), a = (g.first ?? "").split(separator: ".").compactMap { Int($0) }
            guard a.count == 3, a[0] < 66 else { return nil }
            var label = "\(Bible.names[a[0]]) \(a[1]):\(a[2])"
            if g.count > 1 { let e = g[1].split(separator: ".").compactMap { Int($0) }; label += e.count == 2 ? "–\(e[0]):\(e[1])" : "–\(e.first ?? 0)" }
            var text = VerseText.plain(Bible.verse(k.ver, a[0], a[1] - 1, a[2]))
            if text.count > 130 { text = String(text.prefix(127)) + "…" }
            return XRef(b: a[0], c: a[1] - 1, v: a[2], label: label, text: text)
        }
    }
}
