// Listening (the phone reads the chapter aloud, following along verse by verse), verse images to share,
// and a verse of the day.

import SwiftUI
import AVFoundation

// MARK: listen
@Observable
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    var on = false          // reading (or paused)
    var paused = false
    var verse: Int? = nil   // the verse being read
    @ObservationIgnored var onChapterEnd: (() -> Void)?
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    @ObservationIgnored private var map: [ObjectIdentifier: Int] = [:]
    @ObservationIgnored private var last: ObjectIdentifier?
    @ObservationIgnored private var verses: [(Int, String)] = []
    @ObservationIgnored private var rate: Double = 1

    override init() { super.init(); synth.delegate = self }

    /// The best English voice on this phone (Premium or Enhanced if you've downloaded one in Settings › Accessibility › Spoken Content).
    static let voice: AVSpeechSynthesisVoice? = {
        let en = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        let pref = ["en-GB", "en-US", "en-AU", "en-IE"]
        return en.max { a, b in
            (a.quality.rawValue, -(pref.firstIndex(of: a.language) ?? 9)) < (b.quality.rawValue, -(pref.firstIndex(of: b.language) ?? 9))
        } ?? AVSpeechSynthesisVoice(language: "en-GB")
    }()

    func play(_ verses: [(Int, String)], from: Int = 1, rate: Double) {
        stopSpeaking()
        self.verses = verses; self.rate = rate
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        let list = verses.filter { $0.0 >= from && !$0.1.isEmpty }
        guard !list.isEmpty else { finish(); return }
        for (n, t) in list {
            let u = AVSpeechUtterance(string: t)
            u.voice = Self.voice
            u.rate = Float(min(AVSpeechUtteranceMaximumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * Float(rate)))
            u.postUtteranceDelay = 0.25
            map[ObjectIdentifier(u)] = n; last = ObjectIdentifier(u)
            synth.speak(u)
        }
        on = true; paused = false
    }
    func toggle() {
        if paused { synth.continueSpeaking(); paused = false } else { synth.pauseSpeaking(at: .word); paused = true }
    }
    /// Start again from another verse (skip back or ahead).
    func jump(_ d: Int) {
        guard let v = verse else { return }
        let n = max(1, v + d)
        play(verses, from: n, rate: rate)
    }
    func setRate(_ r: Double) { rate = r; if on, let v = verse { play(verses, from: v, rate: r) } }
    func stop() { stopSpeaking(); on = false; paused = false; verse = nil; try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    private func stopSpeaking() { map = [:]; last = nil; synth.stopSpeaking(at: .immediate) }
    private func finish() { on = false; verse = nil; onChapterEnd?() }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        DispatchQueue.main.async { if let n = self.map[id] { self.verse = n } }
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        DispatchQueue.main.async { if id == self.last { self.map = [:]; self.finish() } }
    }
}

struct ListenBar: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let speaker: Speaker
    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Listening").font(.system(size: 11, weight: .semibold)).foregroundStyle(p.muted)
                Text(Bible.ref(m.book, m.chapter, speaker.verse)).font(.system(size: 14, weight: .semibold)).foregroundStyle(p.ink).monospacedDigit()
            }
            Spacer(minLength: 6)
            Button { speaker.jump(-1) } label: { Image(systemName: "backward.fill").frame(width: 38, height: 38) }
            Button { speaker.toggle() } label: { Image(systemName: speaker.paused ? "play.fill" : "pause.fill").font(.system(size: 20)).frame(width: 44, height: 44) }
            Button { speaker.jump(1) } label: { Image(systemName: "forward.fill").frame(width: 38, height: 38) }
            Menu {
                ForEach([0.75, 0.9, 1.0, 1.15, 1.3, 1.5], id: \.self) { r in
                    Button { m.speechRate = r; speaker.setRate(r) } label: { if m.speechRate == r { Label(speed(r), systemImage: "checkmark") } else { Text(speed(r)) } }
                }
            } label: { Text(speed(m.speechRate)).font(.system(size: 13, weight: .semibold)).monospacedDigit().frame(width: 46, height: 38) }
            Button { speaker.stop() } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 34, height: 38) }
        }
        .foregroundStyle(p.ink)
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 6)
        .frame(maxWidth: 460)
        .background(Capsule().fill(p.card).shadow(color: .black.opacity(p.dark ? 0.45 : 0.16), radius: 18, y: 6))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }
    private func speed(_ r: Double) -> String { r == 1 ? "1×" : String(format: "%g×", r) }
}

