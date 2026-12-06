// Settings, search, the menu, the highlights-and-notes list, bookmarks, history, and Sync.

import SwiftUI

struct SettingsSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var pickCompare = false
    var body: some View {
        @Bindable var m = m
        NavigationStack {
            Form {
                Section("Theme") {
                    Picker("Theme", selection: $m.theme) { ForEach(Themes.all, id: \.id) { Text($0.name).tag($0.id) } }.pickerStyle(.menu)
                }
                Section("Text") {
                    HStack {
                        Text("A").font(.system(size: 14))
                        Slider(value: $m.fontSize, in: 14...34, step: 1)
                        Text("A").font(.system(size: 24))
                    }
                    Picker("Font", selection: $m.font) { ForEach(Fonts.all, id: \.id) { f in Text(f.name).font(Fonts.font(f.id, 17)).tag(f.id) } }
                    Picker("Line spacing", selection: $m.spacing) { ForEach(Fonts.spacing, id: \.id) { Text($0.name).tag($0.id) } }.pickerStyle(.segmented)
                }
                Section {
                    Toggle("Full screen", isOn: $m.fullScreen)
                    Button { pickCompare = true } label: {
                        LabeledContent("Show alongside", value: m.compare.isEmpty ? "Off" : Bible.version(m.compare).abbr).foregroundStyle(p.ink)
                    }
                } footer: { Text("Full screen hides the bars and the clock; scroll up a little or tap the chapter heading for the way out. Show alongside puts a second version under each verse (side by side on iPad).") }
                Section {
                    Toggle("Red letters", isOn: $m.redLetters)
                    Toggle("God’s words only", isOn: $m.godOnly)
                    Toggle("Strong’s underlines", isOn: $m.strongs)
                } footer: { Text("Red letters and God’s words are in most versions. Strong’s underlines are in the KJV and BSB; in other versions, More on a verse shows the KJV’s Strong’s words.") }
            }
            .scrollContentBackground(.hidden).background(p.side)
            .navigationTitle("Reading").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $pickCompare) { VersionPicker(compare: true).environment(\.palette, p) }
        }
        .tint(p.accent)
    }
}

/// Search the current version's text, or type a reference ("John 3:16", "ps 23").
struct SearchView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let open: (Int, Int, Int?) -> Void
    @State private var q = ""
    @State private var results: [(b: Int, c: Int, v: Int, text: String)] = []
    @State private var total = 0
    @State private var task: Task<Void, Never>?
    var body: some View {
        NavigationStack {
            List {
                if let r = Bible.parse(q) {
                    Button { open(r.0, r.1, r.2) } label: { Label("Go to \(Bible.ref(r.0, r.1, r.2))", systemImage: "arrow.right.circle.fill").foregroundStyle(p.accent) }.listRowBackground(p.card)
                }
                if q.count >= 3 { Text(total == 0 ? "No verses found" : "\(total.formatted()) \(total == 1 ? "verse" : "verses")\(total > results.count ? ", showing \(results.count)" : "")").font(.system(size: 13)).foregroundStyle(p.muted).listRowBackground(Color.clear) }
                ForEach(Array(results.enumerated()), id: \.offset) { _, r in
                    Button { open(r.b, r.c, r.v) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Bible.ref(r.b, r.c, r.v)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(p.accent)
                            Text(r.text).font(Fonts.font(m.font, 16)).foregroundStyle(p.ink).multilineTextAlignment(.leading)
                        }
                    }.listRowBackground(p.card)
                }
            }
            .scrollContentBackground(.hidden).background(p.side)
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search, or type John 3:16")
            .onSubmit(of: .search) { if let r = Bible.parse(q) { open(r.0, r.1, r.2) } }
            .onChange(of: q) { _, v in run(v) }
            .navigationTitle("Search \(m.ver.abbr)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(p.accent)
    }
    private func run(_ v: String) {
        task?.cancel()
        let words = v.lowercased().split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard v.count >= 3, !words.isEmpty else { results = []; total = 0; return }
        let ver = m.version
        task = Task.detached(priority: .userInitiated) {
            try? await Task.sleep(for: .milliseconds(200)); if Task.isCancelled { return }
            var out: [(Int, Int, Int, String)] = [], n = 0
            for (b, book) in Bible.text(ver).enumerated() { for (c, ch) in book.enumerated() { for (i, s) in ch.enumerated() {
                let t = VerseText.plain(s), lt = t.lowercased()
                if words.allSatisfy({ lt.contains($0) }) { n += 1; if out.count < 300 { out.append((b, c, i + 1, t)) } }
            } }; if Task.isCancelled { return } }
            let res = out, count = n
            await MainActor.run { results = res.map { (b: $0.0, c: $0.1, v: $0.2, text: $0.3) }; total = count }
        }
    }
}

