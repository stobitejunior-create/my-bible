// The Bible text, Strong's dictionary and cross references, read from the files in Bibles/ (made by ios/make_data.py
// from the same data as the Mac app and phone site). Each version is [book][chapter][verse] strings with light markup:
//   word[G1234]  Strong's number for the words since the previous number     {…}  words of Jesus (red letters)
//   «…»          other words spoken by God                                    <em>…</em>  italics (added words)
//   [[…]]        a psalm title

import Foundation

enum Bible {
    static let names = ["Genesis","Exodus","Leviticus","Numbers","Deuteronomy","Joshua","Judges","Ruth","1 Samuel","2 Samuel","1 Kings","2 Kings","1 Chronicles","2 Chronicles","Ezra","Nehemiah","Esther","Job","Psalms","Proverbs","Ecclesiastes","Song of Solomon","Isaiah","Jeremiah","Lamentations","Ezekiel","Daniel","Hosea","Joel","Amos","Obadiah","Jonah","Micah","Nahum","Habakkuk","Zephaniah","Haggai","Zechariah","Malachi","Matthew","Mark","Luke","John","Acts","Romans","1 Corinthians","2 Corinthians","Galatians","Ephesians","Philippians","Colossians","1 Thessalonians","2 Thessalonians","1 Timothy","2 Timothy","Titus","Philemon","Hebrews","James","1 Peter","2 Peter","1 John","2 John","3 John","Jude","Revelation"]
    static let short = ["Gen","Exod","Lev","Num","Deut","Josh","Judg","Ruth","1 Sam","2 Sam","1 Kgs","2 Kgs","1 Chr","2 Chr","Ezra","Neh","Esth","Job","Ps","Prov","Eccl","Song","Isa","Jer","Lam","Ezek","Dan","Hos","Joel","Amos","Obad","Jonah","Mic","Nah","Hab","Zeph","Hag","Zech","Mal","Matt","Mark","Luke","John","Acts","Rom","1 Cor","2 Cor","Gal","Eph","Phil","Col","1 Thess","2 Thess","1 Tim","2 Tim","Titus","Phlm","Heb","Jas","1 Pet","2 Pet","1 John","2 John","3 John","Jude","Rev"]
    static func isNT(_ b: Int) -> Bool { b >= 39 }

