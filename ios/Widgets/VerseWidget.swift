// A verse that shuffles by itself, like the full-screen verses, with a button for another one.

import WidgetKit
import SwiftUI
import AppIntents

struct ShuffleIntent: AppIntent {
    static let title: LocalizedStringResource = "Another verse"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { Shared.skips += 1; return .result() }
}
enum VerseFrom: String, AppEnum {
    case loved, any, marks, chapter, book
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Verses"
    static let caseDisplayRepresentations: [VerseFrom: DisplayRepresentation] = [.loved: "Well-loved verses", .any: "Anywhere in the Bible", .marks: "My highlights", .chapter: "The chapter I’m reading", .book: "The book I’m reading"]
}
enum VerseEvery: Int, AppEnum {
    case m5 = 5, m15 = 15, m30 = 30, h1 = 60, h3 = 180, h6 = 360, day = 1440
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "How often"
    static let caseDisplayRepresentations: [VerseEvery: DisplayRepresentation] = [.m5: "Every 5 minutes", .m15: "Every 15 minutes", .m30: "Every 30 minutes", .h1: "Every hour", .h3: "Every 3 hours", .h6: "Every 6 hours", .day: "Every day"]
}
enum VerseBack: Int, AppEnum {
    case plain = -2, changing = -1, dawn, night, sea, olive, paper, ink, sky, rose        // from 0, the same order as Backs.all
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Background"
    static let caseDisplayRepresentations: [VerseBack: DisplayRepresentation] = [.plain: "Plain", .changing: "Changing", .dawn: "Dawn", .night: "Night", .sea: "Sea", .olive: "Olive", .paper: "Paper", .ink: "Ink", .sky: "Sky", .rose: "Rose"]
}
struct VerseSettings: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Shuffled verses"
    static let description = IntentDescription("Verses that change by themselves.")
    @Parameter(title: "Verses", default: .loved) var from: VerseFrom
    @Parameter(title: "New verse", default: .m30) var every: VerseEvery
    @Parameter(title: "Background", default: .changing) var back: VerseBack
    init() {}
}

struct VerseEntry: TimelineEntry {
    let date: Date; var verse: Shared.Verse?, ver = "KJV", font = "newyork", back = 0       // back -1 = plain
    static let john = Shared.Verse(b: 42, c: 2, v: 16, t: "For God so loved the world, that he gave his only begotten Son, that whosoever believeth in him should not perish, but have everlasting life.", r: "John 3:16")
    static let psalm = Shared.Verse(b: 18, c: 22, v: 1, t: "The LORD is my shepherd; I shall not want.", r: "Psalms 23:1")
}
struct VerseTimes: AppIntentTimelineProvider {
    /// The longest verse that still reads well at each size.
    static func room(_ f: WidgetFamily) -> Int { switch f { case .accessoryRectangular: 75; case .systemSmall: 135; case .systemMedium: 240; default: 600 } }
    static func fit(_ l: [Shared.Verse], _ n: Int) -> [Shared.Verse] { let s = l.filter { $0.t.count <= n }; return s.isEmpty ? Array(l.sorted { $0.t.count < $1.t.count }.prefix(5)) : s }
    /// Which turn it is: goes up by one each time a new verse is due (from midnight, your time).
    static func turn(_ d: Date, _ every: Int) -> Int { Int((d.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: d))) / Double(every * 60)) }

    func placeholder(in c: Context) -> VerseEntry { VerseEntry(date: Date(), verse: Self.room(c.family) < 140 ? VerseEntry.psalm : VerseEntry.john) }
    func snapshot(for s: VerseSettings, in c: Context) async -> VerseEntry { entries(s, c.family, Date(), 1)[0] }
    func timeline(for s: VerseSettings, in c: Context) async -> Timeline<VerseEntry> { Timeline(entries: entries(s, c.family, Date(), s.every == .day ? 7 : 60), policy: .atEnd) }
    func entries(_ s: VerseSettings, _ f: WidgetFamily, _ now: Date, _ count: Int) -> [VerseEntry] {
        let p = Shared.pool(s.from.rawValue) ?? (s.from == .marks ? Shared.Pool(ver: "") : Shared.Pool(ver: "KJV", verses: [VerseEntry.psalm, VerseEntry.john])), l = Self.fit(p.verses, Self.room(f))
        let every = Double(s.every.rawValue * 60), t0 = Self.turn(now, s.every.rawValue), skips = Shared.skips, off = Double(TimeZone.current.secondsFromGMT(for: now))
        return (0..<count).map { i in
            let n = t0 + i + skips
            return VerseEntry(date: i == 0 ? now : Date(timeIntervalSince1970: Double(t0 + i) * every - off), verse: Deal.at(l, n), ver: p.ver, font: p.font, back: s.back == .plain ? -1 : s.back == .changing ? n % Backs.all.count : s.back.rawValue)
        }
    }
}

