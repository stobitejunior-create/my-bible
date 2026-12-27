// The book Library: every EPUB and PDF in a folder you pick once in Files (your iCloud Drive "Authors" folder, the same
// one the Mac app uses). Books are listed from file and folder names, so nothing downloads until you open one.
// Covers: the book's own (once it is on the phone), else the small copy the Mac shares through Sync ("cv-<key>").
// Your place in each book syncs as "r-<key>", the same as the Mac app and phone site.
// Books are never copied into the app, the git repo or the phone site.

import SwiftUI
import PDFKit
import WebKit

struct Book: Identifiable, Hashable {
    let id: String; let rel: String; let title: String; let author: String; let kind: String; let file: String; let dir: Bool; let added: Double; let size: Int
    let key: String       // what the Mac app and phone site call this book's reading place and cover
    var hue: Double { Double((Int(BookFiles.jsHash(title + author).suffix(4), radix: 36) ?? 0) % 360) / 360 }
    var dict: [String: Any] { ["id": id, "r": rel, "t": title, "a": author, "k": kind, "f": file, "d": dir, "ad": added, "ky": key, "sz": size] }
    init(id: String, rel: String, title: String, author: String, kind: String, file: String, dir: Bool, added: Double, size: Int = 0, key: String? = nil) {
        self.key = key ?? BookFiles.jsHash(BookFiles.normT(file) + "|" + (kind == "pdf" ? "pdf" : "book"))
        self.id = id; self.rel = rel; self.title = title; self.author = author; self.kind = kind; self.file = file; self.dir = dir; self.added = added; self.size = size
    }
    init?(_ d: [String: Any]) {
        guard let id = d["id"] as? String, let r = d["r"] as? String else { return nil }
        self.init(id: id, rel: r, title: d["t"] as? String ?? "", author: d["a"] as? String ?? "", kind: d["k"] as? String ?? "epub", file: d["f"] as? String ?? "", dir: d["d"] as? Bool ?? false, added: d["ad"] as? Double ?? 0, size: d["sz"] as? Int ?? 0, key: d["ky"] as? String)
    }
}