    struct Version: Identifiable, Hashable { let id: String; let abbr: String; let name: String; let marked: Bool; let strongs: Bool }
    /// The five free versions built in, then your own copies (Imported/, made by ios/import_versions.mjs; never published).
    static let builtIn = [
        Version(id: "kjv", abbr: "KJV", name: "King James Version", marked: true, strongs: true),
        Version(id: "bsb", abbr: "BSB", name: "Berean Standard Bible", marked: true, strongs: true),
        Version(id: "web", abbr: "WEB", name: "World English Bible", marked: true, strongs: false),
        Version(id: "asv", abbr: "ASV", name: "American Standard Version", marked: false, strongs: false),
        Version(id: "blb", abbr: "BLB", name: "Berean Literal Bible", marked: false, strongs: false),
    ]
    static let imported: [Version] = {
        guard let u = Bundle.main.url(forResource: "versions", withExtension: "json"), let d = try? Data(contentsOf: u),
              let list = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return [] }
        return list.compactMap { x in
            guard let id = x["id"] as? String, let abbr = x["abbr"] as? String else { return nil }
            return Version(id: id, abbr: abbr, name: x["name"] as? String ?? abbr, marked: x["marked"] as? Bool ?? false, strongs: false)
        }.sorted { $0.abbr < $1.abbr }
    }()
    static let versions = builtIn + imported
    static func version(_ id: String) -> Version { versions.first { $0.id == id } ?? versions[0] }

    private static var cache: [String: [[[String]]]] = [:]
    private static let lock = NSLock()
    static func text(_ v: String) -> [[[String]]] {
        if let t = loaded(v) { return t }
        return reading.withLock {       // one at a time, but versions already read in never wait for it
            if let t = loaded(v) { return t }
            let t = (load(v) as? [[[String]]]) ?? []
            lock.withLock { cache[v] = t }; return t
        }
    }
    private static let reading = NSLock()
    static func loaded(_ v: String) -> [[[String]]]? { lock.withLock { cache[v] } }
    private static let counts = [50, 40, 27, 36, 34, 24, 21, 4, 31, 24, 22, 25, 29, 36, 10, 13, 10, 42, 150, 31, 12, 8, 66, 52, 5, 48, 12, 14, 3, 9, 1, 4, 7, 3, 3, 3, 2, 14, 4, 28, 16, 24, 21, 28, 16, 16, 13, 6, 6, 4, 4, 5, 3, 6, 4, 3, 1, 13, 5, 5, 3, 5, 1, 1, 1, 22]
    static func chapters(_ b: Int) -> Int { counts[safe: b] ?? 1 }
    static func chapter(_ v: String, _ b: Int, _ c: Int) -> [String] { text(v)[safe: b]?[safe: c] ?? [] }
    static func verse(_ v: String, _ b: Int, _ c: Int, _ n: Int) -> String { chapter(v, b, c)[safe: n - 1] ?? "" }

    /// Strong's dictionary: id → [original word, transliteration, pronunciation, definition, KJV renderings, origin]
    static let lexicon: [String: [String]] = (load("lex") as? [String: [String]]) ?? [:]
    /// Cross references: [book][chapter][verse] → "b.c.v b.c.v-v …" (1-based chapters and verses)
    static let xrefs: [[[String]]] = (load("xref") as? [[[String]]]) ?? []

    static func load(_ name: String) -> Any? { raw(name).flatMap { try? JSONSerialization.jsonObject(with: $0) } }
    static func raw(_ name: String) -> Data? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "json.z") ?? Bundle.main.url(forResource: name, withExtension: "json.z", subdirectory: "Bibles") ?? Bundle.main.url(forResource: name, withExtension: "json.z", subdirectory: "Imported"),
              let z = try? Data(contentsOf: u), let d = try? (z as NSData).decompressed(using: .zlib) as Data else { return nil }
        return d
    }

    // MARK: references
    static func ref(_ b: Int, _ c: Int, _ v: Int? = nil) -> String { "\(names[b]) \(c + 1)" + (v.map { ":\($0)" } ?? "") }

    /// "John 3:16", "jn 3", "1 cor 13:4", "ps 23" → (book, chapter index, verse)
    static func parse(_ q: String) -> (Int, Int, Int?)? {
        let s = q.lowercased().trimmingCharacters(in: .whitespaces)
        guard let m = s.range(of: #"^([1-3]?\s*[a-z][a-z .]*?)\s*(\d+)(?:\s*[:.]\s*(\d+))?$"#, options: .regularExpression) else { return nil }
        let part = String(s[m])
        let re = try! NSRegularExpression(pattern: #"^([1-3]?\s*[a-z][a-z .]*?)\s*(\d+)(?:\s*[:.]\s*(\d+))?$"#)
        guard let r = re.firstMatch(in: part, range: NSRange(part.startIndex..., in: part)) else { return nil }
        func g(_ i: Int) -> String? { Range(r.range(at: i), in: part).map { String(part[$0]) } }
        let name = (g(1) ?? "").replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ".", with: "")
        guard let b = book(name), let c = Int(g(2) ?? ""), c >= 1, c <= chapters(b) else { return nil }
        return (b, c - 1, g(3).flatMap { Int($0) })
    }
    static func book(_ key: String) -> Int? {
        guard !key.isEmpty else { return nil }
        let squash = { (s: String) in s.lowercased().replacingOccurrences(of: " ", with: "") }
        if let i = names.firstIndex(where: { squash($0) == key }) ?? short.firstIndex(where: { squash($0) == key }) { return i }
        let extra = ["gn": 0, "ex": 1, "lv": 2, "nm": 3, "dt": 4, "jdg": 6, "ps": 18, "psa": 18, "psalm": 18, "pr": 19, "prv": 19, "ecc": 20, "so": 21, "sos": 21,
                     "mt": 39, "mk": 40, "mr": 40, "lk": 41, "jn": 42, "jhn": 42, "rm": 44, "re": 65, "rv": 65, "jas": 58, "jm": 58, "phm": 56, "php": 49]
        if let i = extra[key] { return i }
        return names.firstIndex { squash($0).hasPrefix(key) }
    }
}

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }
