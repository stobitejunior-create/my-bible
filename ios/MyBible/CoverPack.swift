// The covers of your books in one file inside the app (Imported/covers.pack, made by ios/make_covers.sh; never published),
// so a book that is only in iCloud still shows its cover at once.
// The file: 4 bytes (how long the list is), the list {"book key": [start, length]}, then the pictures.

import UIKit
import ImageIO
import UniformTypeIdentifiers

enum CoverPack {
    private static let all: (data: Data, at: [String: [Int]], from: Int)? = {
        guard let u = Bundle.main.url(forResource: "covers", withExtension: "pack") ?? Bundle.main.url(forResource: "covers", withExtension: "pack", subdirectory: "Imported"),
              let d = try? Data(contentsOf: u, options: .alwaysMapped), d.count > 4 else { return nil }
        let n = d.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        guard d.count >= 4 + n, let at = (try? JSONSerialization.jsonObject(with: d.subdata(in: 4..<(4 + n)))) as? [String: [Int]] else { return nil }
        return (d, at, 4 + n)
    }()
    static func has(_ b: Book) -> Bool { all?.at[b.key] != nil }
    static func data(_ b: Book) -> Data? {
        guard let a = all, let r = a.at[b.key], r.count == 2, a.from + r[0] + r[1] <= a.data.count else { return nil }
        return a.data.subdata(in: (a.from + r[0])..<(a.from + r[0] + r[1]))
    }

    #if DEBUG && targetEnvironment(macCatalyst)
    /// Bible -makeCovers <books folder> -coversTo <folder> [-coversMax n]: one picture for each book. A book that was only in iCloud
    /// goes back there afterwards. It can be stopped and run again: it carries on where it was.
    @MainActor static func make() async {
        let d = UserDefaults.standard
        guard let from = d.string(forKey: "makeCovers"), let to = d.string(forKey: "coversTo").map({ URL(fileURLWithPath: $0) }) else { return }
        let shelf = Shelf.shared, fm = FileManager.default; try? fm.createDirectory(at: to, withIntermediateDirectories: true)
        shelf.setFolder(URL(fileURLWithPath: from)); try? await Task.sleep(for: .seconds(1)); while shelf.scanning { try? await Task.sleep(for: .seconds(1)) }
        let max = d.string(forKey: "coversMax").flatMap { Int($0) } ?? .max
        let todo = shelf.byTitle.filter { b in !fm.fileExists(atPath: to.appendingPathComponent(b.key + ".heic").path) && !fm.fileExists(atPath: to.appendingPathComponent(b.key + ".none").path) }
        say("\(shelf.byTitle.count) books, \(todo.count) to do")
        var next = (d.bool(forKey: "coversBack") ? todo.reversed() : todo).prefix(max).makeIterator(), done = 0, made = 0
        await withTaskGroup(of: Bool.self) { g in
            func add() { if let b = next.next() { let l = shelf.copies(b); g.addTask { await one(b, l, to) } } }
            for _ in 0..<14 { add() }
            for await ok in g { done += 1; made += ok ? 1 : 0; if done % 20 == 0 { say("\(done) done, \(made) covers") }; add() }
        }
        say("finished: \(done) done, \(made) covers"); exit(0)
    }
    private static func say(_ s: String) { print("COVERS " + s); fflush(stdout) }
    private static func one(_ b: Book, _ copies: [Book], _ to: URL) async -> Bool {
        let shelf = Shelf.shared; var opened = true
        if FileManager.default.fileExists(atPath: to.appendingPathComponent(b.key + ".heic").path) { return true }
        // a copy that is already here, then the EPUB
        for c in copies.filter({ shelf.isLocal($0) }) + copies.filter({ !shelf.isLocal($0) }) {
            let was = shelf.isLocal(c) || c.dir
            defer { if !was, let u = shelf.url(c) { try? FileManager.default.evictUbiquitousItem(at: u) } }
            guard let s = await shelf.open(c) else { opened = false; say("couldn't open \(c.rel)"); continue }
            if let j = autoreleasepool(invoking: { Shelf.coverData(c, s) }), let h = heic(j) { try? h.write(to: to.appendingPathComponent(b.key + ".heic")); return true }
        }
        if opened { try? Data().write(to: to.appendingPathComponent(b.key + ".none")); say("no cover in \(b.rel)") }
        return false
    }
    private static func heic(_ d: Data) -> Data? {
        guard let i = UIImage(data: d), i.size.height > 0, let src = CGImageSourceCreateWithData(d as CFData, nil),
              let c = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 660] as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let w = CGImageDestinationCreateWithData(out, UTType.heic.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(w, c, [kCGImageDestinationLossyCompressionQuality: 0.55] as CFDictionary)
        return CGImageDestinationFinalize(w) ? out as Data : nil
    }
    #endif
}
