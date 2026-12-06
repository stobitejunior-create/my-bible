// "More" on a verse: highlight the verse or just some words, note, bookmark, copy, image, listen, Strong's for each
// word, the verse in the other versions, and cross references.

import SwiftUI

struct VerseSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let verse: Int
    let open: (Int, Int, Int?) -> Void
    let strongs: (String, String) -> Void
    var image: (String, String) -> Void = { _, _ in }
    var listen: (Int) -> Void = { _ in }
    @State private var note = ""
    @State private var picked: Set<Int> = []     // words picked for a word highlight
    @State private var allVersions = false
    @State private var saved = false
    @State private var noteTask: Task<Void, Never>?
    @State private var copied = false

    var body: some View {
        let b = m.book, c = m.chapter, raw = Bible.verse(m.version, b, c, verse), mk = m.mark(b, c, verse)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(VerseText.plain(raw)).font(Fonts.font(m.font, 18)).foregroundStyle(p.ink).lineSpacing(5).padding(.bottom, 6)

                    label("Highlight")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 10) {
                        ForEach(Highlights.all) { h in
                            Button { m.setMark(b, c + 1, verse, color: mk?.color == h.id ? "" : h.id) } label: {
                                Circle().fill(h.swatch).frame(width: 30, height: 30).overlay(Circle().stroke(p.accent, lineWidth: mk?.color == h.id ? 2.5 : 0).padding(-4))
                            }.accessibilityLabel(h.name)
                        }
                        Button { m.setMark(b, c + 1, verse, color: "") } label: {
                            Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(p.muted).frame(width: 30, height: 30).background(Circle().fill(p.ink.opacity(0.07)))
                        }.accessibilityLabel("No highlight")
                    }

                    wordsSection(raw: raw, mk: mk, b: b, c: c)

                    label("Note")
                    TextEditor(text: $note)
                        .font(.system(size: 16)).scrollContentBackground(.hidden).frame(minHeight: 100)
                        .padding(8).background(RoundedRectangle(cornerRadius: 10).fill(p.card)).overlay(RoundedRectangle(cornerRadius: 10).stroke(p.line, lineWidth: 0.5))
                        .onChange(of: note) { _, v in
                            saved = false; noteTask?.cancel()
                            noteTask = Task { try? await Task.sleep(for: .milliseconds(600)); if !Task.isCancelled { m.setMark(b, c + 1, verse, note: v); saved = true } }
                        }
                    Text(saved ? "Saved" : " ").font(.system(size: 11.5)).foregroundStyle(p.faint).padding(.top, 4)

                    HStack(spacing: 8) {
                        Button { m.toggleBookmark(b, c + 1, verse) } label: { Label(m.isBookmarked(b, c + 1, verse) ? "Bookmarked" : "Bookmark", systemImage: m.isBookmarked(b, c + 1, verse) ? "bookmark.fill" : "bookmark") }
                        Button { UIPasteboard.general.string = "“\(VerseText.plain(raw))” \(Bible.ref(b, c, verse)) (\(m.ver.abbr))"; copied = true } label: { Label(copied ? "Copied" : "Copy", systemImage: "doc.on.doc") }
                        ShareLink(item: "“\(VerseText.plain(raw))” \(Bible.ref(b, c, verse)) (\(m.ver.abbr))") { Label("Share", systemImage: "square.and.arrow.up") }
                    }
                    .buttonStyle(PillStyle(p: p)).labelStyle(.titleAndIcon).padding(.top, 8)
                    HStack(spacing: 8) {
                        Button { image(VerseText.plain(raw), "\(Bible.ref(b, c, verse)) \(m.ver.abbr)") } label: { Label("Image", systemImage: "photo") }
                        Button { listen(verse) } label: { Label("Listen from here", systemImage: "headphones") }
                    }
                    .buttonStyle(PillStyle(p: p)).labelStyle(.titleAndIcon).padding(.top, 8)

                    let words = Bible.version(m.version).strongs ? VerseText.strongsWords(raw) : (Bible.version("kjv").strongs ? VerseText.strongsWords(Bible.verse("kjv", b, c, verse)) : [])
                    if !words.isEmpty {
                        label(m.ver.strongs ? "Strong’s" : "Strong’s (KJV)")
                        FlowLayout(spacing: 6) {
                            ForEach(Array(words.enumerated()), id: \.offset) { _, w in
                                Button { strongs(w.word, w.ids[0]) } label: {
                                    Text(w.word).font(Fonts.font(m.font, 15)).foregroundStyle(p.ink).padding(.horizontal, 11).padding(.vertical, 5)
                                        .background(Capsule().fill(p.card)).overlay(Capsule().stroke(p.line, lineWidth: 0.5))
                                }
                            }
                        }
                    }

                    label("Other versions")
                    let others = Bible.versions.filter { $0.id != m.version && !Bible.verse($0.id, b, c, verse).isEmpty }
                    ForEach(allVersions ? others : Array(others.prefix(4))) { v in
                        let t = VerseText.plain(Bible.verse(v.id, b, c, verse))
                        if !t.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(v.abbr).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(p.accent)
                                Text(t).font(Fonts.font(m.font, 15)).foregroundStyle(p.muted).lineSpacing(3)
                            }.padding(.vertical, 6)
                        }
                    }
                    if others.count > 4 {
                        Button { withAnimation { allVersions.toggle() } } label: { Text(allVersions ? "Show fewer" : "Show all \(others.count) versions").font(.system(size: 14, weight: .medium)) }.padding(.top, 4)
                    }

                    let xr = xrefs(b, c, verse)
                    label("Cross references")
                    if xr.isEmpty { Text("No cross references for this verse.").font(.system(size: 13)).foregroundStyle(p.muted) }
                    ForEach(Array(xr.enumerated()), id: \.offset) { _, x in
                        Button { open(x.b, x.c, x.v) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(x.label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(p.accent)
                                Text(x.text).font(.system(size: 13)).foregroundStyle(p.muted).lineLimit(3).multilineTextAlignment(.leading)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 7)
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 40)
            }
            .background(p.side)
            .navigationTitle(Bible.ref(b, c, verse)).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { note = mk?.note ?? "" }
        }
        .tint(p.accent)
    }
    // MARK: word highlights
    @ViewBuilder private func wordsSection(raw: String, mk: Mark?, b: Int, c: Int) -> some View {
        let text = VerseText.shown(raw)
        let words = VerseText.words(text)
        let marked = wordColors(text, words, mk?.words ?? [])
        label("Highlight words")
        Text(picked.isEmpty ? "Tap the words you want, then a colour." : "\(picked.count) \(picked.count == 1 ? "word" : "words") picked").font(.system(size: 12.5)).foregroundStyle(p.faint).padding(.bottom, 8)
        FlowLayout(spacing: 4) {
            ForEach(words.indices, id: \.self) { i in
                Button { if picked.contains(i) { picked.remove(i) } else { picked.insert(i) } } label: {
                    Text(text[words[i]]).font(Fonts.font(m.font, 17)).foregroundStyle(p.ink).padding(.horizontal, 4).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(marked[i].flatMap { Highlights.of($0)?.fill(p) } ?? .clear))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(p.accent, lineWidth: picked.contains(i) ? 1.5 : 0))
                }.buttonStyle(.plain)
            }
        }
        if !picked.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Highlights.all) { h in
                        Button { setWords(text, words, mk, color: h.id, b: b, c: c) } label: { Circle().fill(h.swatch).frame(width: 30, height: 30) }.accessibilityLabel(h.name)
                    }
                    Button { setWords(text, words, mk, color: "", b: b, c: c) } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(p.muted).frame(width: 30, height: 30).background(Circle().fill(p.ink.opacity(0.07)))
                    }.accessibilityLabel("Take the highlight off these words")
                }.padding(.vertical, 8)
            }
        } else if !(mk?.words ?? []).isEmpty {
            Button("Clear word highlights") { m.setMark(b, c + 1, verse, words: []) }.font(.system(size: 13.5)).padding(.top, 8)
        }
    }
    /// The colour on each word of the verse.
    private func wordColors(_ text: String, _ words: [Range<String.Index>], _ marks: [WordMark]) -> [String?] {
        var out = [String?](repeating: nil, count: words.count)
        for w in marks { if let r = VerseText.find(text, w.q, w.i) { for (i, x) in words.enumerated() where x.overlaps(r) { out[i] = w.c } } }
        return out
    }
    /// Colour the picked words (each unbroken run becomes one highlight), or take the colour off them.
    private func setWords(_ text: String, _ words: [Range<String.Index>], _ mk: Mark?, color: String, b: Int, c: Int) {
        // what's on each word now, with the picked ones changed
        var cols = wordColors(text, words, mk?.words ?? [])
        for i in picked { cols[i] = color.isEmpty ? nil : color }
        // rebuild the list from runs of the same colour
        var out: [WordMark] = [], i = 0
        while i < cols.count {
            guard let col = cols[i] else { i += 1; continue }
            var j = i; while j + 1 < cols.count, cols[j + 1] == col { j += 1 }
            let r = words[i].lowerBound..<words[j].upperBound
            let q = String(text[r])
            var n = 0, from = text.startIndex
            while let f = text.range(of: q, range: from..<text.endIndex), f.lowerBound < r.lowerBound { n += 1; from = f.upperBound }
            out.append(WordMark(q: q, i: n, c: col))
            i = j + 1
        }
        m.setMark(b, c + 1, verse, words: out)
        picked = []
    }

    private func label(_ s: String) -> some View { Text(s).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.muted).padding(.top, 20).padding(.bottom, 8) }

    struct XRef { let b: Int; let c: Int; let v: Int; let label: String; let text: String }
    private func xrefs(_ b: Int, _ c: Int, _ v: Int) -> [XRef] {
        let list = Bible.xrefs[safe: b]?[safe: c]?[safe: v - 1] ?? ""
        return list.split(separator: " ").compactMap { t in
            let g = String(t).split(separator: "-")
            let a = g[0].split(separator: ".").compactMap { Int($0) }
            guard a.count == 3, a[0] < 66 else { return nil }
            var label = "\(Bible.names[a[0]]) \(a[1]):\(a[2])"
            if g.count > 1 { let e = g[1].split(separator: ".").compactMap { Int($0) }; label += e.count == 2 ? "–\(e[0]):\(e[1])" : "–\(e.first ?? 0)" }
            var text = VerseText.plain(Bible.verse(m.version, a[0], a[1] - 1, a[2]))
            if text.count > 130 { text = String(text.prefix(127)) + "…" }
            return XRef(b: a[0], c: a[1] - 1, v: a[2], label: label, text: text)
        }
    }
}

