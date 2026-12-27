// Everything the app remembers: where you are, settings, highlights and notes, bookmarks and history.
// Saved on the device (Application Support/state.json, settings in UserDefaults) and, when you sign in to Sync,
// kept the same as the Mac app and phone site through the same Stobite account and the same documents:
//   m-<book>.<chapter>.<verse>  {b,c,v,color,note,t}   (book 0-based, chapter and verse 1-based)
//   s-p-<id> / s-q-<id> / s-l-<id>  Shepherding: a person, a prayer request, a log entry (see Shepherd.swift)
//   x-bookmarks {list:[{b,c,v,t}]}   x-history {list:[{b,c,t,d}]}  (history chapter 0-based)

import SwiftUI
import Observation

/// Part of a verse highlighted: the words `q`, its `i`th time in the verse (0 = first), colour `c`.
struct WordMark: Equatable, Hashable { var q: String; var i: Int; var c: String
    var dict: [String: Any] { ["q": q, "i": i, "c": c] }
}
struct Mark: Equatable { var b: Int; var c: Int; var v: Int; var color: String; var note: String; var t: Double; var words: [WordMark] = []
    var dict: [String: Any] {
        var d: [String: Any] = ["b": b, "c": c, "v": v, "color": color, "note": note, "t": t]
        if !words.isEmpty { d["words"] = words.map(\.dict) }
        return d
    }
    var isEmpty: Bool { color.isEmpty && words.isEmpty && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    init(b: Int, c: Int, v: Int, color: String = "", note: String = "", t: Double = Date().timeIntervalSince1970 * 1000, words: [WordMark] = []) { self.b = b; self.c = c; self.v = v; self.color = color; self.note = note; self.t = t; self.words = words }
    init?(_ d: [String: Any]) {
        guard let b = d["b"] as? Int, let c = d["c"] as? Int, let v = d["v"] as? Int else { return nil }
        let w = (d["words"] as? [[String: Any]] ?? []).compactMap { x -> WordMark? in
            guard var q = x["q"] as? String, let c = x["c"] as? String else { return nil }
            if q.contains("➔") { q = q.split(whereSeparator: \.isWhitespace).filter { $0 != "➔" }.joined(separator: " ") }       // arrows the KJV had until Dec 2026
            return WordMark(q: q, i: x["i"] as? Int ?? 0, c: c) }
        self.init(b: b, c: c, v: v, color: d["color"] as? String ?? "", note: d["note"] as? String ?? "", t: (d["t"] as? Double) ?? Double(d["t"] as? Int ?? 0), words: w)
    }
}
struct Spot: Equatable, Hashable { var b: Int; var c: Int; var v: Int; var t: Double }

@Observable
final class AppModel {
    static let shared = AppModel()
    // where you are (chapter is 0-based)
    var version = UserDefaults.standard.string(forKey: "version") ?? "kjv" { didSet { save("version", version) } }
    var book = UserDefaults.standard.object(forKey: "book") as? Int ?? 42 { didSet { save("book", book) } }
    var chapter = UserDefaults.standard.object(forKey: "chapter") as? Int ?? 2 { didSet { save("chapter", chapter) } }
    // reading settings
    var theme = UserDefaults.standard.string(forKey: "theme") ?? "auto" { didSet { save("theme", theme) } }
    var font = UserDefaults.standard.string(forKey: "font") ?? "newyork" { didSet { save("font", font) } }
    var fontSize = UserDefaults.standard.object(forKey: "fontSize") as? Double ?? 20 { didSet { save("fontSize", fontSize) } }
    var spacing = UserDefaults.standard.string(forKey: "spacing") ?? "normal" { didSet { save("spacing", spacing) } }
    var redLetters = UserDefaults.standard.object(forKey: "red") as? Bool ?? true { didSet { save("red", redLetters) } }
    var strongs = UserDefaults.standard.object(forKey: "strongs") as? Bool ?? true { didSet { save("strongs", strongs) } }
    var godOnly = UserDefaults.standard.object(forKey: "godOnly") as? Bool ?? false { didSet { save("godOnly", godOnly) } }
    var paragraphs = UserDefaults.standard.object(forKey: "paragraphs") as? Bool ?? false { didSet { save("paragraphs", paragraphs) } }
    @ObservationIgnored var bibleTap = Date.distantPast
    var fullScreen = UserDefaults.standard.object(forKey: "fullScreen") as? Bool ?? false { didSet { save("fullScreen", fullScreen) } }
    /// A second version shown with each verse ("" = off)
    var compare = UserDefaults.standard.string(forKey: "compare") ?? "" { didSet { save("compare", compare) } }
    var autoSpeed = UserDefaults.standard.object(forKey: "autoSpeed") as? Double ?? 1 { didSet { save("autoSpeed", autoSpeed) } }
    var autoStart = false               // asks the Bible page to start scrolling by itself
    var ask: MenuAsk? = nil               // what a menu or keyboard shortcut asked for
    var speechRate = UserDefaults.standard.object(forKey: "speechRate") as? Double ?? 1 { didSet { save("speechRate", speechRate) } }

