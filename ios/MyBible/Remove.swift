// Deleting a book. It can just leave the Library (the file stays where it is, and "Removed books" puts it back), or the file can go too.
// A removed book is kept with the reading places as "hid:<its path>", so it is gone on your other devices as well.
// A deleted file goes to the Trash (Recently Deleted on the phone), never straight away for good unless you say so.

import SwiftUI

extension Book {
    /// The same on every device: accents can be written two ways in a file's name.
    var mark: String { Self.mark(rel) }
    static func mark(_ rel: String) -> String { BookFiles.fnv(rel.precomposedStringWithCanonicalMapping) }
}

extension AppModel {
    func removeBooks(_ l: [Book]) { for b in l { note("hid:" + b.mark, ["on": true, "rel": b.rel.precomposedStringWithCanonicalMapping]) } }
    func putBack(_ l: [Book]) { for b in l where rpos["hid:" + b.mark]?["on"] as? Bool == true { note("hid:" + b.mark, ["on": false]) } }
    /// Tell the Library which books you removed, here or on another device.
    func tellShelf() { Shelf.shared.setRemoved(Set(rpos.compactMap { k, d in k.hasPrefix("hid:") && d["on"] as? Bool == true ? String(k.dropFirst(4)) : nil })) }
}

enum BookBin {
    struct Gone: Sendable { let was: URL, now: URL? }
    struct NoBin: Error {}
    static let kindle = ["mobi", "azw", "azw3"]
    /// "River Glory (1409)": a folder made for one book.
    private static func own(_ dir: String) -> Bool { dir.range(of: #" \(\d+\)$"#, options: .regularExpression) != nil }
    private static func inside(_ u: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: u.path)) ?? []).map { $0.hasPrefix(".") && $0.hasSuffix(".icloud") ? String($0.dropFirst().dropLast(7)) : $0 }.filter { $0 != ".DS_Store" }
    }
    private static func ext(_ s: String) -> String { (s as NSString).pathExtension.lowercased() }
    /// The Kindle files these books came from: in a folder made for the book, with no other book in it.
    static func originals(_ l: [Book], _ root: URL) -> [String] {
        let mine = Set(l.map { $0.rel.precomposedStringWithCanonicalMapping })
        return Set(l.map { ($0.rel as NSString).deletingLastPathComponent }).filter(own).sorted().flatMap { d -> [String] in
            let f = inside(root.appendingPathComponent(d))
            if f.contains(where: { ["epub", "pdf"].contains(ext($0)) && !mine.contains((d + "/" + $0).precomposedStringWithCanonicalMapping) }) { return [] }
            return f.filter { kindle.contains(ext($0)) }.sorted().map { d + "/" + $0 }
        }
    }
    /// To the Trash, or away for good. A file that has already gone is fine.
    private static func drop(_ u: URL, good: Bool) throws -> Gone? {
        guard BookNames.there(u) else { return nil }
        var err: NSError?, fail: Error?, now: URL?
        NSFileCoordinator().coordinate(writingItemAt: u, options: .forDeleting, error: &err) { x in
            do {
                if good { try FileManager.default.removeItem(at: x) } else { var r: NSURL?; try FileManager.default.trashItem(at: x, resultingItemURL: &r); now = r as URL? }
            } catch { fail = error }
        }
        if fail ?? err != nil {
            if !FileManager.default.fileExists(atPath: u.path) {
                guard BookNames.there(u) else { return nil }
                try? FileManager.default.startDownloadingUbiquitousItem(at: u); throw Oops("This book is still in iCloud. It’s downloading now: try again in a minute.")
            }
            if good { throw fail ?? err! }
            throw NoBin()
        }
        return Gone(was: u, now: now)
    }
    /// Delete files, by their paths. What did go is always given back, also when one couldn't.
    static func delete(_ rels: [String], _ root: URL, good: Bool) -> (gone: [Gone], left: [String], error: Error?) {
        var gone: [Gone] = []
        for (i, r) in rels.enumerated() {
            do { if let g = try drop(root.appendingPathComponent(r), good: good) { gone.append(g) } } catch { return (gone, Array(rels[i...]), error) }
        }
        // the folder made for the book, when only its details are left in it
        for d in Set(rels.map { ($0 as NSString).deletingLastPathComponent }).filter(own) {
            let u = root.appendingPathComponent(d), f = inside(u)
            if FileManager.default.fileExists(atPath: u.path), f.allSatisfy({ ["opf", "jpg"].contains(ext($0)) }), let g = try? drop(u, good: good) { gone.append(g) }
        }
        return (gone, [], nil)
    }
    /// Out of the Trash again, the last one first (a folder before what was in it).
    static func back(_ l: [Gone]) throws {
        for g in l.reversed() {
            guard let now = g.now else { throw NoBin() }
            var err: NSError?, fail: Error?
            NSFileCoordinator().coordinate(writingItemAt: now, options: .forMoving, writingItemAt: g.was, options: [], error: &err) { a, b in
                do { try FileManager.default.createDirectory(at: b.deletingLastPathComponent(), withIntermediateDirectories: true); try FileManager.default.moveItem(at: a, to: b) } catch { fail = error }
            }
            if let e = fail ?? err { throw e }
        }
    }
}

