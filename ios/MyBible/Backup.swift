// Backups: once a day each device keeps its own copy of what you have written (highlights, notes, bookmarks, Shepherding,
// collections, schedules and reading places), so that a mistake that has gone to all your devices can still be put right.
// They stay on the device, in Application Support/Backups: "2026-12-24.bible", and "2026-12-24 1530.bible" for the copy made
// just before you put one back. Photos are kept once each, in Backups/photos.

import SwiftUI

struct Backup: Identifiable, Equatable {
    let url: URL, day: String, extra: Bool
    var id: String { url.lastPathComponent }
    var date: Date { Self.days.date(from: day) ?? .distantPast }
    static let days: DateFormatter = { let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f }()

    static let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Backups")
        try? FileManager.default.createDirectory(at: d.appendingPathComponent("photos"), withIntermediateDirectories: true); return d
    }()
    /// Every copy kept, the newest first.
    static func all() -> [Backup] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "bible" }
            .map { u in let n = u.deletingPathExtension().lastPathComponent; return Backup(url: u, day: String(n.prefix(10)), extra: n.count > 10) }
            .sorted { $0.url.deletingPathExtension().lastPathComponent > $1.url.deletingPathExtension().lastPathComponent }
    }
    /// What to throw away: keep the newest 14, then one for each week, up to 12 weeks. It goes by how many there are and not by
    /// their age, so nothing goes while you aren't using the app.
    static func old(_ l: [Backup]) -> [Backup] {
        var weeks: [String] = [], out: [Backup] = []; let c = Calendar(identifier: .iso8601)
        for b in l.dropFirst(14) {
            let w = c.dateComponents([.yearForWeekOfYear, .weekOfYear], from: b.date), k = "\(w.yearForWeekOfYear ?? 0)-\(w.weekOfYear ?? 0)"
            if b.extra || weeks.contains(k) || weeks.count >= 12 { out.append(b) } else { weeks.append(k) }
        }
        return out
    }
    func read() -> [String: Any]? {
        guard let z = try? Data(contentsOf: url), let d = try? (z as NSData).decompressed(using: .zlib) as Data else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }
}

extension AppModel {
    /// What is worth keeping. The same shape as the file in iCloud Drive.
    private var kept: [String: Any] {
        ["marks": marks.mapValues { $0.dict }, "hi": hi.mapValues { $0.dict }, "shep": shepPlain, "photoT": photoTimes, "rpos": rpos,
         "bookmarks": bookmarks.map { ["b": $0.b, "c": $0.c, "v": $0.v, "t": $0.t] }]
    }
    private var nothing: Bool { marks.isEmpty && hi.isEmpty && shepPlain.isEmpty && bookmarks.isEmpty && rpos.isEmpty }
    /// Today's copy, if there isn't one yet. `now`: another one whatever there is, before something is put back.
    @MainActor @discardableResult func backUp(now: Bool = false) -> Bool {
        let f = Backup.days.string(from: Date()), t = Calendar.current.dateComponents([.hour, .minute, .second], from: Date())
        let name = now ? f + String(format: " %02d%02d%02d", t.hour ?? 0, t.minute ?? 0, t.second ?? 0) : f, u = Backup.dir.appendingPathComponent(name + ".bible")
        guard !nothing, now || !FileManager.default.fileExists(atPath: u.path) else { return false }
        guard let d = try? JSONSerialization.data(withJSONObject: kept), let z = try? (d as NSData).compressed(using: .zlib) as Data, (try? z.write(to: u, options: .atomic)) != nil else { return false }
        for case .photo(let x) in shep.values {
            let p = Self.photoCopy(x.pid, x.t); if !FileManager.default.fileExists(atPath: p.path), let d = Data(base64Encoded: x.d) { try? d.write(to: p, options: .atomic) }
        }
        let l = Backup.all(), gone = Backup.old(l)
        if !gone.isEmpty {
            for b in gone { try? FileManager.default.removeItem(at: b.url) }
            var used = Set<String>(); for b in l where !gone.contains(b) { for (id, t) in b.read()?["photoT"] as? [String: NSNumber] ?? [:] { used.insert(Self.photoCopy(id, t.doubleValue).lastPathComponent) } }
            let box = Backup.dir.appendingPathComponent("photos"); for n in (try? FileManager.default.contentsOfDirectory(atPath: box.path)) ?? [] where !used.contains(n) { try? FileManager.default.removeItem(at: box.appendingPathComponent(n)) }
        }
        return true
    }
    private static func photoCopy(_ id: String, _ t: Double) -> URL { Backup.dir.appendingPathComponent("photos/\(id)@\(Int(t)).jpg") }

