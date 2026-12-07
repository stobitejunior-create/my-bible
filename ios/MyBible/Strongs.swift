// The Strong's page: the original word, how to say it, its part of speech, Strong's definition, Thayer's (Greek) or
// Brown-Driver-Briggs (Hebrew), and how the KJV uses it, by word and by book. Numbers, words, books and verses can be tapped.

import SwiftUI

extension Bible {
    /// id → [part of speech, pronunciation, Strong's origin, [[level, "1.", text]…]], made by ios/make_defs.py. Not in every build.
    static let defs: [String: [Any]] = (load("defs") as? [String: [Any]]) ?? [:]
}

/// Every KJV verse with a Strong's number, and the English word used for it there.
struct Usage: Sendable {
    struct Hit: Sendable, Identifiable { let b: Int, c: Int, v: Int; let words: [String]; var id: Int { b * 1_000_000 + c * 1000 + v } }
    let hits: [Hit]; let words: [(word: String, n: Int)]; let books: [(b: Int, n: Int)]
    static func find(_ id: String) -> Usage {
        let tag = "[\(id)]"; var hits: [Hit] = [], ws: [String: Int] = [:], bs: [Int: Int] = [:]
        for (b, cs) in Bible.text("kjv").enumerated() where Bible.isNT(b) == id.hasPrefix("G") {
            for (c, vs) in cs.enumerated() { for (v, raw) in vs.enumerated() where raw.utf8.count > tag.utf8.count && raw.contains(tag) {
                let w = VerseText.groups(raw).filter { $0.ids.contains(id) }.compactMap { g in
                    g.pieces.map(\.text).joined().lowercased().components(separatedBy: .whitespaces).map { $0.trimmingCharacters(in: .punctuationCharacters.subtracting(CharacterSet(charactersIn: "'’"))) }.last { !$0.isEmpty }
                }
                hits.append(Hit(b: b, c: c, v: v + 1, words: w)); bs[b, default: 0] += 1
                for x in w { ws[x, default: 0] += 1 }
            } }
        }
        return Usage(hits: hits, words: ws.map { ($0.key, $0.value) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }, books: bs.map { ($0.key, $0.value) }.sorted { $0.0 < $1.0 })
    }
}

enum StrongsStop: Hashable { case entry(String), word(String, String), book(String, Int), all(String) }

struct StrongsView: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let word: String; let id: String       // id can be several, with spaces between
    var highlight: (() -> Void)? = nil
    var close: (() -> Void)? = nil         // when it is the Mac's side panel
    let open: (Int, Int, Int?) -> Void
    @State private var path: [StrongsStop] = []
    var body: some View {
        NavigationStack(path: $path) {
            page { 
                Text("“\(word)”").font(.system(size: 17, weight: .medium)).foregroundStyle(p.muted)
                ForEach(Array(id.split(separator: " ").map(String.init).enumerated()), id: \.element) { i, x in
                    if i > 0 { Divider().padding(.vertical, 10) }
                    StrongsEntry(id: x) { path.append($0) }
                }
            }
            .navigationTitle("Strong’s").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let highlight { ToolbarItem(placement: .topBarLeading) { Button(action: highlight) { Image(systemName: "highlighter") }.accessibilityLabel("Highlight this word") } }
                done
            }
            .navigationDestination(for: StrongsStop.self) { s in
                Group {
                    switch s {
                    case .entry(let x): page { StrongsEntry(id: x) { path.append($0) } }.navigationTitle(x)
                    case .word(let x, let w): StrongsVerses(id: x, open: open) { $0.words.contains(w) }.navigationTitle("“\(w)” · \(x)")
                    case .book(let x, let b): StrongsVerses(id: x, open: open) { $0.b == b }.navigationTitle("\(Bible.names[b]) · \(x)")
                    case .all(let x): StrongsVerses(id: x, open: open) { _ in true }.navigationTitle("Every verse · \(x)")
                    }
                }.navigationBarTitleDisplayMode(.inline).toolbar { done }
            }
        }
        .tint(p.accent)
        .environment(\.openURL, OpenURLAction { u in       // the links inside definitions
            let v = u.host() ?? ""
            if u.scheme == "strongs" { path.append(.entry(v.uppercased())) }
            else if u.scheme == "verse" { let a = v.split(separator: ".").compactMap { Int($0.dropFirst()) }; if a.count == 3 { open(a[0], a[1], a[2]) } }
            return .handled
        })
    }
    private var done: some ToolbarContent { ToolbarItem(placement: .confirmationAction) { Button("Done") { if let close { close() } else { dismiss() } } } }
    private func page<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 18, content: c).frame(maxWidth: .infinity, alignment: .leading).padding(22) }.background(GlassBack())
    }
}

