// Renaming a book or an author in the Library changes the real file or folder in your books folder, so it shows everywhere
// (Files, Finder, your other devices). A book's author is the folder it is in. Nothing is ever written over or deleted.

import SwiftUI

extension Book {
    /// The author's folder: the first folder, or the second when the first is just a letter (K/Kenneth Hagin).
    static func home(_ rel: String) -> String {
        let p = rel.split(separator: "/").map(String.init)
        return p.count > 2 && p[0].count == 1 ? p[0] + "/" + p[1] : p.count > 1 ? p[0] : ""
    }
    var home: String { Self.home(rel) }
    init(rel: String, dir: Bool, added: Double, size: Int = 0) {
        let name = (rel as NSString).lastPathComponent, file = (name as NSString).deletingPathExtension
        let author = (Self.home(rel) as NSString).lastPathComponent.trimmingCharacters(in: .whitespaces)
        self.init(id: BookFiles.fnv(rel), rel: rel, title: BookFiles.title(file, author), author: author, kind: (name as NSString).pathExtension.lowercased(), file: file, dir: dir, added: added, size: size)
    }
}

struct Oops: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

enum BookNames {
    /// A name the disk accepts. ": " is kept as "_ ", which the Library shows as ": " again.
    static func safe(_ s: String) -> String {
        var t = s.replacingOccurrences(of: ": ", with: "_ ").replacingOccurrences(of: ":", with: "_").replacingOccurrences(of: "/", with: "-")
        t = t.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        while t.hasPrefix(".") { t.removeFirst() }
        while t.utf8.count > 220 { t.removeLast() }
        return t.trimmingCharacters(in: .whitespaces)
    }
    private static func same(_ a: String, _ b: String) -> Bool { a.precomposedStringWithCanonicalMapping.compare(b.precomposedStringWithCanonicalMapping, options: .caseInsensitive) == .orderedSame }
    /// Is something there, on this device or still in iCloud?
    static func there(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) || FileManager.default.fileExists(atPath: waiting(u).path) }
    private static func waiting(_ u: URL) -> URL { u.deletingLastPathComponent().appendingPathComponent(".\(u.lastPathComponent).icloud") }

    /// Move one file or folder, telling iCloud and other apps. Never replaces anything.
    static func move(_ root: URL, _ from: String, _ to: String) throws {
        let a = root.appendingPathComponent(from), b = root.appendingPathComponent(to)
        if from == to { return }
        let onlyCase = same(from, to)
        if !onlyCase, there(b) { throw Oops("There’s already “\(b.deletingPathExtension().lastPathComponent)” there.") }
        try FileManager.default.createDirectory(at: b.deletingLastPathComponent(), withIntermediateDirectories: true)
        let c = NSFileCoordinator(); var err: NSError?, fail: Error?
        c.coordinate(writingItemAt: a, options: .forMoving, writingItemAt: b, options: [], error: &err) { x, y in
            c.item(at: x, willMoveTo: y)
            if onlyCase || FileManager.default.fileExists(atPath: x.path) {
                // RENAME_EXCL: refuse if something turned up there in the meantime
                if (onlyCase ? rename(x.path, y.path) : renamex_np(x.path, y.path, UInt32(RENAME_EXCL))) != 0 {
                    if onlyCase || errno == EEXIST { fail = Oops(String(cString: strerror(errno))) } else { do { try FileManager.default.moveItem(at: x, to: y) } catch { fail = error } }
                }
            } else { do { try FileManager.default.moveItem(at: x, to: y) } catch { try? FileManager.default.startDownloadingUbiquitousItem(at: x); fail = Oops("This book is still in iCloud. It’s downloading now: try again in a minute.") } }
            if fail == nil { c.item(at: x, didMoveTo: y) }
        }
        if let e = fail ?? err { throw e }
    }
    /// Rename an author's folder. If the new name already has a folder, the books go in with those.
    /// Gives back each moved path (old start, new start) and how many things had to stay because of a clash.
    static func author(_ root: URL, _ home: String, _ name: String, homes: [String]) throws -> (moved: [(String, String)], stayed: Int) {
        let up = (home as NSString).deletingLastPathComponent, plain = up.isEmpty ? name : up + "/" + name
        let dest = same(plain, home) ? plain : place(root, name, homes.filter { $0 != home }) ?? plain
        if same(dest, home) || !there(root.appendingPathComponent(dest)) { try move(root, home, dest); return ([(home, dest)], 0) }
        var moved: [(String, String)] = [], stayed = 0
        for n in try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(home).path) where n != ".DS_Store" {
            let n = n.hasPrefix(".") && n.hasSuffix(".icloud") ? String(n.dropFirst().dropLast(7)) : n
            do { try move(root, home + "/" + n, dest + "/" + n); moved.append((home + "/" + n, dest + "/" + n)) } catch { stayed += 1 }
        }
        if stayed == 0 { rmdir(root.appendingPathComponent(home).path) }       // only goes if it is empty
        return (moved, stayed)
    }
    /// The folder an author already has.
    static func place(_ root: URL, _ name: String, _ homes: [String]) -> String? {
        homes.first { same(($0 as NSString).lastPathComponent, name) } ?? (try? FileManager.default.contentsOfDirectory(atPath: root.path))?.first { same($0, name) }
    }
    /// Where a book goes for a new title and author.
    static func path(_ b: Book, _ title: String, _ author: String, _ root: URL, _ homes: [String]) -> String {
        let moving = author != b.author
        let home = !moving ? (b.rel as NSString).deletingLastPathComponent : author.isEmpty ? "" : place(root, safe(author), homes) ?? safe(author)
        let file = BookFiles.title(b.file, author) == title ? b.file : safe(title)
        return (home.isEmpty ? "" : home + "/") + file + "." + (b.rel as NSString).pathExtension
    }
}

