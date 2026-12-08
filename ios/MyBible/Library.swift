// The book Library: every EPUB and PDF in a folder you pick once in Files (your iCloud Drive "Authors" folder, the same
// one the Mac app uses). Books are listed from file and folder names, so nothing downloads until you open one.
// Covers: the book's own (once it is on the phone), else the small copy the Mac shares through Sync ("cv-<key>").
// Your place in each book syncs as "r-<key>", the same as the Mac app and phone site.
// Books are never copied into the app, the git repo or the phone site.

import SwiftUI
import PDFKit
import WebKit

struct Book: Identifiable, Hashable {
    let id: String; let rel: String; let title: String; let author: String; let kind: String; let file: String; let dir: Bool; let added: Double
    let key: String       // what the Mac app and phone site call this book's reading place and cover
    var hue: Double { Double((Int(BookFiles.jsHash(title + author).suffix(4), radix: 36) ?? 0) % 360) / 360 }
    /// "EPUB" or "PDF", with a number when there are two of the same.
    func label(_ all: [Book]) -> String { let same = all.filter { $0.kind == kind }; return kind.uppercased() + (same.count > 1 ? " \((same.firstIndex(of: self) ?? 0) + 1)" : "") }
    var dict: [String: Any] { ["id": id, "r": rel, "t": title, "a": author, "k": kind, "f": file, "d": dir, "ad": added, "ky": key] }
    init(id: String, rel: String, title: String, author: String, kind: String, file: String, dir: Bool, added: Double, key: String? = nil) {
        self.key = key ?? BookFiles.jsHash(BookFiles.normT(file) + "|" + (kind == "pdf" ? "pdf" : "book"))
        self.id = id; self.rel = rel; self.title = title; self.author = author; self.kind = kind; self.file = file; self.dir = dir; self.added = added
    }
    init?(_ d: [String: Any]) {
        guard let id = d["id"] as? String, let r = d["r"] as? String else { return nil }
        self.init(id: id, rel: r, title: d["t"] as? String ?? "", author: d["a"] as? String ?? "", kind: d["k"] as? String ?? "epub", file: d["f"] as? String ?? "", dir: d["d"] as? Bool ?? false, added: d["ad"] as? Double ?? 0, key: d["ky"] as? String)
    }
}