// MARK: verse images
struct VerseImageSheet: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let text: String; let ref: String
    @State private var bg = 0
    @State private var font = 0
    @State private var image: Image? = nil

    static let backs: [(name: String, colors: [Color], ink: Color)] = [
        ("Dawn", [Palette.hex(0xf6d5b8), Palette.hex(0xe8a0a0), Palette.hex(0x8b6fae)], .white),
        ("Night", [Palette.hex(0x0f2027), Palette.hex(0x203a43), Palette.hex(0x2c5364)], .white),
        ("Sea", [Palette.hex(0x2b5876), Palette.hex(0x4e4376)], .white),
        ("Olive", [Palette.hex(0x556b2f), Palette.hex(0x8f9d5a)], .white),
        ("Paper", [Palette.hex(0xf7f1e3), Palette.hex(0xeadfc6)], Palette.hex(0x3b3024)),
        ("Ink", [Palette.hex(0x111111), Palette.hex(0x2a2a2a)], Palette.hex(0xf2f2f2)),
        ("Sky", [Palette.hex(0x89c2f5), Palette.hex(0x4a7fd4)], .white),
        ("Rose", [Palette.hex(0xffdde1), Palette.hex(0xee9ca7)], Palette.hex(0x4a2030)),
    ]
    static let fonts: [(name: String, id: String)] = [("Serif", "newyork"), ("Baskerville", "baskerville"), ("Avenir", "avenir"), ("Georgia", "georgia")]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    card.frame(width: 320, height: 320).clipShape(RoundedRectangle(cornerRadius: 18)).shadow(color: .black.opacity(0.2), radius: 14, y: 6)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Self.backs.indices, id: \.self) { i in
                                Button { bg = i; render() } label: {
                                    RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: Self.backs[i].colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                        .frame(width: 52, height: 52).overlay(RoundedRectangle(cornerRadius: 12).stroke(p.accent, lineWidth: bg == i ? 2.5 : 0).padding(-4))
                                }
                            }
                        }.padding(.horizontal, 20).padding(.vertical, 6)
                    }
                    Picker("Font", selection: $font) { ForEach(Self.fonts.indices, id: \.self) { Text(Self.fonts[$0].name).tag($0) } }
                        .pickerStyle(.segmented).padding(.horizontal, 20).onChange(of: font) { render() }
                    if let image {
                        ShareLink(item: image, preview: SharePreview(ref, image: image)) { Label("Share image", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                            .buttonStyle(PillStyle(p: p, primary: true)).padding(.horizontal, 20)
                    }
                }.padding(.top, 16).padding(.bottom, 30)
            }
            .background(p.side)
            .navigationTitle("Verse image").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { render() }
        }
        .tint(p.accent)
    }
    private var card: some View {
        let b = Self.backs[bg]
        let size: CGFloat = text.count > 320 ? 14 : text.count > 200 ? 17 : text.count > 110 ? 20 : 24
        return ZStack {
            LinearGradient(colors: b.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 16) {
                Text(text).font(Fonts.font(Self.fonts[font].id, size)).multilineTextAlignment(.center).lineSpacing(size * 0.3).minimumScaleFactor(0.5)
                Text(ref.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(1.6).opacity(0.85)
            }
            .foregroundStyle(b.ink).padding(30)
        }
    }
    @MainActor private func render() {
        let r = ImageRenderer(content: card.frame(width: 360, height: 360))
        r.scale = 3
        if let ui = r.uiImage { image = Image(uiImage: ui) }
    }
}

// MARK: verse of the day
enum VerseOfDay {
    // well-loved verses, one a day through the year
    static let refs = ["John 3:16", "Psalms 23:1", "Philippians 4:13", "Jeremiah 29:11", "Romans 8:28", "Proverbs 3:5", "Isaiah 40:31", "Joshua 1:9",
        "Matthew 11:28", "Romans 12:2", "Psalms 46:1", "2 Timothy 1:7", "Hebrews 11:1", "Galatians 2:20", "Ephesians 2:8", "1 Corinthians 13:4",
        "Psalms 119:105", "Isaiah 41:10", "Matthew 6:33", "John 14:6", "Romans 5:8", "2 Corinthians 5:17", "Philippians 4:6", "Psalms 37:4",
        "Proverbs 18:10", "John 16:33", "Lamentations 3:22", "Psalms 91:1", "Hebrews 12:2", "James 1:5", "1 Peter 5:7", "Micah 6:8",
        "Romans 10:9", "Matthew 28:19", "John 1:1", "Psalms 27:1", "Isaiah 53:5", "Romans 15:13", "Colossians 3:23", "Deuteronomy 31:6",
        "Psalms 34:8", "John 10:10", "Ephesians 3:20", "1 John 1:9", "Galatians 5:22", "Psalms 121:1", "Proverbs 16:3", "Romans 8:38",
        "Matthew 5:16", "Isaiah 26:3", "John 15:5", "Hebrews 4:12", "Psalms 139:14", "2 Chronicles 7:14", "Joel 2:25", "Mark 11:24",
        "Psalms 103:2", "Zephaniah 3:17", "1 Thessalonians 5:16", "Revelation 21:4", "Habakkuk 3:19", "Acts 1:8", "Psalms 51:10", "Nahum 1:7"]
    static func today() -> (Int, Int, Int) {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        let r = Bible.parse(refs[day % refs.count])
        return (r?.0 ?? 42, r?.1 ?? 2, r?.2 ?? 16)
    }
}
