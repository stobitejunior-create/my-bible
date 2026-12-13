// The home screen and lock screen widgets for Shepherding: what is due today and who to pray for, with ticks you can tap.

import WidgetKit
import SwiftUI
import AppIntents

struct TickIntent: AppIntent {
    static let title: LocalizedStringResource = "Tick off"
    static let isDiscoverable = false
    @Parameter(title: "Item") var id: String
    @Parameter(title: "Person") var pid: String
    @Parameter(title: "What") var duty: String
    init() {}
    init(_ i: Shared.Item) { id = i.id; pid = i.pid; duty = i.duty }
    func perform() async throws -> some IntentResult { Shared.tick(id, pid, duty); return .result() }
}

/// What you choose when you edit the widget.
struct TodaySettings: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Shepherding"
    static let description = IntentDescription("Who to follow up, visit and pray for.")
    @Parameter(title: "Show upcoming", description: "Also list what is coming up on later days, not only today and past due.", default: false) var ahead: Bool
    init() {}
}

struct Entry: TimelineEntry {
    let date: Date; var list = Shared.List(); var ticked: [Shared.Ticked] = []
    var ahead = false             // list later days too
    /// What the list shows: due by today, or everything not yet ticked when showing upcoming ones.
    var shown: [Shared.Item] { ahead ? list.items.filter { i in !ticked.contains { $0.id == i.id } }.sorted { $0.due < $1.due } : due }
    /// The day in plain words: Today, Yesterday, 3 days ago, Tomorrow, Fri, 22 Dec.
    func day(_ i: Shared.Item) -> String {
        let c = Calendar.current, d = c.startOfDay(for: Date(timeIntervalSince1970: i.due / 1000)), n = c.dateComponents([.day], from: today, to: d).day ?? 0
        switch n {
        case 0: return "Today"
        case -1: return "Yesterday"
        case 1: return "Tomorrow"
        case -13 ..< -1: return "\(-n) days ago"
        case -59 ..< -13: return "\(-n / 7) weeks ago"
        case ..<(-59): return "\(-n / 30) months ago"
        case 2...6: return d.formatted(.dateTime.weekday(.abbreviated))
        default: return d.formatted(.dateTime.day().month(.abbreviated))
        }
    }
    var today: Date { Calendar.current.startOfDay(for: date) }
    /// Due by this entry's day and not ticked, the longest wait first.
    var due: [Shared.Item] { let end = today.addingTimeInterval(86399).timeIntervalSince1970 * 1000, t = Set(ticked.map(\.id)); return list.items.filter { $0.due <= end && !t.contains($0.id) }.sorted { $0.due < $1.due } }
    func done(_ d: String) -> Int { let same = { (ms: Double) in Calendar.current.isDate(Date(timeIntervalSince1970: ms / 1000), inSameDayAs: date) }; return (same(list.day) ? list.done[d] ?? 0 : 0) + ticked.filter { $0.duty == d && same($0.at) }.count }
    func late(_ i: Shared.Item) -> Int { max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date(timeIntervalSince1970: i.due / 1000)), to: today).day ?? 0) }
    func when(_ i: Shared.Item) -> String { day(i) }
    static let sample: Entry = {
        let now = Date().timeIntervalSince1970 * 1000, p = [("Alex", "visit", 3.0), ("Sam", "reach", 0), ("Jordan", "pray", 1), ("Robin", "pray", 0), ("Casey", "reach", 0)]
        return Entry(date: Date(), list: Shared.List(items: p.enumerated().map { i, x in Shared.Item(id: "\(i)", pid: "\(i)", name: x.0, first: x.0, duty: x.1, due: now - x.2 * 86400000, rgb: [[0.35, 0.6, 0.5], [0.6, 0.35, 0.55], [0.35, 0.4, 0.65], [0.62, 0.55, 0.35], [0.35, 0.55, 0.62]][i]) }, day: now, done: ["reach": 1, "pray": 2]))
    }()
}
struct Days: TimelineProvider {
    func placeholder(in: Context) -> Entry { .sample }
    func getSnapshot(in c: Context, completion: @escaping (Entry) -> Void) { let e = now(Date()); completion(c.isPreview && e.list.items.isEmpty ? .sample : e) }
    /// One for now and one for each of the next six midnights, so it stays right when the app isn't opened.
    func getTimeline(in: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let t = Calendar.current.startOfDay(for: Date())
        completion(Timeline(entries: [now(Date())] + (1...6).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: t) }.map(now), policy: .atEnd))
    }
    private func now(_ d: Date) -> Entry { Entry(date: d, list: Shared.read(), ticked: Shared.waiting().map(\.tick)) }
}

struct SetDays: AppIntentTimelineProvider {
    func placeholder(in: Context) -> Entry { .sample }
    func snapshot(for s: TodaySettings, in c: Context) async -> Entry { var e = Days().placeholderOrNow(c); e.ahead = s.ahead; return e }
    func timeline(for s: TodaySettings, in c: Context) async -> Timeline<Entry> {
        await withCheckedContinuation { k in Days().getTimeline(in: c) { t in k.resume(returning: Timeline(entries: t.entries.map { var e = $0; e.ahead = s.ahead; return e }, policy: .atEnd)) } }
    }
}
extension Days { func placeholderOrNow(_ c: Context) -> Entry { var e: Entry? = nil; getSnapshot(in: c) { e = $0 }; return e ?? .sample } }

