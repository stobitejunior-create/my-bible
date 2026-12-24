// The screens for reading schedules: the list of them, making one, and the strip on the Bible page while you read for one.

import SwiftUI

struct PlansView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var form: Sched?
    @State private var dropping: Sched?
    @State private var refused = false
    @Environment(\.openURL) private var openURL
    var body: some View {
        let l = m.plans.filter { !$0.done } + m.plans.filter(\.done)
        NavigationStack {
            ScrollView {
                if l.isEmpty { empty } else {
                    LazyVStack(spacing: 14) { reminder; ForEach(l) { s in PlanCard(s: s, go: { dismiss(); m.openPlan(s) }) { menu(s) } } }
                        .padding(.horizontal, 18).padding(.vertical, 16).frame(maxWidth: 640).frame(maxWidth: .infinity)
                }
            }
            .background(GlassBack())
            .navigationTitle("Reading schedules").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Menu { Button { form = Sched.fresh(bible: true) } label: { Label("For the Bible", systemImage: "book.closed") }; Button { form = Sched.fresh(bible: false) } label: { Label("For a book", systemImage: "books.vertical") } } label: { Image(systemName: "plus") }.accessibilityLabel("New schedule") }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $form) { PlanForm(s: $0).carry(m, p) }
            .confirmationDialog("Delete this schedule?", isPresented: Binding(get: { dropping != nil }, set: { if !$0 { dropping = nil } }), titleVisibility: .visible, presenting: dropping) { s in
                Button("Delete", role: .destructive) { withAnimation { m.drop(s) } }
            } message: { s in Text("“\(s.called)” goes from all your devices. Your highlights and notes stay.") }
        }.tint(p.accent)
    }
    private var reminder: some View {
        VStack(spacing: 12) {
            RemindRow(r: .read, refused: $refused)
            if refused {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Notifications are off for Bible in Settings.").font(.system(size: 14)).foregroundStyle(p.ink)
                    Button("Open Settings") { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) } }.font(.system(size: 14, weight: .semibold))
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 37)
            }
        }.padding(.horizontal, 18).padding(.vertical, 14).pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    @ViewBuilder private func menu(_ s: Sched) -> some View {
        Button { form = s } label: { Label("Change", systemImage: "slider.horizontal.3") }
        if s.begun { Button { withAnimation { m.restart(s) } } label: { Label("Start again", systemImage: "arrow.counterclockwise") } }
        Button(role: .destructive) { dropping = s } label: { Label("Delete", systemImage: "trash") }
    }
    private var empty: some View {
        VStack(spacing: 14) {
            Image(systemName: "calendar").font(.system(size: 42)).foregroundStyle(p.faint)
            Text("Read from here to here").font(.system(size: 20, weight: .semibold)).foregroundStyle(p.ink)
            Text("Choose where to start and stop. Where you end is noted by itself, and you always carry on from there. Have as many as you like.").font(.system(size: 15)).foregroundStyle(p.muted).multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button("For the Bible") { form = Sched.fresh(bible: true) }.buttonStyle(PillStyle(p: p, primary: true))
                Button("For a book") { form = Sched.fresh(bible: false) }.buttonStyle(PillStyle(p: p, primary: true))
            }.padding(.top, 8)
        }.padding(32).padding(.top, 40).frame(maxWidth: 460).frame(maxWidth: .infinity)
    }
}
extension Sched { static func fresh(bible: Bool) -> Sched { var s = Sched(); s.bible = bible; if bible { s.z = all } else { s.per = 10 }; return s } }

