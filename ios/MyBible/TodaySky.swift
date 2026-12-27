// The top of the Today page: the sky as it is now over a hill, a greeting, and what today holds in a sentence. Each sheep on
// the hill is someone you still have to pray for, visit or follow up. Tick them off and they walk home to the fold; when all are
// in, its window is lit. Under it, a verse for the day.

import SwiftUI

struct DayCard: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.accessibilityReduceMotion) private var still
    let left: Set<String>, pray: Int, work: Int
    @State private var now = Date()
    @State private var naming = false
    @State private var name = ""
    private let card = RoundedRectangle(cornerRadius: 26, style: .continuous)

    var body: some View {
        let sky = Sky(now), home = homeNow, v = verse
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Scene(sky: sky, out: min(9, left.count), home: min(9, home), dim: p.dark)
                VStack(alignment: .leading, spacing: 5) {
                    Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 13.5, weight: .medium)).opacity(0.8)
                    Text(hello).font(.system(size: 27, weight: .semibold, design: .serif)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(today(home)).font(.system(size: 15)).opacity(0.88).lineSpacing(2).lineLimit(3).frame(maxWidth: 250, alignment: .leading)
                }.foregroundStyle(sky.bright(p.dark) ? Color(.sRGB, red: 0.13, green: 0.17, blue: 0.22) : .white).shadow(color: .black.opacity(sky.bright(p.dark) ? 0 : 0.22), radius: 5).padding(.horizontal, 20).padding(.top, 18).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            }.frame(height: 218).clipped()
                .contextMenu { Button { name = m.myName; naming = true } label: { Label("Change my name", systemImage: "pencil") } }
            if let v {
                Button { if let u = URL(string: "mybible://verse/\(v.b)/\(v.c)/\(v.v)") { m.openLink(u) } } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(v.text).font(Fonts.font(m.font, 17)).foregroundStyle(p.ink).lineSpacing(5).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Text(Bible.ref(v.b, v.c, v.v)).font(.system(size: 13, weight: .semibold)).foregroundStyle(p.muted)
                    }.padding(.horizontal, 20).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHint("Opens it in the Bible")
            }
        }
        .background(p.pane).clipShape(card)
        .background { card.fill(p.bg).shadow(color: .black.opacity(p.dark ? 0.22 : 0.055), radius: 12, y: 6).shadow(color: .black.opacity(p.dark ? 0.12 : 0.035), radius: 1.5, y: 1) }
        .overlay { card.strokeBorder(p.edge, lineWidth: 0.7).allowsHitTesting(false) }
        .alert("Your name", isPresented: $naming) { TextField("Name", text: $name); Button("Save") { m.note("me:name", ["name": name.trimmingCharacters(in: .whitespaces)]) }; Button("Cancel", role: .cancel) {} } message: { Text("For the greeting on this page.") }
        .onAppear { now = Date(); m.nameFromMac() }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in now = Date() }
    }

    /// People you did something for today, with nothing left to do for them.
    private var homeNow: Int {
        let c = Calendar.current, f = m.flock
        return f.here.filter { x in !left.contains(x.id) && (f.logs[x.id] ?? []).contains { (LogKind.of($0.kind).contact || $0.kind == "prayed") && c.isDateInToday(Date(ms: $0.at)) } }.count
    }
    private var hello: String {
        let c = Calendar.current, h = c.component(.hour, from: now), n = m.myName.isEmpty ? "" : ", " + m.myName
        if h < 4 || h > 22 { return "Still up\(n)?" }
        if c.component(.weekday, from: now) == 1, h < 12 { return "Happy Sunday\(n)" }
        return (h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening") + n
    }
    static func count(_ n: Int) -> String { ["No", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten", "Eleven", "Twelve"][safe: n] ?? "\(n)" }
    /// "Three people to pray for and one to look after. Genesis 4 to 6 is waiting."
    private func today(_ home: Int) -> String {
        let c = Calendar.current, cake = m.flock.here.filter { x in Birthday.next(x.birthday).map { c.isDateInToday($0) } ?? false }.map { $0.name.components(separatedBy: " ")[0] }
        var l: [String] = []
        if let a = cake.first { l.append(cake.count == 1 ? "It’s \(a)’s birthday." : "\(Self.count(cake.count)) birthdays today.") }
        if pray > 0 { l.append("\(Self.count(pray)) \(pray == 1 ? "person" : "people") to pray for" + (work > 0 ? " and \(work == 1 ? "one thing" : "\(Self.count(work).lowercased()) things") to do." : ".")) }
        else if work > 0 { l.append("\(Self.count(work)) \(work == 1 ? "thing" : "things") to do for your people.") }
        else if home > 0 { l.append("Everyone is looked after for today.") }
        let read = m.plans.filter { !$0.done && !$0.readToday(now) }
        if let s = read.first, l.count < 2 { let n = s.nudge(now); l.append(read.count == 1 ? (n.contains(" to ") || Int(String(n.last ?? " ")) != nil && !n.hasPrefix("Start") && !n.hasPrefix("Carry") ? "\(n) to read." : n + ".") : "\(Self.count(read.count)) readings left.") }
        return l.isEmpty ? (c.component(.hour, from: now) < 17 ? "Nothing on your list. A good day to read." : "Nothing left on your list. Rest well.") : l.joined(separator: " ")
    }
    /// A well-loved verse, another each day, in your version.
    private var verse: (b: Int, c: Int, v: Int, text: String)? {
        let d = Int((now.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: now))) / 86400)
        guard let r = Deal.at(Loved.refs, d).flatMap({ Bible.parse($0) }), let n = r.2 else { return nil }
        let t = VerseText.plain(Bible.verse(m.version, r.0, r.1, n)); return t.isEmpty ? nil : (r.0, r.1, n, t)
    }
}