// MARK: pieces
struct Rings: View {
    @Environment(\.colorScheme) private var scheme
    let e: Entry; let size: CGFloat
    var body: some View {
        let w = size * 0.1
        ZStack { ForEach(Array(["reach", "visit", "pray"].enumerated()), id: \.offset) { i, d in
            let done = e.done(d), all = done + e.due.filter { $0.duty == d }.count, c = Shared.color(d, dark: scheme == .dark)
            ZStack { Circle().stroke(c.opacity(0.2), lineWidth: w); Circle().trim(from: 0, to: all == 0 ? 0 : CGFloat(done) / CGFloat(all)).stroke(c, style: StrokeStyle(lineWidth: w, lineCap: .round)).rotationEffect(.degrees(-90)) }.padding(w / 2 + CGFloat(i) * w * 1.28)
        } }.frame(width: size, height: size).widgetAccentable().accessibilityHidden(true)
    }
}
struct Face: View {
    let i: Shared.Item; let size: CGFloat
    var body: some View {
        Group {
            if let u = Shared.face(i.pid), let img = UIImage(contentsOfFile: u.path) { Image(uiImage: img).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill() }
            else { Color(.sRGB, red: i.rgb[0], green: i.rgb[1], blue: i.rgb[2]).overlay { Text(i.first.prefix(1).uppercased()).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white) } }
        }.frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
    }
}
struct Row: View {
    @Environment(\.colorScheme) private var scheme
    let e: Entry, i: Shared.Item; var size: CGFloat = 30
    var body: some View {
        let late = e.late(i) > 0, c = Shared.color(i.duty, dark: scheme == .dark)
        HStack(spacing: 9) {
            Link(destination: URL(string: "mybible://person/" + i.pid)!) {
                HStack(spacing: 9) {
                    Face(i: i, size: size)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(i.first).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Color.primary).lineLimit(1)
                        HStack(spacing: 4) { Image(systemName: Shared.icon(i.duty)).font(.system(size: 9)).foregroundStyle(c); Text("\(Shared.name(i.duty)) · \(e.when(i))").font(.system(size: 12)).foregroundStyle(late ? AnyShapeStyle(.red) : AnyShapeStyle(Color.secondary)).lineLimit(1).minimumScaleFactor(0.8) }
                    }
                    Spacer(minLength: 0)
                }
            }
            Button(intent: TickIntent(i)) { Circle().strokeBorder(c, lineWidth: 1.8).frame(width: 24, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Tick off: \(Shared.name(i.duty)) \(i.first)")
        }
    }
}
struct Back: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let k = scheme == .dark ? 0.3 : 0.2
        ZStack {
            scheme == .dark ? Color(white: 0.1) : Color(red: 0.965, green: 0.965, blue: 0.98)
            RadialGradient(colors: [Shared.color("reach", dark: false).opacity(k), .clear], center: .topLeading, startRadius: 0, endRadius: 260)
            RadialGradient(colors: [Shared.color("pray", dark: false).opacity(k), .clear], center: .trailing, startRadius: 0, endRadius: 240)
            RadialGradient(colors: [Shared.color("visit", dark: false).opacity(k * 0.8), .clear], center: .bottomLeading, startRadius: 0, endRadius: 220)
        }
    }
}