private struct PlanCard<M: View>: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let s: Sched, go: () -> Void; @ViewBuilder let menu: () -> M
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous), book = s.bible ? nil : m.bookNow(s.key, s.file), gone = !s.bible && book == nil
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                if let book { BookCover(book: book, words: false, corner: 4).frame(width: 44) }
                else { Image(systemName: s.bible ? "book.closed" : "books.vertical").font(.system(size: 20)).foregroundStyle(p.ink).frame(width: 44, height: 44).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.ink.opacity(0.06))) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.called).font(.system(size: 17, weight: .semibold)).foregroundStyle(p.ink).lineLimit(2)
                    if s.label != s.called { Text(s.label).font(.system(size: 13.5)).foregroundStyle(p.muted).lineLimit(2) }
                }
                Spacer(minLength: 0)
                Menu { menu() } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).foregroundStyle(p.muted).frame(width: 40, height: 36, alignment: .trailing).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("More")
            }
            VStack(alignment: .leading, spacing: 7) {
                GeometryReader { g in Capsule().fill(p.ink.opacity(0.08)).overlay(alignment: .leading) { Capsule().fill(p.accent).frame(width: s.part > 0 ? max(5, g.size.width * s.part) : 0) } }.frame(height: 5).accessibilityHidden(true)
                HStack(alignment: .firstTextBaseline) {
                    Text(gone ? "This book isn’t in your Library now" : s.late() ? "The date has passed" : s.today() ?? (s.begun ? "\(Int(s.part * 100))% read" : "Not started"))
                    Spacer()
                    if s.pace == .by, !s.done { Text("by " + Date(ms: s.by).formatted(.dateTime.day().month(.abbreviated))) } else if s.begun, !s.done, s.pace != .free { Text("\(Int(s.part * 100))%").monospacedDigit() }
                }.font(.system(size: 13)).foregroundStyle(p.muted)
            }
            if !gone {
                Button(action: go) {
                    HStack(spacing: 6) {
                        Text(s.done ? "Read again" : s.begun ? "Continue" : "Start").fontWeight(.semibold)
                        if !s.done, !s.say(s.at).isEmpty { Text("·"); Text(s.say(s.at)).lineLimit(1) }
                    }
                    .font(.system(size: 15)).foregroundStyle(s.done ? p.ink : .white).padding(.horizontal, 14).frame(maxWidth: .infinity).frame(height: 46)
                    .background(Capsule().fill(s.done ? p.ink.opacity(0.07) : p.accent)).contentShape(Capsule())
                }.buttonStyle(.plain)
            }
        }
        .padding(18).pane(p, shape)
    }
}

