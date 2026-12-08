// Highlights and notes in your books. Each is a document of its own, "h-<id>", kept with the verse highlights and shared
// through iCloud Drive the same way. A place is the chapter (or PDF page) and how many characters into it; the words are kept
// too, so a highlight is still found if the book's file changes.

import SwiftUI

struct BookMark: Equatable, Identifiable {
    var id: String, k: String, fn: String, pdf: Bool           // the book: its key and file name
    var i: Int, s: Int, e: Int, q: String
    var color: String, note: String
    var title: String, author: String, part: String            // the book's name, and the chapter's
    var made: Double, t: Double
    var dict: [String: Any] { ["k": k, "fn": fn, "pdf": pdf, "i": i, "s": s, "e": e, "q": q, "color": color, "note": note, "title": title, "author": author, "part": part, "made": made, "t": t] }
    init(_ b: Book, _ x: BookSel, color: String, part: String, t: Double) {
        id = "h-" + UUID().uuidString.lowercased().prefix(13); k = b.key; fn = b.file; pdf = b.kind == "pdf"
        i = x.i; s = x.s; e = x.e; q = x.q; self.color = color; note = ""; title = b.title; author = b.author; self.part = part; made = t; self.t = t
    }
    init?(_ id: String, _ d: [String: Any]) {
        guard let k = d["k"] as? String, let i = d["i"] as? Int, let s = d["s"] as? Int, let e = d["e"] as? Int, let q = d["q"] as? String else { return nil }
        func str(_ x: String) -> String { d[x] as? String ?? "" }
        self.id = id; self.k = k; self.i = i; self.s = s; self.e = e; self.q = q; fn = str("fn"); pdf = d["pdf"] as? Bool ?? false
        color = str("color"); note = str("note"); title = str("title"); author = str("author"); part = str("part"); t = ShepDoc.num(d["t"]); made = ShepDoc.num(d["made"])
    }
    /// Bold name on top, the words under it in their colour.
    var quote: Quote { Quote(ref: Self.ref(title, author), words: q.split(whereSeparator: \.isWhitespace).map { (String($0), color) }) }
    static func ref(_ title: String, _ author: String) -> String { title + (author.isEmpty ? "" : " | " + author) }
}

extension AppModel {
    func marks(in b: Book) -> [BookMark] { hi.values.filter { $0.k == b.key || ($0.pdf == (b.kind == "pdf") && $0.fn != b.file && namesNow($0.fn).contains(b.file)) }.sorted { ($0.i, $0.s) < ($1.i, $1.s) } }
    func setHi(_ x: BookMark) { var x = x; x.t = now; hi[x.id] = x; tomb[x.id] = nil; put(x.id, x.dict); persist() }
    func dropHi(_ id: String) { guard hi[id] != nil else { return }; hi[id] = nil; tomb[id] = now; put(id, nil); persist() }
    /// Highlight the words picked. What they cover is replaced, and notes there are kept.
    @discardableResult func highlight(_ b: Book, _ x: BookSel, _ color: String, part: String) -> BookMark {
        var n = BookMark(b, x, color: color, part: part, t: now)
        for o in marks(in: b) where o.i == x.i && o.s >= x.s && o.e <= x.e { if !o.note.isEmpty { n.note += (n.note.isEmpty ? "" : "\n") + o.note }; dropHi(o.id) }
        setHi(n); return n
    }
}

/// The note on a highlight in a book, ready to type.
struct BookNoteSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var note = ""
    @FocusState private var typing: Bool
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(m.hi[id]?.q ?? "").font(Fonts.font("newyork", 15)).foregroundStyle(p.muted).lineSpacing(3).lineLimit(4)
                TextEditor(text: $note).font(.system(size: 17)).scrollContentBackground(.hidden).focused($typing).padding(8).pane(p, RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(.horizontal, 20).padding(.vertical, 12).background(GlassBack())
            .navigationTitle("Note").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(p.accent)
        .onAppear { note = m.hi[id]?.note ?? "" }
        .task { try? await Task.sleep(for: .milliseconds(450)); typing = true }
        .onDisappear { if var x = m.hi[id], x.note != note { x.note = note.trimmingCharacters(in: .whitespacesAndNewlines); if x.note.isEmpty && x.color.isEmpty { m.dropHi(id) } else { m.setHi(x) } } }
    }
}

/// One highlight in a list: the words with their colour beside them, then the note.
struct BookMarkRow: View {
    @Environment(\.palette) private var p
    let x: BookMark
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(Highlights.of(x.color)?.swatch ?? p.faint).frame(width: 4)
            VStack(alignment: .leading, spacing: 5) {
                if !x.part.isEmpty { Text(x.part).font(.system(size: 12, weight: .medium)).foregroundStyle(p.muted).lineLimit(1) }
                Text(x.q).font(Fonts.font("newyork", 16)).foregroundStyle(p.ink).lineSpacing(3).lineLimit(8).multilineTextAlignment(.leading)
                if !x.note.isEmpty { Label(x.note, systemImage: "note.text").font(.system(size: 14)).foregroundStyle(p.muted).multilineTextAlignment(.leading) }
            }
            Spacer(minLength: 0)
        }.fixedSize(horizontal: false, vertical: true).contentShape(Rectangle())
    }
}
struct BookMarkMenu: ViewModifier {
    @Environment(AppModel.self) private var m
    let x: BookMark
    func body(content: Content) -> some View {
        content
            .contextMenu { Button { x.quote.copy() } label: { Label("Copy", systemImage: "square.on.square") }; ShareLink(item: x.quote.plain) { Label("Share", systemImage: "square.and.arrow.up") }; Button(role: .destructive) { m.dropHi(x.id) } label: { Label("Remove highlight", systemImage: "trash") } }
            .swipeActions { Button(role: .destructive) { m.dropHi(x.id) } label: { Label("Remove", systemImage: "trash") }; Button { x.quote.copy() } label: { Label("Copy", systemImage: "square.on.square") }.tint(.blue) }
    }
}