struct MenuSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let go: (ReaderView.Sheet) -> Void
    let open: (Int, Int, Int?) -> Void
    var body: some View {
        let (vb, vc, vv) = VerseOfDay.today()
        NavigationStack {
            List {
                Section("Verse of the day") {
                    Button { open(vb, vc, vv) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(VerseText.plain(Bible.verse(m.version, vb, vc, vv))).font(Fonts.font(m.font, 17)).foregroundStyle(p.ink).multilineTextAlignment(.leading)
                            Text("\(Bible.ref(vb, vc, vv)) · \(m.ver.abbr)").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(p.accent)
                        }.padding(.vertical, 4)
                    }.listRowBackground(p.card)
                }
                Section {
                    row("Library", "books.vertical", "\(Shelf.shared.books.count > 0 ? Shelf.shared.books.count.formatted() : "")") { go(.library) }
                }
                Section {
                    row("Highlights and notes", "highlighter", "\(m.marks.count)") { go(.marks) }
                    row("Bookmarks", "bookmark", "\(m.bookmarks.count)") { go(.bookmarks) }
                    row("History", "clock.arrow.circlepath", "") { go(.history) }
                }
                Section {
                    row("Random verse or book", "dice", "") { go(.random) }
                    row("Full-screen verses", "play.rectangle", "") { go(.slides) }
                }
                Section {
                    row("Full screen", "arrow.up.left.and.arrow.down.right", m.fullScreen ? "On" : "Off") { m.fullScreen.toggle(); dismiss() }
                }
                Section {
                    row("iCloud Drive", "icloud", m.cloudOn ? "On" : "Off") { go(.icloud) }
                    row("Sync", "arrow.triangle.2.circlepath", m.syncOn ? "On" : "Off") { go(.sync) }
                } footer: { Text("iCloud Drive keeps your highlights, notes and bookmarks the same on your iPhone and iPad. Sync also keeps them the same as the Mac app and the phone site.") }
            }
            .scrollContentBackground(.hidden).background(p.side)
            .navigationTitle("My Bible").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .tint(p.accent)
    }
    private func row(_ t: String, _ icon: String, _ detail: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack { Label(t, systemImage: icon).foregroundStyle(p.ink); Spacer(); Text(detail).foregroundStyle(p.muted); Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.faint) }
        }.listRowBackground(p.card)
    }
}

struct MarksView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let open: (Int, Int, Int?) -> Void
    @State private var filter = "all"
    var body: some View {
        let list = m.marks.values.filter { filter == "all" || (filter == "note" ? !$0.note.isEmpty : $0.color == filter) }.sorted { ($0.b, $0.c, $0.v) < ($1.b, $1.c, $1.v) }
        NavigationStack {
            List {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        chip("all", "All", nil)
                        ForEach(Highlights.all) { h in chip(h.id, h.name, h.swatch) }
                        chip("note", "With notes", nil)
                    }
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                if list.isEmpty { Text(m.marks.isEmpty ? "Tap any verse while reading to highlight it, or tap More to add a note." : "Nothing matches this filter.").foregroundStyle(p.muted).listRowBackground(Color.clear) }
                ForEach(Array(list.enumerated()), id: \.offset) { _, mk in
                    Button { open(mk.b, mk.c - 1, mk.v) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(Bible.ref(mk.b, mk.c - 1, mk.v)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(p.muted)
                            Text(VerseText.plain(Bible.verse(m.version, mk.b, mk.c - 1, mk.v))).font(Fonts.font(m.font, 16)).foregroundStyle(p.ink)
                                .padding(.horizontal, 5).padding(.vertical, 2).background(RoundedRectangle(cornerRadius: 5).fill(Highlights.of(mk.color)?.fill(p) ?? .clear)).padding(.horizontal, -5)
                                .multilineTextAlignment(.leading)
                            if !mk.note.isEmpty { Text(mk.note).font(.system(size: 13.5)).foregroundStyle(p.muted).padding(.leading, 10).overlay(alignment: .leading) { Rectangle().fill(p.line).frame(width: 2) } }
                        }
                    }.listRowBackground(p.card)
                }
            }
            .scrollContentBackground(.hidden).background(p.side)
            .navigationTitle("Highlights and notes").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(p.accent)
    }
    private func chip(_ id: String, _ name: String, _ c: Color?) -> some View {
        Button { filter = id } label: {
            HStack(spacing: 5) { if let c { Circle().fill(c).frame(width: 10, height: 10) }; Text(name) }
                .font(.system(size: 12.5)).padding(.horizontal, 11).padding(.vertical, 6).foregroundStyle(filter == id ? p.accent : p.ink)
                .background(Capsule().fill(p.card)).overlay(Capsule().stroke(filter == id ? p.accent : p.line, lineWidth: filter == id ? 1 : 0.5))
        }.buttonStyle(.plain)
    }
}