@Observable
final class Shelf {
    static let shared = Shelf()
    var books: [Book] = [] { didSet { order() } }       // by author, then title
    private(set) var byTitle: [Book] = []
    private(set) var byAuthor: [(name: String, books: [Book])] = []
    private(set) var newest: [Book] = []
    private(set) var byKey: [String: Book] = [:]
    /// Every copy of a book (EPUB, PDF, a second file) by any copy's id. The lists show one of them: an EPUB if there is one.
    private(set) var sets: [String: [Book]] = [:]
    func copies(_ b: Book) -> [Book] { sets[b.id] ?? [b] }
    /// Came in during the last month.
    func isNew(_ b: Book) -> Bool { (copies(b).map(\.added).max() ?? 0) > Date().timeIntervalSince1970 - 30 * 86400 }
    func front(_ b: Book) -> Book { sets[b.id]?.first ?? b }
    /// The copy you read last, or the first one.
    func last(_ b: Book, _ m: AppModel) -> Book { copies(b).filter { m.rpos[$0.key] != nil }.max { ShepDoc.num(m.rpos[$0.key]?["t"]) < ShepDoc.num(m.rpos[$1.key]?["t"]) } ?? front(b) }
    /// Copies of one book: the same author and title, or the same title where only one has a subtitle.
    static func together(_ books: [Book]) -> [[Book]] {
        func plain(_ s: String) -> String {
            let w = s.lowercased().replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "")
            var l = w.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            if let y = l.last, w.hasSuffix("(\(y))"), y.count == 4, Int(y) != nil { l.removeLast() }      // "(2006)"
            if l.count > 1, ["the", "a", "an"].contains(l[0]) { l.removeFirst() }
            return l.joined(separator: " ")
        }
        /// Folders that mean a different book under the same name: another language, a short edition, old and new papers.
        func apart(_ rel: String) -> String {
            rel.lowercased().split(separator: "/").dropLast().filter { f in ["french", "spanish", "chinese", "portuguese", "german", "italian", "dutch", "russian", "arabic", "swahili", "twi", "korean", "old", "new"].contains(String(f)) || f.contains(" mini") }.joined(separator: "/")
        }
        var out: [[Book]] = []
        var groups: [String: [(sub: String, book: Book)]] = [:]
        for b in books {
            let cut = b.title.range(of: ": "), main = plain(cut.map { String(b.title[..<$0.lowerBound]) } ?? b.title)
            if main.isEmpty { out.append([b]); continue }
            groups[b.author + "|" + main + "|" + apart(b.rel), default: []].append((cut.map { plain(String(b.title[$0.upperBound...])) } ?? "", b))
        }
        for g in groups.values {
            let subs = Set(g.map(\.sub)).subtracting([""])
            if subs.count < 2 { out.append(g.map(\.book)) } else { out += Dictionary(grouping: g, by: \.sub).values.map { $0.map(\.book) } }
        }
        return out.map { $0.sorted { $0.kind != $1.kind ? $0.kind == "epub" : $0.title.count != $1.title.count ? $0.title.count > $1.title.count : $0.rel < $1.rel } }
    }
    private func order() {
        byKey = Dictionary(books.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let all = Self.together(books)
        sets = [:]; for g in all where g.count > 1 { for b in g { sets[b.id] = g } }
        let heads = Set(all.map { $0[0].id }), books = books.filter { heads.contains($0.id) }
        byTitle = books.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        newest = books.map { b in (b, copies(b).map(\.added).max() ?? 0) }.sorted { $0.1 > $1.1 }.map(\.0)
        byAuthor = Dictionary(grouping: books, by: \.author).map { (name: $0.key, books: $0.value) }
            .sorted { $0.name.isEmpty != $1.name.isEmpty ? $1.name.isEmpty : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    var folderName = UserDefaults.standard.string(forKey: "libraryFolderName") ?? ""
    var scanning = false
    var hasFolder: Bool { UserDefaults.standard.data(forKey: "libraryBookmark") != nil }

    @ObservationIgnored private let fm = FileManager.default
    @ObservationIgnored let caches: URL = {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Library")
        try? FileManager.default.createDirectory(at: u.appendingPathComponent("covers"), withIntermediateDirectories: true)
        return u
    }()
    @ObservationIgnored private var scoped: URL?

    init() {
        if let d = try? Data(contentsOf: caches.appendingPathComponent("books.json")),
           let a = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] { books = a.compactMap { Book($0) }; order() }
    }

    var folder: URL? {
        if let s = scoped { return s }
        guard let d = UserDefaults.standard.data(forKey: "libraryBookmark") else { return nil }
        var stale = false
        guard let u = try? URL(resolvingBookmarkData: d, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        _ = u.startAccessingSecurityScopedResource()
        if stale, let nd = try? u.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) { UserDefaults.standard.set(nd, forKey: "libraryBookmark") }
        scoped = u; return u
    }
    @MainActor func setFolder(_ u: URL) {
        _ = u.startAccessingSecurityScopedResource()
        if let d = try? u.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) { UserDefaults.standard.set(d, forKey: "libraryBookmark") }
        scoped?.stopAccessingSecurityScopedResource(); scoped = u
        folderName = u.lastPathComponent; UserDefaults.standard.set(folderName, forKey: "libraryFolderName")
        books = []
        Task { await scan() }
    }
    func url(_ b: Book) -> URL? { folder?.appendingPathComponent(b.rel) }

    /// Walk the folder (names only; books in iCloud that aren't downloaded show up as ".Name.epub.icloud").
    @MainActor func scan() async {
        guard let root = folder, !scanning else { return }
        scanning = true
        let found: [Book] = await Task.detached(priority: .utility) {
            var out: [Book] = []
            var err: NSError?
            NSFileCoordinator().coordinate(readingItemAt: root, options: [.withoutChanges], error: &err) { root in
                let keys: [URLResourceKey] = [.isDirectoryKey, .creationDateKey]
                guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: []) else { return }
                for case let u0 as URL in e {
                    var name = u0.lastPathComponent, u = u0
                    if name.hasPrefix(".") {
                        guard name.hasSuffix(".icloud") else { if (try? u0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { e.skipDescendants() }; continue }
                        name = String(name.dropFirst().dropLast(7)); u = u0.deletingLastPathComponent().appendingPathComponent(name)
                    }
                    let ext = (name as NSString).pathExtension.lowercased()
                    let v = try? u0.resourceValues(forKeys: Set(keys))
                    let isDir = v?.isDirectory == true
                    if isDir && ext != "epub" { continue }
                    if isDir { e.skipDescendants() }
                    guard ext == "epub" || ext == "pdf" else { continue }
                    let rel = String(u.path.dropFirst(root.path.count + 1))
                    out.append(Book(rel: rel, dir: isDir, added: v?.creationDate?.timeIntervalSince1970 ?? 0))
                }
            }
            return Self.sorted(out)
        }.value
        scanning = false
        if stale { stale = false; return await scan() }        // a book was renamed while looking: look again
        if !found.isEmpty, found != books { books = found; keepList() }       // nothing new: leave the lists as they are
    }
    @ObservationIgnored var stale = false
    func keepList() { if let d = try? JSONSerialization.data(withJSONObject: books.map(\.dict)) { try? d.write(to: caches.appendingPathComponent("books.json")) } }
    static func sorted(_ l: [Book]) -> [Book] { l.sorted { $0.author == $1.author ? $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending : $0.author.localizedCaseInsensitiveCompare($1.author) == .orderedAscending } }

    /// The book's files, downloading it from iCloud first if needed (this can take a while for a big book).
    func open(_ b: Book) async -> (any BookSource)? {
        guard let u = url(b) else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> (any BookSource)? in
            var err: NSError?, out: (any BookSource)?
            try? FileManager.default.startDownloadingUbiquitousItem(at: u)
            NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &err) { u in
                if b.dir { out = FolderSource(root: u) }
                else if let d = try? Data(contentsOf: u, options: .mappedIfSafe) { out = b.kind == "pdf" ? PDFSource(data: d) : Zip(d) }
            }
            return out
        }.value
    }
    /// Is the whole book already on this phone?
    func isLocal(_ b: Book) -> Bool {
        guard let u = url(b) else { return false }
        let v = try? u.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .isUbiquitousItemKey])
        if v?.isUbiquitousItem != true { return fm.fileExists(atPath: u.path) }
        return v?.ubiquitousItemDownloadingStatus == .current
    }

    // MARK: covers
    @ObservationIgnored private let mem: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 120_000_000; return c }()
    private func hold(_ i: UIImage, _ id: String) { mem.setObject(i, forKey: id as NSString, cost: Int(i.size.width * i.scale * i.size.height * i.scale * 4)) }
    func cachedCover(_ b: Book) -> UIImage? { mem.object(forKey: b.id as NSString) }
    /// The book's cover, or the one its other copy has.
    func cover(_ b: Book, model: AppModel) async -> UIImage? {
        for c in [b] + copies(b).filter({ $0 != b }) {
            if Task.isCancelled { return nil }
            if let i = await ownCover(c, model: model) { if c != b { hold(i, b.id) }; return i }
        }
        return nil
    }
    private func ownCover(_ b: Book, model: AppModel) async -> UIImage? {
        if let i = mem.object(forKey: b.id as NSString) { return i }
        let f = caches.appendingPathComponent("covers/\(b.id).jpg")
        if CoverPack.has(b), let i = await Task.detached(priority: .userInitiated, operation: { CoverPack.data(b).flatMap { UIImage(data: $0)?.preparingForDisplay() } }).value { hold(i, b.id); return i }
        if let d = try? Data(contentsOf: f) { if d.isEmpty { return nil }; return keep(b, d) }
        if isLocal(b) {
            let d: Data? = await Task.detached(priority: .utility) { [self] in
                guard let src = await self.open(b) else { return nil }
                return Self.coverData(b, src)
            }.value
            try? (d ?? Data()).write(to: f)
            if let d { return keep(b, d) }
            return nil
        }
        // the Mac's shared copy
        if let s = await model.doc("cv-" + b.key)?["d"] as? String, let comma = s.firstIndex(of: ","), let d = Data(base64Encoded: String(s[s.index(after: comma)...])) {
            try? d.write(to: f); return keep(b, d)
        }
        return nil
    }
    /// Covers saved before they were shown this big are made again from the book, once, if it is on this device.
    @MainActor func sharper(_ b: Book, than old: UIImage) async -> UIImage? {
        let tried = caches.appendingPathComponent("covers/\(b.id).big")
        guard old.size.height * old.scale < 640, !fm.fileExists(atPath: tried.path) else { return nil }
        for c in copies(b) {
            guard await isHere(c), !Task.isCancelled, let s = await open(c) else { continue }
            let d = await Task.detached(priority: .utility) { Self.coverData(c, s) }.value
            try? Data().write(to: tried)
            guard let d, let i = UIImage(data: d), i.size.height > old.size.height * old.scale, abs(i.size.width / i.size.height - old.size.width / old.size.height) < 0.05 else { continue }
            try? d.write(to: caches.appendingPathComponent("covers/\(b.id).jpg")); return keep(b, d)
        }
        return nil
    }
    /// The same as isLocal, asked away from the screen's own work.
    @MainActor func isHere(_ b: Book) async -> Bool { _ = folder; return await Task.detached(priority: .utility) { [self] in isLocal(b) }.value }
    /// After a book is opened: save its own cover, if it didn't have one yet.
    func noteCover(_ b: Book, _ src: any BookSource) {
        let f = caches.appendingPathComponent("covers/\(b.id).jpg")
        if let d = try? Data(contentsOf: f), !d.isEmpty { return }
        if let d = Self.coverData(b, src) { try? d.write(to: f); _ = keep(b, d) }
    }
    private func keep(_ b: Book, _ d: Data) -> UIImage? {
        guard let raw = UIImage(data: d) else { return nil }
        let i = raw.preparingForDisplay() ?? raw       // unpacked here, not while scrolling
        hold(i, b.id); return i
    }
    static func coverData(_ b: Book, _ src: any BookSource) -> Data? {
        if let p = src as? PDFSource {
            guard let doc = PDFDocument(data: p.d), let page = doc.page(at: 0) else { return nil }
            return page.thumbnail(of: CGSize(width: 480, height: 720), for: .mediaBox).jpegData(compressionQuality: 0.82)
        }
        return BookFiles.epubCover(src).flatMap { BookFiles.small($0) }
    }
}