// MARK: today
struct TodayView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let e: Entry
    var body: some View {
        let due = e.due, late = due.filter { e.late($0) > 0 }.count, n = due.count
        switch family {
        case .accessoryInline: Label(n == 0 ? "Shepherding done" : "\(n) to do\(late > 0 ? ", \(late) late" : "")", systemImage: "person.2.fill")
        case .accessoryCircular:
            let d = ["reach", "visit", "pray"].map(e.done).reduce(0, +)
            Gauge(value: Double(d), in: 0...Double(max(1, d + n))) { Image(systemName: "person.2.fill") } currentValueLabel: { if n == 0 { Image(systemName: "checkmark") } else { Text("\(n)") } }.gaugeStyle(.accessoryCircularCapacity).accessibilityLabel("\(n) to do")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(n == 0 ? "All done for today" : "\(n) to do\(late > 0 ? " · \(late) late" : "")").font(.headline).widgetAccentable()
                ForEach(due.prefix(2)) { i in Label("\(Shared.name(i.duty)) \(i.first) · \(e.day(i))", systemImage: Shared.icon(i.duty)).font(.system(size: 13)).lineLimit(1) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        case .systemSmall: SmallList(e: e)
        case .systemMedium:
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 0) { Rings(e: e, size: 72); Spacer(minLength: 2); Text(n == 0 ? "All done" : "\(n) to do").font(.system(size: 18, weight: .bold)); if late > 0 { Text("\(late) past due").font(.system(size: 12, weight: .medium)).foregroundStyle(.red) } }.fixedSize(horizontal: true, vertical: false)
                VStack(spacing: 8) { if e.shown.isEmpty { Text("Nobody is waiting on you today.").font(.system(size: 14)).foregroundStyle(.secondary).frame(maxHeight: .infinity) }; ForEach(e.shown.prefix(3)) { Row(e: e, i: $0) }; if e.shown.count > 0 && e.shown.count < 3 { Spacer(minLength: 0) } }.frame(maxWidth: .infinity)
            }
        default:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    Rings(e: e, size: 64)
                    VStack(alignment: .leading, spacing: 1) { Text(e.date.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 13)).foregroundStyle(.secondary); Text(n == 0 ? "All done for today" : "\(n) to do").font(.system(size: 23, weight: .bold)); if late > 0 { Text("\(late) past due").font(.system(size: 13, weight: .medium)).foregroundStyle(.red) } }
                }
                ForEach(e.shown.prefix(6)) { Row(e: e, i: $0) }
                if e.shown.count > 6 { Text("and \(e.shown.count - 6) more").font(.system(size: 12.5)).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
/// The smallest size: what to do and when, as a short list.
struct SmallList: View {
    @Environment(\.colorScheme) private var scheme
    let e: Entry
    var body: some View {
        let n = e.due.count, late = e.due.filter { e.late($0) > 0 }.count
        let l = e.shown
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "person.2.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Shared.color("reach", dark: scheme == .dark))
                Text("Shepherding").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if n > 0 { Text("\(n)").font(.system(size: 12.5, weight: .bold)).foregroundStyle(late > 0 ? AnyShapeStyle(.red) : AnyShapeStyle(Color.secondary)) }
            }
            if l.isEmpty {
                Spacer(minLength: 0)
                Image(systemName: "checkmark.circle.fill").font(.system(size: 26)).foregroundStyle(.green)
                Text("All done").font(.system(size: 18, weight: .bold)); Text("for today").font(.system(size: 13)).foregroundStyle(.secondary)
            } else {
                ForEach(l.prefix(l.count > 4 ? 3 : 4)) { i in
                    let past = e.late(i) > 0
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 4) {
                            Image(systemName: Shared.icon(i.duty)).font(.system(size: 9.5)).foregroundStyle(Shared.color(i.duty, dark: scheme == .dark)).frame(width: 12)
                            Text("\(Shared.name(i.duty)) \(i.first)").font(.system(size: 13.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        Text(e.day(i)).font(.system(size: 11.5, weight: .medium)).foregroundStyle(past ? AnyShapeStyle(.red) : AnyShapeStyle(Color.secondary)).padding(.leading, 16).lineLimit(1)
                    }
                }
                if l.count > 4 { Text("and \(l.count - 3) more").font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 16) }
            }
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "today", intent: TodaySettings.self, provider: SetDays()) { e in TodayView(e: e).widgetURL(URL(string: "mybible://shepherd")).containerBackground(for: .widget) { Back() } }
            .configurationDisplayName("Shepherding today").description("Who to follow up, visit and pray for. Tick them off right here.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: prayer
struct PrayView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let e: Entry
    var body: some View {
        let l = e.due.filter { $0.duty == "pray" }, c = Shared.color("pray", dark: scheme == .dark)
        if l.isEmpty {
            VStack(spacing: 6) { Image(systemName: "heart.fill").font(.system(size: 26)).foregroundStyle(c); Text("Prayed for everyone").font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center) }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if family == .systemSmall, let i = l.first {
            VStack(spacing: 5) {
                Face(i: i, size: 58)
                Text(i.first).font(.system(size: 16, weight: .bold)).lineLimit(1)
                Button(intent: TickIntent(i)) { Label("Prayed", systemImage: "heart.fill").font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 30).foregroundStyle(.white).background(Capsule().fill(c)) }.buttonStyle(.plain)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack { Label("Pray for", systemImage: "heart.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(c); Spacer(); Text("\(l.count)").font(.system(size: 15, weight: .semibold)).foregroundStyle(.secondary) }
                HStack(alignment: .top, spacing: 0) {
                    ForEach(l.prefix(4)) { i in
                        Button(intent: TickIntent(i)) { VStack(spacing: 4) { Face(i: i, size: 54); Text(i.first).font(.system(size: 13, weight: .semibold)).lineLimit(1); Text(e.when(i)).font(.system(size: 10.5)).foregroundStyle(e.late(i) > 0 ? AnyShapeStyle(.red) : AnyShapeStyle(Color.secondary)).lineLimit(1) }.frame(maxWidth: .infinity) }.buttonStyle(.plain).accessibilityLabel("Prayed for \(i.first)")
                    }
                    ForEach(0..<max(0, 4 - l.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
                Spacer(minLength: 0)
            }
        }
    }
}
struct PrayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "pray", provider: Days()) { e in PrayView(e: e).widgetURL(URL(string: "mybible://pray")).containerBackground(for: .widget) { Back() } }
            .configurationDisplayName("Pray for").description("Who to pray for today. Tap when you’ve prayed.").supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main struct MyBibleWidgets: WidgetBundle { var body: some Widget { TodayWidget(); PrayWidget() } }