@Observable
final class Shelf {
    static let shared = Shelf()
    /// Every book in the folder, by author, then title.
    var all: [Book] = [] { didSet { sift() } }
    /// The ones in the Library: all but those you removed (Remove.swift).
    private(set) var books: [Book] = []
    private(set) var away: [Book] = []
    private(set) var removed = Set(UserDefaults.standard.stringArray(forKey: "libRemoved") ?? [])
    func setRemoved(_ s: Set<String>) { if s != removed { removed = s; UserDefaults.standard.set(Array(s), forKey: "libRemoved"); sift() } }
    private func sift() {
        if removed.isEmpty { books = all; away = [] } else { let g = Dictionary(grouping: all) { removed.contains($0.mark) }; books = g[false] ?? []; away = g[true] ?? [] }
        order()
    }
    /// Something that couldn't be put back, to say so.
    var oops = ""
    private(set) var byTitle: [Book] = []
    private(set) var byAuthor: [(name: String, books: [Book])] = []
    private(set) var newest: [Book] = []
    private(set) var byKey: [String: Book] = [:]
    /// One copy of each book in each language, for searching inside them.
    private(set) var toSearch: [Book] = []
    /// Every copy of a book (EPUB, PDF, another edition or language) by any copy's id. The lists show one of them: see Copies.swift.
    private(set) var sets: [String: [Book]] = [:]
    func copies(_ b: Book) -> [Book] { sets[b.id] ?? [b] }
    /// The copies to choose from, without two files that are the same. The one you have been reading stays.
    func versions(_ b: Book, _ m: AppModel) -> [Book] { let l = copies(b); return l.count < 2 ? l : Copies.apart(l.filter { m.rpos[$0.key] != nil } + l).sorted { l.firstIndex(of: $0)! < l.firstIndex(of: $1)! } }
    /// Came in during the last month.
    func isNew(_ b: Book) -> Bool { (copies(b).map(\.added).max() ?? 0) > Date().timeIntervalSince1970 - 30 * 86400 }
    func front(_ b: Book) -> Book { sets[b.id]?.first ?? b }
    /// The copy you read last, or the first one.
    func last(_ b: Book, _ m: AppModel) -> Book { copies(b).filter { m.rpos[$0.key] != nil }.max { ShepDoc.num(m.rpos[$0.key]?["t"]) < ShepDoc.num(m.rpos[$1.key]?["t"]) } ?? front(b) }
    private func order() {
        byKey = Dictionary(books.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let all = Copies.together(books)
        sets = [:]; for g in all where g.count > 1 { for b in g { sets[b.id] = g } }
        toSearch = all.flatMap { g in var t = Set<String>(); return g.count == 1 ? g : g.filter { t.insert($0.tongue).inserted } }
        let heads = Set(all.map { $0[0].id }), books = books.filter { heads.contains($0.id) }
        byTitle = books.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        newest = books.map { b in (b, copies(b).map(\.added).max() ?? 0) }.sorted { $0.1 > $1.1 }.map(\.0)
        byAuthor = Dictionary(grouping: books, by: \.author).map { (name: $0.key, books: $0.value) }
            .sorted { $0.name.isEmpty != $1.name.isEmpty ? $1.name.isEmpty : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    var folderName = UserDefaults.standard.string(forKey: "libraryFolderName") ?? ""
    var scanning = false
    /// The books already on this device, by id, when last looked at.
    private(set) var here: Set<String> = []
    @MainActor func lookHere() async {
        _ = folder; let l = books
        let now = await Task.detached(priority: .userInitiated) { [self] in Set(l.filter(isLocal).map(\.id)) }.value
        if now != here { here = now }
    }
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
           let a = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] { all = a.compactMap { Book($0) }; sift() }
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
        all = []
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
                let keys: [URLResourceKey] = [.isDirectoryKey, .creationDateKey, .fileSizeKey]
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
                    out.append(Book(rel: rel, dir: isDir, added: v?.creationDate?.timeIntervalSince1970 ?? 0, size: isDir ? 0 : v?.fileSize ?? 0))
                }
            }
            return Self.sorted(out)
        }.value
        scanning = false
        if stale { stale = false; return await scan() }        // a book was renamed while looking: look again
        if !found.isEmpty, found != all { all = found; keepList() }       // nothing new: leave the lists as they are
    }
    @ObservationIgnored var stale = false
    func keepList() { if let d = try? JSONSerialization.data(withJSONObject: all.map(\.dict)) { try? d.write(to: caches.appendingPathComponent("books.json")) } }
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
/// What can be opened from the Library.
enum Stop: Hashable { case book(Book), author(String), list(String) }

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
    @State private var removing: Removing? = nil
    @State private var away = false             // the books you removed
    @State private var path: [Stop] = []
    @State private var planning = false         // reading schedules
    @State private var listing = false          // every collection
    @State private var making: Making? = nil
    @State private var author: String? = nil
    @State private var by = SearchBy()
    @State private var inside = BookSearch()
    @State private var searching = false        // the search box is open at the top (the Mac has its own in the window's bar)
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack(path: $path) {
            // a ZStack, not a Group: the search box hangs on this, and it must stay the same box when what is shown changes
            ZStack {
                if !shelf.hasFolder { empty }
                else {
                    if Mac.on { switch tab { case "books": booksPage; case "authors": authorsWide; default: readingPage } } else {
                    VStack(spacing: 0) {
                        // swipe left and right between the three
                        TabView(selection: $tab) {
                            readingPage.tag("reading"); booksPage.tag("books"); authors.tag("authors")
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never)).ignoresSafeArea(edges: .bottom)
                    }
                    .onAppear { if !["reading", "books", "authors"].contains(tab) { tab = "reading" } }
                    }
                    if searching || !q.isEmpty { results.background(GlassBack(quiet: true)).transition(.opacity) }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { if !Mac.on { top } }
            .background(GlassBack(quiet: true))
            .modifier(MacSearch(q: $q))
            .toolbarVisibility(Mac.on ? .automatic : .hidden, for: .navigationBar)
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
                    Menu { options } label: { Image(systemName: shelf.scanning ? "hourglass" : "ellipsis.circle") }
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in if case .success(let u) = r { shelf.setFolder(u) } }
            .task { if shelf.hasFolder { await shelf.scan(); await BookIndex.shared.refresh() } }
            .onAppear { if let q = UserDefaults.standard.string(forKey: "openBook"), path.isEmpty, let b = shelf.byTitle.first(where: { $0.title.hasPrefix(q) }) { path = [.book(b)] } }      // a launch argument only, like openTab
            .navigationDestination(for: Stop.self) { s in
                switch s {
                case .book(let b): BookPage(book: b) { reading = $0 }
                case .author(let a): AuthorPage(name: a) { grid($0) }
                case .list(let id): ListPage(id: id) { grid($0, in: id) }
                }
            }
            .onChange(of: m.libHome) { path = []; q = ""; searching = false }
            .onChange(of: m.libAsk, initial: true) { _, a in guard let a else { return }; m.libAsk = nil; if a == "all" { listing = true } else { path = [.list(a)]; q = ""; searching = false } }
            .onChange(of: path) { _, l in m.libList = l.lazy.compactMap { if case .list(let id) = $0 { id } else { nil } }.first ?? "" }
            .sheet(isPresented: $planning) { PlansView().carry(m, p) }
            .sheet(isPresented: $listing) { ListsSheet { path = [.list($0)] }.carry(m, p) }
            .sheet(item: $making) { ListForm(making: $0) { _ in }.carry(m, p) }
            .modifier(GettingBook())
            .sheet(item: $renaming) { r in RenameSheet(what: r).carry(m, p) }
            .sheet(item: $removing) { RemoveSheet(what: $0).carry(m, p) }
            .sheet(isPresented: $away) { RemovedSheet().carry(m, p) }
            .alert(shelf.oops, isPresented: Binding(get: { !shelf.oops.isEmpty }, set: { if !$0 { shelf.oops = "" } })) { Button("OK") {} }
            .onChange(of: m.libRead, initial: true) { _, b in if let b { m.libRead = nil; reading = b } }
            .fullScreenCover(item: $reading) { b in BookReader(book: b).carry(m, p) }
        }
        .tint(Mac.on ? p.accent : p.ink)
    }

    @ViewBuilder private var options: some View {
        Button { planning = true } label: { Label("Reading schedules", systemImage: "calendar") }
        if shelf.hasFolder {
            if !Mac.on { Section(shelf.scanning ? "Looking for new books…" : "\(shelf.byTitle.count.formatted()) books") {} }
            Picker("View", selection: $list) { Label("Grid", systemImage: "square.grid.2x2").tag(false); Label("List", systemImage: "list.bullet").tag(true) }.pickerStyle(.inline)
            if !Mac.on && tab == "books" { sorts.pickerStyle(.inline) }
            Button { Task { await shelf.scan() } } label: { Label("Look for new books", systemImage: "arrow.clockwise") }
            if !shelf.away.isEmpty { Button { away = true } label: { Label("Removed books", systemImage: "eye.slash") } }
        }
        Button { picking = true } label: { Label(shelf.hasFolder ? "Choose another folder" : "Choose your books folder", systemImage: "folder") }
    }
    /// The top of the phone and iPad page: the three parts by name, search, and everything else behind one button.
    private var top: some View {
        HStack(spacing: 10) {
            if !shelf.hasFolder { name("Library", true); Spacer() }
            else if searching {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .medium)).foregroundStyle(p.muted)
                    TextField("", text: $q, prompt: Text("Title, author, words or a verse").foregroundStyle(p.muted)).font(.system(size: 16)).foregroundStyle(p.ink).focused($typing).submitLabel(.search).autocorrectionDisabled().onSubmit { Recent.add(q) }.task { typing = true }
                    if !q.isEmpty { Button { q = ""; typing = true } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(p.faint) }.buttonStyle(.plain).accessibilityLabel("Clear") }
                }.padding(.horizontal, 14).frame(height: 42).background(Capsule().fill(p.ink.opacity(0.06)))
                Button("Cancel") { typing = false; withAnimation(.snappy) { q = ""; searching = false; by = SearchBy() } }.font(.system(size: 16)).foregroundStyle(p.ink).buttonStyle(.plain)
            } else { ViewThatFits(in: .horizontal) { parts(19); parts(17) } }
        }
        .padding(.horizontal, edge).frame(height: 60).background(p.bg.ignoresSafeArea(edges: .top))
    }
    private func parts(_ size: CGFloat) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: size - 5) {
                ForEach([("reading", "Reading"), ("books", "Books"), ("authors", "Authors")], id: \.0) { x in
                    Button { withAnimation(.snappy) { tab = x.0 } } label: { name(x.1, tab == x.0, size) }.buttonStyle(.plain).accessibilityAddTraits(tab == x.0 ? .isSelected : [])
                }
            }
            Spacer(minLength: 0)
            Button { listing = true } label: { round("rectangle.stack") }.buttonStyle(.plain).accessibilityLabel("Collections")
            Button { withAnimation(.snappy) { searching = true }; typing = true } label: { round("magnifyingglass") }.buttonStyle(.plain).accessibilityLabel("Search")
            Menu { options } label: { round("ellipsis") }.buttonStyle(.plain).accessibilityLabel("More")
        }
    }
    private func name(_ s: String, _ on: Bool, _ size: CGFloat = 19) -> some View {
        Text(s).font(.system(size: size, weight: .bold)).foregroundStyle(on ? p.ink : p.faint).lineLimit(1).fixedSize().frame(height: 44).contentShape(Rectangle())
    }
    private func round(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(p.ink).frame(width: 38, height: 38).contentShape(Circle()).glass(p, Circle(), touch: true)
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
            VStack(alignment: .leading, spacing: 24) {
                if q.trimmingCharacters(in: .whitespaces).isEmpty { Recent { q = $0 } } else {
                    FilterRow(by: $by, search: inside).padding(.horizontal, -18)
                    if !l.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Books").font(.system(size: 19, weight: .bold)).foregroundStyle(p.ink)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 16) {
                                    ForEach(l) { b in
                                        Button { Recent.add(q); go(b) } label: {
                                            VStack(alignment: .leading, spacing: 6) { BookCover(book: b, words: true).frame(width: 104, height: 156); Text(b.title).font(.system(size: 13, weight: .medium)).foregroundStyle(p.ink).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading) }.frame(width: 104, alignment: .leading)
                                        }.buttonStyle(.plain).contextMenu { choices(b) }
                                    }
                                }.frame(height: 200)
                            }.scrollClipDisabled()
                        }
                    }
                    InsideBooks(q: BookQuery(q, exact: by.exact), by: by, search: inside) { Recent.add(q) }
                }
            }.padding(18).frame(maxWidth: 860).frame(maxWidth: .infinity).padding(.bottom, NavBar.room + 20)
        }.scrollDismissesKeyboard(.interactively)
    }
    /// By the name of any copy ("Loyauté" finds Loyalty and Disloyalty) or the author; accents and capitals don't matter.
    private var matches: [Book] {
        func low(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "’", with: "'") }
        let all = low(q).trimmingCharacters(in: CharacterSet(charactersIn: " \"“”")), words = by.exact ? [all] : all.split(separator: " ").map(String.init), test = by.test(m)
        if all.isEmpty { return [] }
        return shelf.byTitle.filter { b in shelf.copies(b).contains { c in guard test(c) else { return false }; let h = low(c.title + " " + c.author); return words.allSatisfy { h.contains($0) } } }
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
                        Section { ForEach(g.books) { tile($0) } } header: { Text(g.name.isEmpty ? "Other books" : g.name).textCase(.uppercase).font(.system(size: Mac.on ? 16 : 13, weight: .semibold)).tracking(1).foregroundStyle(p.ink).frame(maxWidth: .infinity, alignment: .leading).padding(.top, list ? 22 : 8).padding(.bottom, list ? 6 : 16 - rows) }
                    }
                }.padding(.horizontal, edge).padding(.vertical, list ? 2 : 18).padding(.bottom, NavBar.room + 20)
            } else { grid(sort == "recent" ? shelf.newest : shelf.byTitle) }
        }.id(sort)       // a new order starts from the top
    }
    private var sorts: some View {
        Picker("Sort by", selection: $sort) { Label("By title", systemImage: "textformat").tag("title"); Label("By author", systemImage: "person").tag("author"); Label("Recently added", systemImage: "clock").tag("recent") }
    }
    private var sortMenu: some View {
        Menu { sorts }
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
            NavigationLink(value: Stop.author(g.name)) {
                HStack { Text(a).font(.system(size: 16)).foregroundStyle(p.ink); Spacer(); Text("\(g.books.count)").font(.system(size: 14).monospacedDigit()).foregroundStyle(p.muted) }.padding(.vertical, 6)
            }.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: edge, bottom: 4, trailing: edge)).listRowSeparatorTint(p.line)
            .contextMenu { if let b = g.books.first, !b.author.isEmpty { Button { renaming = .author(b) } label: { Label("Rename author", systemImage: "pencil") } } }
        }
        .scrollContentBackground(.hidden).listStyle(.plain).navRoom()
    }
    // spacing like Apple Books: two across on a phone, more on a bigger screen, with plenty of room around each book
    private var two: Bool { across == .compact && down == .regular }
    private var gap: CGFloat { two ? 22 : Mac.on ? 34 : 25 }
    private var edge: CGFloat { two ? 24 : Mac.on ? 36 : 28 }
    private var rows: CGFloat { list ? 0 : Mac.on ? 40 : 28 }
    private var columns: [GridItem] { list ? [GridItem(.flexible())] : two ? Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .top), count: 2) : [GridItem(.adaptive(minimum: Mac.on ? 210 : 158, maximum: Mac.on ? 280 : 220), spacing: gap, alignment: .top)] }
    private func go(_ b: Book) { if path.last != .book(b) { path.append(.book(b)) } }
    private func grid(_ books: [Book], in id: String? = nil) -> some View {
        LazyVGrid(columns: columns, spacing: rows) { ForEach(books) { tile($0, in: id) } }.padding(.horizontal, edge).padding(.vertical, list ? 2 : 18).padding(.bottom, NavBar.room + 20)
    }
    private func tile(_ b: Book, in l: String? = nil) -> some View {
        Group {
            if list { BookRow(book: b, open: { go(b) }) { choices(b, in: l) } }
            else { BookTile(book: b, open: { go(b) }) { choices(b, in: l) } }
        }
    }
    @ViewBuilder private func choices(_ b: Book, in list: String? = nil) -> some View {
        let l = shelf.versions(b, m)
        each(l, "Read", "book") { reading = $0 }
        ListChoices(book: b) { making = $0 }
        if let list, list != "want", let x = m.list(list), !x.smart { Button { m.put(b, in: list, false) } label: { Label("Remove from \(x.name)", systemImage: "minus.circle") } }
        each(l, "Share book", "square.and.arrow.up") { BookShare.shared.share($0) }
        each(l, "Rename book or author", "pencil") { renaming = .book($0) }
        Divider()
        Button(role: .destructive) { removing = Removing(copies: shelf.copies(b)) } label: { Label("Delete book", systemImage: "trash") }
    }
    /// One button, or a menu of the copies when there are more.
    @ViewBuilder private func each(_ l: [Book], _ name: String, _ icon: String, _ go: @escaping (Book) -> Void) -> some View {
        if l.count > 1 { Menu { ForEach(l) { c in Button(c.label(l)) { go(c) } } } label: { Label(name, systemImage: icon) } }
        else if let b = l.first { Button { go(b) } label: { Label(name, systemImage: icon) } }
    }
}

