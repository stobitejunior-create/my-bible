// A chapter's verses, worked out once and kept, so swiping, scrolling and picking verses only have to draw them. The
// chapters on either side are made ready ahead of time.

import SwiftUI

final class PageVerse {
    let i: Int, raw: String, title: String?, body: AttributedString, count: Int
    let text: Text       // the body, with each word tagged
    init(_ i: Int, _ raw: String, _ st: VerseText.Style, words: Bool) {
        self.i = i; self.raw = raw; title = raw.contains("[[") ? VerseText.title(raw) : nil; body = VerseText.body(raw, st)
        count = words ? VerseText.words(String(body.characters)).count : 0
        text = words ? VerseText.wordText(body, verse: i + 1) : Text(body)
        var b = st; b.strongs = false; bareStyle = b
    }
    private let bareStyle: VerseText.Style
    /// Without the Strong's underlines, for when the verse is picked and has dots of its own.
    private(set) lazy var bare: Text = VerseText.wordText(VerseText.body(raw, bareStyle), verse: i + 1)
}

enum Pages {
    private struct Key: Hashable { let v: String, b: Int, c: Int, st: VerseText.Style, words: Bool }
    private static var kept: [(key: Key, page: [PageVerse])] = []       // the last used is last
    private static let lock = NSLock()
    static func get(_ v: String, _ b: Int, _ c: Int, _ st: VerseText.Style, words: Bool = true) -> [PageVerse] {
        let k = Key(v: v, b: b, c: c, st: st, words: words)
        func find() -> [PageVerse]? { lock.withLock { kept.firstIndex { $0.key == k }.map { i in let x = kept.remove(at: i); kept.append(x); return x.page } } }
        if let p = find() { return p }
        let p = Bible.chapter(v, b, c).enumerated().map { PageVerse($0.offset, $0.element, st, words: words) }
        return lock.withLock {
            if let had = kept.first(where: { $0.key == k }) { return had.page }      // made twice at once: keep the first
            kept.append((k, p)); if kept.count > 12 { kept.removeFirst() }
            return p
        }
    }
}

/// How far a sideways swipe has pulled the page. On its own, so only the page's position follows the finger.
@Observable final class Pull { var x: CGFloat = 0 }
struct Pulled: ViewModifier { let pull: Pull; func body(content: Content) -> some View { content.offset(x: pull.x) } }
