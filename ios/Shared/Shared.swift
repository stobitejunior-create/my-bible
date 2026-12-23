// What the app and its widgets share, through a folder both can open (an App Group): the app writes a small list of who is due,
// and a widget writes a little file for each thing you tick, which the app takes in the next time it runs.

import SwiftUI

enum Shared {
    #if targetEnvironment(macCatalyst)
    static let group = "G73K6G7TQ6.stobitephotography.MyBible"       // a Mac wants the team first (Mac.entitlements)
    #else
    static let group = "group.stobitephotography.MyBible"
    #endif
    static var dir: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }

    struct Item: Codable, Identifiable, Hashable { var id: String, pid: String, name: String, first: String, duty: String, due: Double, rgb: [Double] }
    struct List: Codable { var items: [Item] = [], day = 0.0, done: [String: Int] = [:] }      // done = ticked on `day`, by duty
    struct Ticked: Codable { var id: String, pid: String, duty: String, at: Double }

    static func read() -> List { dir.flatMap { try? Data(contentsOf: $0.appendingPathComponent("due.json")) }.flatMap { try? JSONDecoder().decode(List.self, from: $0) } ?? List() }
    static func write(_ l: List) { if let dir, let d = try? JSONEncoder().encode(l) { try? d.write(to: dir.appendingPathComponent("due.json"), options: .atomic) } }

    private static var ticks: URL? { dir.map { $0.appendingPathComponent("ticks") } }
    static func tick(_ id: String, _ pid: String, _ duty: String) {
        guard let ticks, let d = try? JSONEncoder().encode(Ticked(id: id, pid: pid, duty: duty, at: Date().timeIntervalSince1970 * 1000)) else { return }
        try? FileManager.default.createDirectory(at: ticks, withIntermediateDirectories: true)
        try? d.write(to: ticks.appendingPathComponent(id + ".json"), options: .atomic)
    }
    static func waiting() -> [(file: URL, tick: Ticked)] {
        guard let ticks else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(at: ticks, includingPropertiesForKeys: nil)) ?? []).compactMap { u in (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode(Ticked.self, from: $0) }.map { (u, $0) } }
    }
    static func face(_ pid: String) -> URL? { dir.map { $0.appendingPathComponent("face-" + pid + ".jpg") } }

    static func name(_ duty: String) -> String { switch duty { case "visit": "Visit"; case "pray": "Pray"; default: "Follow up" } }
    static func icon(_ duty: String) -> String { switch duty { case "visit": "house.fill"; case "pray": "heart.fill"; default: "phone.fill" } }
    static func color(_ duty: String, dark: Bool) -> Color {
        func h(_ x: UInt32) -> Color { Color(.sRGB, red: Double(x >> 16 & 255) / 255, green: Double(x >> 8 & 255) / 255, blue: Double(x & 255) / 255) }
        switch duty { case "visit": return h(dark ? 0x45cdbd : 0x0b8f83); case "pray": return h(dark ? 0xe48fdc : 0x9a4fd8); default: return h(dark ? 0x4da3ff : 0x0071e3) }
    }
}