struct StrongsEntry: View {
    @Environment(\.palette) private var p
    let id: String; let go: (StrongsStop) -> Void
    @State private var use: Usage? = nil
    @State private var allWords = false
    private var greek: Bool { id.hasPrefix("G") }
    var body: some View {
        let d = Bible.lexicon[id] ?? [], x = Bible.defs[id] ?? []
        let pos = x[safe: 0] as? String ?? "", pron = (d[safe: 2] ?? "").ifEmpty(x[safe: 1] as? String ?? "")
        let lines = (x[safe: 3] as? [[Any]] ?? []).compactMap { l -> Line? in (l[safe: 2] as? String).map { Line(level: l[safe: 0] as? Int ?? 0, mark: l[safe: 1] as? String ?? "", text: $0) } }
        VStack(alignment: .leading, spacing: 20) {
            if d.isEmpty { Text("No dictionary entry for \(id).").foregroundStyle(p.muted) } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(d[0]).font(.system(size: 36, design: .serif)).foregroundStyle(p.ink)
                    Text(d[safe: 1] ?? "").font(.system(size: 19, design: .serif)).foregroundStyle(p.ink)
                }
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 8) {
                    fact("Strong’s number", id)
                    if !pron.isEmpty { fact("Say it", pron, italic: true) }
                    if !pos.isEmpty { fact("Part of speech", pos) }
                    fact("Language", greek ? "Greek" : "Hebrew")
                }
                sect("Strong’s definition") { Text(linked(strongs(d, x[safe: 2] as? String ?? ""))).font(.system(size: 16)).lineSpacing(4) }
                if !lines.isEmpty { sect(greek ? "Thayer’s definition" : "Brown-Driver-Briggs definition") {
                    VStack(alignment: .leading, spacing: 8) { ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if !l.mark.isEmpty { Text(l.mark).foregroundStyle(p.muted).frame(minWidth: 20, alignment: .trailing) }
                            Text(linked(l.text)).lineSpacing(3)
                        }.padding(.leading, CGFloat(l.level) * 24)
                    } }.font(.system(size: 16))
                } }
            }
            if let use {
                if !use.words.isEmpty { sect("In the KJV, by word") {
                    FlowLayout(spacing: 8) {
                        ForEach(use.words.prefix(allWords ? 400 : 24), id: \.word) { w in chip(w.word, w.n) { go(.word(id, w.word)) } }
                        if !allWords && use.words.count > 24 { Button("\(use.words.count - 24) more") { allWords = true }.font(.system(size: 14, weight: .medium)).padding(.vertical, 7).padding(.horizontal, 6) }
                    }
                } }
                if !use.books.isEmpty { sect("In the KJV, by book") { FlowLayout(spacing: 8) { ForEach(use.books, id: \.b) { x in chip(Bible.names[x.b], x.n) { go(.book(id, x.b)) } } } } }
                if use.hits.count > 1 { Button { go(.all(id)) } label: { Text("Show all \(use.hits.count.formatted()) verses") }.buttonStyle(PillStyle(p: p)) }
            } else { HStack(spacing: 8) { ProgressView(); Text("Finding it in the KJV…").font(.system(size: 14)).foregroundStyle(p.muted) } }
        }
        .foregroundStyle(p.ink).textSelection(.enabled)
        .task(id: id) { let id = id; let u = await Task.detached(priority: .userInitiated) { Usage.find(id) }.value; if !Task.isCancelled { use = u } }
    }
    private struct Line { let level: Int, mark: String, text: String }
    private func fact(_ t: String, _ s: String, italic: Bool = false) -> some View {
        GridRow { Text(t).font(.system(size: 14)).foregroundStyle(p.muted); Text(s).font(.system(size: 16)).italic(italic) }
    }
    private func sect<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 9) { Text(t).font(.system(size: 17, weight: .bold)); c() }
    }
    private func chip(_ t: String, _ n: Int, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { (Text(t).foregroundStyle(p.ink) + Text("  \(n.formatted())").foregroundStyle(p.muted)).font(.system(size: 15)).padding(.horizontal, 12).padding(.vertical, 7).background(Capsule().fill(p.ink.opacity(0.06))) }
            .buttonStyle(.plain).hoverEffect(.highlight).accessibilityLabel("\(t), \(n) times")
    }
    /// Where the word comes from, what it means, then how the KJV translates it, as Strong's prints it.
    private func strongs(_ d: [String], _ better: String) -> String {
        let trim = { (s: String) in s.trimmingCharacters(in: CharacterSet(charactersIn: " ;.")) }
        var from = trim(better.ifEmpty(d[safe: 5] ?? "")); if let f = from.first { from = f.uppercased() + from.dropFirst() }
        let kjv = trim((d[safe: 4] ?? "").replacingOccurrences(of: "[idiom] ", with: "").replacingOccurrences(of: "[phrase] ", with: ""))
        return [from, trim(d[safe: 3] ?? "")].filter { !$0.isEmpty }.joined(separator: "; ") + (kjv.isEmpty ? "." : ". KJV: \(kjv).")
    }
    /// Strong's numbers and verses in the text become links.
    private func linked(_ s: String) -> AttributedString {
        let s = s.replacingOccurrences(of: "⟦", with: "").replacingOccurrences(of: "⟧", with: ""), ns = s as NSString
        var out = AttributedString(), at = 0
        for m in Self.links.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let t = ns.substring(with: m.range); var url: String? = nil
            if m.range(at: 1).location != NSNotFound { let k = ns.substring(with: m.range(at: 1)) + String(Int(ns.substring(with: m.range(at: 2))) ?? 0); if Bible.lexicon[k] != nil { url = "strongs://\(k)" } }
            else if let r = Bible.parse(t.replacingOccurrences(of: ".", with: "")), let v = r.2 { url = "verse://b\(r.0).c\(r.1).v\(v)" }
            guard let url else { continue }
            out += AttributedString(ns.substring(with: NSRange(location: at, length: m.range.location - at)))
            var a = AttributedString(t); a.link = URL(string: url); a.foregroundColor = p.accent; out += a
            at = m.range.location + m.range.length
        }
        return out + AttributedString(ns.substring(from: at))
    }
    private static let links = try! NSRegularExpression(pattern: #"\b([HG])(\d{1,5})\b|\b(?:[1-3] ?)?[A-Z][a-z]{1,14}\.? \d{1,3}:\d{1,3}"#)
}

