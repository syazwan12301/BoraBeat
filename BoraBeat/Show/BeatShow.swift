import Combine
import Foundation
import UIKit

struct SetlistSong: Codable, Equatable {
    var title: String
    var bpm: Double
    var duration: Double
    var aliases: [String]?
    /// [saat, tahap]: 0 tanpa vokal, 1 verse, 2 chorus.
    var cues: [[Double]]?
    /// Dinaikkan bila lirik yang disimpan sebelum ni mungkin versi salah.
    var lyricsRevision: Int?

    func section(at time: Double) -> (index: Int, mood: Mood) {
        guard let cues = cues, let i = cues.lastIndex(where: { $0.count == 2 && $0[0] <= max(0, time) }) else {
            return (0, .verse)
        }
        return (i, Mood(rawValue: Int(cues[i][1])) ?? .verse)
    }
}

/// Rasa satu bahagian lagu. Menentukan berapa kerap dan kuat lampu berdegup.
enum Mood: Int {
    case calm, verse, chorus

    /// Beat antara pukulan. Chorus paling rapat, tapi tak pernah lebih laju dari 0.59 saat.
    static func stride(_ mood: Mood, period: Double) -> Int {
        var beats = 1
        while Double(beats) * period < 0.59 { beats *= 2 }
        switch mood {
        case .chorus: return beats
        case .verse: return beats * 2
        case .calm: return beats * 4
        }
    }
}

/// Satu tempat dalam setlist. Slot lagu kejutan ada beberapa pilihan lagu.
struct SetlistSlot: Codable, Identifiable {
    var number: Int
    var encore: Bool
    var songs: [SetlistSong]
    var id: Int { number }
    var isSurprise: Bool { songs.count > 1 }
}

struct Setlist: Codable {
    var name: String
    var slots: [SetlistSlot]

    static let arirang: Setlist = {
        guard let url = Bundle.main.url(forResource: "ArirangSetlist", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode(Setlist.self, from: data) else {
            return Setlist(name: "Setlist", slots: [])
        }
        return list
    }()
}

/// Grid beat dari BPM. Tiada audio, jadi terang dijana dari beat, bukan dari waveform.
struct BeatGrid {
    var bpm: Double
    /// Masa satu beat yang diketahui, dan nombor beat tu.
    var anchor: Double
    var index = 0

    var period: Double {
        var p = 60 / max(30, bpm)
        // Kekalkan kelipan bawah 3 kali sesaat.
        while p < BeatTracker.minGap { p *= 2 }
        return p
    }

    /// Jadikan `time` tepat atas beat, tanpa ulang kiraan warna.
    mutating func align(to time: Double) {
        index += Int(((time - anchor) / period).rounded())
        anchor = time
    }

    /// Chorus: pukulan kuat, warna kerap. Verse: separuh kerap dan lembut.
    /// Tanpa vokal: naik turun perlahan macam ombak.
    func input(at time: Double, section: Int, mood: Mood) -> ShowInput {
        let steps = ((time - anchor) / period).rounded(.down)
        let beat = max(0, index + Int(steps))
        let stride = Mood.stride(mood, period: period)
        let inStride = beat % stride
        let since = max(0, time - anchor - steps * period) + Double(inStride) * period
        let spacing = Double(stride) * period
        let hit = beat / stride
        let isStrong = hit % 2 == 0
        // Warna kekal 4 pukulan, dan bertukar bila masuk bahagian baru.
        let color = section + hit / 4
        switch mood {
        case .calm:
            let swell = 0.5 - 0.5 * cos(2 * .pi * since / spacing)
            return ShowInput(time: time, level: 0.3 + 0.6 * swell, energy: 0.2, colorIndex: color,
                             sinceBeat: since, spacing: spacing, strength: 0)
        case .verse:
            return ShowInput(time: time, level: 0.5, bass: 0.6, energy: 0.5, colorIndex: color,
                             sinceBeat: since, spacing: spacing, strength: isStrong ? 0.6 : 0.4)
        case .chorus:
            return ShowInput(time: time, level: 0.7, bass: isStrong ? 1 : 0.5, energy: 0.8, colorIndex: color,
                             sinceBeat: since, spacing: spacing, strength: isStrong ? 1 : 0.75)
        }
    }
}

/// Main light show setlist ikut jam, tanpa audio. Semua atas main queue.
final class BeatShow: ObservableObject {
    let setlist = Setlist.arirang

    @Published private(set) var position = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var bpm: Double = 120
    /// Fail lagu pengguna yang sepadan, kalau ada.
    @Published private(set) var match: Song?
    @Published private(set) var timeline: SongTimeline?
    @Published var useWaveform = true
    @Published private var choices: [String: Int]

    /// Lagu dalam tab Lagu.
    var library: () -> [Song] = { [] }

    private var grid = BeatGrid(bpm: 120, anchor: 0)
    private var start: Double = 0
    private var taps: [Double] = []
    private let store = UserDefaults.standard
    private let analysis = DispatchQueue(label: "borabeat.setlist", qos: .userInitiated)

    init() {
        choices = store.dictionary(forKey: "surprise") as? [String: Int] ?? [:]
        bpm = savedBPM ?? song?.bpm ?? 120
    }

    var slot: SetlistSlot? {
        setlist.slots.indices.contains(position) ? setlist.slots[position] : nil
    }
    var song: SetlistSong? { slot.map { song(in: $0) } }
    var isCustomBPM: Bool { savedBPM != nil }
    var usesWaveform: Bool { useWaveform && timeline != nil }