struct PDFSource: BookSource { let d: Data; init(data: Data) { d = data }; func data(_ name: String) -> Data? { nil } }

// MARK: the library screen
struct LibraryView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.verticalSizeClass) private var down
    @State private var shelf = Shelf.shared
    @State private var q = ""
    @AppStorage("libTab") private var tab = "reading"
    @AppStorage("libSort") private var sort = "title"
    @AppStorage("libList") private var list = false
    @State private var picking = false
    @State private var reading: Book? = nil
    @State private var renaming: Renaming? = nil
    @State private var page: Book? = nil
    @State private var author: String? = nil

    var body: some View {
        NavigationStack {
            Group {
                if !shelf.hasFolder { empty }
                else if !q.isEmpty { results }
                else {
                    if Mac.on { switch tab { case "books": booksPage; case "authors": authorsWide; default: readingPage } } else {
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Picker("", selection: $tab.animation(.snappy)) {
                                Image(systemName: "book").accessibilityLabel("Reading").tag("reading")
                                Image(systemName: "books.vertical").accessibilityLabel("Books").tag("books")
                                Image(systemName: "person.2").accessibilityLabel("Authors").tag("authors")
                            }.pickerStyle(.segmented)
                            if tab == "books" {
                                sortMenu.transition(.move(edge: .trailing).combined(with: .opacity))
                            }
                        }.padding(.horizontal, 16).padding(.vertical, 8)
                        // swipe left and right between the three
                        TabView(selection: $tab) {
                            readingPage.tag("reading"); booksPage.tag("books"); authors.tag("authors")
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never)).ignoresSafeArea(edges: .bottom)
                    }
                    .onAppear { if !["reading", "books", "authors"].contains(tab) { tab = "reading" } }
                    }
                }
            }
            .background(p.bg.ignoresSafeArea())
            .searchable(text: $q, placement: Mac.on ? .automatic : .navigationBarDrawer(displayMode: .automatic), prompt: "Title, author, words or a verse")
            .navigationTitle("Library").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(!shelf.hasFolder || !q.isEmpty ? "Library" : tab == "books" ? "Books" : tab == "authors" ? "Authors" : "Reading").font(.system(size: 16, weight: .semibold)).foregroundStyle(p.ink)
                        if shelf.hasFolder { Text(shelf.scanning ? "Looking for new books…" : "\(shelf.byTitle.count.formatted()) books").font(.system(size: 11)).foregroundStyle(p.muted) }
                    }
                }
                if Mac.on && tab == "books" && shelf.hasFolder { ToolbarItem(placement: .primaryAction) { sortMenu } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if shelf.hasFolder { Picker("View", selection: $list) { Label("Grid", systemImage: "square.grid.2x2").tag(false); Label("List", systemImage: "list.bullet").tag(true) }.pickerStyle(.inline) }
                        if shelf.hasFolder { Button { Task { await shelf.scan() } } label: { Label("Look for new books", systemImage: "arrow.clockwise") } }
                        Button { picking = true } label: { Label(shelf.hasFolder ? "Choose another folder" : "Choose your books folder", systemImage: "folder") }
                    } label: { Image(systemName: shelf.scanning ? "hourglass" : "ellipsis.circle") }
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in if case .success(let u) = r { shelf.setFolder(u) } }
            .task { if shelf.hasFolder { await shelf.scan(); await BookIndex.shared.refresh() } }
            .onAppear { if let q = UserDefaults.standard.string(forKey: "openBook"), page == nil { page = shelf.byTitle.first { $0.title.hasPrefix(q) } } }      // a launch argument only, like openTab
            .navigationDestination(item: $page) { b in BookPage(book: b) { reading = $0 } }
            .onChange(of: m.libHome) { page = nil; q = "" }
            .modifier(GettingBook())
            .sheet(item: $renaming) { r in RenameSheet(what: r).carry(m, p) }
            .fullScreenCover(item: $reading) { b in BookReader(book: b).carry(m, p) }
        }
        .tint(p.accent)
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Image(systemName: "books.vertical").font(.system(size: 44)).foregroundStyle(p.faint)
            Text("Your books").font(.system(size: 20, weight: .semibold)).foregroundStyle(p.ink)
            Text("Choose the folder with your books, such as iCloud Drive › Authors (the same one as the Mac app). EPUB and PDF books in it and in its folders show here. Nothing is copied: a book downloads when you open it.")
                .font(.system(size: 14)).foregroundStyle(p.muted).multilineTextAlignment(.center)
            Button { picking = true } label: { Label("Choose folder", systemImage: "folder") }.buttonStyle(PillStyle(p: p, primary: true)).padding(.top, 6)
        }.padding(32).frame(maxWidth: 460).frame(maxHeight: .infinity)
    }
    /// Books with that name or author, then the places inside every book.
    private var results: some View {
        let l = matches
        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if !l.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Books").font(.system(size: 19, weight: .bold)).foregroundStyle(p.ink)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 16) {
                                ForEach(l) { b in
                                    Button { page = b } label: {
                                        VStack(alignment: .leading, spacing: 6) { BookCover(book: b, words: true).frame(width: 104, height: 156); Text(b.title).font(.system(size: 13, weight: .medium)).foregroundStyle(p.ink).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading) }.frame(width: 104, alignment: .leading)
                                    }.buttonStyle(.plain).contextMenu { choices(b) }
                                }
                            }.frame(height: 200)
                        }.scrollClipDisabled()
                    }
                }
                InsideBooks(q: BookQuery(q))
            }.padding(18).frame(maxWidth: 860).frame(maxWidth: .infinity).padding(.bottom, NavBar.room + 20)
        }
    }
    private var matches: [Book] {
        let words = q.lowercased().split(separator: " ").map(String.init)
        return shelf.byTitle.filter { b in let h = (b.title + " " + b.author).lowercased(); return words.allSatisfy { h.contains($0) } }
    }
    private var recent: [Book] {
        m.rpos.filter { shelf.byKey[$0.key] != nil }.sorted { ($0.value["t"] as? Double ?? 0) > ($1.value["t"] as? Double ?? 0) }.compactMap { shelf.byKey[$0.key].map(shelf.front) }.reduce(into: (seen: Set<String>(), out: [Book]())) { r, b in if r.seen.insert(b.id).inserted { r.out.append(b) } }.out
    }
    @ViewBuilder private var readingPage: some View {
        let r = recent
        if r.isEmpty { Text("Books you open show here, with how far you’ve read. Places from your other devices show here too.").font(.system(size: 14)).foregroundStyle(p.muted).multilineTextAlignment(.center).padding(40).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).contentShape(Rectangle()) }
        else { ScrollView { grid(r) } }
    }
    private var booksPage: some View {
        ScrollView {
            if sort == "author" {
                LazyVGrid(columns: columns, spacing: rows) {
                    ForEach(shelf.byAuthor, id: \.name) { g in
                        Section { ForEach(g.books) { tile($0) } } header: { Text(g.name.isEmpty ? "Other books" : g.name).textCase(.uppercase).font(.system(size: Mac.on ? 16 : 13, weight: .semibold)).tracking(1).foregroundStyle(p.ink).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8).padding(.bottom, list ? 4 : 16 - rows) }
                    }
                }.padding(.horizontal, edge).padding(.vertical, 18).padding(.bottom, NavBar.room + 20)
            } else { grid(sort == "recent" ? shelf.newest : shelf.byTitle) }
        }.id(sort)       // a new order starts from the top
    }
    private var sortMenu: some View {
        Menu { Picker("Sort by", selection: $sort) { Label("Title", systemImage: "textformat").tag("title"); Label("Author", systemImage: "person").tag("author"); Label("Recently added", systemImage: "clock").tag("recent") } }
            label: { Label(sort == "author" ? "Author" : sort == "recent" ? "Recent" : "Title", systemImage: "arrow.up.arrow.down").font(.system(size: 13.5, weight: .semibold)).fixedSize() }
            .accessibilityLabel("Sort books")
    }
    /// The Mac has room for the authors and the books of the one you pick.
    private var authorsWide: some View {
        let on = author ?? shelf.byAuthor.first?.name ?? ""
        return HStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(shelf.byAuthor, id: \.name) { g in
                        Button { author = g.name } label: {
                            HStack { Text(g.name.isEmpty ? "Other books" : g.name).lineLimit(1); Spacer(); Text("\(g.books.count)").monospacedDigit().foregroundStyle(g.name == on ? .white.opacity(0.8) : p.faint) }
                                .font(.system(size: 16)).foregroundStyle(g.name == on ? .white : p.ink).padding(.horizontal, 12).frame(height: 38)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(g.name == on ? p.accent : .clear)).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .contextMenu { if let b = g.books.first, !b.author.isEmpty { Button { renaming = .author(b) } label: { Label("Rename author", systemImage: "pencil") } } }
                    }
                }.padding(12)
            }.frame(width: 320).overlay(alignment: .trailing) { Rectangle().fill(p.line).frame(width: 1) }
            ScrollView { grid(shelf.byAuthor.first { $0.name == on }?.books ?? []) }.id(on)
        }
    }
    private var authors: some View {
        List(shelf.byAuthor, id: \.name) { g in
            let a = g.name.isEmpty ? "Other books" : g.name
            NavigationLink { AuthorPage(name: g.name) { grid($0) } } label: {
                HStack { Text(a).foregroundStyle(p.ink); Spacer(); Text("\(g.books.count)").foregroundStyle(p.muted) }
            }.listRowBackground(p.pane)
            .contextMenu { if let b = g.books.first, !b.author.isEmpty { Button { renaming = .author(b) } label: { Label("Rename author", systemImage: "pencil") } } }
        }
        .scrollContentBackground(.hidden).listStyle(.plain).navRoom()
    }
    // spacing like Apple Books: two across on a phone, more on a bigger screen, with plenty of room around each book
    private var two: Bool { across == .compact && down == .regular }
    private var gap: CGFloat { two ? 22 : Mac.on ? 34 : 25 }
    private var edge: CGFloat { list ? 16 : two ? 20 : Mac.on ? 36 : 24 }
    private var rows: CGFloat { list ? 0 : Mac.on ? 40 : 28 }
    private var columns: [GridItem] { list ? [GridItem(.flexible())] : two ? Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .top), count: 2) : [GridItem(.adaptive(minimum: Mac.on ? 210 : 158, maximum: Mac.on ? 280 : 220), spacing: gap, alignment: .top)] }
    private func grid(_ books: [Book]) -> some View {
        LazyVGrid(columns: columns, spacing: rows) { ForEach(books) { tile($0) } }.padding(.horizontal, edge).padding(.vertical, 18).padding(.bottom, NavBar.room + 20)
    }
    private func tile(_ b: Book) -> some View {
        Group {
            if list { Button { page = b } label: { BookRow(book: b) }.buttonStyle(.plain).contextMenu { choices(b) } }
            else { BookTile(book: b, open: { page = b }) { choices(b) } }
        }
    }
    @ViewBuilder private func choices(_ b: Book) -> some View {
        let l = shelf.copies(b)
        ForEach(l) { c in Button { reading = c } label: { Label(l.count > 1 ? "Read \(c.label(l))" : "Read", systemImage: "book") } }
        ForEach(l) { c in Button { BookShare.shared.share(c) } label: { Label(l.count > 1 ? "Share \(c.label(l))" : "Share book", systemImage: "square.and.arrow.up") } }
        ForEach(l) { c in Button { renaming = .book(c) } label: { Label(l.count > 1 ? "Rename \(c.label(l))" : "Rename book or author", systemImage: "pencil") } }
    }
}