/// The verses that use a word, with that word in bold.
struct StrongsVerses: View {
    @Environment(\.palette) private var p
    let id: String; let open: (Int, Int, Int?) -> Void; let keep: (Usage.Hit) -> Bool
    @State private var hits: [Usage.Hit]? = nil
    var body: some View {
        List {
            if let hits {
                Text("\(hits.count.formatted()) \(hits.count == 1 ? "verse" : "verses") in the KJV").font(.system(size: 13)).foregroundStyle(p.muted).listRowBackground(Color.clear)
                ForEach(hits) { h in
                    Button { open(h.b, h.c, h.v) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Bible.ref(h.b, h.c, h.v)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(p.muted)
                            Text(shown(h)).font(.system(size: 16, design: .serif)).foregroundStyle(p.ink).lineSpacing(3).multilineTextAlignment(.leading)
                        }
                    }.listRowBackground(p.pane)
                }
            } else { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
        }
        .scrollContentBackground(.hidden).background(GlassBack())
        .task { let id = id; let u = await Task.detached(priority: .userInitiated) { Usage.find(id) }.value; hits = u.hits.filter(keep) }
    }
    private func shown(_ h: Usage.Hit) -> AttributedString {
        let raw = Bible.verse("kjv", h.b, h.c, h.v), t = VerseText.shown(raw), ids = VerseText.wordStrongs(raw)
        var out = AttributedString(), at = t.startIndex
        for (k, r) in VerseText.words(t).enumerated() where ids[safe: k]?.contains(id) == true {
            out += AttributedString(String(t[at..<r.lowerBound])); at = r.upperBound
            var a = AttributedString(String(t[r])); a.inlinePresentationIntent = .stronglyEmphasized; a.foregroundColor = p.accent; out += a
        }
        return out + AttributedString(String(t[at...]))
    }
}