/// A Strong's dictionary entry.
struct StrongsView: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let word: String; let id: String
    var body: some View {
        let d = Bible.lexicon[id] ?? []
        let hebrew = id.hasPrefix("H")
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("“\(word)”").font(.system(size: 14)).foregroundStyle(p.muted)
                    Text("\(hebrew ? "Hebrew" : "Greek") \(id.dropFirst())").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.accent)
                    if d.isEmpty { Text("No dictionary entry for this number.").foregroundStyle(p.muted) } else {
                        Text(d[0]).font(.system(size: 30, design: .serif)).foregroundStyle(p.ink)
                        Text(d[1] + (d[2].isEmpty ? "" : "  (\(d[2]))")).font(.system(size: 16, design: .serif).italic()).foregroundStyle(p.ink)
                        if d.count > 3, !d[3].isEmpty { Text(d[3]).font(.system(size: 16)).foregroundStyle(p.ink).lineSpacing(3) }
                        if d.count > 4, !d[4].isEmpty { sect("Translated in the KJV as", d[4]) }
                        if d.count > 5, !d[5].isEmpty { sect("Origin", d[5]) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            }
            .background(p.side)
            .navigationTitle("Strong’s").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(p.accent)
    }
    private func sect(_ t: String, _ s: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.muted)
            Text(s).font(.system(size: 15)).foregroundStyle(p.ink)
        }.padding(.top, 8)
    }
}

