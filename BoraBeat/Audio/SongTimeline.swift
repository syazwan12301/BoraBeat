import AVFoundation
import Foundation

/// Hasil analisis satu lagu. Dibuat sekali lalu disimpan, jadi lampu boleh ikut
/// beat tepat pada masanya dan tak perlu teka masa lagu tengah main.
struct SongTimeline: Codable {
    var fps: Double
    var start: Double
    var level: [Float]
    var bass: [Float]
    var energy: [Float]
    var beats: [Double]
    /// Beat yang betul-betul dipukul lampu, ikut bahagian lagu.
    var hits: [Hit]

    struct Hit: Codable {
        var time: Double
        var spacing: Double
        var strength: Double
        var color: Int
    }

    var bpm: Int? {
        guard beats.count > 8, let first = beats.first, let last = beats.last, last > first else { return nil }
        return Int((60 * Double(beats.count - 1) / (last - first)).rounded())
    }

    func input(at time: Double) -> ShowInput {
        let i = Int(((time - start) * fps).rounded())
        guard !level.isEmpty else { return ShowInput(time: time) }
        let k = min(level.count - 1, max(0, i))
        // Binary search: pukulan terakhir sebelum `time`.
        var lo = 0
        var hi = hits.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if hits[mid].time <= time { lo = mid + 1 } else { hi = mid }
        }
        let hit = lo > 0 ? hits[lo - 1] : nil
        return ShowInput(
            time: time,
            level: Double(level[k]),
            bass: Double(bass[k]),
            energy: Double(energy[k]),
            colorIndex: hit?.color ?? 0,
            sinceBeat: hit.map { time - $0.time } ?? 10,
            spacing: hit?.spacing ?? 0.55,
            strength: hit?.strength ?? 0
        )
    }

    static func build(frames: [AudioFrame], sampleRate: Double) -> SongTimeline {
        let fps = sampleRate / Double(SpectrumAnalyzer.hop)
        let start = Double(SpectrumAnalyzer.size) / 2 / sampleRate
        // Dilicinkan supaya lampu tak berkelip laju ikut setiap riak bunyi.
        let level = scaled(smooth(frames.map { $0.level }, radius: Int(fps * 0.15)), low: 0.02, high: 0.95)
        let bass = scaled(frames.map { $0.bass }, low: 0.10, high: 0.95)
        let energy = scaled(smooth(frames.map { $0.level }, radius: Int(fps * 2)), low: 0.10, high: 0.90)
        let beatFrames = BeatTracker.track(frames.map { $0.flux }, fps: fps)

        let beats = beatFrames.map { start + Double($0) / fps }
        let mood = scaled(smooth(frames.map { $0.level }, radius: Int(fps * 4)), low: 0.10, high: 0.90)
        return SongTimeline(fps: fps, start: start, level: level, bass: bass, energy: energy, beats: beats,
                            hits: hits(beats: beats, bass: beatFrames.map { bass[$0] }, mood: beatFrames.map { mood[$0] }))
    }

    /// Pilih beat mana yang dipukul: chorus rapat dan kuat, bahagian perlahan jarang dan lembut.
    static func hits(beats: [Double], bass: [Float], mood: [Float]) -> [Hit] {
        guard beats.count > 1 else {
            return beats.map { Hit(time: $0, spacing: 1, strength: 0.6, color: 0) }
        }
        let gaps = zip(beats.dropFirst(), beats).map { $0 - $1 }.sorted()
        let period = gaps[gaps.count / 2]
        // Beat pertama bar: kedudukan dengan bass paling kuat.
        let cycle = Mood.stride(.calm, period: period)
        var weight = [Float](repeating: 0, count: cycle)
        for (i, b) in bass.enumerated() { weight[i % cycle] += b }
        let phase = weight.indices.max { weight[$0] < weight[$1] } ?? 0

        var out: [Hit] = []
        var color = 0
        var held = 0
        var last = Mood.calm
        for i in beats.indices {
            let now: Mood = mood[i] > 0.65 ? .chorus : (mood[i] > 0.35 ? .verse : .calm)
            let stride = Mood.stride(now, period: period)
            let place = i - phase + cycle
            guard place % stride == 0 else { continue }
            if held >= 4 || (now == .chorus && last != .chorus) {
                color += 1
                held = 0
            }
            held += 1
            last = now
            let isStrong = (place / stride) % 2 == 0
            let strength: Double
            switch now {
            case .chorus: strength = isStrong ? 1 : 0.75
            case .verse: strength = isStrong ? 0.6 : 0.4
            case .calm: strength = 0.3
            }
            out.append(Hit(time: beats[i], spacing: Double(stride) * period, strength: strength, color: color))
        }
        return out
    }

    static func scaled(_ x: [Float], low: Double, high: Double) -> [Float] {
        guard !x.isEmpty else { return [] }
        let sorted = x.sorted()
        let a = sorted[Int(Double(sorted.count - 1) * low)]
        let b = sorted[Int(Double(sorted.count - 1) * high)]
        guard b - a > 1e-6 else { return x.map { _ in 0 } }
        return x.map { min(1, max(0, ($0 - a) / (b - a))) }
    }

    static func smooth(_ x: [Float], radius: Int) -> [Float] {
        let n = x.count
        var prefix = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { prefix[i + 1] = prefix[i] + Double(x[i]) }
        return (0..<n).map { i in
            let a = max(0, i - radius)
            let b = min(n, i + radius + 1)
            return Float((prefix[b] - prefix[a]) / Double(b - a))
        }
    }
}

enum SongAnalyzer {
    /// Lambat (lebih kurang sesaat dua); panggil dari background.
    static func timeline(for url: URL) throws -> SongTimeline {
        let cache = cacheURL(for: url)
        if let data = try? Data(contentsOf: cache),
           let saved = try? PropertyListDecoder().decode(SongTimeline.self, from: data) {
            return saved
        }
        let result = try analyse(url)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        if let data = try? encoder.encode(result) { try? data.write(to: cache) }
        return result
    }

    private static func analyse(_ url: URL) throws -> SongTimeline {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let chunk: AVAudioFrameCount = 65_536
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let analyzer = SpectrumAnalyzer(sampleRate: format.sampleRate)
        let channels = Int(format.channelCount)
        var pending: [Float] = []
        var frames: [AudioFrame] = []
        while file.framePosition < file.length {
            try file.read(into: buffer, frameCount: chunk)
            let count = Int(buffer.frameLength)
            guard count > 0, let data = buffer.floatChannelData else { break }
            for i in 0..<count {
                var sum: Float = 0
                for c in 0..<channels { sum += data[c][i] }
                pending.append(sum / Float(channels))
            }
            var offset = 0
            pending.withUnsafeBufferPointer { p in
                while offset + SpectrumAnalyzer.size <= p.count {
                    frames.append(analyzer.process(p.baseAddress! + offset))
                    offset += SpectrumAnalyzer.hop
                }
            }
            pending.removeFirst(offset)
        }
        return SongTimeline.build(frames: frames, sampleRate: format.sampleRate)
    }

    private static func cacheURL(for url: URL) -> URL {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("timelines-v2", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return folder.appendingPathComponent("\(url.lastPathComponent)-\(size).plist")
    }
}
