// What the verse and reading widgets show. The app writes it, in your version and font; a widget can't open the whole Bible itself.

import SwiftUI

extension Shared {
    struct Verse: Codable, Equatable { var b: Int, c: Int, v: Int, t: String, r: String }        // book and chapter from 0; the words; "John 3:16"
    struct Pool: Codable { var ver = "", font = "newyork", verses: [Verse] = [] }
    static let sources = ["loved", "any", "marks", "chapter", "book"]       // the same names as the full-screen verses use
    static func pool(_ s: String) -> Pool? { get("verses-\(s).json") }
    static func write(_ p: Pool, _ s: String) { set(p, "verses-\(s).json") }

    /// Something you are reading: a chapter of the Bible, or a book (with its cover).
    struct Reading: Codable, Equatable, Identifiable { var id: String, title: String, sub: String, link: String, pct: Double?, hue: Double, t: Double; var bible: Bool { pct == nil } }
    static func readings() -> [Reading] { get("reading.json") ?? [] }
    static func write(_ l: [Reading]) { set(l, "reading.json") }
    static func cover(_ id: String) -> URL? { dir.map { $0.appendingPathComponent("cover-" + id + ".jpg") } }

    private static func get<T: Decodable>(_ f: String) -> T? { dir.flatMap { try? Data(contentsOf: $0.appendingPathComponent(f)) }.flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private static func set<T: Encodable>(_ x: T, _ f: String) { if let dir, let d = try? JSONEncoder().encode(x) { try? d.write(to: dir.appendingPathComponent(f), options: .atomic) } }

    /// How many times you have pressed shuffle.
    static var skips: Int { get { UserDefaults(suiteName: group)?.integer(forKey: "skips") ?? 0 } set { UserDefaults(suiteName: group)?.set(newValue, forKey: "skips") } }
}

/// The same shuffle every time for the same number.
struct Seeded: RandomNumberGenerator {
    var s: UInt64
    init(_ n: Int) { s = UInt64(bitPattern: Int64(n)) &* 0x9e3779b97f4a7c15 &+ 0x1234567 }
    mutating func next() -> UInt64 { s &+= 0x9e3779b97f4a7c15; var z = s; z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9; z = (z ^ (z >> 27)) &* 0x94d049bb133111eb; return z ^ (z >> 31) }
}
enum Deal {
    /// The nth card of a shuffled pack; when the pack runs out it is shuffled again. So nothing comes twice until all have been.
    static func at<T>(_ l: [T], _ n: Int) -> T? {
        if l.isEmpty { return nil }
        var r = Seeded(n / l.count); return l[Array(l.indices).shuffled(using: &r)[n % l.count]]
    }
}
