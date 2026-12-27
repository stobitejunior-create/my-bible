// Books standing on a shelf, and a page about each book, with a button for each copy you have (EPUB, PDF): its cover, what it is about, its details, and a shelf
// of the author's other books down the side.

import SwiftUI
import PDFKit

/// A cover facing you in its own shape, standing on the same line as its neighbours, with a soft shadow (as in Apple Books).
struct StandingBook: View {
    @Environment(\.palette) private var p
    let book: Book; var corner: CGFloat = 4; var small = false
    var body: some View {
        Color.clear.aspectRatio(0.645, contentMode: .fit)
            .overlay(alignment: .bottom) {
                BookCover(book: book, words: !small, corner: corner, whole: true)
                    .overlay { Spine().clipShape(RoundedRectangle(cornerRadius: corner)).allowsHitTesting(false) }
                    .background {
                        RoundedRectangle(cornerRadius: corner).fill(.black).padding(1)
                            .shadow(color: .black.opacity(p.dark ? 0.4 : 0.16), radius: 2, y: 1).shadow(color: .black.opacity(p.dark ? 0.5 : small ? 0.2 : 0.26), radius: small ? 4 : 11, y: small ? 3 : 8)
                    }
            }
            .contentShape(Rectangle())
    }
}
/// The fold down the left of a cover, and the light on its edges.
struct Spine: View {
    var body: some View {
        GeometryReader { g in
            LinearGradient(stops: [.init(color: .black.opacity(0.22), location: 0), .init(color: .white.opacity(0.22), location: 0.12), .init(color: .white.opacity(0.06), location: 0.42), .init(color: .black.opacity(0.26), location: 0.58), .init(color: .white.opacity(0.2), location: 0.72), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing)
                .frame(width: g.size.width * 0.085)
            Rectangle().fill(.black.opacity(0.16)).frame(width: 0.7).frame(maxWidth: .infinity, alignment: .trailing)
            LinearGradient(colors: [.white.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom).frame(height: 1.5)
        }
    }
}

/// What a book says about itself.
struct BookAbout: Sendable {
    var about = "", opening = false, facts: [(String, String)] = []
    static func read(_ b: Book, _ src: any BookSource) -> BookAbout {
        var a = BookAbout()
        func add(_ k: String, _ v: String?) { if let v = v?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty, v.lowercased() != "unknown", v.count < 80 { a.facts.append((k, v)) } }
        if let s = src as? PDFSource {
            guard let d = PDFDocument(data: s.d) else { return a }
            add("Pages", "\(d.pageCount)"); add("Format", "PDF")
            a.about = (d.documentAttributes?[PDFDocumentAttribute.subjectAttribute] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return a
        }
        guard let e = Epub(src) else { return a }
        let opf = BookFiles.first(#"full-path="([^"]+)""#, src.text("META-INF/container.xml") ?? "").flatMap { src.text($0) } ?? ""
        func meta(_ t: String) -> [String] { BookFiles.groups("(?s)<dc:\(t)\\b[^>]*>(.*?)</dc:\(t)>", opf).compactMap { $0.first }.map(plain).filter { !$0.isEmpty } }
        add("Publisher", meta("publisher").first)
        if let y = meta("date").compactMap({ BookFiles.first(#"\b(1[5-9]\d\d|20\d\d)\b"#, $0) }).first { add("Published", y) }       // "0101" means it isn't known
        add("Language", meta("language").first.flatMap { Locale.current.localizedString(forIdentifier: $0.replacingOccurrences(of: "_", with: "-")) })
        add("ISBN", meta("identifier").map { $0.filter { $0.isNumber || $0 == "X" } }.first { $0.count == 13 && ($0.hasPrefix("978") || $0.hasPrefix("979")) })
        let n = Set(e.toc.map(\.title).filter { Int($0) == nil && $0.range(of: "^[ivxlc]+$", options: .regularExpression) == nil }).count       // some list every page too
        add("Chapters", n > 1 && n <= 80 ? "\(n)" : nil); add("Format", "EPUB")
        a.about = meta("description").first ?? ""
        if a.about.count < 40 { a.about = first(e); a.opening = !a.about.isEmpty }
        return a
    }
    /// The first real paragraph, past the title and copyright pages.
    private static func first(_ e: Epub) -> String {
        let skip = ["copyright", "©", "isbn", "rights reserved", "scripture quotations", "published by", "unless otherwise", "printed in", "permission", "www.", "dedicat", "ebook", "e-book", "your device", "trademark", "thank you for", "document outline", "table of contents"]
        for i in e.spine.indices.prefix(14) {
            guard let t = e.src.text(e.spine[i]) else { continue }
            let low = t.lowercased(); if low.contains("rights reserved") || low.contains("isbn") { continue }
            for g in BookFiles.groups(#"(?s)<p\b[^>]*>(.*?)</p>"#, t) { let s = plain(g.first ?? ""), l = s.lowercased(); if s.count > 160, l.components(separatedBy: "chapter ").count < 4, !skip.contains(where: { l.contains($0) }) { return s } }
        }
        return ""
    }
    private static func plain(_ s: String) -> String {
        var t = s
        for _ in 0..<2 {       // descriptions are often HTML written inside XML
            for (a, b) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&#8217;", "’"), ("&#8216;", "‘"), ("&#8220;", "“"), ("&#8221;", "”"), ("&#8212;", "—"), ("&#8211;", "–"), ("&mdash;", "—"), ("&ndash;", "–"), ("&rsquo;", "’"), ("&lsquo;", "‘"), ("&ldquo;", "“"), ("&rdquo;", "”"), ("&hellip;", "…")] { t = t.replacingOccurrences(of: a, with: b) }
            t = t.replacingOccurrences(of: #"</(p|div|h\d|li)>|<br\s*/?>"#, with: " ", options: .regularExpression); t = Epub.clean(t)
        }
        return t
    }
}

struct BookPage: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State var book: Book
    let read: (Book) -> Void
    @State private var about: BookAbout? = nil
    @State private var failed = false
    @State private var making: Making?
    @State private var planning: Sched?
    @State private var more = false
    @State private var removing: Removing?
    @State private var known: [Book] = []        // its copies, to stay on one that is left when others are deleted
    @State private var away = false        // still in iCloud
    @State private var asking = false        // which copy to read
    private var copies: [Book] { Shelf.shared.versions(book, m) }
    private var here: Book { Shelf.shared.front(book) }       // the copy that stands on the shelf
    /// The author's books, this one too: the arrow keys go through them.
    private var shelf: [Book] { book.author.isEmpty ? [here] : Shelf.shared.byAuthor.first { $0.name == book.author }?.books ?? [here] }
    private var tongues: [String] { copies.map(\.tongue).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
    private var others: [Book] { shelf.filter { $0.id != here.id } }
    var body: some View {
        GeometryReader { g in
            let wide = g.size.width > 760
            HStack(spacing: 0) {
                ScrollView {
                    let l = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 56)) : AnyLayout(VStackLayout(spacing: 34))
                    l { cover(min(wide ? g.size.width * 0.24 : 220, 300)); words.frame(maxWidth: 520, alignment: .leading) }
                        .padding(.horizontal, wide ? 48 : 26).padding(.top, wide ? max(36, (g.size.height - 620) / 2) : 26).padding(.bottom, NavBar.room + 30)
                        .frame(maxWidth: .infinity)
                }
                if wide, !others.isEmpty { side.frame(width: 168).padding(.top, 1) }       // the 1 keeps it below the buttons at the top
            }
        }
        .background(GlassBack(quiet: true)).toolbarVisibility(.visible, for: .navigationBar)
        .keys { k in
            guard m.tab == .library, let i = shelf.firstIndex(of: here) else { return false }
            switch k { case .esc: dismiss(); case .right, .down: if i + 1 < shelf.count { withAnimation(.snappy) { book = shelf[i + 1] } }; case .left, .up: if i > 0 { withAnimation(.snappy) { book = shelf[i - 1] } }; default: return false }
            return true
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $planning) { PlanForm(s: $0, book: Shelf.shared.last(book, m)).carry(m, p) }
        .sheet(item: $making) { ListForm(making: $0) { _ in }.carry(m, p) }
        .sheet(item: $removing) { RemoveSheet(what: $0).carry(m, p) }
        .onChange(of: book.id, initial: true) { known = Shelf.shared.copies(book) }
        .onChange(of: Shelf.shared.books) { _, l in
            let ids = Set(l.map(\.id)), left = known.filter { ids.contains($0.id) }
            if left.isEmpty { dismiss() } else if !ids.contains(book.id) || left.count < known.count { book = Shelf.shared.front(left[0]) }
            known = Shelf.shared.copies(book)
        }
        .toolbar { ToolbarItem(placement: .primaryAction) { Menu { ListChoices(book: book) { making = $0 } } label: { Image(systemName: "rectangle.stack.badge.plus") }.accessibilityLabel("Add to collection") }
            ToolbarItem(placement: .primaryAction) { 
            if copies.count > 1 { Menu { ForEach(copies) { c in Button("Share \(c.label(copies))") { BookShare.shared.share(c) } } } label: { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Share book") }
            else { Button { BookShare.shared.share(book) } label: { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Share book") }
         }
            ToolbarItem(placement: .primaryAction) { Button { removing = Removing(copies: Shelf.shared.copies(book)) } label: { Image(systemName: "trash") }.accessibilityLabel("Delete book") } }
        .task(id: book.id) {
            about = nil; failed = false; away = false; more = false
            // on a phone or iPad, looking at a book doesn't download it
            guard let b = copies.first(where: { Shelf.shared.isLocal($0) }) ?? (Mac.on ? here : nil) else { away = true; return }
            guard let s = await Shelf.shared.open(b) else { if !Task.isCancelled { failed = true }; return }
            if Task.isCancelled { return }
            Shelf.shared.noteCover(b, s)
            let a = await Task.detached(priority: .userInitiated) { BookAbout.read(b, s) }.value
            if !Task.isCancelled { withAnimation { about = a } }
        }
    }
    private func cover(_ w: CGFloat) -> some View {
        VStack(spacing: 26) {
            Button { start() } label: {
                StandingBook(book: here, corner: 6).id(book.id + (about == nil ? "" : "+")).frame(width: w)
                    .background { Circle().fill(p.ink.opacity(0.05)).frame(width: w * 1.3, height: w * 1.3) }
            }.buttonStyle(.plain).accessibilityLabel("Read \(book.title)")
            let l = copies, last = Shelf.shared.last(book, m)
            VStack(spacing: 10) {
                Button { start() } label: { Text(say(last)).lineLimit(1).fixedSize() }.buttonStyle(PillStyle(p: p, primary: true)).keyboardShortcut(.defaultAction)
                    .confirmationDialog("Which one would you like to read?", isPresented: $asking, titleVisibility: .visible) { ForEach(l) { c in Button(c.label(l)) { read(c) } } }
                if l.count > 1 { versions(l, last).padding(.vertical, 8) }
                let done = m.finished(book)
                Button { UISelectionFeedbackGenerator().selectionChanged(); m.finish(book, !done) } label: {
                    Label(done ? "Finished" : "Mark as finished", systemImage: done ? "checkmark.circle.fill" : "circle").lineLimit(1).fixedSize()
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(done ? p.ink : p.muted).padding(.horizontal, 14).frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(done ? "Finished. Mark as not finished" : "Mark as finished")
                let plan = m.plans.first { s in !s.bible && !s.done && l.contains { $0.key == s.key } }
                Button { if let plan { m.openPlan(plan) } else { planning = Sched.fresh(bible: false) } } label: {
                    Label(plan.map { "Continue schedule" + ($0.today().map { " · " + $0.replacingOccurrences(of: "Today: ", with: "") } ?? "") } ?? "Make a reading schedule", systemImage: "calendar").lineLimit(1).fixedSize()
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(p.muted).padding(.horizontal, 14).frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.padding(.horizontal, w * 0.15)
    }
    /// Carry on with the copy you were reading; if you haven't started any, ask which.
    private func start() { let l = copies; if l.count > 1, !l.contains(where: { m.rpos[$0.key] != nil }) { asking = true } else { read(Shelf.shared.last(book, m)) } }
    private func say(_ c: Book) -> String { (m.rpos[c.key]?["pct"] as? Double).map { $0 > 0.995 && m.finished(c) ? "Read again" : "Continue" + ($0 < 0.01 ? "" : " · \(min(99, Int($0 * 100)))%") } ?? "Read" }
    /// Every copy: its language, its edition, EPUB or PDF, and how far you are in it.
    private func versions(_ l: [Book], _ last: Book) -> some View {
        let started = m.rpos[last.key] != nil
        return VStack(spacing: 0) {
            ForEach(l) { c in
                let w = c.parts(l), pct = m.rpos[c.key]?["pct"] as? Double, twin = l.contains { $0 != c && $0.kind == c.kind && $0.tongue == c.tongue && Copies.edition($0) == Copies.edition(c) }, place = twin ? Copies.place(c) : ""
                if c != l[0] { Rectangle().fill(p.line).frame(height: 0.7).padding(.leading, 16) }
                Button { read(c) } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) { Text(w[0]).fontWeight(.semibold).foregroundStyle(p.ink); if w.count > 1 { Text(w.dropFirst().joined(separator: " · ")).foregroundStyle(p.muted) } }.font(.system(size: 14))
                            if !place.isEmpty { Text(place).font(.system(size: 11.5)).foregroundStyle(p.muted) }
                        }.lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 4)
                        if let pct { Text(pct > 0.995 ? "Read" : "\(max(1, Int(pct * 100)))%").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(started && c == last ? p.accent : p.muted) }
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(p.faint)
                    }.padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: 46).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Read \(c.label(l))")
            }
        }.pane(p, RoundedRectangle(cornerRadius: 16, style: .continuous)).frame(width: 290)
    }
    private var words: some View {
        let parts = here.title.components(separatedBy: ": ")
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(parts[0]).font(.system(size: 34, weight: .bold, design: .serif)).foregroundStyle(p.ink).fixedSize(horizontal: false, vertical: true)
                if !book.author.isEmpty { (Text("by ").foregroundStyle(p.muted) + Text(book.author).fontWeight(.semibold).foregroundStyle(p.ink)).font(.system(size: 15)) }
            }
            if parts.count > 1 { Text(parts.dropFirst().joined(separator: ": ")).font(.system(size: 19, design: .serif).italic()).foregroundStyle(p.ink).lineSpacing(4) }
            if let a = about {
                if !a.about.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        if a.opening { Text("From the book").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.muted) }
                        Text(a.about).font(.system(size: 15.5, design: .serif)).foregroundStyle(p.ink).lineSpacing(6).lineLimit(more ? nil : 9).textSelection(.enabled)
                        if a.about.count > 560 { Button(more ? "Less" : "More") { withAnimation { more.toggle() } }.font(.system(size: 14, weight: .medium)) }
                    }
                }
                Rectangle().fill(p.line).frame(height: 1).padding(.vertical, 6)
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)], alignment: .leading, spacing: 14) {
                    ForEach(a.facts, id: \.0) { f in
                        HStack(alignment: .firstTextBaseline, spacing: 10) { Text(f.0).fontWeight(.semibold).foregroundStyle(p.ink).frame(width: 74, alignment: .leading); Text(f.0 == "Format" && Set(copies.map(\.kind)).count > 1 ? "EPUB and PDF" : f.0 == "Language" && tongues.count > 1 ? tongues.joined(separator: ", ") : f.1).foregroundStyle(p.muted).textSelection(.enabled) }.font(.system(size: 13))
                    }
                }
            } else if away { Text("This book is in iCloud. It downloads when you open it.").font(.system(size: 14)).foregroundStyle(p.muted) }
            else if failed { Text("Couldn’t open this book. Check it opens in Finder, then try again.").font(.system(size: 14)).foregroundStyle(p.muted) }
            else { HStack(spacing: 10) { ProgressView(); Text("Getting the book…").font(.system(size: 14)).foregroundStyle(p.muted) } }
        }
    }
    private var side: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                Text("More by \(book.author)").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.muted).multilineTextAlignment(.center).padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 4)
                ForEach(others) { b in
                    Button { withAnimation(.snappy) { book = b } } label: {
                        VStack(spacing: 10) {
                            StandingBook(book: b, corner: 3).frame(width: 74)
                            Text(b.title.components(separatedBy: ": ")[0]).font(.system(size: 11, weight: .semibold)).foregroundStyle(p.ink).multilineTextAlignment(.center).lineLimit(2)
                        }
                        .padding(.horizontal, 14).frame(maxWidth: .infinity).frame(height: 186).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(.bottom, NavBar.room + 20)
        }
        .modifier(NoTopEdge())
        .overlay(alignment: .leading) { Rectangle().fill(p.line).frame(width: 1) }
    }
}
/// Without the pale strip the system puts behind the title bar.
private struct NoTopEdge: ViewModifier { func body(content: Content) -> some View { if #available(iOS 26, *) { content.scrollEdgeEffectHidden(true, for: .top) } else { content } } }