/// One author's books, kept up to date if one is renamed.
struct AuthorPage<G: View>: View {
    @Environment(\.palette) private var p
    let name: String; @ViewBuilder let grid: ([Book]) -> G
    var body: some View {
        ScrollView { grid(Shelf.shared.byAuthor.first { $0.name == name }?.books ?? []) }.background(p.bg.ignoresSafeArea()).navigationTitle(name.isEmpty ? "Other books" : name).navigationBarTitleDisplayMode(.inline)
    }
}

/// A book's cover, or its name on a colour until there is one.
struct BookCover: View {
    @Environment(AppModel.self) private var m
    let book: Book; let words: Bool; var corner: CGFloat = 6; var whole = false      // whole: the cover's own shape, never cropped
    @State private var got: (id: String, img: UIImage)? = nil
    var body: some View {
        let img = got?.id == book.id ? got?.img : Shelf.shared.cachedCover(book)
        ZStack {
            if let img { Color.clear.overlay { Image(uiImage: img).resizable().scaledToFill() } }       // an odd-shaped cover is cropped, not wider
            else {
                LinearGradient(colors: [Color(hue: book.hue, saturation: 0.35, brightness: 0.55), Color(hue: book.hue, saturation: 0.45, brightness: 0.35)], startPoint: .top, endPoint: .bottom)
                if words { VStack(spacing: 6) {
                    Text(book.title).font(.system(size: Mac.on ? 21 : 17, weight: .semibold, design: .serif)).multilineTextAlignment(.center).lineLimit(6).minimumScaleFactor(0.45)
                    if !book.author.isEmpty { Text(book.author).font(.system(size: Mac.on ? 14 : 11.5)).opacity(0.8).lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center) }
                }.foregroundStyle(.white).padding(.vertical, 10).padding(.leading, 18).padding(.trailing, 10) }
            }
        }
        .aspectRatio(whole ? img.map { $0.size.width / max(1, $0.size.height) } ?? 2 / 3 : 2 / 3, contentMode: .fit).frame(maxWidth: whole ? nil : .infinity)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .task(id: book.id) { let b = book; 
            if Shelf.shared.cachedCover(b) == nil, let i = await Shelf.shared.cover(b, model: m), !Task.isCancelled { got = (b.id, i) }
            guard words, let i = got?.id == b.id ? got?.img : Shelf.shared.cachedCover(b) else { return }
            try? await Task.sleep(for: .milliseconds(400)); if Task.isCancelled { return }       // not for books flying past
            if let s = await Shelf.shared.sharper(b, than: i), !Task.isCancelled { got = (b.id, s) }
        }
    }
}

