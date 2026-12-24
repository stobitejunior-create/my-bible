// Listening (the phone reads the chapter aloud, following along verse by verse), verse images to share,
// and the list of well-loved verses.

import SwiftUI
import AVFoundation
import MediaPlayer

// MARK: listen
/// Reads aloud, and goes on when the phone is locked or you are in another app (App.plist allows it). The lock screen and
/// headphones get play, pause, and back or on a verse.
@Observable
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    var on = false          // reading (or paused)
    var paused = false
    var verse: Int? = nil   // the verse being read
    /// The chapter is finished: go to the next one and say whether there was one.
    @ObservationIgnored var onChapterEnd: (() -> Bool)?
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    @ObservationIgnored private var map: [ObjectIdentifier: Int] = [:]
    @ObservationIgnored private var last: ObjectIdentifier?
    @ObservationIgnored private var verses: [(Int, String)] = []
    @ObservationIgnored private var rate: Double = 1
    @ObservationIgnored private var title = ""
    @ObservationIgnored private var version = ""
    @ObservationIgnored private var cut = false          // stopped by a call or another app, so it may go on by itself afterwards
    @ObservationIgnored private var wired = false

    override init() { super.init(); synth.delegate = self }

    /// The best English voice on this phone (Premium or Enhanced if you've downloaded one in Settings › Accessibility › Spoken Content).
    static let voice: AVSpeechSynthesisVoice? = {
        let en = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        let pref = ["en-GB", "en-US", "en-AU", "en-IE"]
        return en.max { a, b in
            (a.quality.rawValue, -(pref.firstIndex(of: a.language) ?? 9)) < (b.quality.rawValue, -(pref.firstIndex(of: b.language) ?? 9))
        } ?? AVSpeechSynthesisVoice(language: "en-GB")
    }()

    func play(_ verses: [(Int, String)], from: Int = 1, rate: Double, title: String? = nil, version: String? = nil) {
        stopSpeaking(); wire()
        self.verses = verses; self.rate = rate; if let title { self.title = title }; if let version { self.version = version }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        on = true; paused = false; cut = false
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
        verse = list[0].0; tell()
    }
    func toggle() { paused ? resume() : pause() }
    func pause() { guard on, !paused else { return }; synth.pauseSpeaking(at: .word); paused = true; tell() }
    func resume() {
        guard on, paused else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        paused = false; cut = false
        if !synth.continueSpeaking(), let v = verse { play(verses, from: v, rate: rate) }        // it lost its place, after a long call for one
        tell()
    }
    /// Start again from another verse (skip back or ahead).
    func jump(_ d: Int) {
        guard on, let v = verse else { return }
        let n = max(1, v + d)
        play(verses, from: n, rate: rate)
    }
    func setRate(_ r: Double) { rate = r; if on, let v = verse { play(verses, from: v, rate: r) } }
    func stop() {
        stopSpeaking(); on = false; paused = false; verse = nil; cut = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    private func stopSpeaking() { map = [:]; last = nil; synth.stopSpeaking(at: .immediate) }
    private func finish() { verse = nil; if on, onChapterEnd?() != true { stop() } }

    /// What the lock screen shows.
    private func tell() {
        let c = MPNowPlayingInfoCenter.default()
        c.nowPlayingInfo = [MPMediaItemPropertyTitle: title, MPMediaItemPropertyArtist: verse.map { "Verse \($0) · \(version)" } ?? version, MPNowPlayingInfoPropertyPlaybackRate: paused ? 0.0 : 1.0]
        c.playbackState = paused ? .paused : .playing
    }
    private func wire() {
        if wired { return }; wired = true
        let r = MPRemoteCommandCenter.shared()
        func add(_ c: MPRemoteCommand, _ f: @escaping (Speaker) -> Void) { c.addTarget { [weak self] _ in guard let self, on else { return .noActionableNowPlayingItem }; DispatchQueue.main.async { f(self) }; return .success } }
        add(r.playCommand) { $0.resume() }; add(r.pauseCommand) { $0.pause() }; add(r.togglePlayPauseCommand) { $0.toggle() }
        add(r.nextTrackCommand) { $0.jump(1) }; add(r.previousTrackCommand) { $0.jump(-1) }
        let n = NotificationCenter.default
        n.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] x in
            guard let self, on, let k = (x.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init) else { return }
            if k == .began { if !paused { pause(); cut = true } }
            else if cut, AVAudioSession.InterruptionOptions(rawValue: x.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0).contains(.shouldResume) { resume() }
        }
        // headphones pulled out: don't carry on out loud
        n.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] x in
            if (x.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.pause() }
        }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        DispatchQueue.main.async { if let n = self.map[id] { self.verse = n; self.tell() } }
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        DispatchQueue.main.async { if id == self.last { self.map = [:]; self.last = nil; self.finish() } }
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
        .glass(p, tint: p.card.opacity(0.35))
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

    static var backs: [(name: String, colors: [Color], ink: Color)] { Backs.all }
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
            .background(GlassBack())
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

// MARK: well-loved verses
enum Loved {
    static let refs = ["John 3:16", "Psalms 23:1", "Philippians 4:13", "Jeremiah 29:11", "Romans 8:28", "Proverbs 3:5", "Isaiah 40:31", "Joshua 1:9",
        "Matthew 11:28", "Romans 12:2", "Psalms 46:1", "2 Timothy 1:7", "Hebrews 11:1", "Galatians 2:20", "Ephesians 2:8", "1 Corinthians 13:4",
        "Psalms 119:105", "Isaiah 41:10", "Matthew 6:33", "John 14:6", "Romans 5:8", "2 Corinthians 5:17", "Philippians 4:6", "Psalms 37:4",
        "Proverbs 18:10", "John 16:33", "Lamentations 3:22", "Psalms 91:1", "Hebrews 12:2", "James 1:5", "1 Peter 5:7", "Micah 6:8",
        "Romans 10:9", "Matthew 28:19", "John 1:1", "Psalms 27:1", "Isaiah 53:5", "Romans 15:13", "Colossians 3:23", "Deuteronomy 31:6",
        "Psalms 34:8", "John 10:10", "Ephesians 3:20", "1 John 1:9", "Galatians 5:22", "Psalms 121:1", "Proverbs 16:3", "Romans 8:38",
        "Matthew 5:16", "Isaiah 26:3", "John 15:5", "Hebrews 4:12", "Psalms 139:14", "2 Chronicles 7:14", "Joel 2:25", "Mark 11:24",
        "Psalms 103:2", "Zephaniah 3:17", "1 Thessalonians 5:16", "Revelation 21:4", "Habakkuk 3:19", "Acts 1:8", "Psalms 51:10", "Nahum 1:7"]
}