extension AppModel {
    /// What to call you. It goes to your other devices with your places.
    var myName: String { rpos["me:name"]?["name"] as? String ?? "" }
    /// The Mac knows your name, so you needn't type it.
    func nameFromMac() {
        #if targetEnvironment(macCatalyst)
        guard rpos["me:name"] == nil, let g = getpwuid(getuid())?.pointee.pw_gecos, let n = String(cString: g).split(separator: " ").first, n.count > 1 else { return }
        note("me:name", ["name": String(n)])
        #endif
    }
}

/// Where the sun or moon is, and the colours, for a time of day.
struct Sky {
    let h: Double
    init(_ d: Date) { let c = Calendar.current.dateComponents([.hour, .minute], from: d); h = Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60 }
    init(hour: Double) { h = hour }
    typealias RGB = (Double, Double, Double)
    // the time, the top of the sky, the bottom, and the hills far and near
    private static let table: [(Double, RGB, RGB, RGB, RGB)] = [
        (0, (0.07, 0.09, 0.19), (0.17, 0.19, 0.33), (0.13, 0.17, 0.26), (0.08, 0.12, 0.18)),
        (4.8, (0.10, 0.12, 0.25), (0.33, 0.28, 0.42), (0.18, 0.20, 0.30), (0.11, 0.15, 0.21)),
        (6.3, (0.62, 0.68, 0.83), (0.99, 0.80, 0.66), (0.60, 0.62, 0.62), (0.40, 0.49, 0.42)),
        (8.5, (0.74, 0.86, 0.95), (0.99, 0.95, 0.86), (0.72, 0.82, 0.70), (0.52, 0.68, 0.46)),
        (13, (0.68, 0.84, 0.96), (0.95, 0.97, 0.95), (0.70, 0.83, 0.67), (0.49, 0.68, 0.43)),
        (17, (0.76, 0.85, 0.93), (1.0, 0.92, 0.76), (0.75, 0.79, 0.60), (0.55, 0.64, 0.38)),
        (19.3, (0.55, 0.53, 0.73), (0.99, 0.69, 0.52), (0.55, 0.47, 0.51), (0.34, 0.36, 0.36)),
        (21, (0.14, 0.16, 0.31), (0.39, 0.32, 0.46), (0.21, 0.22, 0.33), (0.12, 0.16, 0.23)),
        (24, (0.07, 0.09, 0.19), (0.17, 0.19, 0.33), (0.13, 0.17, 0.26), (0.08, 0.12, 0.18))]
    private func mix(_ k: KeyPath<(Double, RGB, RGB, RGB, RGB), RGB>) -> Color {
        let t = Self.table, i = max(0, (t.firstIndex { $0.0 > h } ?? t.count - 1) - 1), a = t[i], b = t[min(i + 1, t.count - 1)], f = b.0 > a.0 ? min(1, max(0, (h - a.0) / (b.0 - a.0))) : 0
        let x = a[keyPath: k], y = b[keyPath: k]
        return Color(.sRGB, red: x.0 + (y.0 - x.0) * f, green: x.1 + (y.1 - x.1) * f, blue: x.2 + (y.2 - x.2) * f)
    }
    var top: Color { mix(\.1) }
    var low: Color { mix(\.2) }
    var far: Color { mix(\.3) }
    var near: Color { mix(\.4) }
    var night: Bool { h < 5.6 || h > 20 }
    /// 0 when it comes up, 1 when it goes down.
    var along: Double { night ? ((h > 20 ? h - 20 : h + 4) / 9.6) : (h - 5.6) / 14.4 }
    /// Light enough behind the words for dark ones.
    func bright(_ dark: Bool) -> Bool { !dark && h > 6.2 && h < 18 }
}

