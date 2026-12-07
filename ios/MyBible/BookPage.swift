// Books that stand at an angle, with their pages showing, and (on the Mac) a page about each book: its cover, what it is
// about, its details, and a shelf of the author's other books down the side.

import SwiftUI
import PDFKit

/// A cover turned a little to the side, with the edge of the pages and a shadow. Point at it and it turns to face you.
struct TiltedBook: View {
    let book: Book; var big = false
    @State private var over = false
    var body: some View {
        let turn = over ? 8.0 : 24.0
        // the book takes the same room as a flat 2:3 cover: the cover is a little smaller, leaving space for the pages
        Color.clear.aspectRatio(2 / 3, contentMode: .fit).overlay {
            GeometryReader { g in
                let w = g.size.width * 0.99, h = w * 1.5, edge = w * (over ? 0.045 : 0.1), y = (g.size.height - h) / 2
                ZStack(alignment: .topLeading) {
                    // the shadow it throws on the table
                    Ellipse().fill(.black.opacity(0.38)).frame(width: w * 0.95, height: h * 0.05).blur(radius: w * 0.04).offset(x: w * 0.2, y: h * 0.965)
                    PageEdge(drop: edge * 0.22)
                        .fill(LinearGradient(colors: [Color(white: 0.72), Color(red: 0.96, green: 0.93, blue: 0.87), Color(red: 0.86, green: 0.82, blue: 0.75)], startPoint: .leading, endPoint: .trailing))
                        .overlay { PageLines(drop: edge * 0.22).stroke(.black.opacity(0.1), lineWidth: 0.5) }
                        .frame(width: edge, height: h).offset(x: w - 0.5)
                    BookCover(book: book, words: true, corner: big ? 4 : 2)
                        .overlay { LinearGradient(stops: [.init(color: .black.opacity(0.28), location: 0), .init(color: .white.opacity(0.22), location: 0.025), .init(color: .black.opacity(0.16), location: 0.055), .init(color: .clear, location: 0.1), .init(color: .clear, location: 0.8), .init(color: .white.opacity(0.1), location: 1)], startPoint: .leading, endPoint: .trailing).allowsHitTesting(false) }
                        .frame(width: w, height: h)
                        .rotation3DEffect(.degrees(-turn), axis: (0, 1, 0), anchor: .trailing, perspective: 0.45)
                }.offset(x: -w * 0.1, y: y)
            }
        }
        .contentShape(Rectangle())
        .onHover { x in withAnimation(.snappy(duration: 0.3)) { over = x } }
    }
}
/// The side of the pages, getting smaller as it goes back.
private struct PageEdge: Shape { var drop: CGFloat
    func path(in r: CGRect) -> Path { Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: r.maxX, y: drop)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - drop)); p.addLine(to: CGPoint(x: 0, y: r.maxY)); p.closeSubpath() } }
}
private struct PageLines: Shape { var drop: CGFloat
    func path(in r: CGRect) -> Path { Path { p in for k in [0.25, 0.42, 0.58, 0.75] { let x = r.width * k; p.move(to: CGPoint(x: x, y: drop * k)); p.addLine(to: CGPoint(x: x, y: r.maxY - drop * k)) } } }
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
        let skip = ["copyright", "©", "isbn", "rights reserved", "scripture quotations", "published by", "unless otherwise", "printed in", "permission", "www.", "dedicat", "ebook", "e-book", "your device", "trademark", "thank you for"]
        for i in e.spine.indices.prefix(14) {
            guard let t = e.src.text(e.spine[i]) else { continue }
            let low = t.lowercased(); if low.contains("rights reserved") || low.contains("isbn") { continue }
            for g in BookFiles.groups(#"(?s)<p\b[^>]*>(.*?)</p>"#, t) { let s = plain(g.first ?? ""), l = s.lowercased(); if s.count > 160, !skip.contains(where: { l.contains($0) }) { return s } }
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
    @State private var more = false
    private var shelf: [Book] {
        let l = Shelf.shared.books.filter { $0.author == book.author }
        return l.count > 1 ? l : Array(Shelf.shared.byTitle.drop { $0.id != book.id }.prefix(20))
    }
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
                if wide { side.frame(width: 168) }
            }
        }
        .background(GlassBack())
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { BookShare.shared.share(book) } label: { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Share book") } }
        .task(id: book.id) {
            about = nil; failed = false; more = false
            let b = book
            guard let s = await Shelf.shared.open(b) else { if !Task.isCancelled { failed = true }; return }
            if Task.isCancelled { return }
            Shelf.shared.noteCover(b, s)
            let a = await Task.detached(priority: .userInitiated) { BookAbout.read(b, s) }.value
            if !Task.isCancelled { withAnimation { about = a } }
        }
    }
    private func cover(_ w: CGFloat) -> some View {
        VStack(spacing: 26) {
            Button { read(book) } label: {
                TiltedBook(book: book, big: true).id(book.id + (about == nil ? "" : "+")).frame(width: w)
                    .background { Circle().fill(p.ink.opacity(0.05)).frame(width: w * 1.3, height: w * 1.3) }
            }.buttonStyle(.plain).accessibilityLabel("Read \(book.title)")
            Button { read(book) } label: { Text(pct.map { $0 > 0.995 ? "Read again" : "Continue · \(Int($0 * 100))%" } ?? "Read") }.buttonStyle(PillStyle(p: p, primary: true)).keyboardShortcut(.defaultAction)
        }.padding(.horizontal, w * 0.15)
    }
    private var pct: Double? { m.rpos[book.key]?["pct"] as? Double }
    private var words: some View {
        let parts = book.title.components(separatedBy: ": ")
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
                        HStack(alignment: .firstTextBaseline, spacing: 10) { Text(f.0).fontWeight(.semibold).foregroundStyle(p.ink).frame(width: 74, alignment: .leading); Text(f.1).foregroundStyle(p.muted).textSelection(.enabled) }.font(.system(size: 13))
                    }
                }
            } else if failed { Text("Couldn’t open this book. Check it opens in Finder, then try again.").font(.system(size: 14)).foregroundStyle(p.muted) }
            else { HStack(spacing: 10) { ProgressView(); Text("Getting the book…").font(.system(size: 14)).foregroundStyle(p.muted) } }
        }
    }
    private var side: some View {
        ScrollViewReader { r in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(shelf) { b in
                        Button { withAnimation(.snappy) { book = b } } label: {
                            VStack(spacing: 10) {
                                TiltedBook(book: b).frame(width: 74)
                                Text(b.title.components(separatedBy: ": ")[0]).font(.system(size: 11, weight: .semibold)).foregroundStyle(p.ink).multilineTextAlignment(.center).lineLimit(2)
                            }
                            .padding(.vertical, 18).padding(.horizontal, 14).frame(maxWidth: .infinity)
                            .background(b.id == book.id ? p.ink.opacity(0.05) : .clear)
                            .overlay(alignment: .leading) { if b.id == book.id { Rectangle().fill(p.accent).frame(width: 3) } }
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).id(b.id)
                    }
                }.padding(.bottom, NavBar.room + 20)
            }
            .modifier(NoTopEdge())
            .overlay(alignment: .leading) { Rectangle().fill(p.line).frame(width: 1) }
            .onAppear { r.scrollTo(book.id, anchor: .center) }
        }
    }
}
/// Without the pale strip the system puts behind the title bar.
private struct NoTopEdge: ViewModifier { func body(content: Content) -> some View { if #available(iOS 26, *) { content.scrollEdgeEffectHidden(true, for: .top) } else { content } } }
