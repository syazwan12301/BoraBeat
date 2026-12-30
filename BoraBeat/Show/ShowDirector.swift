import Combine
import Foundation

enum Source: String, CaseIterable, Identifiable {
    case songs, setlist, mic
    var id: String { rawValue }
    var label: String {
        switch self {
        case .songs: return "Lagu"
        case .setlist: return "Setlist"
        case .mic: return "Mic"
        }
    }
}

final class ShowSettings: ObservableObject {
    @Published var mode: ShowMode { didSet { store.set(mode.rawValue, forKey: "mode") } }
    @Published var palette: Palette { didSet { store.set(palette.rawValue, forKey: "palette") } }
    @Published var custom: RGB {
        didSet { if let d = try? JSONEncoder().encode(custom) { store.set(d, forKey: "custom") } }
    }
    @Published var brightness: Double { didSet { store.set(brightness, forKey: "brightness") } }
    /// Guna warna dan rentak khas untuk lagu yang ada dalam setlist.
    @Published var usesSongLight: Bool { didSet { store.set(usesSongLight, forKey: "songLight") } }
    /// Benar masa jari pegang slider Terang: tunjuk warna penuh yang tetap, bukan show.
    @Published var isAdjustingBrightness = false
    static let brightnessRange = 0.2...1.0
    /// Milisaat. Positif = lampu lebih awal.
    @Published var offset: Double { didSet { store.set(offset, forKey: "offset") } }

    private let store: UserDefaults

    init() {
        let store = UserDefaults.standard
        self.store = store
        mode = ShowMode(rawValue: store.string(forKey: "mode") ?? "") ?? .concert
        palette = Palette(rawValue: store.string(forKey: "palette") ?? "") ?? .purple
        if let d = store.data(forKey: "custom"), let c = try? JSONDecoder().decode(RGB.self, from: d) {
            custom = c
        } else {
            custom = .purple
        }
        let saved = store.object(forKey: "brightness") as? Double ?? 1
        brightness = min(1, max(ShowSettings.brightnessRange.lowerBound, saved))
        offset = store.double(forKey: "offset")
        usesSongLight = store.object(forKey: "songLight") as? Bool ?? true
    }

    var colors: [RGB] { palette.colors(custom: custom) }
}

/// Warna skrin sahaja; diasingkan supaya 30 fps tak lukis semula seluruh app.
final class Glow: ObservableObject {
    @Published var color: RGB = .purple
}

/// Jantung app: 30 kali sesaat, tukar lagu -> warna -> semua lightstick.
final class ShowDirector: ObservableObject {
    let hub = StickHub()
    let player = MusicPlayer()
    let mic = MicListener()
    let beats = BeatShow()
    let settings = ShowSettings()
    let glow = Glow()

    /// Apa yang kawal lampu. Bertukar bila sesuatu dimainkan, bukan bila tab dibuka.
    @Published private(set) var source: Source = .setlist {
        didSet {
            guard source != oldValue else { return }
            if source != .mic { mic.stop(keepSession: source == .songs) }
            if source != .songs { player.pause() }
            if source != .setlist { beats.stop() }
        }
    }

    private var timer: DispatchSourceTimer?
    private var watchers: Set<AnyCancellable> = []
    /// Masa purata warna sampai ke lampu melalui Bluetooth.
    private let radioDelay = 0.05

    init() {
        beats.library = { [player] in player.songs }
        follow(player.$isPlaying, .songs)
        follow(beats.$isPlaying, .setlist)
        follow(mic.$isOn, .mic)
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now(), repeating: .milliseconds(33), leeway: .milliseconds(3))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    deinit { timer?.cancel() }

    /// Tab dibuka: tunjuk warna tab tu, tapi jangan ganggu yang tengah main.
    func browse(_ tab: AppTab) {
        guard !player.isPlaying, !beats.isPlaying, !mic.isOn else { return }
        switch tab {
        case .setlist: source = .setlist
        case .songs: source = .songs
        case .mic: source = .mic
        case .light: break
        }
    }

    private func follow(_ isOn: Published<Bool>.Publisher, _ source: Source) {
        isOn.removeDuplicates()
            .filter { $0 }
            .sink { [weak self] _ in self?.source = source }
            .store(in: &watchers)
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let light = songLight
        let set = light?.rgb ?? []
        let colors = set.isEmpty ? settings.colors : set
        let mode = set.isEmpty ? settings.mode : .concert
        let color: RGB
        if settings.isAdjustingBrightness {
            color = colors[0]
        } else if source == .mic && mic.isOn {
            color = ShowEngine.color(mode: mode, colors: colors, input: mic.input(now: now))
        } else if source == .songs && player.isPlaying, let timeline = player.timeline {
            let t = player.audibleTime + radioDelay + settings.offset / 1000
            color = ShowEngine.color(mode: mode, colors: colors, input: timeline.input(at: t))
        } else if source == .setlist,
                  let input = beats.input(at: now + radioDelay + settings.offset / 1000, style: light?.style ?? .hit) {
            color = ShowEngine.color(mode: mode, colors: colors, input: input)
        } else {
            color = ShowEngine.resting(colors[0], time: now)
        }
        // Skrin dan lampu guna warna yang sama, jadi preview ikut slider Terang.
        let visible = color.scaled(settings.brightness)
        glow.color = visible
        hub.show(ledColor(visible))
    }

    private var songLight: SongLight? {
        guard settings.usesSongLight else { return nil }
        switch source {
        case .setlist: return beats.song?.light
        case .songs: return player.current.flatMap { beats.light(for: $0) }
        case .mic: return nil
        }
    }

    /// Mata nampak LED 30% macam dah terang, jadi gelapkan bahagian bawah sikit.
    private func ledColor(_ c: RGB) -> RGB {
        let peak = max(c.r, c.g, c.b)
        guard peak > 0 else { return .black }
        return c.scaled(pow(peak, 0.7))
    }
}