    // tabs
    var tab = AppTab(rawValue: UserDefaults.standard.string(forKey: "openTab") ?? "") ?? .bible      // never saved: only a launch argument (-openTab shepherd -openPart people), to look at a screen from the Mac
    @ObservationIgnored var leftAt: Date?        // when you last left the app
    @ObservationIgnored var sentAt = Date.distantPast       // when a link or notification last opened something
    var undo: Undo?                     // something was just deleted, and can be brought back for a moment
    var shepGo: String? = nil           // a notification or widget asks Shepherding to open here
    var shepPart = UserDefaults.standard.string(forKey: "openPart") ?? "dash"      // dash, people or church
    var libHome = 0                     // the Mac sidebar asks the Library to go back to its first page
    var libRead: Book? = nil            // a widget asks the Library to open this book
    var closeAll = 0                    // a widget opens something: sheets and books in the way close
    @ObservationIgnored var bookOpen: String?       // the book on screen
    @ObservationIgnored var sharedVerses: [String: String] = [:]      // what the widgets have (WidgetVerses.swift)
    @ObservationIgnored var sharedReading: [Shared.Reading] = []
    @ObservationIgnored var reading: Task<Void, Never>?
    // the reading schedule on the Bible page (Schedule.swift)
    var planOn = UserDefaults.standard.string(forKey: "planOn") { didSet { save("planOn", planOn ?? "") } }
    var planFollow = false              // the page is being read for it, so where you stop is noted
    var planMine = Sched.At()           // the place this device noted last
    var planGo: Sched.At? = nil         // asks the Bible to open here, at the top of the page
    @ObservationIgnored var planBook: String?       // the schedule the next book is opened for
    var libAsk: String? = nil           // and to open a collection ("all" = the list of them)
    var libList = ""                    // the collection the Library is showing
    var sideOff = UserDefaults.standard.bool(forKey: "sideOff") { didSet { save("sideOff", sideOff) } }
    var navHidden = false               // the Bible hides the bottom bar while you read down
    var jump: Spot? = nil               // another tab asks the Bible to open here (chapter 0-based; v 0 = the whole chapter)

    /// Shepherding, by document id: people, prayer requests and log entries
    var shep: [String: ShepDoc] = [:] { didSet { sorted = nil } }
    @ObservationIgnored private var sorted: Flock?
    /// Everyone and everything about them, sorted once for each change.
    var flock: Flock { let s = shep; if let f = sorted { return f }; let f = Flock(s); sorted = f; return f }
    @ObservationIgnored private var listed: Lists?
    /// Your book collections, kept with the reading places (see Lists.swift).
    var lists: Lists { let r = rpos; if let l = listed { return l }; let l = Lists(r); listed = l; return l }
    var marks: [String: Mark] = [:]
    var hi: [String: BookMark] = [:]    // highlights and notes in books, by document id (see BookMarks.swift)
    var bookmarks: [Spot] = []
    var bookmarksT: Double = 0          // when the bookmarks list last changed
    var history: [Spot] = []
    var tomb: [String: Double] = [:]
    /// Your place in each book, by book key (the same "r-<key>" documents as the Mac app and phone site): {i, f, pct, bm, t, title, author, fn, k}
    var rpos: [String: [String: Any]] = [:] { didSet { listed = nil } }    // highlights/notes taken off, and when (so other devices take them off too)
    // sync
    var session: [String: Any]? = nil      // {access, refresh, exp, email}
    var outbox: [String: [String: Any]] = [:]
    var syncLast = "1970-01-01T00:00:00Z"
    var syncBusy = false
    var syncError = ""
    var syncAt: Double = 0

    private func save(_ k: String, _ v: Any) { UserDefaults.standard.set(v, forKey: k) }

    init() { loadState() }

    var ver: Bible.Version { Bible.version(version) }
    var godOn: Bool { godOnly && ver.marked }
    static func key(_ b: Int, _ c: Int, _ v: Int) -> String { "m-\(b).\(c).\(v)" }
    func mark(_ b: Int, _ c: Int, _ v: Int) -> Mark? { marks[Self.key(b, c + 1, v)] }

    // MARK: going places
    func go(_ b: Int, _ c: Int) {
        book = b; chapter = max(0, min(c, Bible.chapters(b) - 1))
        if history.first.map({ $0.b != b || $0.c != chapter }) ?? true {
            history.insert(Spot(b: b, c: chapter, v: 0, t: now), at: 0); history = Array(history.prefix(100))
            put("x-history", ["list": history.map { ["b": $0.b, "c": $0.c, "t": $0.t, "d": "iPhone"] }])
        }
        persist()
    }
    func next(_ d: Int) -> (Int, Int)? { next(d, book, chapter) }
    func next(_ d: Int, _ b0: Int, _ c0: Int) -> (Int, Int)? {
        var b = b0, c = c0 + d
        if c < 0 { b -= 1; guard b >= 0 else { return nil }; c = Bible.chapters(b) - 1 }
        else if c >= Bible.chapters(b) { b += 1; guard b < 66 else { return nil }; c = 0 }
        return (b, c)
    }
    var now: Double { Date().timeIntervalSince1970 * 1000 }

