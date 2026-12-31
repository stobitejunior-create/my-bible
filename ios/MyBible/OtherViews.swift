// Settings, search, the menu, the highlights-and-notes list, bookmarks, history, and Sync.

import SwiftUI

/// How wide the words go across a big screen.
struct WidthRow: View {
    @Binding var width: Double
    var body: some View { HStack(spacing: 12) { Image(systemName: "arrow.right.and.line.vertical.and.arrow.left"); Slider(value: $width, in: 560...2200, step: 40).accessibilityLabel("Page width"); Image(systemName: "arrow.left.and.line.vertical.and.arrow.right") } }
}

struct SettingsSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var pickCompare = false
    @AppStorage("readWidth") private var readWidth = Mac.readWidth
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
                    if UIDevice.current.userInterfaceIdiom != .phone { WidthRow(width: $readWidth) }
                    Picker("Line spacing", selection: $m.spacing) { ForEach(Fonts.spacing, id: \.id) { Text($0.name).tag($0.id) } }.pickerStyle(.segmented)
                }
                Section {
                    Toggle("Each verse on its own line", isOn: Binding(get: { !m.paragraphs }, set: { m.paragraphs = !$0 }))
                } footer: { Text("Off runs the verses together as paragraphs. Show alongside always puts each verse on its own line.") }
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "tortoise").foregroundStyle(p.muted)
                        Slider(value: Binding(get: { Double(AutoBar.speeds.firstIndex(of: m.autoSpeed) ?? 3) }, set: { m.autoSpeed = AutoBar.speeds[Int($0.rounded())] }), in: 0...Double(AutoBar.speeds.count - 1), step: 1).accessibilityLabel("Auto-scroll speed")
                        Image(systemName: "hare").foregroundStyle(p.muted)
                        Text(AutoBar.name(m.autoSpeed)).monospacedDigit().frame(width: 52, alignment: .trailing)
                    }
                    Button { m.autoStart = true } label: { Label("Start auto-scroll", systemImage: "arrow.down.circle") }
                } header: { Text("Auto-scroll") } footer: { Text("The page moves by itself and goes on to the next chapter. Touch it to hold it still.") }
                Section {
                    Toggle("Full screen", isOn: $m.fullScreen)
                    Button { pickCompare = true } label: {
                        LabeledContent("Show alongside", value: m.compare.isEmpty ? "Off" : Bible.version(m.compare).abbr).foregroundStyle(p.ink)
                    }
                } footer: { Text("Full screen hides the bars and the clock; scroll up a little, or pull down at the top, for the way out. Show alongside puts a second version under each verse (side by side on iPad).") }
                Section {
                    Toggle("Red letters", isOn: $m.redLetters)
                    Toggle("God’s words only", isOn: $m.godOnly)
                    Toggle("Strong’s underlines", isOn: $m.strongs)
                } footer: { Text("Red letters and God’s words are in most versions. Strong’s underlines are in the KJV and BSB; hold any word for its Strong’s; other versions use the KJV’s word in that verse.") }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("Reading").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $pickCompare) { VersionPicker(compare: true).carry(m, p) }
        }
        .tint(p.accent)
    }
}

