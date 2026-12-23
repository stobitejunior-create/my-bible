// Back to where you were: your chapter of the Bible, and the books you are in the middle of.

import WidgetKit
import SwiftUI

struct ReadingEntry: TimelineEntry {
    let date: Date; var list: [Shared.Reading] = []
    static let sample = ReadingEntry(date: Date(), list: [Shared.Reading(id: "bible", title: "John 3", sub: "There was a man of the Pharisees, named Nicodemus", link: "mybible://bible", pct: nil, hue: 0, t: 2), Shared.Reading(id: "-", title: "A book you’re reading", sub: "", link: "mybible://library", pct: 0.4, hue: 0.58, t: 1)])
}
struct ReadingTimes: TimelineProvider {
    func placeholder(in: Context) -> ReadingEntry { .sample }
    func getSnapshot(in c: Context, completion: @escaping (ReadingEntry) -> Void) { let l = Shared.readings(); completion(l.isEmpty ? .sample : ReadingEntry(date: Date(), list: l)) }
    func getTimeline(in: Context, completion: @escaping (Timeline<ReadingEntry>) -> Void) { completion(Timeline(entries: [ReadingEntry(date: Date(), list: Shared.readings())], policy: .never)) }       // the app says when it changes
}
/// A book's cover, or for the Bible a dark one with the chapter on it.
struct Cover: View {
    let r: Shared.Reading; let h: CGFloat
    var body: some View {
        Group {
            if !r.bible, let u = Shared.cover(r.id), let i = UIImage(contentsOfFile: u.path) { Image(uiImage: i).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFit() }
            else {
                (r.bible ? LinearGradient(colors: [Color(white: 0.24), Color(white: 0.1)], startPoint: .top, endPoint: .bottom) : LinearGradient(colors: [Color(hue: r.hue, saturation: 0.35, brightness: 0.55), Color(hue: r.hue, saturation: 0.45, brightness: 0.35)], startPoint: .top, endPoint: .bottom))
                    .overlay { VStack(spacing: h * 0.06) { if r.bible { Image(systemName: "book.closed.fill").font(.system(size: h * 0.16)).opacity(0.7) }; Text(r.title).font(.system(size: h * (r.bible ? 0.15 : 0.1), weight: .semibold, design: .serif)).multilineTextAlignment(.center).minimumScaleFactor(0.5) }.foregroundStyle(.white).padding(5) }
                    .aspectRatio(0.66, contentMode: .fit)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4)).shadow(color: .black.opacity(0.22), radius: 3, y: 2).frame(maxHeight: h, alignment: .bottom)
    }
}
struct ReadingView: View {
    @Environment(\.widgetFamily) private var family
    let e: ReadingEntry
    private func far(_ r: Shared.Reading) -> String { r.pct.map { "\(min(99, max(1, Int($0 * 100))))%" } ?? "Bible" }
    var body: some View {
        if let r = e.list.first {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) { Text("Keep reading").font(.system(size: 12)).opacity(0.8); Text(r.title).font(.headline).widgetAccentable().lineLimit(r.sub.isEmpty ? 2 : 1).minimumScaleFactor(0.8); if let p = r.pct { ProgressView(value: p) } else { Text(r.sub).font(.system(size: 12)).lineLimit(1) } }.frame(maxWidth: .infinity, alignment: .leading)
            case .systemSmall:
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .bottom) { Cover(r: r, h: 82); Spacer(minLength: 0); Text(far(r)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary) }
                    Spacer(minLength: 6)
                    Text(r.title).font(.system(size: 14, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.85)
                    if r.bible { Text(r.sub).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            default:
                HStack(alignment: .bottom, spacing: 14) {
                    ForEach(e.list.prefix(4)) { r in
                        Link(destination: URL(string: r.link)!) {
                            VStack(spacing: 7) { Cover(r: r, h: 100).frame(height: 100, alignment: .bottom); Text(far(r)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.secondary) }.frame(maxWidth: .infinity)
                        }.accessibilityLabel("\(r.title), \(far(r))")
                    }
                    ForEach(0..<max(0, 4 - e.list.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else { Text("Open Bible once and what you’re reading shows here.").font(.system(size: 14)).foregroundStyle(.secondary).multilineTextAlignment(.center) }
    }
}
struct ReadingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "reading", provider: ReadingTimes()) { e in ReadingView(e: e).widgetURL(URL(string: e.list.first?.link ?? "mybible://bible")).containerBackground(for: .widget) { Back() } }
            .configurationDisplayName("Keep reading").description("Back to your chapter of the Bible and the books you’re reading.").supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