// MARK: making one
struct PlanForm: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State var s: Sched
    @State private var book: Book?
    @State private var parts: BookParts?
    @State private var failed = false
    @State private var lo = 0                // the first and last part, or page
    @State private var hi = 0
    @State private var fromNow = false       // a new one begins where you already are in the book
    @State private var pick: Pick?
    @State private var date = Calendar.current.date(byAdding: .day, value: 30, to: Date())!
    private enum Pick: String, Identifiable { case from, to, book; var id: String { rawValue } }
    init(s: Sched, book: Book? = nil) { _s = State(initialValue: s); _book = State(initialValue: book) }
    private var old: Bool { m.plan(s.id) != nil }
    private var ready: Bool { s.bible || (book != nil && parts != nil) }
    private static let sets: [(String, Int, Int)] = [("Whole Bible", 0, 66), ("Old Testament", 0, 39), ("New Testament", 39, 66), ("Gospels", 39, 43), ("Psalms and Proverbs", 18, 20), ("Paul’s letters", 44, 57)]
    /// Where you already are in the book, if that is inside what you chose.
    private var mine: Sched.At? {
        guard !old, let b = book, parts != nil, let d = m.rpos[b.key], let i = d["i"] as? Int, let pct = d["pct"] as? Double, pct > 0.005, pct < 0.99 else { return nil }
        let at = Sched.At(i: i, f: d["f"] as? Double ?? 0, o: d["o"] as? Int ?? 0, name: name(i)), x = built
        return x.pos(at) > x.start && x.pos(at) < x.end ? at : nil
    }
    private func name(_ i: Int) -> String { parts?.parts.last { $0.i <= i }?.name ?? "" }
    /// The schedule as it stands on the form.
    private var built: Sched {
        var x = s; x.by = Calendar.current.startOfDay(for: date).ms; x.name = s.name.trimmingCharacters(in: .whitespaces)
        if !x.bible, let b = book, let q = parts {
            x.key = b.key; x.file = b.file.precomposedStringWithCanonicalMapping; x.title = b.title; x.author = b.author; x.pdf = b.kind == "pdf"; x.lens = q.lens; x.pages = q.pages
            if x.pdf { x.from = BookSpot(i: lo); x.to = BookSpot(i: hi + 1); x.fromName = "Page \(lo + 1)"; x.toName = "page \(hi + 1)"; x.anchor = "" }
            else if let a = q.parts[safe: lo], let z = q.parts[safe: hi] { x.from = BookSpot(i: a.i, f: a.f); x.to = q.end(hi); x.fromName = a.name; x.toName = z.name; x.anchor = a.anchor }
        }
        if !old { x.at = x.first }
        return x
    }
    var body: some View {
        let x = built
        NavigationStack {
            Form {
                if s.bible {
                    Section { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(Self.sets, id: \.0) { c in
                        let a = Sched.starts[c.1], z = Sched.starts[c.2], on = s.a == a && s.z == z
                        Button { s.a = a; s.z = z } label: { Text(c.0).font(.system(size: 14, weight: on ? .semibold : .regular)).foregroundStyle(on ? p.accent : p.ink).padding(.horizontal, 14).frame(height: 36).pane(p, Capsule(), on: on) }.buttonStyle(.plain)
                    } }.padding(.horizontal, 16).padding(.vertical, 6) } }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    Section { row("From", say(s.a)) { pick = .from }; row("To the end of", say(s.z - 1)) { pick = .to } }.listRowBackground(p.pane)
                } else {
                    Section { row("Book", book?.title ?? "Choose") { pick = .book } }.listRowBackground(p.pane)
                    if let q = parts, book != nil {
                        Section {
                            if q.pages > 0 { PageRow(name: "From page", n: $lo, most: q.pages); PageRow(name: "To page", n: $hi, most: q.pages) }
                            else { row("From", q.parts[safe: lo]?.name ?? "") { pick = .from }; row("To the end of", q.parts[safe: hi]?.name ?? "") { pick = .to } }
                            if let w = mine { Toggle(isOn: $fromNow) { VStack(alignment: .leading, spacing: 2) { Text("Start where I am now").foregroundStyle(p.ink); Text(book?.kind == "pdf" ? "Page \(w.i + 1)" : w.name).font(.system(size: 13)).foregroundStyle(p.muted).lineLimit(1) } } }
                        }.listRowBackground(p.pane)
                    } else if failed { Text("Couldn’t open this book. Check it opens in the Library, then try again.").foregroundStyle(p.muted).listRowBackground(Color.clear) }
                    else if book != nil { HStack(spacing: 10) { ProgressView(); Text("Getting its chapters…").foregroundStyle(p.muted) }.listRowBackground(Color.clear) }
                }
                if ready {
                    Section {
                        Picker("How much", selection: $s.pace) { Text("Any time").tag(Sched.Pace.free); Text("Each day").tag(Sched.Pace.daily); Text("Finish by").tag(Sched.Pace.by) }.pickerStyle(.segmented).listRowSeparator(.hidden)
                        if s.pace == .daily { Stepper(value: $s.per, in: 1...100) { Text("\(s.per) \(s.bible ? "chapter" : "page")\(s.per == 1 ? "" : "s") a day").foregroundStyle(p.ink) } }
                        if s.pace == .by { DatePicker("Finish by", selection: $date, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date).foregroundStyle(p.ink) }
                    } footer: { Text((fromNow && mine != nil ? { var y = x; y.at = mine!; return y }() : x).outlook() + (s.pace == .free ? "" : " Miss a day and it carries on from where you are.")) }.listRowBackground(p.pane)
                    Section { TextField("Name", text: $s.name, prompt: Text(x.bible ? x.label : x.title).foregroundStyle(p.faint)).foregroundStyle(p.ink) } header: { Text("Name") }.listRowBackground(p.pane)
                }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle(old ? "Change schedule" : s.bible ? "Bible schedule" : "Book schedule").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { var x = built; if fromNow, let w = mine { x.at = w }; m.save(x); dismiss() }.disabled(!ready) }
            }
            .onAppear { if s.by > 0 { date = Date(ms: s.by) }; if book == nil, !s.key.isEmpty { book = Shelf.shared.byKey[s.key] ?? m.bookNow(s.key, s.file) } }
            .task(id: book?.id) { await load() }
            .sheet(item: $pick) { sheet($0).carry(m, p) }
        }.tint(p.accent)
    }
    private func say(_ i: Int) -> String { let x = Sched.bc(i); return Bible.ref(x.b, x.c) }
    private func row(_ t: String, _ v: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { HStack(spacing: 12) { Text(t).foregroundStyle(p.ink).fixedSize(); Spacer(minLength: 0); Text(v).foregroundStyle(p.muted).lineLimit(1); Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.faint) }.contentShape(Rectangle()) }.buttonStyle(.plain)
    }
    private func load() async {
        guard let b = book, !s.bible else { return }
        parts = nil; failed = false
        guard let src = await Shelf.shared.open(b), let q = await Task.detached(priority: .userInitiated, operation: { BookParts.read(b, src) }).value, q.pages > 0 || !q.parts.isEmpty else { if !Task.isCancelled { failed = true }; return }
        if Task.isCancelled { return }
        if s.key == b.key, old {       // the same choice as before
            if q.pages > 0 { lo = min(s.from.i, q.pages - 1); hi = min(max(lo, s.to.i - 1), q.pages - 1) }
            else { lo = q.parts.lastIndex { ($0.i, $0.f) <= (s.from.i, s.from.f + 0.0005) } ?? 0; hi = max(lo, q.parts.indices.last { let e = q.end($0); return (e.i, e.f) <= (s.to.i, s.to.f + 0.0005) } ?? q.parts.count - 1) }
        } else { lo = 0; hi = max(0, (q.pages > 0 ? q.pages : q.parts.count) - 1) }
        parts = q; fromNow = mine != nil
    }
    @ViewBuilder private func sheet(_ k: Pick) -> some View {
        if k == .book { PlanBooks { book = $0; pick = nil } }
        else if s.bible {
            BookPicker { b, c in
                let i = Sched.abs(b, c)
                if k == .from { s.a = i; if s.z <= i { s.z = Sched.starts[b + 1] } } else { s.z = i + 1; if s.a > i { s.a = Sched.starts[b] } }
                pick = nil
            }
        } else if let q = parts { PlanParts(parts: q.parts, title: k == .from ? "Start at" : "Stop after", on: k == .from ? lo : hi) { i in if k == .from { lo = i; hi = max(hi, i) } else { hi = i; lo = min(lo, i) }; pick = nil } }
    }
}
/// A page number to type, or step.
private struct PageRow: View {
    @Environment(\.palette) private var p
    let name: String; @Binding var n: Int; let most: Int
    var body: some View {
        HStack { Text(name).foregroundStyle(p.ink); Spacer()
            TextField("", value: Binding(get: { n + 1 }, set: { n = min(max(1, $0), most) - 1 }), format: .number.grouping(.never)).keyboardType(.numberPad).multilineTextAlignment(.trailing).foregroundStyle(p.ink).frame(width: 70)
            Text("of \(most)").foregroundStyle(p.muted).monospacedDigit()
            Stepper(name, value: Binding(get: { n + 1 }, set: { n = $0 - 1 }), in: 1...max(1, most)).labelsHidden() }
    }
}
private struct PlanParts: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let parts: [BookPart], title: String, on: Int, go: (Int) -> Void
    var body: some View {
        NavigationStack {
            ScrollViewReader { r in
                List(parts) { x in
                    Button { go(x.id) } label: { HStack { Text(x.name).fontWeight(x.id == on ? .semibold : .regular).foregroundStyle(x.id == on ? p.accent : p.ink); Spacer(); if x.id == on { Image(systemName: "checkmark").foregroundStyle(p.accent) } }.contentShape(Rectangle()) }.buttonStyle(.plain).listRowBackground(p.pane).id(x.id)
                }.onAppear { r.scrollTo(on, anchor: .center) }
            }
            .scrollContentBackground(.hidden).background(GlassBack()).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }.tint(p.accent)
    }
}
/// Which book: the ones you are reading first, then all of them.
private struct PlanBooks: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let go: (Book) -> Void
    @State private var q = ""
    var body: some View {
        let s = Shelf.shared, words = q.lowercased().split(separator: " ").map(String.init)
        let l = s.byTitle.filter { b in let h = (b.title + " " + b.author).lowercased(); return words.allSatisfy { h.contains($0) } }
        let now = !q.isEmpty ? [] : m.rpos.filter { s.byKey[$0.key] != nil }.sorted { ShepDoc.num($0.value["t"]) > ShepDoc.num($1.value["t"]) }.prefix(12).compactMap { s.byKey[$0.key].map(s.front) }.reduce(into: [Book]()) { r, b in if r.count < 6, !r.contains(b) { r.append(b) } }
        NavigationStack {
            List {
                if !s.hasFolder { Text("Choose your books folder in the Library first.").foregroundStyle(p.muted).listRowBackground(Color.clear) }
                if !now.isEmpty { Section("Reading") { ForEach(now) { row($0) } } }
                Section(now.isEmpty ? "" : "All books") { ForEach(l) { row($0) } }
            }
            .scrollContentBackground(.hidden).background(GlassBack()).searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title or author")
            .navigationTitle("Choose a book").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }.tint(p.accent)
    }
    private func row(_ b: Book) -> some View {
        Button { go(Shelf.shared.last(b, m)) } label: {
            HStack(spacing: 12) { BookCover(book: b, words: false, corner: 3).frame(width: 32); VStack(alignment: .leading, spacing: 2) { Text(b.title).foregroundStyle(p.ink).lineLimit(2); if !b.author.isEmpty { Text(b.author).font(.system(size: 13)).foregroundStyle(p.muted).lineLimit(1) } }; Spacer(minLength: 0) }.contentShape(Rectangle())
        }.buttonStyle(.plain).listRowBackground(p.pane)
    }
}

