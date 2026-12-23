// What rises from the bottom when verses (or words) are picked: the highlight colours you used last, with the rest behind
// them, then Save, Note, Copy, Share and so on. Swipe it up for the whole verse page, down to put it away.

import SwiftUI
import UIKit

struct PickPanel<Tiles: View>: View {
    @Environment(\.palette) private var p
    let current: String               // the colour it all has already ("" = none, or a mixture)
    let anyColor: Bool
    let color: (String) -> Void       // "" takes it off
    let hint: String
    var up: (() -> Void)? = nil
    let close: () -> Void
    var top = false                   // at the top of the page, when what is picked is at the bottom
    @ViewBuilder let tiles: Tiles
    @AppStorage("recentColors") private var recent = "g b y"
    @State private var all = false
    @State private var dy: CGFloat = 0
    @State private var opened = false

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(p.ink.opacity(0.22)).frame(width: 50, height: 4).padding(.top, 7).padding(.bottom, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { colors; tiles }.padding(.horizontal, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            if all { more.padding(.horizontal, 20).padding(.top, 18).transition(.opacity) }
            Button { up?() } label: {
                HStack(spacing: 9) { if up != nil { Image(systemName: "chevron.up").font(.system(size: 11, weight: .semibold)) }; Text(hint).font(.system(size: 13)) }
                    .foregroundStyle(p.muted).frame(maxWidth: .infinity).frame(height: 54).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(up == nil)
        }
        .frame(maxWidth: 560)
        .background { shape.fill(p.card) }
        .clipShape(shape)
        .overlay { shape.strokeBorder(p.line, lineWidth: 0.8).allowsHitTesting(false) }
        .shadow(color: .black.opacity(p.dark ? 0.45 : 0.16), radius: 22, y: 4)
        .contentShape(shape)
        .gesture(UpDown { y, done in
            if opened { if done { opened = false }; return }
            if y < -30, let up { opened = true; up(); return }       // don't wait for the finger to lift
            if !done { dy = y < 0 ? (up == nil ? y / 5 : y / 2) : y; return }
            if y > 44 { close() }
            withAnimation(.snappy) { dy = 0 }
        })
        .offset(y: dy)
        .padding(.horizontal, 8).padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: top ? .top : .bottom)
        .ignoresSafeArea(.container, edges: top ? [] : .bottom)
    }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 36, style: .continuous) }

    /// Three colours: the one it has now, then the last ones used.
    private var front: [HighlightColor] {
        var ids = current.isEmpty ? [] : [current]
        for c in recent.split(separator: " ").map(String.init) + ["g", "b", "y"] where !ids.contains(c) { ids.append(c) }
        let shown = Set(ids.prefix(3)), r = recent.split(separator: " ").map(String.init)
        // they keep their places when the one it has now is already among them
        return (shown == Set(r) ? r : Array(ids.prefix(3))).compactMap(Highlights.of)
    }
    private var colors: some View {
        let f = front, rest = Highlights.all.filter { h in !f.contains { $0.id == h.id } }
        return HStack(spacing: 8) {
            ForEach(f) { dot($0) }
            Button { withAnimation(.snappy) { all.toggle() } } label: {
                ZStack { ForEach(Array(rest.filter { ["p", "o", "r", "v"].contains($0.id) }.prefix(3).reversed().enumerated()), id: \.offset) { i, h in
                    Circle().fill(h.swatch).overlay(Circle().stroke(p.card, lineWidth: 1)).frame(width: 20, height: 20).offset(x: CGFloat(1 - i) * 6)
                } }.frame(width: 34, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(all ? "Fewer colours" : "More colours")
        }
        .padding(.horizontal, 13).frame(height: 54).background(PickTile.back(p))
    }
    private func dot(_ h: HighlightColor) -> some View {
        Button { pick(h.id) } label: {
            Circle().fill(h.swatch).overlay(Circle().strokeBorder(.black.opacity(0.14), lineWidth: 1)).frame(width: 29, height: 29)
                .overlay { if current == h.id { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.black.opacity(0.65)) } }
                .frame(height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(current == h.id ? "Take off \(h.name)" : h.name)
    }
    private var more: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 4) {
            ForEach(Highlights.all) { dot($0) }
            Button { pick("") } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.muted).frame(width: 29, height: 29).background(Circle().fill(p.ink.opacity(0.07))).frame(height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!anyColor).opacity(anyColor ? 1 : 0.35).accessibilityLabel("No highlight")
        }
    }
    private func pick(_ id: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if id.isEmpty || id == current { color("") } else {
            color(id)
            let r = recent.split(separator: " ").map(String.init)
            if !r.contains(id) { recent = ([id] + r).prefix(3).joined(separator: " ") }
        }
        close()
    }
}