/// The picture: sky, sun or moon, hills, the fold and the sheep.
private struct Scene: View {
    @Environment(\.accessibilityReduceMotion) private var still
    let sky: Sky, out: Int, home: Int, dim: Bool
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, hh = g.size.height, foldX = w - min(74, w * 0.17), k = sky.along
            ZStack {
                LinearGradient(colors: [sky.top, sky.low], startPoint: .top, endPoint: .init(x: 0.5, y: 0.82))
                if sky.night { Stars() }
                // the sun or moon keeps to the right, clear of the words
                let at = CGPoint(x: w < 600 ? w - 68 + 26 * k : w * (0.70 + 0.2 * k), y: hh * (0.58 - 0.41 * sin(k * .pi)))
                if sky.night { Moon().fill(.white.opacity(0.92)).frame(width: 24, height: 24).shadow(color: .white.opacity(0.5), radius: 9).position(at) }
                else {
                    RadialGradient(colors: [.white.opacity(0.75), .white.opacity(0)], center: .center, startRadius: 6, endRadius: 80).frame(width: 160, height: 160).position(at)
                    Circle().fill(Color(.sRGB, red: 1, green: 0.95, blue: 0.80)).frame(width: 32, height: 32).position(at)
                }
                Hill(a: 0.70, b: 0.055, turn: 0.4, waves: 1.3).fill(sky.far.opacity(0.75))
                Hill(a: 0.78, b: 0.045, turn: 2.6, waves: 0.9).fill(LinearGradient(colors: [sky.near, sky.near.opacity(0.86)], startPoint: .top, endPoint: .bottom))
                // when everyone is in, the light is on
                Fold(lit: out == 0 && home > 0, night: sky.night).frame(width: 50, height: 40).position(x: foldX, y: Hill.y(foldX / w, 0.78, 0.045, 2.6, 0.9) * hh - 12)
                ForEach(0..<9, id: \.self) { i in
                    let there = i < out, inside = !there && i < out + home, x = there ? w * (0.09 + 0.066 * Double(i)) + Double(i * 37 % 11) : foldX - 42 - Double(i % 3) * 15
                    let y = Hill.y(x / w, 0.78, 0.045, 2.6, 0.9) * hh + (there ? 12 + Double(i * 53 % 17) : 13 + Double(i % 3) * 5)
                    Sheep(left: i % 3 == 1 && there).frame(width: 25, height: 19).brightness(sky.night ? -0.18 : 0).position(x: x, y: y).opacity(there || (inside && i < out + 3) ? 1 : 0)
                        .animation(still ? nil : .easeInOut(duration: 1.6).delay(Double(i % 3) * 0.12), value: out)
                }
                if dim { Color.black.opacity(sky.night ? 0.08 : 0.34) }
            }
        }.accessibilityHidden(true)
    }
}
private struct Hill: Shape {
    let a: Double, b: Double, turn: Double, waves: Double
    static func y(_ x: Double, _ a: Double, _ b: Double, _ turn: Double, _ waves: Double) -> Double { a + b * sin(x * waves * 2 * .pi + turn) }
    func path(in r: CGRect) -> Path {
        var p = Path(); p.move(to: CGPoint(x: 0, y: r.height))
        for i in 0...60 { let x = Double(i) / 60; p.addLine(to: CGPoint(x: x * r.width, y: Self.y(x, a, b, turn, waves) * r.height)) }
        p.addLine(to: CGPoint(x: r.width, y: r.height)); p.closeSubpath(); return p
    }
}
private struct Stars: View {
    var body: some View {
        Canvas { c, z in
            var r = Seeded(7)
            for _ in 0..<46 { let x = Double.random(in: 0...1, using: &r), y = Double.random(in: 0.03...0.6, using: &r), s = Double.random(in: 0.7...1.9, using: &r)
                if x * z.width < 340, y * z.height < 104 { continue }       // not behind the words
                c.fill(Path(ellipseIn: CGRect(x: x * z.width, y: y * z.height, width: s, height: s)), with: .color(.white.opacity(0.35 + 0.5 * (1 - y)))) }
        }
    }
}
private struct Moon: Shape {
    func path(in r: CGRect) -> Path { Path(ellipseIn: r).subtracting(Path(ellipseIn: r.offsetBy(dx: r.width * 0.34, dy: -r.height * 0.16))) }
}
/// A small stone fold with a window.
private struct Fold: View {
    let lit: Bool, night: Bool
    var body: some View {
        Canvas { c, z in
            let w = z.width, h = z.height, wall = Color(.sRGB, red: 0.93, green: 0.89, blue: 0.82), roof = Color(.sRGB, red: 0.55, green: 0.36, blue: 0.29)
            c.fill(Path(CGRect(x: w * 0.16, y: h * 0.42, width: w * 0.68, height: h * 0.58)), with: .color(wall))
            var r = Path(); r.move(to: CGPoint(x: w * 0.06, y: h * 0.45)); r.addLine(to: CGPoint(x: w * 0.28, y: h * 0.1)); r.addLine(to: CGPoint(x: w * 0.72, y: h * 0.1)); r.addLine(to: CGPoint(x: w * 0.94, y: h * 0.45)); r.closeSubpath(); c.fill(r, with: .color(roof))
            c.fill(Path(roundedRect: CGRect(x: w * 0.25, y: h * 0.58, width: w * 0.2, height: h * 0.42), cornerRadius: 3), with: .color(Color(.sRGB, red: 0.40, green: 0.28, blue: 0.22)))
            c.fill(Path(roundedRect: CGRect(x: w * 0.56, y: h * 0.57, width: w * 0.17, height: h * 0.2), cornerRadius: 1.5), with: .color(lit ? Color(.sRGB, red: 1, green: 0.80, blue: 0.36) : Color(.sRGB, red: 0.45, green: 0.47, blue: 0.52)))
        }
        .brightness(night ? -0.22 : 0)
        .background { if lit { RadialGradient(colors: [Color(.sRGB, red: 1, green: 0.8, blue: 0.4).opacity(night ? 0.55 : 0.35), .clear], center: .center, startRadius: 1, endRadius: 42).frame(width: 90, height: 90).offset(x: 7, y: 6) } }
        .animation(.easeIn(duration: 0.8).delay(1.2), value: lit)
    }
}
private struct Sheep: View {
    let left: Bool
    var body: some View {
        Canvas { c, z in
            let w = z.width, h = z.height, face = Color(.sRGB, red: 0.26, green: 0.24, blue: 0.25), wool = Color(.sRGB, red: 0.98, green: 0.97, blue: 0.94)
            func round(_ x: Double, _ y: Double, _ s: Double, _ k: Color) { c.fill(Path(ellipseIn: CGRect(x: (x - s / 2) * w, y: y * h - s / 2 * w, width: s * w, height: s * w)), with: .color(k)) }
            c.fill(Path(ellipseIn: CGRect(x: w * 0.12, y: h * 0.88, width: w * 0.72, height: h * 0.14)), with: .color(.black.opacity(0.13)))
            for x in [0.28, 0.38, 0.58, 0.67] { c.fill(Path(roundedRect: CGRect(x: x * w, y: h * 0.62, width: w * 0.06, height: h * 0.33), cornerRadius: 1), with: .color(face)) }
            round(0.27, 0.48, 0.34, wool); round(0.45, 0.36, 0.40, wool); round(0.62, 0.44, 0.36, wool); round(0.45, 0.56, 0.44, wool); round(0.33, 0.58, 0.32, wool); round(0.6, 0.58, 0.32, wool)
            c.fill(Path(ellipseIn: CGRect(x: w * 0.72, y: h * 0.32, width: w * 0.2, height: h * 0.36)), with: .color(face))
            c.fill(Path(ellipseIn: CGRect(x: w * 0.66, y: h * 0.33, width: w * 0.13, height: h * 0.13)), with: .color(face))
            round(0.74, 0.30, 0.13, wool)
        }.scaleEffect(x: left ? -1 : 1)
    }
}