    // MARK: highlights, notes, bookmarks
    func setMark(_ b: Int, _ c1: Int, _ v: Int, color: String? = nil, note: String? = nil, words: [WordMark]? = nil) {
        let k = Self.key(b, c1, v)
        var m = marks[k] ?? Mark(b: b, c: c1, v: v)
        if let color { m.color = color }; if let note { m.note = note }; if let words { m.words = words }; m.t = now
        if m.isEmpty { if marks[k] != nil { tomb[k] = now }; marks[k] = nil; put(k, nil) }
        else { marks[k] = m; tomb[k] = nil; put(k, m.dict) }
        persist()
    }
    func isBookmarked(_ b: Int, _ c1: Int, _ v: Int) -> Bool { bookmarks.contains { $0.b == b && $0.c == c1 && $0.v == v } }
    @discardableResult func toggleBookmark(_ b: Int, _ c1: Int, _ v: Int) -> Bool {
        let on: Bool
        if let i = bookmarks.firstIndex(where: { $0.b == b && $0.c == c1 && $0.v == v }) { bookmarks.remove(at: i); on = false }
        else { bookmarks.insert(Spot(b: b, c: c1, v: v, t: now), at: 0); on = true }
        tomb[Self.spotKey(b, c1, v)] = on ? nil : now
        bookmarksT = now; putBookmarks(); persist()
        return on
    }
    // Each bookmark stands for itself, so ones added on two devices both stay; "k-<book>.<chapter>.<verse>" in `tomb` says when one was taken off.
    static func spotKey(_ b: Int, _ c1: Int, _ v: Int) -> String { "k-\(b).\(c1).\(v)" }
    private func putBookmarks() { put("x-bookmarks", ["list": bookmarks.map { ["b": $0.b, "c": $0.c, "v": $0.v, "t": $0.t] }, "gone": tomb.filter { $0.key.hasPrefix("k-") }]) }
    /// Take in another device's bookmarks, and the ones it took off. True if ours changed.
    @discardableResult func takeBookmarks(_ theirs: [Spot], gone: [String: Double]) -> Bool {
        var at: [String: Spot] = [:]
        for s in bookmarks + theirs { let k = Self.spotKey(s.b, s.c, s.v); if s.t > at[k]?.t ?? -1 { at[k] = s } }
        for (k, t) in gone where k.hasPrefix("k-") && t > tomb[k] ?? 0 { tomb[k] = t }
        for (k, s) in at { if let t = tomb[k] { if t >= s.t { at[k] = nil } else { tomb[k] = nil } } }
        let l = at.values.sorted { ($1.t, $0.b, $0.c, $0.v) < ($0.t, $1.b, $1.c, $1.v) }
        guard l != bookmarks else { return false }
        bookmarks = l; return true
    }

