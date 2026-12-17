// The screens for collections: all of them, one of them, making one, and putting books in (see Lists.swift).

import SwiftUI

/// A collection being made or changed. `book` goes into a new one straight away.
struct Making: Identifiable { var list: BookList, book: Book? = nil, new = true; var id: String { list.id } }

/// Every collection, with how many books are in each.
struct ListsSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let open: (String) -> Void
    @State private var edit = EditMode.inactive
    @State private var making: Making?
    @State private var asking: BookList?
    var body: some View {
        let own = m.lists.own
        NavigationStack {
            List {
                Section { ForEach(BookList.ready) { row($0) } }.listRowBackground(p.pane)
                if !own.isEmpty {
                    Section {
                        ForEach(own) { l in
                            row(l).contextMenu { Button { making = Making(list: l, new: false) } label: { Label(l.smart ? "Change rules" : "Rename", systemImage: "pencil") }; Button(role: .destructive) { asking = l } label: { Label("Delete", systemImage: "trash") } }
                        }
                        .onMove { a, b in var l = own; l.move(fromOffsets: a, toOffset: b); m.order(l) }
                        .onDelete { i in asking = i.first.map { own[$0] } }
                    } header: { Text("My collections").textCase(nil).foregroundStyle(p.muted) }.listRowBackground(p.pane)
                }
                Section {
                    add("New collection", "You choose the books") { making = Making(list: BookList()) }
                    add("New smart collection", "Fills itself from rules you set") { making = Making(list: BookList(smart: true)) }
                }.listRowBackground(p.pane)
            }
            .environment(\.editMode, $edit)
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("Collections").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text("Collections").font(.system(size: 18, weight: .bold, design: .serif)).foregroundStyle(p.ink) }
                if !own.isEmpty { ToolbarItem(placement: .primaryAction) { Button(edit == .active ? "Done" : "Edit") { withAnimation { edit = edit == .active ? .inactive : .active } } } }
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close") }
            }
        }
        .tint(p.ink)
        .task { await Shelf.shared.lookHere() }
        .sheet(item: $making) { x in ListForm(making: x) { l in if x.new { go(l.id) } }.carry(m, p) }
        .confirmationDialog("Delete “\(asking?.name ?? "")”?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { l in
            Button("Delete collection", role: .destructive) { withAnimation { m.drop(l) } }
        } message: { _ in Text("The books stay in your Library.") }
    }
    private func go(_ id: String) { dismiss(); open(id) }
    private func row(_ l: BookList) -> some View {
        Button { if edit == .active { if !l.fixed { making = Making(list: l, new: false) } } else { go(l.id) } } label: {
            let n = m.books(l).count
            HStack(spacing: 14) {
                Image(systemName: l.icon).font(.system(size: 19)).frame(width: 28)
                Text(l.name).font(.system(size: 16.5)).lineLimit(1)
                Spacer(minLength: 8)
                if n > 0 { Text(n.formatted()).font(.system(size: 15).monospacedDigit()).foregroundStyle(p.muted) }
                if edit == .inactive { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint) }
            }.foregroundStyle(p.ink).frame(minHeight: 34).contentShape(Rectangle())
        }.buttonStyle(.plain).listRowSeparatorTint(p.line).opacity(edit == .active && l.fixed ? 0.4 : 1)
    }
    private func add(_ t: String, _ about: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 14) {
                Image(systemName: "plus").font(.system(size: 18)).foregroundStyle(p.muted).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 16.5)).foregroundStyle(p.ink); Text(about).font(.system(size: 13)).foregroundStyle(p.muted) }
                Spacer(minLength: 0)
            }.frame(minHeight: 40).contentShape(Rectangle())
        }.buttonStyle(.plain).listRowSeparatorTint(p.line)
    }
}

