// Reading inside EPUB books: a small ZIP reader, the cover finder (the same rules as the Mac app), and helpers.

import Foundation
import UIKit
import PDFKit
import Compression

enum BookFiles {
    /// The cover an EPUB names: EPUB 3 cover-image; <meta name="cover"> by id or by file name; the guide's cover page;
    /// an image called cover; a page called cover; else the picture on the first page.
    static func epubCover(_ z: any BookSource) -> Data? {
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
        let h = min(720, img.size.height * img.scale), w = max(1, img.size.width / img.size.height * h)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { _ in img.draw(in: CGRect(x: 0, y: 0, width: w, height: h)) }.jpegData(compressionQuality: 0.82)
    }

    // MARK: helpers
    /// The same as the phone site's fileTitle, so titles (and so reading places) match.
    static func title(_ name: String, _ author: String) -> String {
        var t = name
        if !author.isEmpty, t.lowercased().hasSuffix(" - " + author.lowercased()) { t = String(t.dropLast(author.count + 3)) }
        else if author.isEmpty, let m = groups(#"^(.*) - ([^-]{3,40})$"#, t).first, m.count == 2 { t = m[0] }
        t = t.replacingOccurrences(of: "_ ", with: ": ").replacingOccurrences(of: "_", with: " ")
        t = t.trimmingCharacters(in: .whitespaces)
        if t.hasSuffix(", The") { t = "The " + t.dropLast(5) }
        return t.trimmingCharacters(in: .whitespaces)
    }
    /// The phone site's hash (FNV-1a over UTF-16, base 36), for book keys that match the Mac and phone.
    static func jsHash(_ s: String) -> String {
        var h: UInt32 = 0x811c9dc5
        for u in s.utf16 { h ^= UInt32(u); h = h &* 0x01000193 }
        return String(h, radix: 36)
    }
    static func normT(_ s: String) -> String {
        String(String.UnicodeScalarView(s.lowercased().unicodeScalars.filter { sc in
            switch sc.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber: return true
            default: return false }
        }))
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

protocol BookSource { func data(_ name: String) -> Data? }
extension BookSource { func text(_ name: String) -> String? { data(name).map { String(decoding: $0, as: UTF8.self) } } }
/// An EPUB that is a folder rather than a ZIP file.
struct FolderSource: BookSource {
    let root: URL
    func data(_ name: String) -> Data? { try? Data(contentsOf: root.appendingPathComponent(name.removingPercentEncoding ?? name)) }
}

/// A small ZIP reader (stored and deflated entries), enough to read an EPUB.
struct Zip: BookSource {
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
}
