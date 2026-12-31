// For the Mac version (and an iPad with a keyboard): menus with keyboard shortcuts, and finding your iCloud folders by itself.

import SwiftUI

/// What a menu asks the Bible page to do.
enum MenuAsk: String { case search, books, versions, settings, next, back, listen, marks, bookmarks, history, plans, god, calm }

struct Keys: Commands {
    let m: AppModel
    var body: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandMenu("Bible") {
            ask("Search", .search, "f")
            ask("Go to Book and Chapter", .books, "g")
            ask("Version", .versions, "e")
            Divider()
            ask("Next Chapter", .next, "]")
            ask("Previous Chapter", .back, "[")
            Divider()
            ask("Listen", .listen, "l")
            Button("Reading Schedules") { m.tab = .bible; m.ask = .plans }
            ask("Calm Reading", .calm, "d")
            Button("Auto-scroll") { m.tab = .bible; m.autoStart = true }.keyboardShortcut("r")
            Divider()
            Button("Bigger Text") { m.fontSize = min(34, m.fontSize + 1) }.keyboardShortcut("=")
            Button("Smaller Text") { m.fontSize = max(14, m.fontSize - 1) }.keyboardShortcut("-")
            ask("Reading Settings", .settings, "t")
        }
        CommandGroup(replacing: .sidebar) { Button(m.sideOff ? "Show Sidebar" : "Hide Sidebar") { withAnimation(.snappy) { m.sideOff.toggle() } }.keyboardShortcut("s", modifiers: [.command, .control]) }
        CommandMenu("Go") {
            ForEach(Array(AppTab.allCases.enumerated()), id: \.offset) { i, t in Button(t.name) { m.tab = t }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)"))) }
        }
    }
    private func ask(_ name: String, _ a: MenuAsk, _ key: KeyEquivalent) -> some View { Button(name) { m.tab = .bible; m.ask = a }.keyboardShortcut(key) }
}

extension AppModel {
    /// On the Mac the app can look in iCloud Drive itself, so the first time it opens it uses the folder your iPhone shares
    /// (the one holding "My Bible.json") and your Authors folder. Turning either off later is remembered.
    @MainActor func macFolders() {
        #if targetEnvironment(macCatalyst)
        guard !UserDefaults.standard.bool(forKey: "macLooked") else { return }
        let drive = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs"), fm = FileManager.default
        guard let l = try? fm.contentsOfDirectory(at: drive, includingPropertiesForKeys: nil) else { return }
        if !cloudOn, let f = l.first(where: { d in [Self.cloudFile, ".\(Self.cloudFile).icloud"].contains { fm.fileExists(atPath: d.appendingPathComponent($0).path) } }) { setCloudFolder(f) }
        if !Shelf.shared.hasFolder, let f = l.first(where: { $0.lastPathComponent == "Authors" }) { Shelf.shared.setFolder(f) }
        UserDefaults.standard.set(true, forKey: "macLooked")
        #endif
    }
}