// MARK: on the Bible page
/// What you are reading for, and a button for when you stop. If you have gone off to look at something else, the way back.
struct PlanStrip: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let s: Sched; let list: () -> Void, stop: () -> Void
    var body: some View {
        let on = m.planFollowed
        HStack(spacing: 10) {
            Button(action: list) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.called).font(.system(size: 14, weight: .semibold)).foregroundStyle(p.ink)
                    Text(on ? s.today() ?? "\(Int(s.part * 100))% read" : "You stopped at \(s.say(s.at))").font(.system(size: 12)).foregroundStyle(p.muted)
                }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.accessibilityHint("Opens your reading schedules")
            Button { if on { stop() } else { m.openPlan(s) } } label: { Text(on ? "Stop here" : "Continue").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 15).frame(height: 36).background(Capsule().fill(p.accent)).fixedSize() }
            if !on { Button { withAnimation(.snappy) { m.planOn = nil } } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.muted).frame(width: 30, height: 36).contentShape(Rectangle()) }.accessibilityLabel("Close the schedule") }
        }
        .buttonStyle(.plain).padding(.leading, 20).padding(.trailing, on ? 9 : 12).frame(height: 54).frame(maxWidth: 460).glass(p).padding(.horizontal, 16).padding(.bottom, Mac.on ? 16 : 8)
    }
}
