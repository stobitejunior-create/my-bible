// The search screens for books: in the Library (titles, then inside every book), in the book you are reading, and what your
// books say about a verse. The looking itself is in BookText.swift.

import SwiftUI

/// One search through every book, filling in as books are found.
@MainActor @Observable final class BookSearch {
    var found: [BookHits] = []
    var done = 0
    var busy = false
    var asked: BookQuery?
    func clear() { found = []; done = 0; busy = false; asked = nil }
    func run(_ q: BookQuery) async {
        if asked == q, !busy, done == BookIndex.parts { return }
        asked = q; found = []; done = 0; busy = true
        await BookIndex.shared.search(q) { [self] l, n in
            guard asked == q else { return }
            done = n; let shelf = Shelf.shared
            found = (found + l.filter { shelf.byKey[$0.key] != nil }).sorted { ($0.exact, $0.total, $1.key) > ($1.exact, $1.total, $0.key) }
        }
        if asked == q { busy = false }
    }
}

/// "…the words around it, with what you looked for in bold…"
struct SnippetText: View {
    @Environment(\.palette) private var p
    let h: BookHit
    var body: some View {
        (Text("…" + h.before) + Text(h.hit).fontWeight(.bold).foregroundColor(p.accent) + Text(h.after + "…"))
            .font(Fonts.font("newyork", 15.5)).foregroundStyle(p.ink).lineSpacing(3).lineLimit(5).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What was found inside the books, a book at a time. Goes inside a scroll view.
struct InsideBooks: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let q: BookQuery?
    @State private var search = BookSearch()
    @State private var author = ""
    @State private var shown = 30
    @State private var more: [String: [BookHit]] = [:]
    private var shelf: Shelf { Shelf.shared }

    var body: some View {
        let l = author.isEmpty ? search.found : search.found.filter { shelf.byKey[$0.key]?.author == author }
        LazyVStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("Inside your books").font(.system(size: 19, weight: .bold)).foregroundStyle(p.ink)
                Spacer(minLength: 8)
                if search.busy { ProgressView().controlSize(.small) }
                if search.found.count > 1 { filter }
            }
            if let b = BookIndex.shared.making, b.of > 0 { note("Reading your books so they can be searched: \(b.done.formatted()) of \(b.of.formatted()).") }
            if !BookIndex.shared.exists() { note(Mac.on ? "Your books haven’t been read yet. Keep the app open and it will do it by itself." : "Open Bible on your Mac once. It reads all your books, then you can search inside them here too.") }
            else if q == nil { note("Keep typing to search inside your books.") }
            else if l.isEmpty, search.busy { note(Mac.on ? "Looking…" : "Looking… The first search takes longer, while the words come down from iCloud.") }
            else if l.isEmpty, search.done > 0 { note("Nothing found inside your books.") }
            else if !l.isEmpty { note("\(l.reduce(0) { $0 + $1.total }.formatted()) places in \(l.count.formatted()) \(l.count == 1 ? "book" : "books")") }
            ForEach(l.prefix(shown)) { x in if let b = shelf.byKey[x.key] { card(b, x) } }
            if l.count > shown { Button { shown += 40 } label: { Text("Show more books").frame(maxWidth: .infinity) }.buttonStyle(PillStyle(p: p)) }
        }
        .task(id: q) {
            more = [:]; shown = 30; author = ""
            guard let q else { search.clear(); return }
            try? await Task.sleep(for: .milliseconds(350)); if Task.isCancelled { return }
            await search.run(q)
        }
    }
    private func note(_ s: String) -> some View { Text(s).font(.system(size: 14)).foregroundStyle(p.muted) }
    private var filter: some View {
        let names = Dictionary(grouping: search.found.compactMap { shelf.byKey[$0.key]?.author }.filter { !$0.isEmpty }, by: { $0 }).mapValues(\.count).sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        return Menu {
            Picker("Author", selection: $author) { Text("All authors").tag(""); ForEach(names, id: \.key) { Text("\($0.key) (\($0.value))").tag($0.key) } }
        } label: { HStack(spacing: 5) { Text(author.isEmpty ? "All authors" : author).lineLimit(1); Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)) }.font(.system(size: 14, weight: .medium)).foregroundStyle(p.accent) }
    }
    private func card(_ b: Book, _ x: BookHits) -> some View {
        let l = more[x.key] ?? x.two
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                BookCover(book: b, words: false, corner: 3).frame(width: 32, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.title).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(p.ink).lineLimit(2)
                    if !b.author.isEmpty { Text(b.author).font(.system(size: 13)).foregroundStyle(p.muted).lineLimit(1) }
                }
                Spacer(minLength: 8)
                Text(x.total.formatted()).font(.system(size: 13).monospacedDigit()).foregroundStyle(p.muted)
            }.padding(14)
            ForEach(l) { h in
                Rectangle().fill(p.line).frame(height: 0.7).padding(.leading, 14)
                Button { BookAsk(b, h).show(m) } label: {
                    VStack(alignment: .leading, spacing: 4) { SpotName(b: b, h: h); SnippetText(h: h) }.padding(14).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if l.count < x.total, more[x.key] == nil {
                Rectangle().fill(p.line).frame(height: 0.7).padding(.leading, 14)
                Button { if let q { Task { if let a = await BookIndex.shared.all(x.key, q) { withAnimation(.snappy) { more[x.key] = a.hits } } } } } label: { Text("Show all \(x.total.formatted()) in this book").font(.system(size: 14, weight: .medium)).foregroundStyle(p.accent).frame(maxWidth: .infinity, alignment: .leading).padding(14).contentShape(Rectangle()) }.buttonStyle(.plain)
            }
        }.pane(p, RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
/// The chapter's name, or the page in a PDF.
struct SpotName: View {
    @Environment(\.palette) private var p
    let b: Book, h: BookHit
    var body: some View { let s = b.kind == "pdf" ? "Page \(h.i + 1)" : h.name; if !s.isEmpty { Text(s).font(.system(size: 12, weight: .medium)).foregroundStyle(p.muted).lineLimit(1) } }
}

/// Every book, from a word picked while reading or from a verse.
struct LibrarySearchSheet: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    var first = ""
    var verse: (b: Int, c: Int, v: Int)? = nil
    @State private var q = ""
    @State private var began = false
    var body: some View {
        NavigationStack {
            ScrollView { InsideBooks(q: verse.map { BookQuery.verse($0.b, $0.c, $0.v) } ?? BookQuery(began ? q : first)).padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity) }
                .background(GlassBack())
                .navigationTitle(verse.map { Bible.ref($0.b, $0.c, $0.v) } ?? "Search your books").navigationBarTitleDisplayMode(.inline)
                .modifier(Field(on: verse == nil, q: $q))
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.tint(p.accent).onAppear { if !began { q = first; began = true } }
    }
    private struct Field: ViewModifier { let on: Bool; @Binding var q: String
        func body(content: Content) -> some View { if on { content.searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Words, or a verse like John 15:5") } else { content } } }
}

/// The book you are reading.
struct InBookSearch: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let book: Book; let text: (text: [Data], names: [String])?; let first: String
    let go: (BookHit) -> Void
    @State private var q = ""
    @State private var found: BookHits?
    @State private var looked = false
    @FocusState private var typing: Bool
    private struct Ask: Equatable { let q: String, ready: Bool }
    var body: some View {
        NavigationStack {
            List {
                if text == nil { HStack(spacing: 10) { ProgressView(); Text("Getting the book ready to search…").foregroundStyle(p.muted) }.listRowBackground(Color.clear) }
                else if let f = found {
                    Text("\(f.total.formatted()) \(f.total == 1 ? "place" : "places")").font(.system(size: 14)).foregroundStyle(p.muted).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    ForEach(f.hits) { h in Button { go(h) } label: { VStack(alignment: .leading, spacing: 4) { SpotName(b: book, h: h); SnippetText(h: h) }.contentShape(Rectangle()) }.listRowBackground(p.pane) }
                } else { Text(looked ? "Not found in this book." : "Type words, or a verse like John 15:5.").foregroundStyle(p.muted).listRowBackground(Color.clear) }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("Search this book").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Words, or a verse like John 15:5").searchFocused($typing)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task(id: Ask(q: q, ready: text != nil)) {
                guard let t = text, let x = BookQuery(q) else { found = nil; looked = false; return }
                try? await Task.sleep(for: .milliseconds(200)); if Task.isCancelled { return }
                let k = book.key, r = await Task.detached(priority: .userInitiated) { BookFinder.look(k, t, x) }.value
                if !Task.isCancelled { found = r; looked = true }
            }
        }.tint(p.accent)
        .onAppear { if q.isEmpty { q = first } }
        .task { try? await Task.sleep(for: .milliseconds(450)); typing = true }
    }
}
