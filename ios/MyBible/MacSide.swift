// What makes it a Mac app: a sidebar instead of the bar at the bottom, a plain window, and keys that work wherever you are
// (arrows, space, page up and down, Escape). The keys also work on an iPad with a keyboard.

import SwiftUI
import UIKit

enum Mac {
    #if targetEnvironment(macCatalyst)
    static let on = true
    #else
    static let on = false
    #endif
    /// No title text in the window, and never too small for the sidebar.
    @MainActor static func window() {
        #if targetEnvironment(macCatalyst)
        for case let s as UIWindowScene in UIApplication.shared.connectedScenes {
            s.titlebar?.titleVisibility = .hidden; s.titlebar?.separatorStyle = .none; s.titlebar?.toolbar = nil
            s.sizeRestrictions?.minimumSize = CGSize(width: 1000, height: 680)
        }
        #endif
    }
    /// An iPad app on a Mac is drawn at 77%, a little small for reading. There is no public setting for it, so this steps in
    /// where the window is told its size. Called before there is a window; does nothing if a later macOS works differently.
    static func bigger() {
        #if targetEnvironment(macCatalyst)
        typealias Set = @convention(c) (AnyObject, Selector, Double) -> Void
        for (name, set) in [("UINSSceneContainerView", "setSceneToSceneViewScaleForLayout:"), ("UINSSceneView", "setFixedSceneToSceneViewScaleFactor:")] {
            let sel = NSSelectorFromString(set)
            guard let k = NSClassFromString(name), let m = class_getInstanceMethod(k, sel), method_getTypeEncoding(m).map({ String(cString: $0).hasSuffix("d16") }) == true else { continue }
            let real = unsafeBitCast(method_getImplementation(m), to: Set.self)
            let mine: @convention(block) (AnyObject, Double) -> Void = { v, x in real(v, sel, abs(x - 0.77) < 0.001 ? 0.86 : x) }
            method_setImplementation(m, imp_implementationWithBlock(mine))
        }
        #endif
    }
    /// How wide the words go, in the Bible and in books ("readWidth").
    static let readWidth = on ? 1360.0 : 680.0
}