    /// Put back a copy: what was in it goes back to how it was that day, and what you have added since stays. Gives back how many
    /// things changed, or nil if it can't be read. Everything put back counts as new, so it goes to your other devices too.
    @MainActor func putBack(_ b: Backup) -> Int? {
        guard let j = b.read() else { return nil }
        backUp(now: true)
        var n = 0
        func same(_ a: [String: Any]?, _ b: [String: Any]) -> Bool { guard var a else { return false }; var b = b; a["t"] = nil; b["t"] = nil; return NSDictionary(dictionary: a).isEqual(to: b) }
        for (k, d) in j["marks"] as? [String: [String: Any]] ?? [:] { if var x = Mark(d), !same(marks[k]?.dict, x.dict) { x.t = now; marks[k] = x; tomb[k] = nil; put(k, x.dict); n += 1 } }
        for (k, d) in j["hi"] as? [String: [String: Any]] ?? [:] { if var x = BookMark(k, d), !same(hi[k]?.dict, x.dict) { x.t = now; hi[k] = x; tomb[k] = nil; put(k, x.dict); n += 1 } }
        for (k, d) in j["shep"] as? [String: [String: Any]] ?? [:] {
            guard let was = ShepDoc(k, d), !same(shep[k]?.dict, was.dict) else { continue }
            var e = d; e["t"] = now; if let x = ShepDoc(k, e) { shep[k] = x; tomb[k] = nil; put(k, x.dict); n += 1 }
        }
        for (id, t) in j["photoT"] as? [String: NSNumber] ?? [:] {
            let k = "s-i-" + id; if case .photo(let x)? = shep[k], x.t == t.doubleValue { continue }
            guard shep["s-p-" + id] != nil, let d = try? Data(contentsOf: Self.photoCopy(id, t.doubleValue)) else { continue }
            let x = ShepDoc.photo(Photo(pid: id, d: d.base64EncodedString(), t: now.rounded())); shep[k] = x; tomb[k] = nil; put(k, x.dict); storePhoto(id); n += 1
        }
        for s in Self.spots(j["bookmarks"]) where !isBookmarked(s.b, s.c, s.v) { toggleBookmark(s.b, s.c, s.v); n += 1 }
        // collections and schedules that were deleted come back; how far you have read since is left alone
        for (k, d) in j["rpos"] as? [String: [String: Any]] ?? [:] where d["gone"] as? Bool != true && (rpos[k] == nil || rpos[k]?["gone"] as? Bool == true) {
            if rpos[k] == nil { rpos[k] = d; put("r-" + k, d) } else { note(k, d) }
            n += 1
        }
        persist(); remind()
        return n
    }
}

// MARK: the page
struct BackupsView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var list: [Backup] = []
    @State private var about: [String: String] = [:]
    @State private var asking: Backup?
    @State private var said = ""
    var body: some View {
        NavigationStack {
            List {
                if !said.isEmpty { Section { Label(said, systemImage: "checkmark.circle.fill").foregroundStyle(p.ink) }.listRowBackground(p.pane) }
                Section {
                    ForEach(list) { b in
                        Button { asking = b } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(b.extra ? "Before you put one back, \(b.date.formatted(.dateTime.day().month(.wide)))" : Calendar.current.isDateInToday(b.date) ? "Today" : Calendar.current.isDateInYesterday(b.date) ? "Yesterday" : b.date.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 16, weight: .medium)).foregroundStyle(p.ink)
                                    if let a = about[b.id] { Text(a).font(.system(size: 13)).foregroundStyle(p.muted) }
                                }
                                Spacer(); Text("Put back").font(.system(size: 14, weight: .medium)).foregroundStyle(p.accent)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).listRowBackground(p.pane)
                    }
                    if list.isEmpty { Text("The first copy is made once you have a highlight, a note or a person to keep.").foregroundStyle(p.muted).listRowBackground(Color.clear) }
                } footer: { Text("A copy of your highlights, notes, bookmarks and Shepherding is kept on this device each day you open the app: the last 14, then one a week. Putting one back doesn’t remove anything you’ve added since.") }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("Backups").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await look() }
            .confirmationDialog("Put this copy back?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { b in
                Button("Put it back") { let n = m.putBack(b); said = n.map { $0 == 0 ? "Nothing was missing or different." : "\($0) \($0 == 1 ? "thing" : "things") put back." } ?? "This copy can’t be read."; Task { await look() } }
            } message: { _ in Text("Anything deleted or changed since then goes back to how it was, on all your devices. What you’ve added since stays. A copy of how things are now is made first.") }
        }.tint(p.accent)
    }
    private func look() async {
        let l = Backup.all(); list = l
        about = await Task.detached(priority: .userInitiated) {
            l.reduce(into: [:]) { o, b in
                guard let j = b.read() else { o[b.id] = "Can’t be read"; return }
                let marks = (j["marks"] as? [String: Any])?.count ?? 0, hi = (j["hi"] as? [String: Any])?.count ?? 0, people = (j["shep"] as? [String: Any] ?? [:]).keys.filter { $0.hasPrefix("s-p-") && $0 != "s-p-me" }.count
                o[b.id] = "\((marks + hi).formatted()) highlights and notes, \(people) \(people == 1 ? "person" : "people")"
            }
        }.value
    }
}
