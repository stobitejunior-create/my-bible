// Swiped up from the panel (PickBar.swift): what the panel doesn't have. Strong's for each word, the verse in the other
// versions, and cross references.

import SwiftUI

struct VerseSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let verse: Int
    let open: (Int, Int, Int?) -> Void
    let strongs: (String, String) -> Void
    @State private var allVersions = false

    var body: some View {
        let b = m.book, c = m.chapter, raw = Bible.verse(m.version, b, c, verse)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(VerseText.plain(raw)).font(Fonts.font(m.font, 18)).foregroundStyle(p.ink).lineSpacing(5).padding(.bottom, 6)

                    let words = Bible.version(m.version).strongs ? VerseText.strongsWords(raw) : (Bible.version("kjv").strongs ? VerseText.strongsWords(Bible.verse("kjv", b, c, verse)) : [])
                    if !words.isEmpty {
                        label(m.ver.strongs ? "Strong’s" : "Strong’s (KJV)")
                        FlowLayout(spacing: 6) {
                            ForEach(Array(words.enumerated()), id: \.offset) { _, w in
                                Button { strongs(w.word, w.ids[0]) } label: {
                                    Text(w.word).font(Fonts.font(m.font, 15)).foregroundStyle(p.ink).padding(.horizontal, 11).padding(.vertical, 5)
                                        .pane(p, Capsule())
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
            .background(GlassBack())
            .navigationTitle(Bible.ref(b, c, verse)).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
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
    let pick: (Int, Int) -> Void
    @State private var book: Int? = nil
    @State private var filter = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                if let b = book {
                    grid(Bible.chapters(b), current: b == m.book ? m.chapter : -2) { c in pick(b, c) }.padding(16)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        let f = filter.lowercased().replacingOccurrences(of: " ", with: "")
                        let ot = (0..<39).filter { matches($0, f) }, nt = (39..<66).filter { matches($0, f) }
                        if !ot.isEmpty { section("Old Testament", ot) }
                        if !nt.isEmpty { section("New Testament", nt) }
                    }.padding(16)
                }
            }
            .background(GlassBack())
            .navigationTitle(book.map { Bible.names[$0] } ?? "Books").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if book != nil { ToolbarItem(placement: .cancellationAction) { Button { book = nil } label: { Label("Back", systemImage: "chevron.left") } } }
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
    private func open(_ b: Int) { if Bible.chapters(b) == 1 { pick(b, 0) } else { book = b } }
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
                    Button { m.compare = ""; dismiss() } label: { row("Off", "No second version", m.compare.isEmpty) }.listRowBackground(p.pane)
                }
                Section("Free versions") { ForEach(Bible.builtIn) { v in item(v) } }
                if !Bible.imported.isEmpty {
                    Section { ForEach(Bible.imported) { v in item(v) } } header: { Text("Your versions") } footer: { Text("Your own copies, on this device only.") }
                }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle(compare ? "Show alongside" : "Version").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .tint(p.accent)
    }
    private func item(_ v: Bible.Version) -> some View {
        Button { pick(v.id) } label: { row(v.abbr, v.name, (compare ? m.compare : m.version) == v.id) }
            .listRowBackground(p.pane)
    }
    /// Read the version in first, so the page doesn't stop while it loads.
    private func pick(_ id: String) {
        dismiss()
        Task { @MainActor in _ = await Task.detached(priority: .userInitiated) { Bible.text(id).count }.value; if compare { m.compare = id } else { m.version = id } }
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