/// Find verses by their words, in any order. It starts in the KJV every time; the button at the top picks another version.
struct SearchView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let open: (Int, Int, Int?) -> Void
    @State private var q = ""
    @State private var ver = "kjv"
    @State private var results: [Finder.Hit] = []
    @State private var total = 0
    @State private var asked = ""          // what the results are for
    @State private var task: Task<Void, Never>?
    @FocusState private var typing: Bool
    var body: some View {
        NavigationStack {
            List {
                if let r = Bible.parse(q) {
                    Button { open(r.0, r.1, r.2) } label: { Label("Go to \(Bible.ref(r.0, r.1, r.2))", systemImage: "arrow.right.circle.fill").foregroundStyle(p.accent) }.listRowBackground(p.pane)
                }
                if q.isEmpty { Text("Type any words you remember, in any order.").font(.system(size: 15)).foregroundStyle(p.muted).listRowBackground(Color.clear) }
                else if !asked.isEmpty { Text(total == 0 ? "No verses have all of those words." : "\(total.formatted()) \(total == 1 ? "verse" : "verses")\(total > results.count ? ", showing \(results.count)" : "")").font(.system(size: 13)).foregroundStyle(p.muted).listRowBackground(Color.clear) }
                ForEach(Array(results.enumerated()), id: \.offset) { _, r in
                    Button { open(r.b, r.c, r.v) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Bible.ref(r.b, r.c, r.v)).font(.system(size: 13, weight: .semibold)).foregroundStyle(p.accent)
                            Text(shown(r.text)).font(Fonts.font(m.font, 16)).foregroundStyle(p.ink).multilineTextAlignment(.leading)
                        }
                    }.listRowBackground(p.pane)
                }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Words, or John 3:16")
            .searchFocused($typing)
            .task { try? await Task.sleep(for: .milliseconds(350)); typing = true }       // ready to type
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .onSubmit(of: .search) { if let r = Bible.parse(q) { open(r.0, r.1, r.2) } }
            .onChange(of: q) { run() }.onChange(of: ver) { run() }
            .task { let v = ver; await Task.detached(priority: .userInitiated) { Finder.warm(v) }.value }
            .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Menu { Picker("Version", selection: $ver) { ForEach(Bible.versions) { Text($0.name).tag($0.id) } } } label: { Text(Bible.version(ver).abbr).fontWeight(.semibold) }.accessibilityLabel("Searching the \(Bible.version(ver).name)") }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(p.accent)
    }
    /// The verse with the words you typed in bold.
    private func shown(_ t: String) -> AttributedString {
        let ws = Finder.words(asked); var out = AttributedString(), at = t.startIndex
        for r in VerseText.words(t) {
            out += AttributedString(String(t[at..<r.lowerBound])); at = r.upperBound
            var a = AttributedString(String(t[r])); let x = Finder.words(String(t[r]))
            if x.contains(where: { w in ws.contains { w.starts(with: $0) } }) { a.inlinePresentationIntent = .stronglyEmphasized; a.foregroundColor = p.accent }
            out += a
        }
        return out
    }
    private func run() {
        task?.cancel()
        let v = q, ver = ver
        guard v.trimmingCharacters(in: .whitespaces).count >= 2 else { results = []; total = 0; asked = ""; return }
        task = Task {
            try? await Task.sleep(for: .milliseconds(150)); if Task.isCancelled { return }
            let x = await Task.detached(priority: .userInitiated) { Finder.search(ver, v) }.value
            if !Task.isCancelled { results = x.hits; total = x.total; asked = v }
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
        NavigationStack {
            List {
                Section { row("Reading schedules", "calendar", "\(m.plans.filter { !$0.done }.count)") { go(.plans) } }
                Section {
                    row("Highlights and notes", "highlighter", "\(m.marks.count)") { go(.marks) }
                    row("Bookmarks", "bookmark", "\(m.bookmarks.count)") { go(.bookmarks) }
                    row("History", "clock.arrow.circlepath", "") { go(.history) }
                }
                Section {
                    row("Calm reading", "leaf", "One verse at a time") { go(.calm) }
                    row("Auto-scroll", "arrow.down.circle", AutoBar.name(m.autoSpeed)) { m.autoStart = true }
                    row("Full-screen verses", "play.rectangle", "") { go(.slides) }
                }
                Section {
                    row("Full screen", "arrow.up.left.and.arrow.down.right", m.fullScreen ? "On" : "Off") { m.fullScreen.toggle(); dismiss() }
                }
                Section {
                    row("iCloud Drive", m.cloudTrouble == nil ? "icloud" : "exclamationmark.icloud", m.cloudTrouble != nil ? "Needs a look" : m.cloudOn ? "On" : "Off") { go(.icloud) }
                    row("Backups", "clock.arrow.2.circlepath", "") { go(.backups) }
                    if m.syncOn { row("Sync", "arrow.triangle.2.circlepath", "On") { go(.sync) } }
                } footer: { Text("iCloud Drive keeps your highlights, notes, bookmarks and Shepherding the same on your iPhone, iPad and Mac. Choose the same folder on each.") }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("Bible").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .tint(p.accent)
    }
    private func row(_ t: String, _ icon: String, _ detail: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack { Label(t, systemImage: icon).foregroundStyle(p.ink); Spacer(); Text(detail).foregroundStyle(p.muted); Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.faint) }
        }.listRowBackground(p.pane)
    }
}