/// One collection's books.
struct ListPage<G: View>: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let id: String; @ViewBuilder let grid: ([Book]) -> G
    @AppStorage("listSort") private var sort = "title"
    @State private var making: Making?
    @State private var adding = false
    @State private var asking = false
    var body: some View {
        let l = m.list(id) ?? BookList(id: id, name: ""), books = sorted(l)
        Group {
            if books.isEmpty { nothing(l) } else { ScrollView { grid(books) }.id(sort) }
        }
        .background(GlassBack(quiet: true)).toolbarVisibility(.visible, for: .navigationBar)
        .navigationTitle(l.name).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(l.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(p.ink).lineLimit(1)
                    if !books.isEmpty { Text("\(books.count.formatted()) \(books.count == 1 ? "book" : "books")").font(.system(size: 11)).foregroundStyle(p.muted) }
                }
            }
            if !l.smart { ToolbarItem(placement: .primaryAction) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add books") } }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Sort by", selection: $sort) { Label("By title", systemImage: "textformat").tag("title"); Label("By author", systemImage: "person").tag("author"); Label("Recently added", systemImage: "clock").tag("recent") }.pickerStyle(.inline)
                    if !l.fixed {
                        Button { making = Making(list: l, new: false) } label: { Label(l.smart ? "Change rules" : "Rename", systemImage: "pencil") }
                        Button(role: .destructive) { asking = true } label: { Label("Delete collection", systemImage: "trash") }
                    }
                } label: { Image(systemName: "ellipsis") }.accessibilityLabel("More")
            }
        }
        .task(id: id) { await Shelf.shared.lookHere() }
        .sheet(item: $making) { ListForm(making: $0) { _ in }.carry(m, p) }
        .sheet(isPresented: $adding) { AddBooks(list: l).carry(m, p) }
        .confirmationDialog("Delete “\(l.name)”?", isPresented: $asking, titleVisibility: .visible) { Button("Delete collection", role: .destructive) { dismiss(); m.drop(l) } } message: { Text("The books stay in your Library.") }
    }
    private func sorted(_ l: BookList) -> [Book] {
        let b = m.books(l)
        switch sort {
        case "author": return Shelf.sorted(b)
        case "recent": let t = l.smart ? Dictionary(b.map { x in (x.id, Shelf.shared.copies(x).map(\.added).max() ?? 0) }, uniquingKeysWith: max) : m.inside(l.id); return b.sorted { (t[$0.id] ?? 0) > (t[$1.id] ?? 0) }
        default: return b }
    }
    private func nothing(_ l: BookList) -> some View {
        VStack(spacing: 14) {
            Image(systemName: l.icon).font(.system(size: 40, weight: .light)).foregroundStyle(p.faint)
            Text(l.smart ? "No books fit this yet. They show here by themselves when they do." : "No books here yet.").font(.system(size: 15)).foregroundStyle(p.muted).multilineTextAlignment(.center)
            if !l.smart { Button("Add books") { adding = true }.buttonStyle(PillStyle(p: p)) } else if !l.fixed { Button("Change rules") { making = Making(list: l, new: false) }.buttonStyle(PillStyle(p: p)) }
        }.padding(40).padding(.bottom, NavBar.room).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The name of a collection, and the rules of a smart one, with what they find shown as you go.
struct ListForm: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State var making: Making
    let done: (BookList) -> Void
    @FocusState private var naming: Bool
    private var l: BookList { making.list }
    private var name: String { l.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ok: Bool { !name.isEmpty && (!l.smart || l.rules.contains(where: \.ready)) }
    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Name", text: $making.list.name).font(.system(size: 17)).focused($naming) } footer: { if let b = making.book { Text("“\(b.title)” goes in it.") } }.listRowBackground(p.pane)
                if l.smart {
                    if l.rules.count > 1 { Section { Picker("Books must fit", selection: $making.list.any) { Text("every rule").tag(false); Text("any rule").tag(true) } }.listRowBackground(p.pane) }
                    ForEach($making.list.rules) { $r in
                        Section { RuleRow(r: $r, drop: l.rules.count > 1 ? { withAnimation { making.list.rules.removeAll { $0.id == r.id } } } : nil) }.listRowBackground(p.pane)
                    }
                    Section { Button { withAnimation { making.list.rules.append(Rule(l.rules.contains { $0.field == .author } ? .progress : .author)) } } label: { Label("Add a rule", systemImage: "plus") } }.listRowBackground(p.pane)
                    found
                }
            }
            .scrollContentBackground(.hidden).background(GlassBack()).listSectionSpacing(14)
            .navigationTitle(making.new ? (l.smart ? "New smart collection" : "New collection") : l.smart ? "Change rules" : "Rename").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(making.new ? "Create" : "Save") { save() }.disabled(!ok).tint(p.dark ? p.accent : p.ink) }
            }
        }
        .tint(p.ink).presentationDetents(l.smart ? [.large] : [.medium, .large])
        .task { await Shelf.shared.lookHere() }
        .task { if making.new { try? await Task.sleep(for: .milliseconds(450)); naming = true } }
    }
    private var found: some View {
        let b = m.books(l)
        return Section {
            if !b.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .bottom, spacing: 14) { ForEach(b.prefix(20)) { StandingBook(book: $0, corner: 2.5, small: true).frame(width: 56).accessibilityLabel($0.title) } }.padding(.vertical, 8).frame(height: 104)
                }
            }
        } header: { Text(!l.rules.contains(where: \.ready) ? "Fill in a rule to see its books" : b.isEmpty ? "No books fit yet" : b.count == 1 ? "1 book fits" : "\(b.count.formatted()) books fit").textCase(nil).foregroundStyle(p.muted) }
            .listRowBackground(p.pane)
    }
    private func save() {
        var x = l; x.name = name; x.rules.removeAll { !$0.ready }
        m.save(x); if let b = making.book { m.put(b, in: x.id, true) }
        dismiss(); done(x)
    }
}