    func song(in slot: SetlistSlot) -> SetlistSong {
        slot.songs[min(choice(in: slot), slot.songs.count - 1)]
    }

    func choice(in slot: SetlistSlot) -> Int { max(0, choices[String(slot.number)] ?? 0) }

    func choose(_ index: Int, in slot: SetlistSlot) {
        choices[String(slot.number)] = index
        store.set(choices, forKey: "surprise")
        if slot.number == self.slot?.number { load() }
    }

    // MARK: Butang

    func toggle() {
        if isPlaying { stop() } else { play() }
    }

    func stop() {
        isPlaying = false
        taps = []
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Next masa tengah main terus mula lagu baru.
    func skip(_ step: Int) { select(position + step) }

    func select(_ index: Int) {
        guard setlist.slots.indices.contains(index) else { return }
        position = index
        load()
    }

    /// Masa dalam lagu sekarang, untuk lirik.
    var elapsed: Double? {
        isPlaying ? ProcessInfo.processInfo.systemUptime - start : nil
    }

    /// Baris lirik ditekan: lagu sekarang berada di `time`. Grid BPM kekal pada rentaknya,
    /// sebab permulaan baris tak semestinya tepat atas beat.
    func seek(to time: Double) {
        if !isPlaying { play() }
        start = ProcessInfo.processInfo.systemUptime - time
    }

    /// Ketukan pengguna = beat. Empat ketukan atau lebih turut baiki BPM.
    func tap() {
        let now = ProcessInfo.processInfo.systemUptime
        if !isPlaying { play() }
        if let last = taps.last, now - last > 2 { taps = [] }
        taps.append(now)
        if taps.count > 16 { taps.removeFirst() }

        if usesWaveform, let beats = timeline?.beats,
           let near = beats.min(by: { abs($0 - (now - start)) < abs($1 - (now - start)) }) {
            start = now - near
            return
        }
        grid.align(to: now)
        guard taps.count >= 4, let first = taps.first, let base = song?.bpm else { return }
        var tapped = 60 * Double(taps.count - 1) / (now - first)
        // Ketuk separuh atau dua kali ganda tempo masih lagu yang sama.
        while tapped < base * 0.7 { tapped *= 2 }
        while tapped > base * 1.42 { tapped /= 2 }
        // Jauh dari data: perlukan lebih ketukan sebelum percaya.
        guard abs(tapped / base - 1) < 0.08 || taps.count >= 8 else { return }
        bpm = (tapped * 10).rounded() / 10
        grid.bpm = bpm
        saveBPM(bpm)
    }

    func resetBPM() {
        saveBPM(nil)
        taps = []
        bpm = song?.bpm ?? 120
        grid.align(to: grid.anchor)
        grid.bpm = bpm
    }

    // MARK: Light loop

    func input(at time: Double) -> ShowInput? {
        guard isPlaying else { return nil }
        let section = song?.section(at: time - start) ?? (index: 0, mood: Mood.verse)
        if usesWaveform, let timeline = timeline {
            let t = time - start
            // Konsert selalunya lebih panjang dari fail: lepas habis, sambung ikut BPM.
            if let last = timeline.beats.last, t > last + 1 {
                return BeatGrid(bpm: bpm, anchor: start + last)
                    .input(at: time, section: section.index, mood: section.mood)
            }
            return timeline.input(at: t)
        }
        return grid.input(at: time, section: section.index, mood: section.mood)
    }

    /// Cari fail lagu yang sama dan ambil waveform sebenar.
    func refreshMatch() {
        let found = song.flatMap { wanted in
            library()
                .filter { BeatShow.matches(wanted, $0) }
                .min { $0.title.count < $1.title.count }
        }
        guard found?.id != match?.id else { return }
        match = found
        timeline = nil
        guard let found = found else { return }
        analysis.async { [weak self] in
            let result = try? SongAnalyzer.timeline(for: found.url)
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.match?.id == found.id,
                      let result = result, !result.beats.isEmpty else { return }
                self.timeline = result
            }
        }
    }

    // MARK: Dalaman

    private func play() {
        restart()
        isPlaying = true
        // iOS berhentikan app tanpa audio bila skrin terkunci.
        UIApplication.shared.isIdleTimerDisabled = true
    }

    private func restart() {
        start = ProcessInfo.processInfo.systemUptime
        grid = BeatGrid(bpm: bpm, anchor: start)
        taps = []
    }

    private func load() {
        bpm = savedBPM ?? song?.bpm ?? 120
        restart()
        refreshMatch()
    }

    private var bpmKey: String? { song.map { "bpm-" + $0.title } }

    private var savedBPM: Double? {
        guard let key = bpmKey else { return nil }
        return store.object(forKey: key) as? Double
    }

    private func saveBPM(_ value: Double?) {
        guard let key = bpmKey else { return }
        if let value = value { store.set(value, forKey: key) } else { store.removeObject(forKey: key) }
    }

    private static func matches(_ wanted: SetlistSong, _ song: Song) -> Bool {
        let names = [song.title, song.url.deletingPathExtension().lastPathComponent].map(words)
        return ([wanted.title] + (wanted.aliases ?? [])).map(words).contains { w in
            names.contains { $0.contains(w) }
        }
    }

    /// " run bts " supaya padanan ikut perkataan penuh.
    static func words(_ text: String) -> String {
        let plain = text.precomposedStringWithCanonicalMapping.lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\u{2019}", with: "")
        let parts = plain.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return " " + parts.joined(separator: " ") + " "
    }
}