struct MarksView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let open: (Int, Int, Int?) -> Void
    @State private var filter = "all"
    @AppStorage("marksBooks") private var books = false
    /// The books with highlights, the one marked last first.
    private var inBooks: [(id: String, title: String, author: String, l: [BookMark])] {
        Dictionary(grouping: m.hi.values.filter { filter == "all" || (filter == "note" ? !$0.note.isEmpty : $0.color == filter) }, by: \.k)
            .map { (id: $0.key, title: $0.value[0].title, author: $0.value[0].author, l: $0.value.sorted { ($0.i, $0.s) < ($1.i, $1.s) }) }
            .sorted { ($0.l.map(\.made).max() ?? 0) > ($1.l.map(\.made).max() ?? 0) }
    }
    private func book(_ x: BookMark) -> Book? { let s = Shelf.shared; if let b = s.byKey[x.k] { return b }; let n = m.namesNow(x.fn); return s.books.first { n.contains($0.file) && ($0.kind == "pdf") == x.pdf } }
    var body: some View {
        let list = m.marks.values.filter { filter == "all" || (filter == "note" ? !$0.note.isEmpty : $0.color == filter) }.sorted { ($0.b, $0.c, $0.v) < ($1.b, $1.c, $1.v) }
        NavigationStack {
            List {
                Picker("", selection: $books) { Text("Verses").tag(false); Text("Books").tag(true) }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        chip("all", "All", nil)
                        ForEach(Highlights.all) { h in chip(h.id, h.name, h.swatch) }
                        chip("note", "With notes", nil)
                    }
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                if books {
                    let g = inBooks
                    if g.isEmpty { Text(m.hi.isEmpty ? "Hold a word while reading a book, then pick a colour. It shows here." : "Nothing matches this filter.").foregroundStyle(p.muted).listRowBackground(Color.clear) }
                    ForEach(g, id: \.id) { b in
                        Section { ForEach(b.l) { x in Button { if let k = book(x) { BookAsk(k, x).show(m) { m.tab = .bible; m.ask = .marks } } } label: { BookMarkRow(x: x) }.modifier(BookMarkMenu(x: x)).listRowBackground(p.pane) } }
                            header: { Text(BookMark.ref(b.title, b.author)).textCase(nil).font(.system(size: 14, weight: .semibold)).foregroundStyle(p.ink) }
                    }
                } else {
                if list.isEmpty { Text(m.marks.isEmpty ? "Tap any verse while reading to highlight it, or tap More to add a note." : "Nothing matches this filter.").foregroundStyle(p.muted).listRowBackground(Color.clear) }
                ForEach(Array(list.enumerated()), id: \.offset) { _, mk in
                    Button { open(mk.b, mk.c - 1, mk.v) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(Bible.ref(mk.b, mk.c - 1, mk.v)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(p.muted)
                            VerseText.wordText(AttributedString(VerseText.plain(Bible.verse(m.version, mk.b, mk.c - 1, mk.v)))).font(Fonts.font(m.font, 16)).foregroundStyle(p.ink).lineSpacing(4)
                                .textRenderer(WordRenderer(box: WordBox(), whole: Highlights.of(mk.color)?.fill(p), fills: [:], sel: nil, selColor: .clear))
                                .multilineTextAlignment(.leading)
                            if !mk.note.isEmpty { Text(mk.note).font(.system(size: 13.5)).foregroundStyle(p.muted).padding(.leading, 10).overlay(alignment: .leading) { Rectangle().fill(p.line).frame(width: 2) } }
                        }
                    }.listRowBackground(p.pane)
                }
                }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("Highlights and notes").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(p.accent)
    }
    private func chip(_ id: String, _ name: String, _ c: Color?) -> some View {
        Button { filter = id } label: {
            HStack(spacing: 5) { if let c { Circle().fill(c).frame(width: 10, height: 10) }; Text(name) }
                .font(.system(size: 12.5)).padding(.horizontal, 11).padding(.vertical, 6).foregroundStyle(filter == id ? p.accent : p.ink)
                .pane(p, Capsule(), on: filter == id)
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
                    }.listRowBackground(p.pane)
                }
                .onDelete(perform: !bookmarks ? nil : { idx in for i in idx.sorted(by: >) { let s = m.bookmarks[i]; m.toggleBookmark(s.b, s.c, s.v) } })
            }
            .scrollContentBackground(.hidden).background(GlassBack())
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
            .scrollContentBackground(.hidden).background(GlassBack())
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

/// Shown where things are empty because this device isn't sharing with your others yet.
struct ConnectCard: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @State private var picking = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("This device isn’t connected yet", systemImage: "icloud").font(.system(size: 18, weight: .semibold)).foregroundStyle(p.ink)
            Text("To see your people, highlights and notes from your other devices, choose the iCloud Drive folder they use. It has “\(AppModel.cloudFile)” in it.").font(.system(size: 14.5)).foregroundStyle(p.muted)
            Button { picking = true } label: { Label("Choose the folder", systemImage: "folder") }.buttonStyle(PillStyle(p: p, primary: true))
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18).pane(p, RoundedRectangle(cornerRadius: 26, style: .continuous))
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in if case .success(let u) = r { m.setCloudFolder(u) } }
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
                    } footer: { Text("Your highlights, notes, bookmarks and Shepherding are in “\(AppModel.cloudFile)” in this folder. Pick the same folder on your other devices.") }
                    Section {
                        Button("Save now") { Task { await m.cloudSync() } }
                        Button(m.cloudLost ? "Choose the folder again" : "Pick another folder") { picking = true }
                        Button("Stop saving to iCloud", role: .destructive) { m.cloudOff() }
                    }
                } else {
                    Section {
                        Button { picking = true } label: { Label("Choose an iCloud Drive folder", systemImage: "folder.badge.plus") }
                    } footer: { Text("Pick (or make) a folder in iCloud Drive, such as “Bible”. The app keeps your highlights, notes, bookmarks and Shepherding there, and your iPhone, iPad and Mac stay the same when they all use that folder.") }
                }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("iCloud Drive").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in if case .success(let u) = r { m.setCloudFolder(u) } }
        }
        .tint(p.accent)
    }
}