extension Shelf {
    /// Is the books folder in iCloud?
    var inCloud: Bool { folder.map { FileManager.default.isUbiquitousItem(at: $0) } ?? false }
    /// Every file of this version: one that is exactly the same shows only once, so it goes along.
    static func files(_ c: Book, of l: [Book], rows: [Book]) -> [Book] { l.filter { $0 == c || (c.size > 0 && $0.size == c.size && $0.kind == c.kind && $0.tongue == c.tongue && !rows.contains($0)) } }
    /// Delete the files of these books (and their Kindle files). Gives back the paths that are still there if it stopped.
    @MainActor func delete(_ l: [Book], and more: [String], good: Bool, model m: AppModel) async -> (left: [String], error: Error?) {
        guard let root = folder else { return ([], Oops("Choose your books folder first.")) }
        let rels = more + l.map(\.rel), r = await Task.detached(priority: .userInitiated) { BookBin.delete(rels, root, good: good) }.value
        let left = Set(r.left), went = l.filter { !left.contains($0.rel) }, hid = went.filter { removed.contains($0.mark) }
        let ids = Set(went.map(\.id)); all.removeAll { ids.contains($0.id) }; keepList(); stale = scanning
        m.putBack(hid)       // nothing to remember about a file that is gone
        if !r.gone.isEmpty, r.gone.allSatisfy({ $0.now != nil }), r.error == nil {
            withAnimation(.snappy) { m.undo = Undo(text: Mac.on ? "Moved to the Trash" : "Moved to Recently Deleted") {
                Task { @MainActor in
                    do {
                        try await Task.detached { try BookBin.back(r.gone) }.value
                        let have = Set(self.all.map(\.id)); self.all = Self.sorted(self.all + went.filter { !have.contains($0.id) }); self.keepList(); self.stale = self.scanning; m.removeBooks(hid)
                    } catch { self.oops = "Couldn’t put it back from here. Look in \(Mac.on ? "the Trash" : "Recently Deleted in the Files app")."; await self.scan() }
                }
            } }
        }
        return (r.left, r.error)
    }
}

// MARK: the question
/// A book to delete: its copies on the shelf, or the ones already removed from it.
struct Removing: Identifiable { let copies: [Book]; var hidden = false; var id: String { copies.map(\.id).joined() } }

