// Bible for iPhone, iPad and Mac, written in Swift (SwiftUI). The same Bibles, Strong's dictionary and cross
// references as the Mac app, and the same Stobite account for Sync.

import SwiftUI

@main
struct MyBibleApp: App {
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var phase
    init() {
        Mac.bigger()
        Notices.shared.start()
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in AppModel.shared.flush() }
    }
    var body: some Scene {
        WindowGroup { Root().environment(model).onOpenURL { model.openLink($0) }.handlesExternalEvents(preferring: ["*"], allowing: ["*"]).task {
            #if DEBUG && targetEnvironment(macCatalyst)
            if UserDefaults.standard.string(forKey: "makeCovers") != nil { return await CoverPack.make() }
            #endif
            Mac.window(); model.backUp(); model.newDay(); model.macFolders()
            if Mac.on, Shelf.shared.hasFolder { try? await Task.sleep(for: .seconds(8)); await Shelf.shared.scan(); await BookIndex.shared.refresh() } } }       // keep the words of new books ready to search
            .defaultSize(width: 1180, height: 820)
            .commands { Keys(m: model) }
            .onChange(of: phase) { was, p in if p == .active { model.backUp(); model.newDay(); model.takeTicks(); model.remind(); Task { await model.syncNow(); await model.cloudSync() } } else { model.flush(); if was == .active { model.leftAt = Date(); if Remind.read.on { Task { await model.setReading() } } }; if Mac.on, p == .inactive { model.share() }; if p == .background { Wake.ask(); model.share(); Task { await model.cloudSync() } } } }
        .backgroundTask(.appRefresh(Wake.id)) { await Wake.run() }
    }
}

struct Root: View {
    @Environment(AppModel.self) private var m
    @Environment(\.colorScheme) private var scheme
    @State private var opened: Set<AppTab> = [.bible]     // a tab is made the first time you open it, then kept as you left it
    var body: some View {
        let p = Palette.of(m.theme, scheme)
        HStack(spacing: 0) {
        if Mac.on && !m.sideOff && !(m.fullScreen && m.tab == .bible) { MacSide().frame(width: 264).zIndex(1).transition(.move(edge: .leading)) }
        ZStack {
            ReaderView().modifier(TabPage(on: m.tab == .bible))
            if opened.contains(.today) { TodayView().modifier(TabPage(on: m.tab == .today)) }
            if opened.contains(.library) { LibraryView().modifier(TabPage(on: m.tab == .library)) }
            if opened.contains(.shuffle) { ShuffleView().modifier(TabPage(on: m.tab == .shuffle)) }
            if opened.contains(.shepherd) { ShepherdView().modifier(TabPage(on: m.tab == .shepherd)) }
            if !Mac.on { VStack { Spacer(); if m.tab != .bible || !m.navHidden { NavBar().transition(.move(edge: .bottom).combined(with: .opacity)) } }
                .ignoresSafeArea(.keyboard) }
            VStack { Spacer(); if let u = m.undo { UndoBar(u: u).id(u.id).padding(.bottom, NavBar.room + 8).transition(.move(edge: .bottom).combined(with: .opacity)) } }.ignoresSafeArea(.keyboard)
        }
        }
            .onChange(of: m.tab, initial: true) { _, t in opened.insert(t) }
            .environment(\.palette, p)
            .preferredColorScheme(m.theme == "auto" ? nil : (p.dark ? .dark : .light))
            .tint(p.accent)
            .task(priority: .utility) {       // ready before they are asked for: the KJV and the Strong's dictionary
                try? await Task.sleep(for: .seconds(1.5))
                await Task.detached(priority: .utility) { _ = Bible.text("kjv"); _ = Bible.lexicon.count; _ = Bible.defs.count }.value
            }
            .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)); await m.syncNow(); await m.cloudSync(); if Mac.on { m.takeTicks(); m.share() } } }   // on a Mac the widgets are in view while the app is open; other devices' changes
    }
}

/// One tab's screen: kept in place but hidden and untouchable while another tab is up.
struct TabPage: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { content.opacity(on ? 1 : 0).allowsHitTesting(on).accessibilityHidden(!on) }
}

enum AppTab: String, CaseIterable {
    case today, bible, library, shuffle, shepherd
    var name: String { switch self { case .today: "Today"; case .bible: "Bible"; case .library: "Library"; case .shuffle: "Shuffle"; case .shepherd: "Shepherding" } }
    var icon: String { switch self { case .today: "sun.max"; case .bible: "book"; case .library: "books.vertical"; case .shuffle: "shuffle"; case .shepherd: "person.2" } }
}

/// The floating bar at the bottom. In the Bible it slides away while you read down, like the top bar.
extension AppModel {
    /// Double tap Bible in the bar: God's words only, or the whole chapter again.
    func bibleTapped() { if Date().timeIntervalSince(bibleTap) < 0.4 { bibleTap = .distantPast; ask = .god } else { bibleTap = Date() } }
}
struct NavBar: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Namespace private var ns
    static let room: CGFloat = Mac.on ? 12 : 72      // space to leave under a page so the bar doesn't cover its end
    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { t in
                let on = m.tab == t
                Button {
                    if !on { UISelectionFeedbackGenerator().selectionChanged() }
                    withAnimation(.snappy(duration: 0.25)) { m.tab = t }
                    if t == .bible { m.bibleTapped() } else { m.bibleTap = .distantPast }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.icon).symbolVariant(on && t != .shuffle ? .fill : .none).font(.system(size: 18, weight: on ? .semibold : .regular)).frame(height: 22)
                        Text(t.name).font(.system(size: 10.5, weight: on ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(p.ink)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background { if on { Capsule().fill(p.ink.opacity(p.dark ? 0.14 : 0.08)).matchedGeometryEffect(id: "on", in: ns) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(5).frame(maxWidth: 440)
        .glass(p, tint: p.card.opacity(0.25))
        .padding(.horizontal, 14).padding(.bottom, 4)
    }
}
extension View { func navRoom() -> some View { contentMargins(.bottom, NavBar.room + 12, for: .scrollContent) } }
