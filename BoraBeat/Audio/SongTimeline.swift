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
    var colorSteps: [Int]

    var bpm: Int? {
        guard beats.count > 8, let first = beats.first, let last = beats.last, last > first else { return nil }
        return Int((60 * Double(beats.count - 1) / (last - first)).rounded())
    }

    func input(at time: Double) -> ShowInput {
        let i = Int(((time - start) * fps).rounded())
        guard !level.isEmpty else { return ShowInput(time: time) }
        let k = min(level.count - 1, max(0, i))
        // Binary search: beat terakhir sebelum `time`.
        var lo = 0
        var hi = beats.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if beats[mid] <= time { lo = mid + 1 } else { hi = mid }
        }
        let beat = lo - 1
        return ShowInput(
            time: time,
            level: Double(level[k]),
            bass: Double(bass[k]),
            energy: Double(energy[k]),
            colorIndex: beat >= 0 ? colorSteps[beat] : 0,
            sinceBeat: beat >= 0 ? time - beats[beat] : 10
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

        // Bahagian perlahan tukar warna setiap 4 beat, chorus setiap beat.
        var steps: [Int] = []
        var index = 0
        var held = 0
        for f in beatFrames {
            let every = energy[f] > 0.65 ? 1 : (energy[f] > 0.35 ? 2 : 4)
            if held >= every {
                index += 1
                held = 0
            }
            held += 1
            steps.append(index)
        }
        return SongTimeline(fps: fps, start: start, level: level, bass: bass, energy: energy,
                            beats: beatFrames.map { start + Double($0) / fps }, colorSteps: steps)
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
            .appendingPathComponent("timelines-v1", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return folder.appendingPathComponent("\(url.lastPathComponent)-\(size).plist")
    }
}