extension Shelf {
    @MainActor func rename(_ b: Book, title: String, author: String, model: AppModel) async throws {
        guard let root = folder else { throw Oops("Choose your books folder first.") }
        let homes = Array(Set(all.map(\.home))).filter { !$0.isEmpty }
        let to = try await Task.detached { let to = BookNames.path(b, title, author, root, homes); try BookNames.move(root, b.rel, to); return to }.value
        took([(b.rel, to)], model)
    }
    @MainActor func renameAuthor(_ b: Book, to name: String, model: AppModel) async throws {
        guard let root = folder else { throw Oops("Choose your books folder first.") }
        var stayed = 0
        for home in Set(all.filter { $0.author == b.author }.map(\.home)).sorted() {       // usually one folder, but there can be two
            let homes = Array(Set(all.map(\.home))).filter { !$0.isEmpty }
            let r = try await Task.detached { try BookNames.author(root, home, BookNames.safe(name), homes: homes) }.value
            took(r.moved, model); stayed += r.stayed
        }
        if stayed > 0 { throw Oops("\(stayed) \(stayed == 1 ? "book" : "books") stayed under \(b.author), because \(name) already has one with the same name.") }
    }
    /// Carry each moved book's cover and reading place over to its new name.
    @MainActor private func took(_ moved: [(String, String)], _ m: AppModel) {
        var hid: [(Book, Book)] = []
        all = Self.sorted(all.map { b in
            guard let (from, to) = moved.first(where: { b.rel == $0.0 || b.rel.hasPrefix($0.0 + "/") }) else { return b }
            let n = Book(rel: to + b.rel.dropFirst(from.count), dir: b.dir, added: b.added, size: b.size)
            let c = caches.appendingPathComponent("covers")
            if n.id != b.id { try? FileManager.default.copyItem(at: c.appendingPathComponent(b.id + ".jpg"), to: c.appendingPathComponent(n.id + ".jpg")) }
            if removed.contains(b.mark) { hid.append((b, n)) }
            m.renamed(b, n); return n
        })
        m.putBack(hid.map(\.0)); m.removeBooks(hid.map(\.1))       // a removed book in that folder stays removed
        keepList(); stale = scanning; m.persist()
    }
}