/// One of the squares in the panel: a picture over a word.
struct PickTile: View {
    @Environment(\.palette) private var p
    let name: String, icon: String
    static func back(_ p: Palette) -> some View { RoundedRectangle(cornerRadius: 13, style: .continuous).fill(p.ink.opacity(p.dark ? 0.1 : 0.07)) }
    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 16, weight: .medium)).frame(height: 19)
            Text(name).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize()
        }
        .foregroundStyle(p.ink).padding(.horizontal, 8).frame(minWidth: 52).frame(height: 54).background(Self.back(p)).contentShape(Rectangle())
    }
}

/// A finger going up or down. Sideways is left to the row of buttons, and a swipe never presses the button it began on.
struct UpDown: UIGestureRecognizerRepresentable {
    let moved: (CGFloat, Bool) -> Void
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { guard let g = g as? UIPanGestureRecognizer else { return true }; let v = g.velocity(in: nil); return abs(v.y) > abs(v.x) }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer { let g = UIPanGestureRecognizer(); g.delegate = context.coordinator; return g }
    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        let y = g.translation(in: nil).y
        switch g.state { case .changed: moved(y, false); case .ended: moved(y, true); case .cancelled, .failed: moved(0, true); default: break }
    }
}

/// For picked verses.
struct HighlightBar: View {
    @Environment(AppModel.self) private var m
    let verses: [Int]; let close: () -> Void
    let more: (Int) -> Void, note: (Int) -> Void, image: (String, String) -> Void, listen: (Int) -> Void, copied: () -> Void, stopped: (Sched, Int) -> Void
    var body: some View {
        let plans = m.plansHere(m.book, m.chapter), last = verses.last ?? 1
        let b = m.book, c = m.chapter
        let colors = Set(verses.map { m.mark(b, c, $0)?.color ?? "" })
        let saved = verses.allSatisfy { m.isBookmarked(b, c + 1, $0) }
        let noted = verses.first { !(m.mark(b, c, $0)?.note ?? "").isEmpty }
        PickPanel(current: colors.count == 1 ? colors.first! : "", anyColor: colors.contains { !$0.isEmpty },
                  color: { id in for v in verses { m.setMark(b, c + 1, v, color: id) } },
                  hint: Mac.on ? "More" : "Swipe up for more", up: { if let v = verses.first { more(v) } }, close: close) {
            // the last verse you read, for a reading schedule
            if plans.count == 1 || plans.first.map({ $0.id == m.planOn }) == true { Button { stopped(plans[0], last) } label: { PickTile(name: "Stopped here", icon: "flag") } }
            else if !plans.isEmpty { Menu { ForEach(plans) { s in Button(s.called) { stopped(s, last) } } } label: { PickTile(name: "Stopped here", icon: "flag") } }
            Button { for v in verses where m.isBookmarked(b, c + 1, v) == saved { m.toggleBookmark(b, c + 1, v) }; UIImpactFeedbackGenerator(style: .light).impactOccurred() } label: { PickTile(name: saved ? "Saved" : "Save", icon: saved ? "bookmark.fill" : "bookmark") }
            Button { if let v = noted ?? verses.first { note(v) } } label: { PickTile(name: noted == nil ? "Note" : "My note", icon: "note.text") }
            Button { passage.copy(); copied() } label: { PickTile(name: "Copy", icon: "square.on.square") }
            ShareLink(item: passage.plain) { PickTile(name: "Share", icon: "square.and.arrow.up") }
            Button { image(words, "\(HighlightBar.ref(b, c, verses)) \(m.ver.abbr)") } label: { PickTile(name: "Image", icon: "photo") }
            Button { if let v = verses.first { listen(v) } } label: { PickTile(name: "Listen", icon: "headphones") }
        }
        .buttonStyle(.plain)
    }
    private var words: String { verses.map { VerseText.plain(Bible.verse(m.version, m.book, m.chapter, $0)) }.joined(separator: " ") }
    private var passage: Quote {
        let words = verses.flatMap { v in (verses.count > 1 ? [(text: "\(v)", color: "")] : []) + m.coloredWords(v) }
        return Quote(ref: "\(HighlightBar.ref(m.book, m.chapter, verses)) (\(m.ver.abbr))", words: words)
    }
    /// "John 3:16–18, 20"
    static func ref(_ b: Int, _ c: Int, _ vs: [Int]) -> String {
        var parts: [String] = [], i = 0
        while i < vs.count { var j = i; while j + 1 < vs.count, vs[j + 1] == vs[j] + 1 { j += 1 }; parts.append(i == j ? "\(vs[i])" : "\(vs[i])–\(vs[j])"); i = j + 1 }
        return "\(Bible.names[b]) \(c + 1):" + parts.joined(separator: ", ")
    }
}