/// Wraps its children onto new lines, like words in a paragraph.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? .infinity; var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews { let sz = s.sizeThatFits(.unspecified); if x > 0 && x + sz.width > w { y += row + spacing; x = 0; row = 0 }; x += sz.width + spacing; row = max(row, sz.height); maxX = max(maxX, x) }
        return CGSize(width: min(maxX, w), height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews { let sz = s.sizeThatFits(.unspecified); if x > bounds.minX && x + sz.width > bounds.maxX { y += row + spacing; x = bounds.minX; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz)); x += sz.width + spacing; row = max(row, sz.height) }
    }
}

/// Books, then chapters, then verses.
struct BookPicker: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let pick: (Int, Int, Int?) -> Void
    @State private var book: Int? = nil
    @State private var chapter: Int? = nil
    @State private var filter = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                if let b = book, let c = chapter {
                    VStack(alignment: .leading, spacing: 12) {
                        Button { pick(b, c, nil) } label: { Label("Read all of \(Bible.ref(b, c))", systemImage: "book").frame(maxWidth: .infinity) }.buttonStyle(PillStyle(p: p, primary: true))
                        grid(Bible.chapter("kjv", b, c).count, current: b == m.book && c == m.chapter ? -1 : -2) { v in pick(b, c, v + 1) }
                    }.padding(16)
                } else if let b = book {
                    grid(Bible.chapters(b), current: b == m.book ? m.chapter : -2) { c in chapter = c }.padding(16)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        let f = filter.lowercased().replacingOccurrences(of: " ", with: "")
                        let ot = (0..<39).filter { matches($0, f) }, nt = (39..<66).filter { matches($0, f) }
                        if !ot.isEmpty { section("Old Testament", ot) }
                        if !nt.isEmpty { section("New Testament", nt) }
                    }.padding(16)
                }
            }
            .background(p.side)
            .navigationTitle(chapter.map { Bible.ref(book!, $0) } ?? book.map { Bible.names[$0] } ?? "Books").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if book != nil { ToolbarItem(placement: .cancellationAction) { Button { if chapter != nil { chapter = nil } else { book = nil } } label: { Label("Back", systemImage: "chevron.left") } } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .safeAreaInset(edge: .top) {
                if book == nil {
                    TextField("Find a book", text: $filter).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(.horizontal, 12).frame(height: 38).background(RoundedRectangle(cornerRadius: 10).fill(p.ink.opacity(0.06)))
                        .padding(.horizontal, 16).padding(.top, 6)
                        .onSubmit { let f = filter.lowercased().replacingOccurrences(of: " ", with: ""); if let b = (0..<66).first(where: { matches($0, f) }) { open(b) } }
                }
            }
        }
        .tint(p.accent)
    }
    private func matches(_ b: Int, _ f: String) -> Bool {
        f.isEmpty || Bible.names[b].lowercased().replacingOccurrences(of: " ", with: "").hasPrefix(f) || Bible.short[b].lowercased().replacingOccurrences(of: " ", with: "").hasPrefix(f)
    }
    private func open(_ b: Int) { book = b; chapter = Bible.chapters(b) == 1 ? 0 : nil }
    private func grid(_ n: Int, current: Int, _ tap: @escaping (Int) -> Void) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 8)], spacing: 8) {
            ForEach(0..<n, id: \.self) { i in
                Button { tap(i) } label: {
                    Text("\(i + 1)").font(.system(size: 16, weight: i == current ? .bold : .regular)).monospacedDigit()
                        .frame(maxWidth: .infinity, minHeight: 46).background(RoundedRectangle(cornerRadius: 10).fill(i == current ? p.accent.opacity(0.18) : p.ink.opacity(0.05)))
                        .foregroundStyle(p.ink)
                }
            }
        }
    }
    private func section(_ t: String, _ r: [Int]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.muted).padding(.top, 8)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                ForEach(r, id: \.self) { b in
                    Button { open(b) } label: {
                        Text(Bible.short[b]).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(p.ink)
                            .background(RoundedRectangle(cornerRadius: 10).fill(b == m.book ? p.accent.opacity(0.18) : (Bible.isNT(b) ? p.accent.opacity(0.07) : p.ink.opacity(0.05))))
                    }
                }
            }
        }
    }
}

