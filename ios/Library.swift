// My Bible (iPhone/iPad): the book Library, read straight from a folder you pick once in Files (your iCloud Drive
// "Authors" folder). The app keeps a bookmark to that folder, so it can list and open the books without copying them.
// bible://app/lib/index.json   every EPUB and PDF in the folder, from file and folder names (nothing is downloaded)
// bible://app/lib/file/<id>     the book's bytes for the reader (iCloud downloads it first if it isn't on the device)
// bible://app/lib/cover/<id>    the book's cover picture (EPUB: the one the book names; PDF: page 1), cached
// Books never leave the device through the app: they are not in the app, the git repo or the phone site.

import Foundation
import UIKit
import PDFKit
import Compression

final class BookLibrary {
    static let shared = BookLibrary()
    struct Book { let id: String; let url: URL; let title: String; let author: String; let kind: String; let size: Int; let added: Double }

    private let fm = FileManager.default
    private(set) var books: [String: Book] = [:]
    private lazy var caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Library")
    let work = DispatchQueue(label: "library", attributes: .concurrent)
    private let idxQ = DispatchQueue(label: "library-index")

    // MARK: the folder (a security-scoped bookmark from the folder picker)
    private var scoped: URL?
    var folder: URL? {
        if let s = scoped { return s }
        guard let d = UserDefaults.standard.data(forKey: "libraryBookmark") else { return nil }
        var stale = false
        guard let u = try? URL(resolvingBookmarkData: d, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        _ = u.startAccessingSecurityScopedResource()
        if stale, let nd = try? u.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) { UserDefaults.standard.set(nd, forKey: "libraryBookmark") }
        scoped = u; return u
    }
    var hasFolder: Bool { UserDefaults.standard.data(forKey: "libraryBookmark") != nil }
    func setFolder(_ u: URL) {
        _ = u.startAccessingSecurityScopedResource()
        if let d = try? u.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) { UserDefaults.standard.set(d, forKey: "libraryBookmark") }
        scoped?.stopAccessingSecurityScopedResource(); scoped = u
        try? fm.removeItem(at: caches.appendingPathComponent("index.json"))
    }

    // MARK: index
    static let kinds = ["epub": "epub", "pdf": "pdf"]
    func quickIndexJSON() -> Data {
        let f = caches.appendingPathComponent("index.json")
        if let d = try? Data(contentsOf: f) { work.async { _ = self.indexJSON() }; return d }
        return indexJSON()
    }
    func indexJSON() -> Data { idxQ.sync { buildIndex() } }
    private func buildIndex() -> Data {
        guard let root = folder else { return Data(#"{"books":[],"missing":true,"nofolder":true}"#.utf8) }
        var found: [String: Book] = [:]
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .creationDateKey]
        var err: NSError?
        var out = Data(#"{"books":[]}"#.utf8)
        // coordinated, so iCloud gives us an up-to-date listing
        NSFileCoordinator().coordinate(readingItemAt: root, options: [.withoutChanges], error: &err) { root in
            guard let e = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: []) else { return }
            for case let u0 as URL in e {
                var u = u0, name = u0.lastPathComponent
                if name.hasPrefix(".") {
                    // a book that is only in iCloud shows up as ".Name.epub.icloud"
                    guard name.hasSuffix(".icloud") else { if (try? u0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { e.skipDescendants() }; continue }
                    name = String(name.dropFirst().dropLast(7)); u = u0.deletingLastPathComponent().appendingPathComponent(name)
                }
                let ext = (name as NSString).pathExtension.lowercased()
                let v = try? u0.resourceValues(forKeys: Set(keys))
                if v?.isDirectory == true { if ext == "epub" { e.skipDescendants() }; continue }
                guard let kind = Self.kinds[ext] else { continue }
                let rel = u.path.replacingOccurrences(of: root.path + "/", with: "")
                let parts = rel.split(separator: "/").map(String.init)
                let author = parts.count > 1 ? parts[0].trimmingCharacters(in: .whitespaces) : ""
                let b = Book(id: Self.fnv(rel), url: u, title: Self.title((name as NSString).deletingPathExtension, author), author: author, kind: kind,
                             size: v?.fileSize ?? 0, added: v?.creationDate?.timeIntervalSince1970 ?? 0)
                found[b.id] = b
            }
            books = found
            let list: [[String: Any]] = found.values.sorted { $0.author == $1.author ? $0.title < $1.title : $0.author < $1.author }.map {
                ["id": $0.id, "t": $0.title, "a": $0.author, "k": $0.kind, "s": $0.size, "d": Int($0.added)] as [String: Any]
            }
            out = (try? JSONSerialization.data(withJSONObject: ["books": list, "folder": root.lastPathComponent])) ?? out
        }
        try? fm.createDirectory(at: caches, withIntermediateDirectories: true)
        try? out.write(to: caches.appendingPathComponent("index.json"))
        return out
    }
    func book(_ id: String) -> Book? {
        if let b = books[id] { return b }
        _ = indexJSON(); return books[id]
    }

    /// The file's bytes. Reading through a file coordinator makes iCloud download it first if needed.
    func read(_ u: URL) -> Data? {
        var err: NSError?, d: Data?
        NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &err) { u in d = try? Data(contentsOf: u, options: .mappedIfSafe) }
        return d
    }
    func file(_ id: String) -> (Data, String)? {
        guard let b = book(id), let d = read(b.url) else { return nil }
        return (d, b.kind)
    }

    // MARK: covers
    func cover(_ id: String) -> Data? {
        let f = caches.appendingPathComponent("covers/\(id).jpg")
        if let d = try? Data(contentsOf: f) { return d.isEmpty ? nil : d }
        guard let b = book(id) else { return nil }
        try? fm.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        var out: Data?
        if let d = read(b.url) {
            if b.kind == "epub", let z = Zip(d) { out = Self.epubCover(z).flatMap { Self.small($0) } }
            if b.kind == "pdf", let doc = PDFDocument(data: d), let p = doc.page(at: 0) {
                out = p.thumbnail(of: CGSize(width: 320, height: 480), for: .mediaBox).jpegData(compressionQuality: 0.82)
            }
        }
        try? (out ?? Data()).write(to: f)   // an empty file = no cover; don't try again
        return out
    }
    /// The cover an EPUB names: EPUB 3 cover-image; <meta name="cover"> by id or by file name; the guide's cover page;
    /// an image called cover; a page called cover; else the picture on the first page.
    static func epubCover(_ z: Zip) -> Data? {
        guard let c = z.text("META-INF/container.xml"), let opfPath = first(#"full-path="([^"]+)""#, c), let opf = z.text(opfPath) else { return nil }
        let base = (opfPath as NSString).deletingLastPathComponent
        var items: [[String: String]] = []
        for tag in all(#"<item\b[^>]*>"#, opf) {
            var a: [String: String] = [:]
            for kv in groups(#"([\w:.-]+)\s*=\s*"([^"]*)""#, tag) where kv.count == 2 { a[kv[0]] = kv[1] }
            items.append(a)
        }
        let isImg = { (a: [String: String]) in (a["media-type"] ?? "").hasPrefix("image/") }
        func get(_ h: String?) -> Data? { h.flatMap { z.data(join(base, $0)) } }
        func pageImage(_ page: String) -> Data? {
            guard let t = z.text(page), let src = first(#"<img[^>]+src\s*=\s*["']([^"']+)["']"#, t) ?? first(#"<image[^>]+href\s*=\s*["']([^"']+)["']"#, t) else { return nil }
            return z.data(join((page as NSString).deletingLastPathComponent, src.removingPercentEncoding ?? src))
        }
        if let d = get(items.first(where: { ($0["properties"] ?? "").contains("cover-image") })?["href"]) { return d }
        if let c = first(#"<meta[^>]*name="cover"[^>]*content="([^"]+)""#, opf) ?? first(#"<meta[^>]*content="([^"]+)"[^>]*name="cover""#, opf) {
            if let d = get(items.first(where: { $0["id"] == c && isImg($0) })?["href"]) { return d }
            if let d = get(items.first(where: { isImg($0) && (($0["href"] ?? "") == c || ($0["href"] ?? "").hasSuffix("/" + c)) })?["href"]) { return d }
            if let d = z.data(join(base, c)) { return d }
        }
        if let g = first(##"<reference[^>]*type="cover"[^>]*href="([^"#]+)"##, opf) ?? first(##"<reference[^>]*href="([^"#]+)[^"]*"[^>]*type="cover""##, opf),
           let d = pageImage(join(base, g)) { return d }
        if let d = get(items.first(where: { isImg($0) && (($0["id"] ?? "") + ($0["href"] ?? "")).lowercased().contains("cover") })?["href"]) { return d }
        if let cp = items.first(where: { ($0["media-type"] ?? "").contains("html") && ($0["href"] ?? "").lowercased().contains("cover") })?["href"],
           let d = pageImage(join(base, cp)) { return d }
        if let firstRef = first(#"<itemref[^>]*idref="([^"]+)""#, opf), let fh = items.first(where: { $0["id"] == firstRef })?["href"] { return pageImage(join(base, fh)) }
        return nil
    }
    static func small(_ d: Data) -> Data? {
        guard let img = UIImage(data: d), img.size.height > 0 else { return nil }
        let h = min(480, img.size.height * img.scale), w = max(1, img.size.width / img.size.height * h)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { _ in img.draw(in: CGRect(x: 0, y: 0, width: w, height: h)) }.jpegData(compressionQuality: 0.82)
    }

    // MARK: helpers
    static func title(_ name: String, _ author: String) -> String {
        // the same as the Mac app, so reading positions, renames and covers match between devices
        var t = name
        if !author.isEmpty, t.lowercased().hasSuffix(" - " + author.lowercased()) { t = String(t.dropLast(author.count + 3)) }
        t = t.replacingOccurrences(of: "_ ", with: ": ").replacingOccurrences(of: "_", with: " ")
        if t.hasSuffix(", The") { t = "The " + t.dropLast(5) }
        return t.trimmingCharacters(in: .whitespaces)
    }
    static func fnv(_ s: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return String(h, radix: 36)
    }
    static func join(_ dir: String, _ rel: String) -> String {
        var parts = dir.isEmpty ? [] : dir.split(separator: "/").map(String.init)
        for p in rel.split(separator: "/").map(String.init) { if p == ".." { if !parts.isEmpty { parts.removeLast() } } else if p != "." { parts.append(p) } }
        return parts.joined(separator: "/")
    }
    static func groups(_ pattern: String, _ s: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (1..<max(1, m.numberOfRanges)).compactMap { i in m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
        }
    }
    static func first(_ pattern: String, _ s: String) -> String? { groups(pattern, s).first?.first }
    static func all(_ pattern: String, _ s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }
}

/// A small ZIP reader (stored and deflated entries), enough to pull the package file and cover out of an EPUB.
struct Zip {
    let d: Data
    var entries: [String: (off: Int, method: Int, csize: Int, usize: Int)] = [:]
    init?(_ data: Data) {
        d = data
        let n = d.count; guard n > 22 else { return nil }
        func u16(_ i: Int) -> Int { Int(d[d.startIndex + i]) | Int(d[d.startIndex + i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        var eocd = -1
        var i = n - 22
        while i >= max(0, n - 65557) { if u32(i) == 0x06054b50 { eocd = i; break }; i -= 1 }
        guard eocd >= 0 else { return nil }
        var p = u32(eocd + 16); let count = u16(eocd + 10)
        for _ in 0..<count {
            guard p + 46 <= n, u32(p) == 0x02014b50 else { break }
            let method = u16(p + 10), cs = u32(p + 20), us = u32(p + 24), nl = u16(p + 28), el = u16(p + 30), cl = u16(p + 32), lo = u32(p + 42)
            guard p + 46 + nl <= n else { break }
            let name = String(decoding: d[(d.startIndex + p + 46)..<(d.startIndex + p + 46 + nl)], as: UTF8.self)
            if lo + 30 <= n { let dataOff = lo + 30 + u16(lo + 26) + u16(lo + 28); entries[name] = (dataOff, method, cs, us) }
            p += 46 + nl + el + cl
        }
    }
    func data(_ name: String) -> Data? {
        guard let e = entries[name] ?? entries[name.removingPercentEncoding ?? name], e.off + e.csize <= d.count else { return nil }
        let raw = d.subdata(in: (d.startIndex + e.off)..<(d.startIndex + e.off + e.csize))
        if e.method == 0 { return raw }
        guard e.method == 8, e.usize > 0 else { return nil }
        var out = Data(count: e.usize)
        let got = out.withUnsafeMutableBytes { o in raw.withUnsafeBytes { r in
            compression_decode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, e.usize, r.bindMemory(to: UInt8.self).baseAddress!, raw.count, nil, COMPRESSION_ZLIB) } }
        return got == e.usize ? out : nil
    }
    func text(_ name: String) -> String? { data(name).map { String(decoding: $0, as: UTF8.self) } }
}