/// One author's books, kept up to date if one is renamed.
struct AuthorPage<G: View>: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let name: String; @ViewBuilder let grid: ([Book]) -> G
    var body: some View {
        ScrollView { grid(Shelf.shared.byAuthor.first { $0.name == name }?.books ?? []) }.background(GlassBack(quiet: true)).toolbarVisibility(.visible, for: .navigationBar).onChange(of: Shelf.shared.byAuthor.contains { $0.name == name }) { _, on in if !on { dismiss() } }.navigationTitle(name.isEmpty ? "Other books" : name).navigationBarTitleDisplayMode(.inline)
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
        .onDisappear { got = nil }
        .task(id: book.id) { let b = book
            // held on to while it is on screen: the shared store is emptied when the phone runs low or you leave the app
            if got?.id != b.id { if let i = Shelf.shared.cachedCover(b) { got = (b.id, i) } else if let i = await Shelf.shared.cover(b, model: m), !Task.isCancelled { got = (b.id, i) } }
            guard words, let i = got?.id == b.id ? got?.img : Shelf.shared.cachedCover(b) else { return }
            try? await Task.sleep(for: .milliseconds(400)); if Task.isCancelled { return }       // not for books flying past
            if let s = await Shelf.shared.sharper(b, than: i), !Task.isCancelled { got = (b.id, s) }
        }
    }
}

