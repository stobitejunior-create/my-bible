// My Bible for iPhone and iPad, written in Swift (SwiftUI). The same Bibles, Strong's dictionary and cross
// references as the Mac app, and the same Stobite account for Sync.

import SwiftUI

@main
struct MyBibleApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup { Root().environment(model) }
            .onChange(of: phase) { _, p in if p == .active { Task { await model.syncNow(); await model.cloudSync() } } else if p == .background { Task { await model.cloudSync() } } }
    }
}

struct Root: View {
    @Environment(AppModel.self) private var m
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let p = Palette.of(m.theme, scheme)
        ReaderView()
            .environment(\.palette, p)
            .preferredColorScheme(m.theme == "auto" ? nil : (p.dark ? .dark : .light))
            .tint(p.accent)
            .task { _ = Bible.text(m.version) }   // warm up the current version
            .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)); await m.syncNow(); await m.cloudSync() } }   // other devices' changes
    }
}