struct RemoveSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let what: Removing
    @State private var off: Set<String> = []        // versions to keep
    @State private var kindle: [String] = []
    @State private var withKindle = true
    @State private var busy = false
    @State private var error = ""
    @State private var good = false                 // there is no Trash: ask before deleting for good
    @State private var tall: CGFloat = 420
    private var rows: [Book] { what.hidden ? Copies.apart(what.copies) : Shelf.shared.versions(what.copies[0], m) }
    private var picked: [Book] { let r = rows; return r.filter { !off.contains($0.id) }.flatMap { Shelf.files($0, of: what.copies, rows: r) } }
    private var extra: [String] { withKindle ? kindle : [] }
    var body: some View {
        let r = rows, l = picked, b = what.copies[0], n = l.count + extra.count, place = Shelf.shared.inCloud ? "iCloud" : "your books folder"
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        BookCover(book: b, words: false, corner: 4).frame(width: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(b.title).font(.system(size: 17, weight: .semibold, design: .serif)).foregroundStyle(p.ink).lineLimit(3)
                            if !b.author.isEmpty { Text(b.author).font(.system(size: 14)).foregroundStyle(p.muted).lineLimit(1) }
                        }
                    }
                    if r.count > 1 || !kindle.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            if r.count > 1 { Text("Which versions?").font(.system(size: 14, weight: .semibold)).foregroundStyle(p.muted) }
                            VStack(spacing: 0) {
                                if r.count > 1 { ForEach(r) { c in
                                    if c != r[0] { line }
                                    tick(c.label(r), twin(c, r), !off.contains(c.id)) { if off.contains(c.id) { off.remove(c.id) } else { off.insert(c.id) } }
                                } }
                                if !kindle.isEmpty {
                                    if r.count > 1 { line }
                                    tick(kindle.count == 1 ? "Kindle file" : "\(kindle.count) Kindle files", "Goes too if you delete the \(l.count == 1 ? "file" : "files")", withKindle) { withKindle.toggle() }
                                }
                            }.pane(p, RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    VStack(spacing: 10) {
                        if !what.hidden {
                            choice("Remove from Library", "The \(l.count == 1 ? "file stays" : "files stay") in \(place). You can put \(l.count == 1 ? "it" : "them") back from Removed books.", "eye.slash", p.ink) { hide() }
                        }
                        choice(n > 1 ? "Delete \(n) files from \(place)" : "Delete from \(place)\(what.hidden ? "" : " too")", "Gone from all your devices. You can get \(n > 1 ? "them" : "it") back from \(Mac.on ? "the Trash" : "Recently Deleted in the Files app").", "trash", p.red) { wipe(false) }
                    }.disabled(l.isEmpty || busy).opacity(l.isEmpty || busy ? 0.5 : 1)
                    if busy { HStack(spacing: 10) { ProgressView(); Text("Deleting…").font(.system(size: 14)).foregroundStyle(p.muted) } }
                    if !error.isEmpty { Text(error).font(.system(size: 14)).foregroundStyle(p.red) }
                }
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 + 64 }
            }
            .scrollBounceBehavior(.basedOnSize).background(GlassBack())
            .navigationTitle(what.hidden ? "Delete file" : "Delete book").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) } }
        }
        .tint(p.accent).presentationDetents([.height(min(tall, 760)), .large]).interactiveDismissDisabled(busy)
        .task(id: l.map(\.id)) {
            guard let root = Shelf.shared.folder else { return }
            let k = await Task.detached { BookBin.originals(l, root) }.value; if !Task.isCancelled { withAnimation(.snappy) { kindle = k } }
        }
        .alert("Delete for good?", isPresented: $good) {
            Button("Delete for good", role: .destructive) { wipe(true) }; Button("Cancel", role: .cancel) {}
        } message: { Text("This can’t go to \(Mac.on ? "the Trash" : "Recently Deleted") from here. You won’t be able to get it back.") }
    }
    private var line: some View { Rectangle().fill(p.line).frame(height: 0.7).padding(.leading, 50) }
    /// Two files of the same kind: say which folder this one is in.
    private func twin(_ c: Book, _ r: [Book]) -> String { r.contains { $0 != c && $0.kind == c.kind && $0.tongue == c.tongue && Copies.edition($0) == Copies.edition(c) } ? Copies.place(c) : "" }
    private func tick(_ name: String, _ more: String, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 21)).foregroundStyle(on ? p.accent : p.faint)
                VStack(alignment: .leading, spacing: 1) { Text(name).font(.system(size: 15, weight: .medium)).foregroundStyle(p.ink); if !more.isEmpty { Text(more).font(.system(size: 12)).foregroundStyle(p.muted) } }.lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func choice(_ name: String, _ more: String, _ icon: String, _ c: Color, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium)).foregroundStyle(c).frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.system(size: 16, weight: .semibold)).foregroundStyle(c)
                    Text(more).font(.system(size: 13)).foregroundStyle(p.muted).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 16).padding(.vertical, 14).contentShape(Rectangle()).pane(p, RoundedRectangle(cornerRadius: 16, style: .continuous))
        }.buttonStyle(.plain)
    }
    private func hide() {
        let l = picked; dismiss()
        withAnimation(.snappy) { m.removeBooks(l); m.undo = Undo(text: "Removed from Library") { [m] in m.putBack(l) } }
    }
    private func wipe(_ forGood: Bool) {
        busy = true; error = ""; let l = picked, more = extra
        Task { @MainActor in
            let r = await Shelf.shared.delete(l, and: more, good: forGood, model: m)
            busy = false
            if r.error == nil { dismiss() } else if r.error is BookBin.NoBin { good = true } else { error = r.error?.localizedDescription ?? "" }
        }
    }
}

/// The books you removed, to put back or delete.
struct RemovedSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var removing: Removing?
    var body: some View {
        let l = Copies.together(Shelf.shared.away)
        NavigationStack {
            List {
                Section {
                    ForEach(l, id: \.[0].id) { g in
                        HStack(spacing: 14) {
                            BookCover(book: g[0], words: false, corner: 3).frame(width: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g[0].title).font(.system(size: 16)).foregroundStyle(p.ink).lineLimit(2)
                                Text([g[0].author, Copies.apart(g).map { $0.label(g) }.joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(p.muted).lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Button("Put back") { withAnimation { m.putBack(g) } }.buttonStyle(PillStyle(p: p))
                            Button { removing = Removing(copies: g, hidden: true) } label: { Image(systemName: "trash").font(.system(size: 15)).foregroundStyle(p.red).frame(width: 34, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Delete the file")
                        }.padding(.vertical, 2)
                    }
                } footer: { Text(l.isEmpty ? "No removed books. When you remove a book from the Library, it waits here." : "These don’t show in the Library, but the files are still in your books folder.") }.listRowBackground(p.pane)
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("Removed books").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close") } }
        }
        .tint(p.ink).sheet(item: $removing) { RemoveSheet(what: $0).carry(m, p) }
    }
}