struct SpotsView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let title: String; let bookmarks: Bool
    let open: (Int, Int, Int?) -> Void
    var body: some View {
        let list = bookmarks ? m.bookmarks : m.history
        NavigationStack {
            List {
                if list.isEmpty { Text(bookmarks ? "Bookmark a verse from its More view." : "Chapters you read show here.").foregroundStyle(p.muted).listRowBackground(Color.clear) }
                ForEach(Array(list.enumerated()), id: \.offset) { _, s in
                    Button { bookmarks ? open(s.b, s.c - 1, s.v) : open(s.b, s.c, nil) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(bookmarks ? Bible.ref(s.b, s.c - 1, s.v) : Bible.ref(s.b, s.c)).font(.system(size: 15, weight: .semibold)).foregroundStyle(p.ink)
                            if bookmarks { Text(VerseText.plain(Bible.verse(m.version, s.b, s.c - 1, s.v))).font(.system(size: 13.5)).foregroundStyle(p.muted).lineLimit(2) }
                            else if s.t > 0 { Text(Date(timeIntervalSince1970: s.t / 1000).formatted(.relative(presentation: .named))).font(.system(size: 12.5)).foregroundStyle(p.muted) }
                        }
                    }.listRowBackground(p.card)
                }
                .onDelete { idx in if bookmarks { for i in idx.sorted(by: >) { let s = m.bookmarks[i]; m.toggleBookmark(s.b, s.c, s.v) } } }
            }
            .scrollContentBackground(.hidden).background(p.side)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(p.accent)
    }
}

struct SyncView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var msg = ""
    @State private var err = ""
    var body: some View {
        NavigationStack {
            Form {
                if m.syncOn {
                    Section {
                        LabeledContent("Signed in", value: m.email)
                        LabeledContent("Status", value: m.syncBusy ? "Syncing…" : m.syncAt > 0 ? "Last synced \(Date(timeIntervalSince1970: m.syncAt / 1000).formatted(.relative(presentation: .named)))" : "Not synced yet")
                        if !m.outbox.isEmpty && !m.syncBusy { LabeledContent("Waiting", value: "\(m.outbox.count) \(m.outbox.count == 1 ? "change" : "changes")") }
                        if !m.syncError.isEmpty { Text(m.syncError).foregroundStyle(.red).font(.system(size: 13)) }
                    }
                    Section {
                        Button("Sync now") { Task { await m.syncNow() } }
                        Button("Sign out", role: .destructive) { m.signOut() }
                    }
                } else {
                    Section {
                        TextField("Email", text: $email).textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("Password", text: $password).textContentType(.password)
                    } footer: { Text("Sign in with your Stobite account (the same one as the Mac app and phone site) to keep highlights, notes and bookmarks the same everywhere.") }
                    if !msg.isEmpty { Text(msg).font(.system(size: 13)) }
                    if !err.isEmpty { Text(err).foregroundStyle(.red).font(.system(size: 13)) }
                    Section {
                        Button(busy ? "Signing in…" : "Sign in") { go(create: false) }.disabled(busy)
                        Button("Create account") { go(create: true) }.disabled(busy)
                    }
                }
            }
            .scrollContentBackground(.hidden).background(p.side)
            .navigationTitle("Sync").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(p.accent)
    }
    private func go(create: Bool) {
        err = ""; msg = ""
        let e = email.trimmingCharacters(in: .whitespaces)
        guard !e.isEmpty, password.count >= 6 else { err = "Enter your email and a password of at least 6 characters."; return }
        busy = true
        Task {
            do { if let note = try await m.signIn(email: e, password: password, create: create) { msg = note } }
            catch {
                let t = error.localizedDescription
                err = t.range(of: "invalid login", options: .caseInsensitive) != nil ? "That email and password don’t match." : t.range(of: "not confirmed", options: .caseInsensitive) != nil ? "Confirm your email first (check your inbox), then sign in." : t
            }
            busy = false
        }
    }
}

/// Save highlights, notes and bookmarks in an iCloud Drive folder, so the iPhone and iPad share them.
struct CloudView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    var body: some View {
        NavigationStack {
            Form {
                if m.cloudOn {
                    Section {
                        LabeledContent("Folder", value: m.cloudFolder)
                        LabeledContent("Saved", value: m.cloudAt > 0 ? Date(timeIntervalSince1970: m.cloudAt / 1000).formatted(.relative(presentation: .named)) : "Not yet")
                        if !m.cloudError.isEmpty { Text(m.cloudError).foregroundStyle(.red).font(.system(size: 13)) }
                    } footer: { Text("Your highlights, notes and bookmarks are in “\(AppModel.cloudFile)” in this folder. Pick the same folder on your other iPhone or iPad.") }
                    Section {
                        Button("Save now") { Task { await m.cloudSync() } }
                        Button("Pick another folder") { picking = true }
                        Button("Stop saving to iCloud", role: .destructive) { m.cloudOff() }
                    }
                } else {
                    Section {
                        Button { picking = true } label: { Label("Choose an iCloud Drive folder", systemImage: "folder.badge.plus") }
                    } footer: { Text("Pick (or make) a folder in iCloud Drive, such as “My Bible”. The app keeps your highlights, notes and bookmarks there, and your iPhone and iPad stay the same when they both use that folder.") }
                }
            }
            .scrollContentBackground(.hidden).background(p.side)
            .navigationTitle("iCloud Drive").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in if case .success(let u) = r { m.setCloudFolder(u) } }
        }
        .tint(p.accent)
    }
}