struct VersionPicker: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    var compare = false
    var body: some View {
        @Bindable var m = m
        NavigationStack {
            List {
                if compare {
                    Button { m.compare = ""; dismiss() } label: { row("Off", "No second version", m.compare.isEmpty) }.listRowBackground(p.card)
                }
                Section("Free versions") { ForEach(Bible.builtIn) { v in item(v) } }
                if !Bible.imported.isEmpty {
                    Section { ForEach(Bible.imported) { v in item(v) } } header: { Text("Your versions") } footer: { Text("Your own copies, on this device only.") }
                }
            }
            .scrollContentBackground(.hidden).background(p.side)
            .navigationTitle(compare ? "Show alongside" : "Version").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .tint(p.accent)
    }
    private func item(_ v: Bible.Version) -> some View {
        Button { if compare { m.compare = v.id } else { m.version = v.id }; dismiss() } label: { row(v.abbr, v.name, (compare ? m.compare : m.version) == v.id) }
            .listRowBackground(p.card)
    }
    private func row(_ a: String, _ n: String, _ on: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(a).font(.system(size: 15, weight: .semibold)).foregroundStyle(p.ink)
                Text(n).font(.system(size: 13)).foregroundStyle(p.muted)
            }
            Spacer()
            if on { Image(systemName: "checkmark").foregroundStyle(p.accent) }
        }
    }
}