// MARK: the sidebar
struct MacSide: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @AppStorage("libTab") private var lib = "reading"
    var body: some View {
        VStack(spacing: 0) {
            search.padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    row("Today", "sun.max", m.tab == .today) { m.tab = .today }
                    row("Read", "book", m.tab == .bible, "\(Bible.names[m.book]) \(m.chapter + 1)") { m.tab = .bible; m.bibleTapped() }
                    row("Calm reading", "leaf", false) { ask(.calm) }
                    row("Schedules", "calendar", false, count(m.plans.filter { !$0.done }.count)) { ask(.plans) }
                    row("Highlights", "highlighter", false, count(m.marks.count)) { ask(.marks) }
                    row("Bookmarks", "bookmark", false, count(m.bookmarks.count)) { ask(.bookmarks) }
                    row("History", "clock", false) { ask(.history) }
                    row("Shuffle", "shuffle", m.tab == .shuffle) { m.tab = .shuffle }
                    head("Library")
                    ForEach([("Reading", "bookmark.square", "reading"), ("Books", "books.vertical", "books"), ("Authors", "person.crop.circle", "authors")], id: \.2) { x in
                        row(x.0, x.1, m.tab == .library && m.libList.isEmpty && lib == x.2) { lib = x.2; m.tab = .library; m.libHome += 1 }
                    }
                    head("Collections")
                    ForEach([BookList.ready[0]] + m.lists.own) { l in row(l.name, l.icon, m.tab == .library && m.libList == l.id) { m.tab = .library; m.libAsk = l.id } }
                    row("All collections", "square.stack.3d.up", false) { m.tab = .library; m.libAsk = "all" }
                    head("Shepherding")
                    ForEach([("Dashboard", "square.grid.2x2", "dash"), ("People", "person.2", "people"), ("Log", "checklist", "church")], id: \.2) { x in
                        row(x.0, x.1, m.tab == .shepherd && m.shepPart == x.2) { m.openShepherd(x.2) }
                    }
                }.padding(.horizontal, 12).padding(.bottom, 16)
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
            if m.cloudTrouble != nil { row("iCloud needs a look", "exclamationmark.icloud", false) { m.tab = .today }.padding(.horizontal, 12) }
            row("Settings", "gearshape", false) { ask(.settings) }.padding(.horizontal, 12).padding(.vertical, 12)
        }
        .background { p.side.ignoresSafeArea() }
        .overlay(alignment: .trailing) { Rectangle().fill(p.line).frame(width: 1).ignoresSafeArea() }
    }
    private func ask(_ a: MenuAsk) { m.tab = .bible; m.ask = a }
    private func count(_ n: Int) -> String { n > 0 ? "\(n)" : "" }
    private var search: some View {
        Button { ask(.search) } label: {
            HStack(spacing: 8) { Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)); Text("Search").font(.system(size: 15)); Spacer(minLength: 0) }
                .foregroundStyle(p.muted).padding(.horizontal, 11).frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.ink.opacity(0.06))).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func head(_ t: String) -> some View { Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(p.muted).padding(.leading, 11).padding(.top, 22).padding(.bottom, 5).accessibilityAddTraits(.isHeader) }
    private func row(_ t: String, _ icon: String, _ on: Bool, _ side: String = "", _ go: @escaping () -> Void) -> some View { SideRow(name: t, icon: icon, on: on, side: side, go: go) }
}
/// An icon and a name. The one you are on has a soft back, and its icon is filled in.
private struct SideRow: View {
    @Environment(\.palette) private var p
    let name: String, icon: String, on: Bool, side: String, go: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: go) {
            HStack(spacing: 11) {
                Image(systemName: icon).symbolVariant(on ? .fill : .none).font(.system(size: 17)).foregroundStyle(on ? p.accent : p.ink.opacity(0.7)).frame(width: 24)
                Text(name).font(.system(size: 16, weight: on ? .semibold : .regular)).foregroundStyle(p.ink).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 0)
                if !side.isEmpty { Text(side).font(.system(size: 13)).monospacedDigit().foregroundStyle(p.muted).lineLimit(1) }
            }
            .padding(.horizontal, 11).frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.ink.opacity(on ? 0.085 : over ? 0.045 : 0))).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { over = $0 }.accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: keys
enum Key { case left, right, up, down, space, spaceBack, pageUp, pageDown, home, end, esc }