    // MARK: saving on the device
    private var stateURL: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("state.json")
    }
    @ObservationIgnored private let saver = DispatchQueue(label: "save", qos: .utility)
    @ObservationIgnored private var saving = false
    @ObservationIgnored private var edits = 0            // goes up with every change
    /// Save in a moment, away from the screen; changes that come together are saved once.
    func persist() {
        edits += 1
        if saving { return }; saving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in if saving { write() } }
    }
    /// Save now, and wait for it: the app is being left.
    func flush() { if saving { write() }; saver.sync {} }
    private func write() {
        saving = false
        let s: [String: Any] = [
            "marks": marks.mapValues { $0.dict }, "hi": hi.mapValues { $0.dict },
            "bookmarks": bookmarks.map { ["b": $0.b, "c": $0.c, "v": $0.v, "t": $0.t] },
            "history": history.map { ["b": $0.b, "c": $0.c, "t": $0.t] },
            "bookmarksT": bookmarksT, "tomb": tomb, "rpos": rpos, "shep": shepPlain,
            "session": session ?? NSNull(), "outbox": outbox, "syncLast": syncLast, "syncAt": syncAt,
        ]
        let u = stateURL
        saver.async { if let d = try? JSONSerialization.data(withJSONObject: s) { try? d.write(to: u, options: .atomic) } }
    }
    /// What was saved last time. If the file is damaged it is put aside, never written over, and the newest backup is used.
    private func readState() -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: stateURL.path) else { return nil }
        if let d = try? Data(contentsOf: stateURL), let s = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { return s }
        try? FileManager.default.moveItem(at: stateURL, to: stateURL.deletingLastPathComponent().appendingPathComponent("state-damaged-\(Int(now)).json"))
        return Backup.all().lazy.compactMap { $0.read() }.first
    }
    private func loadState() {
        guard let s = readState() else { return }
        for (k, v) in s["marks"] as? [String: [String: Any]] ?? [:] { if let m = Mark(v) { marks[k] = m } }
        for (k, v) in s["hi"] as? [String: [String: Any]] ?? [:] { if let x = BookMark(k, v) { hi[k] = x } }
        bookmarks = Self.spots(s["bookmarks"])
        history = Self.spots(s["history"])
        bookmarksT = s["bookmarksT"] as? Double ?? 0
        tomb = s["tomb"] as? [String: Double] ?? [:]
        for (k, v) in s["shep"] as? [String: [String: Any]] ?? [:] { shep[k] = ShepDoc(k, v) }
        loadPhotos()
        rpos = s["rpos"] as? [String: [String: Any]] ?? [:]; tellShelf()
        session = s["session"] as? [String: Any]
        outbox = s["outbox"] as? [String: [String: Any]] ?? [:]
        syncLast = s["syncLast"] as? String ?? syncLast
        syncAt = s["syncAt"] as? Double ?? 0
    }
    static func spots(_ x: Any?) -> [Spot] {
        (x as? [[String: Any]] ?? []).compactMap { d in
            guard let b = d["b"] as? Int, let c = d["c"] as? Int else { return nil }
            return Spot(b: b, c: c, v: d["v"] as? Int ?? 0, t: (d["t"] as? Double) ?? Double(d["t"] as? Int ?? 0))
        }
    }

    // MARK: sync (Stobite account; Supabase table bible_docs, one row per document)
    static let sbURL = "https://hfamehbhdwptnlwmjsgi.supabase.co", sbKey = "sb_publishable_kd0MfCYGKikPa_VEhjxdpQ_3mzlP6En"
    var syncOn: Bool { session != nil }
    var email: String { session?["email"] as? String ?? "" }
    @ObservationIgnored private var pushTask: Task<Void, Never>?

    /// Queue a change for the other devices (nil = deleted).
    func put(_ id: String, _ data: [String: Any]?) {
        outbox[id] = data.map { id.hasPrefix("s-i-") ? ["photo": true] : ["data": $0] } ?? ["deleted": true, "data": [String: Any]()]
        cloudSoon()
        guard syncOn else { return }
        pushTask?.cancel()
        pushTask = Task { try? await Task.sleep(for: .seconds(1.5)); if !Task.isCancelled { await syncNow() } }
    }

    struct SyncError: LocalizedError { let errorDescription: String? }
    private func auth(_ path: String, _ body: [String: Any]) async throws -> [String: Any] {
        var r = URLRequest(url: URL(string: Self.sbURL + "/auth/v1/" + path)!)
        r.httpMethod = "POST"; r.setValue(Self.sbKey, forHTTPHeaderField: "apikey"); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (d, res) = try await URLSession.shared.data(for: r)
        let j = (try? JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
        if let h = res as? HTTPURLResponse, h.statusCode >= 300 {
            throw SyncError(errorDescription: (j["msg"] ?? j["error_description"] ?? j["message"] ?? j["error"]) as? String ?? "Something went wrong (\(h.statusCode))")
        }
        return j
    }
    private func keep(_ j: [String: Any]) {
        let user = j["user"] as? [String: Any]
        session = ["access": j["access_token"] ?? "", "refresh": j["refresh_token"] ?? "",
                   "exp": now + Double(j["expires_in"] as? Int ?? 3600) * 1000, "email": user?["email"] as? String ?? email]
        persist()
    }
    private func token() async throws -> String {
        guard let s = session else { throw SyncError(errorDescription: "Not signed in") }
        if now > (s["exp"] as? Double ?? 0) - 60000 {
            do { keep(try await auth("token?grant_type=refresh_token", ["refresh_token": s["refresh"] ?? ""])) }
            catch { if error.localizedDescription.range(of: "refresh token|invalid|expired|not found", options: [.regularExpression, .caseInsensitive]) != nil { session = nil; persist() }; throw error }
        }
        return session?["access"] as? String ?? ""
    }
    private func rest(_ method: String, _ path: String, _ body: Any? = nil, _ extra: [String: String] = [:]) async throws -> Any? {
        var r = URLRequest(url: URL(string: Self.sbURL + "/rest/v1/" + path)!)
        r.httpMethod = method
        r.setValue(Self.sbKey, forHTTPHeaderField: "apikey"); r.setValue("Bearer " + (try await token()), forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (k, v) in extra { r.setValue(v, forHTTPHeaderField: k) }
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (d, res) = try await URLSession.shared.data(for: r)
        if let h = res as? HTTPURLResponse, h.statusCode >= 300 { throw SyncError(errorDescription: String(decoding: d.prefix(160), as: UTF8.self)) }
        return d.isEmpty ? nil : try JSONSerialization.jsonObject(with: d)
    }

    @MainActor func signIn(email: String, password: String, create: Bool) async throws -> String? {
        if create {
            let j = try await auth("signup", ["email": email, "password": password])
            if j["access_token"] == nil { return "Account created. Open the confirmation email, then come back and sign in." }
            keep(j)
        } else { keep(try await auth("token?grant_type=password", ["email": email, "password": password])) }
        syncLast = "1970-01-01T00:00:00Z"
        await syncNow(first: true)
        return nil
    }
    /// Save your place in a book (and share it with your other devices).
    func setPlace(_ key: String, _ p: [String: Any]) {
        var d = rpos[key] ?? [:]
        for (k, v) in p { d[k] = v }
        d["t"] = now
        rpos[key] = d
        persist()
        placeTask?.cancel()
        placeTask = Task { @MainActor in try? await Task.sleep(for: .seconds(3)); if !Task.isCancelled { self.put("r-" + key, d) } }
    }
    @ObservationIgnored var remindTask: Task<Void, Never>?
    @ObservationIgnored var readTask: Task<Void, Never>?
    @ObservationIgnored var readRun = 0
    @ObservationIgnored private var placeTask: Task<Void, Never>?
    /// One synced document (for the covers the Mac shares as "cv-<key>").
    func doc(_ id: String) async -> [String: Any]? {
        guard syncOn else { return nil }
        let enc = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id
        let rows = try? await rest("GET", "bible_docs?select=data&deleted=is.false&id=eq.\(enc)") as? [[String: Any]]
        return rows?.first?["data"] as? [String: Any]
    }

    @MainActor func signOut() { session = nil; outbox = [:]; syncLast = "1970-01-01T00:00:00Z"; persist() }

    @MainActor func syncNow(first: Bool = false) async {
        guard syncOn, !syncBusy else { return }
        syncBusy = true; syncError = ""
        defer { syncBusy = false }
        do {
            var rows: [[String: Any]] = [], off = 0
            let since = first ? "1970-01-01T00:00:00Z" : syncLast
            let enc = { (s: String) in s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s }
            while true {
                let page = try await rest("GET", "bible_docs?select=id,data,deleted,updated_at&updated_at=gt.\(enc(since))&or=(id.like.m-*,id.like.x-*,id.like.r-*,id.like.s-*)&order=updated_at.asc&limit=1000&offset=\(off)") as? [[String: Any]] ?? []
                rows += page; if page.count < 1000 { break }; off += 1000
            }
            if !UserDefaults.standard.bool(forKey: "rposPulled") {
                // reading places from before this app read them
                var off2 = 0
                while true {
                    let page = try await rest("GET", "bible_docs?select=id,data,deleted,updated_at&id=like.r-*&order=updated_at.asc&limit=1000&offset=\(off2)") as? [[String: Any]] ?? []
                    rows += page; if page.count < 1000 { break }; off2 += 1000
                }
                UserDefaults.standard.set(true, forKey: "rposPulled")
            }
            if first {
                // anything only on this device goes up too
                let have = Set(rows.compactMap { $0["id"] as? String })
                for (k, m) in marks where !have.contains(k) && outbox[k] == nil { outbox[k] = ["data": m.dict] }
                for (k, x) in hi where !have.contains(k) && outbox[k] == nil { outbox[k] = ["data": x.dict] }
                for (k, d) in shep where !have.contains(k) && outbox[k] == nil { outbox[k] = k.hasPrefix("s-i-") ? ["photo": true] : ["data": d.dict] }
                if !bookmarks.isEmpty && !have.contains("x-bookmarks") { outbox["x-bookmarks"] = ["data": ["list": bookmarks.map { ["b": $0.b, "c": $0.c, "v": $0.v, "t": $0.t] }]] }
            }
            apply(rows, first: first)
            if let last = rows.compactMap({ $0["updated_at"] as? String }).max(), last > syncLast { syncLast = last }
            let snap = outbox, ids = Array(snap.keys)
            for i in stride(from: 0, to: ids.count, by: 100) {
                let part = ids[i..<min(i + 100, ids.count)].map { id -> [String: Any] in ["id": id, "data": snap[id]?["data"] ?? (snap[id]?["photo"] != nil ? shep[id]?.dict : nil) ?? [String: Any](), "deleted": snap[id]?["deleted"] as? Bool ?? false] }
                _ = try await rest("POST", "bible_docs?on_conflict=user_id,id", part, ["Prefer": "resolution=merge-duplicates,return=minimal"])
            }
            for id in ids { outbox[id] = nil }
            syncAt = now
        } catch { syncError = error.localizedDescription }
        remind(); persist()
    }
    private func apply(_ rows: [[String: Any]], first: Bool) {
        for r in rows {
            guard let id = r["id"] as? String, outbox[id] == nil else { continue }
            let d = (r["deleted"] as? Bool ?? false) ? nil : r["data"] as? [String: Any]
            if id.hasPrefix("m-") {
                if first, let mine = marks[id], (d == nil || mine.t > (Mark(d!)?.t ?? 0)) { outbox[id] = ["data": mine.dict]; continue }
                marks[id] = d.flatMap { Mark($0) }
                if marks[id] == nil { tomb[id] = now }
            } else if id.hasPrefix("h-") {
                if first, let mine = hi[id], d == nil || mine.t > ShepDoc.num(d!["t"]) { outbox[id] = ["data": mine.dict]; continue }
                hi[id] = d.flatMap { BookMark(id, $0) }
                if hi[id] == nil { tomb[id] = now } else { tomb[id] = nil }
            } else if id.hasPrefix("s-") {
                if first, let mine = shep[id], d == nil || mine.t > ShepDoc.num(d!["t"]) { outbox[id] = id.hasPrefix("s-i-") ? ["photo": true] : ["data": mine.dict]; continue }
                shep[id] = d.flatMap { ShepDoc(id, $0) }
                if id.hasPrefix("s-i-") { storePhoto(String(id.dropFirst(4))) }
                if shep[id] == nil { tomb[id] = now } else { tomb[id] = nil }
            } else if id == "x-bookmarks" {
                let theirs = Self.spots(d?["list"]), gone = d?["gone"] as? [String: NSNumber]
                bookmarksT = now
                if first || gone != nil { takeBookmarks(theirs, gone: (gone ?? [:]).mapValues(\.doubleValue)) } else { bookmarks = theirs }      // the phone site doesn't say what it took off
            } else if id.hasPrefix("r-") {
                let k = String(id.dropFirst(2))
                if let d, (d["t"] as? Double ?? 0) > (rpos[k]?["t"] as? Double ?? 0) { rpos[k] = d; if k.hasPrefix("hid:") { tellShelf() } }
            } else if id == "x-history" {
                let theirs = Self.spots(d?["list"])
                history = Array((history + theirs).sorted { $0.t > $1.t }.reduce(into: [Spot]()) { acc, s in if acc.last.map({ $0.b != s.b || $0.c != s.c }) ?? true { acc.append(s) } }.prefix(100))
            }
        }
    }

    // MARK: iCloud Drive
    // A free Apple ID can't use Apple's iCloud database, so the app keeps "My Bible.json" in an iCloud Drive folder you
    // pick (Files). Every device that picks the same folder shares it; each highlight and note keeps the newest change.
    var cloudFolder = UserDefaults.standard.string(forKey: "cloudFolder") ?? ""
    var cloudAt = UserDefaults.standard.double(forKey: "cloudAt") { didSet { save("cloudAt", cloudAt); if cloudError.isEmpty, cloudBad > 0 { cloudBad = 0 } } }      // when it last worked
    var cloudError = "" { didSet { if cloudError.isEmpty { cloudBad = 0; cloudLost = false } else if cloudBad == 0 { cloudBad = now } } }
    var cloudLost = false               // the folder itself can't be found
    private var cloudBad = UserDefaults.standard.double(forKey: "cloudBad") { didSet { save("cloudBad", cloudBad) } }      // when it first went wrong, since it last worked
    /// Worth telling you about: the folder is gone, or nothing has got through for a while (a few minutes is normal while iCloud catches up).
    var cloudTrouble: String? {
        guard cloudOn, !cloudError.isEmpty, cloudLost || (cloudBad > 0 && now - cloudBad > 15 * 60000) else { return nil }
        return cloudLost ? cloudError : cloudError + (cloudAt > 0 ? " It last worked \(Date(ms: cloudAt).formatted(.relative(presentation: .named)))." : "")
    }
    var cloudOn: Bool { !cloudFolder.isEmpty }
    @ObservationIgnored private var cloudTask: Task<Void, Never>?
    @ObservationIgnored private var cloudBusy = false
    @ObservationIgnored private var cloudSeen: (file: Data, edits: Int)?      // the file and our changes, the last time they agreed
    static let cloudFile = "My Bible.json"

    @MainActor func setCloudFolder(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
        do {
            let d = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(d, forKey: "cloudBookmark")
            cloudFolder = url.lastPathComponent; save("cloudFolder", cloudFolder); cloudError = ""
            Task { await cloudSync() }
        } catch { cloudError = "Couldn’t use that folder: \(error.localizedDescription)" }
    }
    @MainActor func cloudOff() { cloudFolder = ""; save("cloudFolder", ""); UserDefaults.standard.removeObject(forKey: "cloudBookmark"); cloudError = ""; cloudAt = 0 }
    private func cloudURL() -> URL? {
        guard let d = UserDefaults.standard.data(forKey: "cloudBookmark") else { return nil }
        var stale = false
        guard let u = try? URL(resolvingBookmarkData: d, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale, let nd = try? u.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) { UserDefaults.standard.set(nd, forKey: "cloudBookmark") }
        return u
    }
    private func cloudSoon() {
        guard cloudOn else { return }
        cloudTask?.cancel()
        cloudTask = Task { @MainActor in try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { await cloudSync() } }
    }
    /// Read the folder's file, take in anything newer, write the result back.
    @MainActor func cloudSync() async {
        guard cloudOn, !cloudBusy else { return }
        guard let dir = cloudURL(), !dir.path.contains("/.Trash/"), Self.coordinated(dir, { FileManager.default.fileExists(atPath: dir.path) }) else {
            cloudLost = true; cloudError = "The “\(cloudFolder)” folder can’t be found. It may have been moved, renamed or deleted, so this device isn’t sharing with your others."; return
        }
        cloudLost = false; cloudBusy = true; defer { cloudBusy = false }
        let file = dir.appendingPathComponent(Self.cloudFile)
        let theirs: Data? = await Task.detached { Self.coordinated(dir) { () -> Data? in
            try? FileManager.default.startDownloadingUbiquitousItem(at: file)
            var out: Data?, err: NSError?
            NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &err) { u in out = try? Data(contentsOf: u) }
            return out
        } }.value
        // the file is there but iCloud hasn't brought it down yet: never write over it unread
        if theirs == nil, Self.coordinated(dir, { FileManager.default.fileExists(atPath: file.path) || FileManager.default.fileExists(atPath: dir.appendingPathComponent(".\(Self.cloudFile).icloud").path) }) { cloudError = "Waiting for iCloud to download. It will try again in a minute."; return }
        // two devices saved at the same moment: take in both copies
        let twins: [Data] = await Task.detached { Self.coordinated(dir) {
            (NSFileVersion.unresolvedConflictVersionsOfItem(at: file) ?? []).compactMap { v in let d = try? Data(contentsOf: v.url); if d != nil { v.isResolved = true; try? v.remove() }; return d }
        } }.value
        if twins.isEmpty, let s = cloudSeen, s.edits == edits, s.file == theirs { if !cloudError.isEmpty { cloudError = "" }; cloudAt = now; return }
        for d in twins { if let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { merge(j) } }
        var theirPhotos: [String: Double] = [:]
        let old: [String: Any]? = await Task.detached { theirs.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }.value
        if let j = old { merge(j); theirPhotos = (j["photoT"] as? [String: NSNumber] ?? [:]).mapValues(\.doubleValue) }
        await cloudPhotos(dir, theirPhotos)
        let mine = edits
        let doc: [String: Any] = [
            "app": "My Bible", "v": 1, "t": now,
            "marks": marks.mapValues { $0.dict }, "hi": hi.mapValues { $0.dict }, "tomb": tomb, "shep": shepPlain, "photoT": photoTimes,
            "bookmarks": bookmarks.map { ["b": $0.b, "c": $0.c, "v": $0.v, "t": $0.t] }, "bookmarksT": bookmarksT,
            "history": history.prefix(100).map { ["b": $0.b, "c": $0.c, "t": $0.t] }, "rpos": rpos,
        ]
        // nothing new to say: leave the file alone, so the devices don't keep writing over each other
        let (same, made): (Bool, Data?) = await Task.detached {
            if var old { var new = doc; old["t"] = nil; new["t"] = nil
                if let a = try? JSONSerialization.data(withJSONObject: old, options: .sortedKeys), let b = try? JSONSerialization.data(withJSONObject: new, options: .sortedKeys), a == b { return (true, nil) } }
            return (false, try? JSONSerialization.data(withJSONObject: doc, options: [.sortedKeys]))
        }.value
        if same { cloudError = ""; cloudAt = now; cloudSeen = theirs.map { ($0, mine) }; return }
        guard let out = made else { return }
        let wrote: String? = await Task.detached { Self.coordinated(dir) { () -> String? in
            var err: NSError?, fail: String?
            NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: &err) { u in
                do { try out.write(to: u, options: .atomic) } catch { fail = error.localizedDescription }
            }
            return fail ?? err?.localizedDescription
        } }.value
        if let wrote { cloudError = wrote } else { cloudError = ""; cloudAt = now; cloudSeen = (out, mine) }
    }
    /// Photos are files of their own in "My Bible Photos", written only when they change.
    @MainActor private func cloudPhotos(_ dir: URL, _ theirs: [String: Double]) async {
        let box = dir.appendingPathComponent("My Bible Photos"), mine = photoTimes
        let want = theirs.filter { $0.value > max(mine[$0.key] ?? 0, tomb["s-i-" + $0.key] ?? 0) }
        let give = mine.filter { $0.value > (theirs[$0.key] ?? 0) }.keys.compactMap { id -> (String, Data)? in if case .photo(let x)? = shep["s-i-" + id], let d = Data(base64Encoded: x.d) { return (id, d) }; return nil }
        guard !want.isEmpty || !give.isEmpty else { return }
        let got: [(String, Data)] = await Task.detached { Self.coordinated(dir) {
            var out: [(String, Data)] = []
            if !give.isEmpty { try? FileManager.default.createDirectory(at: box, withIntermediateDirectories: true) }
            for (id, d) in give { var e: NSError?; NSFileCoordinator().coordinate(writingItemAt: box.appendingPathComponent(id + ".jpg"), options: .forReplacing, error: &e) { try? d.write(to: $0, options: .atomic) } }
            for id in want.keys { var e: NSError?; NSFileCoordinator().coordinate(readingItemAt: box.appendingPathComponent(id + ".jpg"), options: [], error: &e) { if let d = try? Data(contentsOf: $0) { out.append((id, d)) } } }
            return out
        } }.value
        for (id, d) in got { let x = ShepDoc.photo(Photo(pid: id, d: d.base64EncodedString(), t: want[id] ?? now)); shep[x.key] = x; tomb[x.key] = nil; put(x.key, x.dict); storePhoto(id) }
        if !got.isEmpty { persist() }
    }
    nonisolated private static func coordinated<T>(_ dir: URL, _ f: () -> T) -> T {
        let ok = dir.startAccessingSecurityScopedResource(); defer { if ok { dir.stopAccessingSecurityScopedResource() } }
        return f()
    }
    /// Take in another device's file: the newest change to each verse wins.
    private func merge(_ j: [String: Any]) {
        var changed = false
        for (k, d) in j["marks"] as? [String: [String: Any]] ?? [:] {
            guard let x = Mark(d) else { continue }
            if x.t > max(marks[k]?.t ?? 0, tomb[k] ?? 0) { marks[k] = x; tomb[k] = nil; put(k, x.dict); changed = true }
        }
        for (k, d) in j["hi"] as? [String: [String: Any]] ?? [:] {
            guard let x = BookMark(k, d) else { continue }
            if x.t > max(hi[k]?.t ?? 0, tomb[k] ?? 0) { hi[k] = x; tomb[k] = nil; put(k, x.dict); changed = true }
        }
        for (k, t) in j["tomb"] as? [String: Double] ?? [:] where k.hasPrefix("h-") && t > max(hi[k]?.t ?? 0, tomb[k] ?? 0) {
            let had = hi[k] != nil; hi[k] = nil; tomb[k] = t
            if had { put(k, nil); changed = true }
        }
        for (k, d) in j["shep"] as? [String: [String: Any]] ?? [:] {
            guard let x = ShepDoc(k, d) else { continue }
            if x.t > max(shep[k]?.t ?? 0, tomb[k] ?? 0) { shep[k] = x; tomb[k] = nil; put(k, x.dict); changed = true }
        }
        for (k, t) in j["tomb"] as? [String: Double] ?? [:] where k.hasPrefix("s-") && t > max(shep[k]?.t ?? 0, tomb[k] ?? 0) {
            let had = shep[k] != nil; shep[k] = nil; tomb[k] = t
            if had { put(k, nil); changed = true; if k.hasPrefix("s-i-") { storePhoto(String(k.dropFirst(4))) } }
        }
        for (k, t) in j["tomb"] as? [String: Double] ?? [:] where !k.hasPrefix("s-") && !k.hasPrefix("h-") && !k.hasPrefix("k-") && t > max(marks[k]?.t ?? 0, tomb[k] ?? 0) {
            let had = marks[k] != nil; marks[k] = nil; tomb[k] = t
            if had { put(k, nil); changed = true }
        }
        let spots = Self.spots(j["bookmarks"])
        if takeBookmarks(spots, gone: j["tomb"] as? [String: Double] ?? [:]) { changed = true; putBookmarks() }
        bookmarksT = Set(spots.map { Self.spotKey($0.b, $0.c, $0.v) }) == Set(bookmarks.map { Self.spotKey($0.b, $0.c, $0.v) }) ? max(bookmarksT, j["bookmarksT"] as? Double ?? 0) : now
        for (k, d) in j["rpos"] as? [String: [String: Any]] ?? [:] where ShepDoc.num(d["t"]) > ShepDoc.num(rpos[k]?["t"]) { rpos[k] = d; changed = true }
        if changed { followNames(); tellShelf() }
        let theirs = Self.spots(j["history"])
        if !theirs.isEmpty {
            let all = Array((history + theirs).sorted { $0.t > $1.t }.reduce(into: [Spot]()) { acc, s in if !acc.contains(where: { $0.b == s.b && $0.c == s.c && abs($0.t - s.t) < 1 }) && (acc.last.map { $0.b != s.b || $0.c != s.c } ?? true) { acc.append(s) } }.prefix(100))
            if all != history { history = all; persist() }
        }
        if changed { persist(); remind() }
    }
}
