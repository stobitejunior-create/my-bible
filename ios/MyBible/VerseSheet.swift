// "More" on a verse: highlight, note, bookmark, copy, Strong's for each word, the verse in the other versions,
// and cross references.

import SwiftUI

struct VerseSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let verse: Int
    let open: (Int, Int, Int?) -> Void
    let strongs: (String, String) -> Void
    @State private var note = ""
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
                    ForEach(Bible.versions.filter { $0.id != m.version }) { v in
                        let t = VerseText.plain(Bible.verse(v.id, b, c, verse))
                        if !t.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(v.abbr).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(p.accent)
                                Text(t).font(Fonts.font(m.font, 15)).foregroundStyle(p.muted).lineSpacing(3)
                            }.padding(.vertical, 6)
                        }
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

/// Books, then chapters.
struct BookPicker: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let pick: (Int, Int) -> Void
    @State private var book: Int? = nil
    var body: some View {
        NavigationStack {
            ScrollView {
                if let b = book {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 8)], spacing: 8) {
                        ForEach(0..<Bible.chapters(b), id: \.self) { c in
                            Button { pick(b, c) } label: {
                                Text("\(c + 1)").font(.system(size: 16, weight: b == m.book && c == m.chapter ? .bold : .regular)).monospacedDigit()
                                    .frame(maxWidth: .infinity, minHeight: 46).background(RoundedRectangle(cornerRadius: 10).fill(b == m.book && c == m.chapter ? p.accent.opacity(0.18) : p.ink.opacity(0.05)))
                                    .foregroundStyle(p.ink)
                            }
                        }
                    }.padding(16)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        section("Old Testament", 0..<39)
                        section("New Testament", 39..<66)
                    }.padding(16)
                }
            }
            .background(p.side)
            .navigationTitle(book.map { Bible.names[$0] } ?? "Books").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if book != nil { ToolbarItem(placement: .cancellationAction) { Button { book = nil } label: { Label("Books", systemImage: "chevron.left") } } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(p.accent)
    }
    private func section(_ t: String, _ r: Range<Int>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.muted).padding(.top, 8)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                ForEach(Array(r), id: \.self) { b in
                    Button { if Bible.chapters(b) == 1 { pick(b, 0) } else { book = b } } label: {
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
    var body: some View {
        @Bindable var m = m
        NavigationStack {
            List {
                ForEach(Bible.versions) { v in
                    Button { m.version = v.id; dismiss() } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(v.abbr).font(.system(size: 15, weight: .semibold)).foregroundStyle(p.ink)
                                Text(v.name).font(.system(size: 13)).foregroundStyle(p.muted)
                            }
                            Spacer()
                            if v.id == m.version { Image(systemName: "checkmark").foregroundStyle(p.accent) }
                        }
                    }
                    .listRowBackground(p.card)
                }
            }
            .scrollContentBackground(.hidden).background(p.side)
            .navigationTitle("Version").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium])
        .tint(p.accent)
    }
}