/// For picked words.
struct WordBar: View {
    @Environment(AppModel.self) private var m
    let sel: WordSel; let close: () -> Void, copied: () -> Void
    var body: some View {
        let colors = Set(m.picked(sel).flatMap { x -> [String] in
            let t = VerseText.shown(Bible.verse(m.version, m.book, m.chapter, x.v)), cols = VerseText.wordColors(t, VerseText.words(t), m.mark(m.book, m.chapter, x.v)?.words ?? [])
            return x.idx.map { (cols[safe: $0] ?? nil) ?? "" }
        })
        let q = Quote(ref: "\(HighlightBar.ref(m.book, m.chapter, Array(sel.a.v...sel.b.v))) (\(m.ver.abbr))", words: m.pickedWords(sel))
        PickPanel(current: colors.count == 1 ? colors.first! : "", anyColor: colors.contains { !$0.isEmpty }, color: { m.colorPicked(sel, $0) },
                  hint: "Drag the handles to take in more words", close: close) {
            Button { q.copy(); copied() } label: { PickTile(name: "Copy", icon: "square.on.square") }
            ShareLink(item: q.plain) { PickTile(name: "Share", icon: "square.and.arrow.up") }
            Button(action: close) { PickTile(name: "Done", icon: "checkmark.circle") }
        }
        .buttonStyle(.plain)
    }
}

/// Just the note, ready to type.
struct NoteSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let b: Int, c: Int, verse: Int
    @State private var note = ""
    @State private var wait: Task<Void, Never>?
    @FocusState private var typing: Bool
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(VerseText.plain(Bible.verse(m.version, b, c, verse))).font(Fonts.font(m.font, 15)).foregroundStyle(p.muted).lineSpacing(3).lineLimit(4)
                TextEditor(text: $note).font(.system(size: 17)).scrollContentBackground(.hidden).focused($typing)
                    .padding(8).pane(p, RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onChange(of: note) { wait?.cancel(); wait = Task { try? await Task.sleep(for: .milliseconds(600)); if !Task.isCancelled { save() } } }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(GlassBack())
            .navigationTitle(Bible.ref(b, c, verse)).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(p.accent)
        .onAppear { note = m.mark(b, c, verse)?.note ?? "" }
        .task { try? await Task.sleep(for: .milliseconds(450)); typing = true }       // it has to be on screen first
        .onDisappear { wait?.cancel(); save() }
    }
    private func save() { if note != m.mark(b, c, verse)?.note ?? "" { m.setMark(b, c + 1, verse, note: note) } }
}