struct VerseView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    let e: VerseEntry
    private var ink: Color { e.back < 0 || mode != .fullColor ? .primary : Backs.all[e.back].ink }
    private var size: CGFloat {
        let n = e.verse?.t.count ?? 0
        switch family {
        case .systemSmall: return n > 105 ? 12.5 : n > 75 ? 14 : n > 45 ? 16 : 19
        case .systemMedium: return n > 180 ? 14 : n > 120 ? 16 : n > 70 ? 18.5 : 22
        default: return n > 420 ? 16 : n > 280 ? 19 : n > 160 ? 22 : 27
        }
    }
    var body: some View {
        if family == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 1) {
                if let v = e.verse { Text(v.t).font(.system(size: 13, design: .serif)).lineLimit(3).minimumScaleFactor(0.75); Text(v.r).font(.system(size: 11.5, weight: .semibold)).widgetAccentable().lineLimit(1) }
                else { Text("No highlights yet").font(.headline) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        } else if let v = e.verse {
            VStack(spacing: 6) {
                Text("“\(v.t)”").font(Fonts.font(e.font, size)).multilineTextAlignment(.center).lineSpacing(size * 0.18).minimumScaleFactor(0.6)
                    .shadow(color: .black.opacity(e.back >= 0 && ink == .white ? 0.22 : 0), radius: 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).id(v.r).transition(.opacity)
                HStack(spacing: 6) {
                    if family != .systemSmall { Color.clear.frame(width: 30, height: 1) }        // keeps the name in the middle
                    Text(family == .systemSmall || e.ver.isEmpty ? v.r : "\(v.r)  ·  \(e.ver)").font(.system(size: family == .systemSmall ? 11.5 : 12.5, weight: .semibold)).opacity(0.85).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: family == .systemSmall ? .leading : .center)
                    Button(intent: ShuffleIntent()) { Image(systemName: "shuffle").font(.system(size: 12, weight: .bold)).frame(width: 30, height: 30).background(Circle().fill(ink.opacity(0.16))).contentShape(Circle()) }
                        .buttonStyle(.plain).accessibilityLabel("Another verse")
                }
            }.foregroundStyle(ink)
        } else { Text("Highlight some verses and they show here.").font(.system(size: 14)).multilineTextAlignment(.center).foregroundStyle(ink).frame(maxWidth: .infinity, maxHeight: .infinity) }
    }
}
struct VerseBackground: View {
    let e: VerseEntry
    var body: some View { if e.back < 0 { Back() } else { LinearGradient(colors: Backs.all[e.back].colors, startPoint: .topLeading, endPoint: .bottomTrailing) } }
}
struct VerseWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "verse", intent: VerseSettings.self, provider: VerseTimes()) { e in
            VerseView(e: e).widgetURL(URL(string: e.verse.map { "mybible://verse/\($0.b)/\($0.c)/\($0.v)" } ?? "mybible://bible")).containerBackground(for: .widget) { VerseBackground(e: e) }
        }
        .configurationDisplayName("Shuffled verses").description("Verses that change by themselves. Tap the arrows for another one.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge, .accessoryRectangular])
    }
}
