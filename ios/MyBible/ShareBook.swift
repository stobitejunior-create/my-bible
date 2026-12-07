// Sharing a book sends the book's own file (EPUB or PDF), under its own name. One that is still in iCloud downloads first.

import SwiftUI

@Observable final class BookShare {
    static let shared = BookShare()
    var getting: Book? = nil
    var failed = false
    @ObservationIgnored private var turn = 0
    @MainActor func share(_ b: Book) {
        guard let u = Shelf.shared.url(b) else { return }
        turn += 1; let mine = turn; getting = b; failed = false
        Task { @MainActor in
            let f = await Self.copy(u)
            guard mine == turn else { return }        // cancelled, or another book was picked
            getting = nil
            if let f { Self.show(f) } else { failed = true }
        }
    }
    @MainActor func cancel() { turn += 1; getting = nil }
    /// A copy other apps can open.
    static func copy(_ u: URL) async -> URL? {
        await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default, box = fm.temporaryDirectory.appendingPathComponent("Share")
            try? fm.removeItem(at: box)
            let dir = box.appendingPathComponent(UUID().uuidString), to = dir.appendingPathComponent(u.lastPathComponent)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? fm.startDownloadingUbiquitousItem(at: u)
            var err: NSError?, ok = false
            NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &err) { x in
                var dir: ObjCBool = false
                // some EPUBs are kept as a folder: pack it, so it is one file again
                if fm.fileExists(atPath: x.path, isDirectory: &dir), dir.boolValue { ok = Pack.epub(x, to) } else { ok = (try? fm.copyItem(at: x, to: to)) != nil }
            }
            return ok ? to : nil
        }.value
    }
    @MainActor static func show(_ f: URL) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive } ?? UIApplication.shared.connectedScenes.first as? UIWindowScene
        guard var top = (scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first)?.rootViewController else { return }
        while let n = top.presentedViewController, !n.isBeingDismissed { top = n }
        let a = UIActivityViewController(activityItems: [f], applicationActivities: nil)
        if let pop = a.popoverPresentationController { pop.sourceView = top.view; pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1); pop.permittedArrowDirections = [] }
        top.present(a, animated: true)
    }
}

/// "Getting the book from iCloud…", with a way to stop.
struct GettingBook: ViewModifier {
    @Environment(\.palette) private var p
    @State private var s = BookShare.shared
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let b = s.getting {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Getting “\(b.title)” ready…").font(.system(size: 14, weight: .medium)).foregroundStyle(p.ink).lineLimit(1)
                    Button("Cancel") { s.cancel() }.font(.system(size: 14, weight: .semibold)).foregroundStyle(p.accent)
                }
                .padding(.horizontal, 18).frame(height: 48).frame(maxWidth: 420).glass(p, tint: p.card.opacity(0.5))
                .padding(.horizontal, 18).padding(.bottom, NavBar.room + 8).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.25), value: s.getting)
        .alert("Couldn’t get this book", isPresented: $s.failed) { Button("OK") {} } message: { Text("If it’s still in iCloud, check you’re online and try again.") }
    }
}

/// Packs an EPUB folder into an .epub file (a ZIP whose first entry is "mimetype", nothing squeezed).
enum Pack {
    private static let table: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 } }
    static func crc(_ d: Data) -> UInt32 { ~d.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 255)] ^ ($0 >> 8) } }
    static func epub(_ root: URL, _ to: URL) -> Bool {
        let root = root.resolvingSymlinksInPath(), fm = FileManager.default
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return false }
        var names: [String] = []
        for case let u as URL in e where (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true && u.lastPathComponent != ".DS_Store" && u.lastPathComponent != "iTunesMetadata.plist" { names.append(String(u.resolvingSymlinksInPath().path.dropFirst(root.path.count + 1))) }
        names = names.filter { $0 != "mimetype" }.sorted()
        var out = Data(), list = Data(), n = 0
        func le(_ v: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8((v >> (8 * $0)) & 255) }) }
        func add(_ name: String, _ d: Data) {
            let f = Data(name.utf8), head = le(20, 2) + le(0x0800, 2) + le(0, 2) + le(0, 2) + le(0x21, 2) + le(Int(crc(d)), 4) + le(d.count, 4) + le(d.count, 4) + le(f.count, 2) + le(0, 2)
            list += le(0x02014b50, 4) + le(20, 2) + head + le(0, 2) + le(0, 2) + le(0, 2) + le(0, 4) + le(out.count, 4) + f
            out += le(0x04034b50, 4) + head + f + d; n += 1
        }
        add("mimetype", Data("application/epub+zip".utf8))
        for x in names { guard let d = try? Data(contentsOf: root.appendingPathComponent(x)) else { return false }; add(x, d) }
        guard n > 1 else { return false }
        let at = out.count
        out += list + le(0x06054b50, 4) + le(0, 2) + le(0, 2) + le(n, 2) + le(n, 2) + le(list.count, 4) + le(at, 4) + le(0, 2)
        return (try? out.write(to: to)) != nil
    }
}