extension AppModel {
    /// Your place in a book goes by its file name, so it moves to the new one. The old and new names are kept too ("name:…",
    /// shared like places), so Shuffle still finds the book.
    func renamed(_ a: Book, _ b: Book) {
        if var d = rpos[a.key] { d["title"] = b.title; d["author"] = b.author; d["fn"] = b.file; if a.key == b.key { d["t"] = now }; if ShepDoc.num(d["t"]) >= ShepDoc.num(rpos[b.key]?["t"]) { rpos[b.key] = d; put("r-" + b.key, d) } }
        let x = a.file.precomposedStringWithCanonicalMapping, y = b.file.precomposedStringWithCanonicalMapping
        if x != y { rpos["name:" + x] = ["to": y, "t": now] }
    }
    /// Books renamed somewhere else (another device, or many at once on the Mac): take your place over to the new name.
    func followNames() {
        for (k, d) in rpos where k.hasPrefix("name:") {
            guard let to = d["to"] as? String else { continue }
            for kind in ["book", "pdf"] {
                let a = BookFiles.jsHash(BookFiles.normT(String(k.dropFirst(5))) + "|" + kind), b = BookFiles.jsHash(BookFiles.normT(to) + "|" + kind)
                if a != b, var x = rpos[a], ShepDoc.num(x["t"]) > ShepDoc.num(rpos[b]?["t"]) { x["fn"] = to; rpos[b] = x }
            }
        }
    }
    /// Every name a book has had since it was called this.
    func namesNow(_ file: String) -> Set<String> {
        var out: Set<String> = [file], at = file
        while let n = rpos["name:" + at]?["to"] as? String, out.insert(n).inserted { at = n }
        return out
    }
}

// MARK: the form
enum Renaming: Identifiable { case book(Book), author(Book)
    var id: String { switch self { case .book(let b): "b" + b.id; case .author(let b): "a" + b.author } } }

struct RenameSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let what: Renaming
    @State private var title = ""
    @State private var author = ""
    @State private var everyone = false
    @State private var busy = false
    @State private var error = ""
    private var b: Book { switch what { case .book(let b), .author(let b): b } }
    private var whole: Bool { if case .author = what { true } else { false } }
    private var t: String { title.trimmingCharacters(in: .whitespaces) }
    private var a: String { author.trimmingCharacters(in: .whitespaces) }
    private var count: Int { Shelf.shared.books.filter { $0.author == b.author }.count }
    private var all: Bool { whole || (everyone && a != b.author && !b.author.isEmpty && count > 1) }
    private var ok: Bool { !busy && (whole || !BookNames.safe(t).isEmpty) && (a.isEmpty ? !all && b.author.isEmpty : !BookNames.safe(a).isEmpty) && (a != b.author || (!whole && t != b.title)) }
    var body: some View {
        NavigationStack {
            Form {
                if !whole { Section("Title") { TextField("Title", text: $title, axis: .vertical) }.listRowBackground(p.pane) }
                Section {
                    TextField("Author", text: $author)
                    if !whole, a != b.author, !b.author.isEmpty, count > 1 {
                        Picker("Change it for", selection: $everyone) { Text("This book").tag(false); Text("All \(count) books").tag(true) }
                    }
                } header: { Text("Author") } footer: {
                    Text(whole ? "Renames the folder for \(count == 1 ? "1 book" : "\(count) books"). If the new name already has a folder, the books go in with those." : "This renames the real file. A new author moves it to that author’s folder.")
                }.listRowBackground(p.pane)
                if !error.isEmpty { Section { Text(error).foregroundStyle(p.red) }.listRowBackground(p.pane) }
            }
            .autocorrectionDisabled()
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle(whole ? "Rename author" : "Rename book").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button("Save") { save() }.disabled(!ok) } }
            }
        }
        .tint(p.accent).presentationDetents(whole ? [.medium] : [.medium, .large]).interactiveDismissDisabled(busy)
        .onAppear { title = b.title; author = b.author }
    }
    private func save() {
        busy = true; error = ""
        Task { @MainActor in
            defer { busy = false }
            do {
                if !all { try await Shelf.shared.rename(b, title: t, author: a, model: m) }
                else {
                    // the title first, while the book is still where it was
                    var now = b
                    if !whole, t != b.title { try await Shelf.shared.rename(b, title: t, author: b.author, model: m); now = Shelf.shared.books.first { $0.author == b.author } ?? b }
                    try await Shelf.shared.renameAuthor(now, to: a, model: m)
                }
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
