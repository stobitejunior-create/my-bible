// Gives the widgets their verses, and what you are reading; and opens what you tap on them.

import SwiftUI
import WidgetKit

extension AppModel {
    /// Write what changed since last time. "Anywhere in the Bible" is a new handful each week.
    @MainActor func shareReading() {
        guard Shared.dir != nil else { return }
        let v = version, abbr = ver.abbr, f = font, b = book, c = chapter, week = Int(Date().timeIntervalSince1970 / 604800)
        let mine = marks.values.filter { !$0.color.isEmpty || !$0.words.isEmpty }.map { ($0.b, $0.c - 1, $0.v) }.sorted { $0 < $1 }
        var h = Hasher(); for x in mine { h.combine(x.0); h.combine(x.1); h.combine(x.2) }
        let base = "\(v) \(f)", want = ["loved": base, "any": "\(base) \(week)", "marks": "\(base) \(h.finalize())", "chapter": "\(base) \(b) \(c)", "book": "\(base) \(b)"]
        let todo = want.filter { sharedVerses[$0.key] != $0.value }
        // what you are reading, the latest first
        let shelf = Shelf.shared, ends = self.ends
        var seen = Set<String>(), books: [(Shared.Reading, Book)] = []
        for (k, d) in rpos.sorted(by: { ShepDoc.num($0.value["t"]) > ShepDoc.num($1.value["t"]) }) {
            guard let x = shelf.byKey[k], let pct = d["pct"] as? Double, seen.insert(shelf.front(x).id).inserted, ends[shelf.front(x).id]?.on != true, !finished(x) else { continue }
            books.append((Shared.Reading(id: k, title: x.title, sub: x.author, link: "mybible://book/" + k, pct: pct, hue: x.hue, t: ShepDoc.num(d["t"])), x)); if books.count == 4 { break }
        }
        if todo.isEmpty, reading == nil, sharedReading == books.map(\.0) + [bibleNow(first: "")] { return }
        let app = UIApplication.shared; var job = UIBackgroundTaskIdentifier.invalid
        job = app.beginBackgroundTask { app.endBackgroundTask(job); job = .invalid }        // a few seconds more, when you have just left the app
        let before = reading
        reading = Task { @MainActor in
            await before?.value
            let first = await Task.detached(priority: .utility) {
                for s in todo.keys {
                    let l: [(Int, Int, Int)]
                    switch s {
                    case "any": var r = Seeded(week); l = (0..<400).compactMap { _ in Random.all.randomElement(using: &r) }
                    case "marks": l = mine
                    case "chapter": l = Bible.chapter(v, b, c).indices.map { (b, c, $0 + 1) }
                    case "book": l = (0..<Bible.chapters(b)).flatMap { c in Bible.chapter(v, b, c).indices.map { (b, c, $0 + 1) } }
                    default: l = Loved.refs.compactMap { Bible.parse($0) }.compactMap { p in p.2.map { (p.0, p.1, $0) } }
                    }
                    Shared.write(Shared.Pool(ver: abbr, font: f, verses: l.compactMap { x in let t = VerseText.plain(Bible.verse(v, x.0, x.1, x.2)); return t.isEmpty ? nil : Shared.Verse(b: x.0, c: x.1, v: x.2, t: t, r: Bible.ref(x.0, x.1, x.2)) }), s)
                }
                return String(VerseText.plain(Bible.verse(v, b, c, 1)).prefix(90))
            }.value
            for (k, x) in todo { sharedVerses[k] = x }
            if !todo.isEmpty { WidgetCenter.shared.reloadTimelines(ofKind: "verse") }
            for (r, x) in books {
                guard let u = Shared.cover(r.id), !FileManager.default.fileExists(atPath: u.path), let i = await shelf.cover(x, model: self) else { continue }
                let fm = UIGraphicsImageRendererFormat(); fm.scale = 1; fm.opaque = true
                let z = CGSize(width: (300 * i.size.width / max(1, i.size.height)).rounded(), height: 300)
                try? UIGraphicsImageRenderer(size: z, format: fm).image { _ in i.draw(in: CGRect(origin: .zero, size: z)) }.jpegData(compressionQuality: 0.85)?.write(to: u, options: .atomic)
            }
            let l = (books.map(\.0) + [bibleNow(first: first)]).sorted { $0.t > $1.t }
            if l != Shared.readings() { Shared.write(l) }
            WidgetCenter.shared.reloadTimelines(ofKind: "reading")
            // covers of books you are no longer reading
            if let d = Shared.dir { for n in (try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? [] where n.hasPrefix("cover-") && !l.contains(where: { n == "cover-\($0.id).jpg" }) { try? FileManager.default.removeItem(at: d.appendingPathComponent(n)) } }
            sharedReading = books.map(\.0) + [bibleNow(first: "")]; reading = nil
            app.endBackgroundTask(job); job = .invalid
        }
    }
    private func bibleNow(first: String) -> Shared.Reading { Shared.Reading(id: "bible", title: Bible.ref(book, chapter), sub: first, link: "mybible://bible", pct: nil, hue: 0, t: history.first?.t ?? 0) }

    /// A verse or a book tapped on a widget. Whatever is open over the app closes first.
    @MainActor func openReading(_ u: URL) {
        let p = u.pathComponents.filter { $0 != "/" }, n = p.compactMap(Int.init)
        if u.host() == "book", let k = p.first, bookOpen == k { return }        // you are in it already
        let up = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).contains { $0.rootViewController?.presentedViewController != nil }
        closeAll += 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(up ? 600 : 60))
            switch u.host() {
            case "verse": tab = .bible; if n.count == 3 { jump = Spot(b: n[0], c: n[1], v: n[2], t: now) }
            case "book": tab = .library; if let k = p.first, let b = Shelf.shared.byKey[k] { try? await Task.sleep(for: .milliseconds(60)); libRead = b }
            case "library": tab = .library
            default: tab = .bible
            }
        }
    }
}
/// Closes a sheet or a book when a widget opens something else. Not in Shepherding, where you may be in the middle of writing.
struct ClosesForWidgets: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    let m: AppModel
    func body(content: Content) -> some View { content.onChange(of: m.closeAll) { if m.tab != .shepherd { dismiss() } } }
}