/// One rule: what to look at, then what it should be.
private struct RuleRow: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Binding var r: Rule
    let drop: (() -> Void)?
    var body: some View {
        let says = r.field.says
        HStack(spacing: 4) {
            Picker("", selection: Binding(get: { r.field }, set: { r.field = $0; r.value = $0.start; r.no = false })) { ForEach(Rule.Field.allCases, id: \.self) { Text($0.name).tag($0) } }.labelsHidden().fixedSize().accessibilityLabel("What to look at")
            Picker("", selection: $r.no) { Text(says.0).tag(false); Text(says.1).tag(true) }.labelsHidden().fixedSize().accessibilityLabel("How")
            Spacer(minLength: 0)
            if let drop { Button(action: drop) { Image(systemName: "minus.circle").foregroundStyle(p.muted).frame(width: 34, height: 34).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Remove rule") }
        }.buttonStyle(.borderless).padding(.leading, -8)
        switch r.field {
        case .author, .title:
            TextField(r.field == .author ? "Part of the name" : "Words in the title", text: $r.value).autocorrectionDisabled()
            if r.field == .author, !r.text.isEmpty {
                ForEach(Shelf.shared.byAuthor.map(\.name).filter { $0.localizedStandardContains(r.text) && $0 != r.value }.prefix(4), id: \.self) { a in Button { r.value = a } label: { Text(a).foregroundStyle(p.muted).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain) }
            }
        case .list: Picker("Which", selection: $r.value) { ForEach(m.handLists) { Text($0.name).tag($0.id) } }
        case .here, .marks: EmptyView()
        default: Picker("Which", selection: $r.value) { ForEach(r.field.choices, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().pickerStyle(.menu).padding(.leading, -10)
        }
    }
}

/// Every book, with a tick on those in the collection.
struct AddBooks: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let list: BookList
    @State private var q = ""
    var body: some View {
        let inside = m.inside(list.id), words = q.split(separator: " ").map(String.init)
        NavigationStack {
            List(Shelf.shared.byTitle.filter { b in words.allSatisfy { b.title.localizedStandardContains($0) || b.author.localizedStandardContains($0) } }) { b in
                let on = inside[b.id] != nil
                Button { UISelectionFeedbackGenerator().selectionChanged(); m.put(b, in: list.id, !on) } label: {
                    HStack(spacing: 14) {
                        StandingBook(book: b, corner: 2, small: true).frame(width: 36)
                        VStack(alignment: .leading, spacing: 2) { Text(b.title).font(.system(size: 15)).foregroundStyle(p.ink).lineLimit(2); if !b.author.isEmpty { Text(b.author).font(.system(size: 13)).foregroundStyle(p.muted).lineLimit(1) } }
                        Spacer(minLength: 8)
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(on ? p.ink : p.faint)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).listRowBackground(Color.clear).listRowSeparatorTint(p.line)
            }
            .listStyle(.plain).scrollContentBackground(.hidden).background(GlassBack(quiet: true))
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title or author")
            .navigationTitle(inside.isEmpty ? "Add books" : "\(inside.count.formatted()) in \(list.name)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.tint(p.dark ? p.accent : p.ink) } }
        }.tint(p.ink)
    }
}

/// For a book's menu: in or out of Want to Read and your own collections.
struct ListChoices: View {
    @Environment(AppModel.self) private var m
    let book: Book; let new: (Making) -> Void
    var body: some View {
        let want = m.isIn(book, "want"), done = m.finished(book)
        Button { m.finish(book, !done) } label: { Label(done ? "Mark as not finished" : "Mark as finished", systemImage: done ? "circle" : "checkmark.circle") }
        Button { m.put(book, in: "want", !want) } label: { Label(want ? "Remove from Want to Read" : "Want to Read", systemImage: want ? "minus.circle" : "arrow.right.circle") }
        Menu {
            ForEach(m.handLists.dropFirst()) { l in let on = m.isIn(book, l.id); Button { m.put(book, in: l.id, !on) } label: { if on { Label(l.name, systemImage: "checkmark") } else { Text(l.name) } } }
            Button { new(Making(list: BookList(), book: book)) } label: { Label("New collection", systemImage: "plus") }
        } label: { Label("Add to collection", systemImage: "rectangle.stack.badge.plus") }
    }
}