/// Takes plain keys before anything else on the page can, and gives them to whatever is in front. Typing is left alone.
@MainActor final class KeyHub {
    static let shared = KeyHub()
    private var list: [(id: UUID, act: (Key) -> Bool)] = []
    private var held: CADisplayLink?, heldKey: UIKeyboardHIDUsage?, pager: Pager?, dir = 0.0, since = 0.0
    private static var ready = false
    func add(_ id: UUID, _ act: @escaping (Key) -> Bool) {
        if !Self.ready, let a = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.sendEvent(_:))), let b = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.bibleSend(_:))) { method_exchangeImplementations(a, b); Self.ready = true }
        if let i = list.firstIndex(where: { $0.id == id }) { list[i].act = act } else { list.append((id, act)) }
    }
    func remove(_ id: UUID) { list.removeAll { $0.id == id } }
    /// True when the key was used.
    func take(_ e: UIPressesEvent, _ w: UIWindow) -> Bool {
        var used = false
        for x in e.allPresses {
            guard let k = x.key else { continue }
            if x.phase == .ended || x.phase == .cancelled { if k.keyCode == heldKey { let_go(); used = true }; continue }
            guard x.phase == .began, k.modifierFlags.isDisjoint(with: [.command, .control, .alternate]), !typing(w), let key = Self.key(k) else { continue }
            for l in list.reversed() where l.act(key) { used = true; if key == .up || key == .down { heldKey = k.keyCode } else { heldKey = nil }; break }
        }
        return used
    }
    private static func key(_ k: UIKey) -> Key? {
        switch k.keyCode {
        case .keyboardLeftArrow: .left; case .keyboardRightArrow: .right; case .keyboardUpArrow: .up; case .keyboardDownArrow: .down
        case .keyboardSpacebar: k.modifierFlags.contains(.shift) ? .spaceBack : .space
        case .keyboardPageUp: .pageUp; case .keyboardPageDown: .pageDown; case .keyboardHome: .home; case .keyboardEnd: .end; case .keyboardEscape: .esc
        default: nil }
    }
    private func typing(_ w: UIWindow) -> Bool {
        func first(_ v: UIView) -> UIView? { if v.isFirstResponder { return v }; for s in v.subviews { if let f = first(s) { return f } }; return nil }
        return first(w).map { $0 is UITextField || $0 is UITextView } ?? false
    }
    /// Up or down: a small step, then smooth scrolling for as long as the key is held.
    func glide(_ p: Pager, _ d: Double) {
        let_go(); pager = p; dir = d; since = CACurrentMediaTime(); p.by(d * 90)
        let l = CADisplayLink(target: self, selector: #selector(step)); l.add(to: .main, forMode: .common); held = l
    }
    @objc private func step(_ l: CADisplayLink) {
        guard let s = pager?.view, heldKey != nil || l.timestamp - since < 0.3 else { let_go(); return }
        if l.timestamp - since > 0.3 { s.contentOffset.y = min(Pager.end(s), max(Pager.top(s), s.contentOffset.y + dir * 900 * min(0.05, l.targetTimestamp - l.timestamp))) }
    }
    private func let_go() { held?.invalidate(); held = nil; heldKey = nil; pager = nil }
}
extension UIWindow { @objc func bibleSend(_ e: UIEvent) { if let k = e as? UIPressesEvent, KeyHub.shared.take(k, self) { return }; bibleSend(e) } }       // swapped with sendEvent

/// The page that scrolls, moved by keys.
@MainActor final class Pager {
    weak var view: UIScrollView?
    static func top(_ s: UIScrollView) -> CGFloat { -s.adjustedContentInset.top }
    static func end(_ s: UIScrollView) -> CGFloat { max(top(s), s.contentSize.height + s.adjustedContentInset.bottom - s.bounds.height) }
    func by(_ d: Double) { if let s = view { go(s.contentOffset.y + d) } }
    func go(_ y: Double) { if let s = view { s.setContentOffset(CGPoint(x: s.contentOffset.x, y: min(Self.end(s), max(Self.top(s), y))), animated: true) } }
    /// A screenful on or back, keeping a couple of lines. False when it is already at that end.
    func page(_ d: Double) -> Bool {
        guard let s = view else { return false }
        if d > 0 ? s.contentOffset.y >= Self.end(s) - 2 : s.contentOffset.y <= Self.top(s) + 2 { return false }
        by(d * (s.bounds.height - s.adjustedContentInset.top - s.adjustedContentInset.bottom) * 0.86); return true
    }
    /// The keys that only scroll.
    func scroll(_ k: Key) -> Bool {
        guard let s = view else { return false }
        switch k {
        case .up: KeyHub.shared.glide(self, -1); case .down: KeyHub.shared.glide(self, 1)
        case .home: go(Self.top(s)); case .end: go(Self.end(s))
        default: return false }
        return true
    }
}
struct Keyed: ViewModifier {
    let act: (Key) -> Bool
    @State private var id = UUID()
    func body(content: Content) -> some View { content.onAppear { KeyHub.shared.add(id, act) }.onDisappear { KeyHub.shared.remove(id) } }
}
extension View {
    /// Give this page the keys while it is on screen; return false to pass one on to the page behind.
    func keys(_ act: @escaping (Key) -> Bool) -> some View { modifier(Keyed(act: act)) }
}