/// Search in the window's own bar, on the Mac only.
private struct MacSearch: ViewModifier { @Binding var q: String
    func body(content: Content) -> some View { if Mac.on { content.searchable(text: $q, prompt: "Title, author, words or a verse") } else { content } } }

/// A book as one line of the list: its cover standing in its own shape, and beside it the name, the author and how far you are (as in Apple Books).
struct BookRow<Choices: View>: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let book: Book; let open: () -> Void; @ViewBuilder let choices: () -> Choices
    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                StandingBook(book: book, corner: 2.5, small: true).frame(width: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(book.title).font(.system(size: 15)).foregroundStyle(p.ink).lineLimit(2).multilineTextAlignment(.leading)
                    Group {
                        if !book.author.isEmpty { Text(book.author).font(.system(size: 13)).lineLimit(1) }
                        BookState(book: book, size: 13)
                    }.foregroundStyle(p.muted).padding(.trailing, 64)
                }
                Spacer(minLength: 0)
            }.padding(.vertical, 13).contentShape(Rectangle())
        }
        .buttonStyle(.plain).contextMenu { choices() }
        .overlay(alignment: .bottomTrailing) { BookButtons(book: book, size: 16, choices: choices).padding(.bottom, 10) }
        .overlay(alignment: .bottom) { Rectangle().fill(p.line).frame(height: 0.7) }
    }
}