/// A book as one line of the list.
struct BookRow: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let book: Book
    var body: some View {
        let pct = m.rpos[Shelf.shared.last(book, m).key]?["pct"] as? Double
        HStack(spacing: 12) {
            BookCover(book: book, words: false).frame(width: 38, height: 57)
            VStack(alignment: .leading, spacing: 3) {
                Text(book.title).font(.system(size: 15.5, weight: .medium)).foregroundStyle(p.ink).lineLimit(2).multilineTextAlignment(.leading)
                if !book.author.isEmpty { Text(book.author).font(.system(size: 13)).foregroundStyle(p.muted).lineLimit(1) }
            }
            Spacer(minLength: 8)
            if book.kind == "pdf" { Text("PDF").font(.system(size: 10, weight: .bold)).foregroundStyle(p.muted) }
            if let pct, pct >= 0.01 { Text(pct > 0.995 ? "Finished" : "\(Int(pct * 100))%").font(.system(size: 13).monospacedDigit()).foregroundStyle(p.muted) }
        }
        .padding(.vertical, 8).contentShape(Rectangle())
        .overlay(alignment: .bottom) { Rectangle().fill(p.line).frame(height: 0.5).padding(.leading, 50) }
    }
}

/// A big cover and, under it, only how far you are, a cloud if it isn't on this device, and the menu (as in Apple Books).
struct BookTile<Choices: View>: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let book: Book; let open: () -> Void; @ViewBuilder let choices: () -> Choices
    @State private var away = false
    @State private var getting = false
    var body: some View {
        let shelf = Shelf.shared, pct = m.rpos[shelf.last(book, m).key]?["pct"] as? Double, size: CGFloat = Mac.on ? 15 : 12.5
        VStack(spacing: Mac.on ? 8 : 5) {
            Button(action: open) { StandingBook(book: book, corner: Mac.on ? 4 : 3) }.buttonStyle(.plain).contextMenu { choices() }
                .accessibilityLabel(book.author.isEmpty ? book.title : "\(book.title), \(book.author)")
            HStack(spacing: 0) {
                if let pct { Text(pct > 0.995 ? "Finished" : "\(max(1, Int(pct * 100)))%").monospacedDigit() }
                else if shelf.isNew(book) { Text("NEW").font(.system(size: size - 1.5, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(p.accent)) }
                Spacer(minLength: 4)
                if getting { ProgressView().controlSize(.mini).frame(width: 30, height: 30) }
                else if away { Button(action: get) { Image(systemName: "icloud").frame(width: 30, height: 30).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Download") }
                Menu { choices() } label: { Image(systemName: "ellipsis").font(.system(size: size + 3, weight: .semibold)).frame(width: 34, height: 30, alignment: .trailing).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("More")
            }
            .font(.system(size: size + 0.5)).foregroundStyle(p.muted).frame(height: 30)
        }
        .task(id: book.id) { away = false; for c in shelf.copies(book) { if await shelf.isHere(c) { return } }; if !Task.isCancelled { away = true } }
    }
    private func get() {
        getting = true
        Task { @MainActor in if await Shelf.shared.open(Shelf.shared.last(book, m)) != nil { away = false } else { BookShare.shared.failed = true }; getting = false }
    }
}

// MARK: EPUB
final class Epub {
    let src: any BookSource
    let spine: [String]
    private var at: [String: Int] = [:], names: [String?] = []
    let toc: [(title: String, href: String, depth: Int)]
    init?(_ src: any BookSource) {
        self.src = src
        guard let c = src.text("META-INF/container.xml"), let opfPath = BookFiles.first(#"full-path="([^"]+)""#, c), let opf = src.text(opfPath) else { return nil }
        let base = (opfPath as NSString).deletingLastPathComponent
        var man: [String: (href: String, type: String, props: String)] = [:]
        for tag in BookFiles.all(#"<item\b[^>]*>"#, opf) {
            var a: [String: String] = [:]
            for kv in BookFiles.groups(#"([\w:.-]+)\s*=\s*"([^"]*)""#, tag) where kv.count == 2 { a[kv[0]] = kv[1] }
            if let id = a["id"], let h = a["href"] { man[id] = (BookFiles.join(base, h.removingPercentEncoding ?? h), a["media-type"] ?? "", a["properties"] ?? "") }
        }
        spine = BookFiles.all(#"<itemref\b[^>]*>"#, opf).compactMap { BookFiles.first(#"idref="([^"]+)""#, $0).flatMap { man[$0]?.href } }
        guard !spine.isEmpty else { return nil }
        // contents: EPUB 3 nav, else the NCX
        var t: [(String, String, Int)] = []
        if let nav = man.values.first(where: { $0.props.contains("nav") }), let html = src.text(nav.href) {
            let dir = (nav.href as NSString).deletingLastPathComponent
            let tocPart = BookFiles.first(#"(?s)<nav[^>]*toc[^>]*>(.*?)</nav>"#, html) ?? html
            for g in BookFiles.groups(#"(?s)<a[^>]*href="([^"]+)"[^>]*>(.*?)</a>"#, tocPart) where g.count == 2 {
                t.append((Epub.clean(g[1]), BookFiles.join(dir, g[0].removingPercentEncoding ?? g[0]), 0))
            }
        }
        if t.isEmpty, let ncx = man.values.first(where: { $0.type.contains("ncx") }), let x = src.text(ncx.href) {
            let dir = (ncx.href as NSString).deletingLastPathComponent
            for g in BookFiles.groups(#"(?s)<navLabel>\s*<text>(.*?)</text>\s*</navLabel>\s*<content[^>]*src="([^"]+)""#, x) where g.count == 2 {
                t.append((Epub.clean(g[0]), BookFiles.join(dir, g[1].removingPercentEncoding ?? g[1]), 0))
            }
        }
        toc = t
        for (i, x) in spine.enumerated() where at[x] == nil { at[x] = i }
        // each chapter's name: its own entry in the contents, else the last one before it
        names = Array(repeating: nil, count: spine.count)
        for x in toc { if let i = spineIndex(x.href) { names[i] = x.title } }
        for i in names.indices.dropFirst() where names[i] == nil { names[i] = names[i - 1] }
    }
    static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#160;", with: " ")
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
    func spineIndex(_ href: String) -> Int? {
        at[href.components(separatedBy: "#")[0]]
    }
    /// The contents title for a chapter, if it has one.
    func title(at i: Int) -> String? { names[safe: i] ?? nil }
    static func mime(_ path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "xhtml", "xht": return "application/xhtml+xml"
        case "html", "htm": return "text/html"
        case "css": return "text/css"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        case "webp": return "image/webp"
        case "otf": return "font/otf"
        case "ttf": return "font/ttf"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        default: return "application/octet-stream"
        }
    }
}

/// Serves the book's files to the page as epub://book/<path>.
final class EpubScheme: NSObject, WKURLSchemeHandler {
    let epub: Epub
    init(_ e: Epub) { epub = e }
    func webView(_ w: WKWebView, start task: WKURLSchemeTask) {
        guard let u = task.request.url else { return }
        let path = String(u.path.dropFirst()).removingPercentEncoding ?? String(u.path.dropFirst())
        let d = epub.src.data(path) ?? Data()
        task.didReceive(URLResponse(url: u, mimeType: Epub.mime(path), expectedContentLength: d.count, textEncodingName: "utf-8"))
        task.didReceive(d); task.didFinish()
    }
    func webView(_ w: WKWebView, stop task: WKURLSchemeTask) {}
}