/// A big cover and, under it, only how far you are, a cloud if it isn't on this device, and the menu (as in Apple Books).
struct BookTile<Choices: View>: View {
    @Environment(\.palette) private var p
    let book: Book; let open: () -> Void; @ViewBuilder let choices: () -> Choices
    var body: some View {
        let size: CGFloat = Mac.on ? 15 : 12.5
        VStack(spacing: Mac.on ? 8 : 5) {
            Button(action: open) { StandingBook(book: book, corner: Mac.on ? 4 : 3) }.buttonStyle(.plain).contextMenu { choices() }
                .accessibilityLabel(book.author.isEmpty ? book.title : "\(book.title), \(book.author)")
            HStack(spacing: 0) { BookState(book: book, size: size + 0.5); Spacer(minLength: 4); BookButtons(book: book, size: size + 3, choices: choices) }
                .foregroundStyle(p.muted).frame(height: 30)
        }
    }
}

/// How far you are in a book, or that it is new.
private struct BookState: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let book: Book; let size: CGFloat
    var body: some View {
        let shelf = Shelf.shared
        let pct = m.rpos[shelf.last(book, m).key]?["pct"] as? Double, done = m.finished(book)
        if done || pct != nil { Text(done ? "Finished" : "\(min(99, max(1, Int((pct ?? 0) * 100))))%").font(.system(size: size).monospacedDigit()) }
        else if shelf.isNew(book) { Text("NEW").font(.system(size: size - 2, weight: .bold)).foregroundStyle(p.bg).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(p.ink)) }
    }
}
/// The cloud, if the book isn't on this device, and the menu.
private struct BookButtons<Choices: View>: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let book: Book; let size: CGFloat; @ViewBuilder let choices: () -> Choices
    @State private var away = false
    @State private var getting = false
    var body: some View {
        let shelf = Shelf.shared
        HStack(spacing: 0) {
            if getting { ProgressView().controlSize(.mini).frame(width: 30, height: 30) }
            else if away { Button(action: get) { Image(systemName: "icloud").font(.system(size: size - 1)).frame(width: 30, height: 30).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Download") }
            Menu { choices() } label: { Image(systemName: "ellipsis").font(.system(size: size, weight: .semibold)).frame(width: 34, height: 30, alignment: .trailing).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("More")
        }
        .foregroundStyle(p.muted)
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
    /// Copy-protected: its pages are scrambled, and only the app it came from can open it.
    let locked: Bool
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
        for (i, x) in spine.enumerated() where at[x] == nil { at[x] = i }
        toc = Epub.mend(t, spine, at, src)
        locked = Epub.scrambled(src, spine)
        // each chapter's name: its own entry in the contents, else the last one before it
        names = Array(repeating: nil, count: spine.count)
        for x in toc { if let i = spineIndex(x.href) { names[i] = x.title } }
        for i in names.indices.dropFirst() where names[i] == nil { names[i] = names[i - 1] }
    }
    static func clean(_ s: String) -> String {
        letters(s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
    private static let code = try! NSRegularExpression(pattern: "&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z]{2,10});")
    /// The letters that codes like &#8217; and &quot; stand for. Some books have them coded twice (&amp;#8217;).
    static func letters(_ s: String) -> String {
        var s = s
        for _ in 0..<2 where s.contains("&") {
            var out = "", at = s.startIndex
            for m in code.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                guard let r = Range(m.range, in: s) else { continue }
                let e = String(s[r].dropFirst().dropLast()), n = e.hasPrefix("#x") || e.hasPrefix("#X") ? UInt32(e.dropFirst(2), radix: 16) : e.hasPrefix("#") ? UInt32(e.dropFirst()) : nil
                let c = e.hasPrefix("#") ? n.flatMap(Unicode.Scalar.init).map { $0.value == 160 ? " " : $0.value == 173 ? "" : String(Character($0)) } : e == "rsquo" ? "’" : e == "lsquo" ? "‘" : BookText.names[e]
                out += s[at..<r.lowerBound] + (c ?? String(s[r])); at = r.upperBound
            }
            s = out + s[at...]
        }
        return s
    }
    /// Contents entries that point at a file that isn't one of the pages: books that were cut into smaller files, or put together
    /// again, often keep the old names. Find where each one is now; what can't be found is left out.
    private static func mend(_ t: [(String, String, Int)], _ spine: [String], _ at: [String: Int], _ src: any BookSource) -> [(title: String, href: String, depth: Int)] {
        func file(_ h: String) -> String { h.components(separatedBy: "#")[0] }
        guard t.contains(where: { at[file($0.1)] == nil }) else { return t.map { (title: $0.0, href: $0.1, depth: $0.2) } }
        func tail(_ s: String) -> String { ((s.removingPercentEncoding ?? s) as NSString).lastPathComponent }
        func stem(_ s: String) -> (name: String, n: Int) {       // "Book_split_003.html" is part 3 of "Book"
            let b = (tail(s) as NSString).deletingPathExtension
            guard let r = b.range(of: #"_split_\d+$"#, options: .regularExpression) else { return (b, 0) }
            return (String(b[..<r.lowerBound]), Int(b[r].dropFirst(7)) ?? 0)
        }
        let parts = spine.map(stem); var text: [Int: String] = [:]
        return t.compactMap { x in
            let f = file(x.1), id = x.1.contains("#") ? x.1.components(separatedBy: "#").last ?? "" : ""
            if at[f] != nil { return (title: x.0, href: x.1, depth: x.2) }
            if let i = spine.firstIndex(where: { tail($0) == tail(f) }) { return (title: x.0, href: spine[i] + (id.isEmpty ? "" : "#" + id), depth: x.2) }
            let s = stem(f), mine = parts.indices.filter { parts[$0].name == s.name }
            if !id.isEmpty, let i = mine.first(where: { i in
                if text[i] == nil { text[i] = src.text(spine[i]) ?? "" }
                return text[i]!.contains("id=\"\(id)\"") || text[i]!.contains("name=\"\(id)\"")
            }) { return (title: x.0, href: spine[i] + "#" + id, depth: x.2) }
            return mine.first { parts[$0].n >= s.n }.map { (title: x.0, href: spine[$0], depth: x.2) }
        }
    }
    /// Only fonts are often scrambled, which is no trouble, so look at the pages themselves.
    private static func scrambled(_ src: any BookSource, _ spine: [String]) -> Bool {
        guard let t = src.text("META-INF/encryption.xml") else { return false }
        let names = Set(BookFiles.groups(#"URI\s*=\s*"([^"]+)""#, t).compactMap { $0.first.map { $0.removingPercentEncoding ?? $0 } })
        let listed = spine.filter(names.contains); guard !listed.isEmpty else { return false }
        let bad = listed.prefix(6).filter { p in
            guard let d = src.data(p)?.prefix(600), !d.isEmpty else { return false }
            if d.starts(with: [0xFF, 0xFE]) || d.starts(with: [0xFE, 0xFF]) { return false }
            return d.filter { $0 < 32 && $0 != 9 && $0 != 10 && $0 != 13 }.count * 40 > d.count       // real pages have none of these
        }
        return bad.count * 2 > listed.prefix(6).count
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
