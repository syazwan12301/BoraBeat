import AVFoundation
import Combine
import Foundation

/// Dengar lagu dari mana-mana (Spotify, YouTube, TV, konsert) guna mic.
/// Bunyi dianalisis terus dan tak disimpan.
final class MicListener: ObservableObject {
    @Published private(set) var isOn = false
    @Published var message: String?

    /// Dibaca oleh light loop di main queue.
    private(set) var latest = ShowInput(time: 0)
    private var lastBeat: Double = -10
    private var engine: AVAudioEngine?
    private var observer: NSObjectProtocol?

    func start() {
        guard !isOn else { return }
        AVAudioApplication.requestRecordPermission { [weak self] allowed in
            DispatchQueue.main.async { [weak self] in
                if allowed {
                    self?.begin()
                } else {
                    self?.message = "Izinkan Microphone di Settings > BoraBeat."
                }
            }
        }
    }

    /// `keepSession`: lagu baru mula main, jadi jangan matikan sesi audio dia.
    func stop(keepSession: Bool = false) {
        guard isOn else { return }
        teardown()
        isOn = false
        if keepSession { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Input untuk masa sekarang, dengan umur beat yang dikira semula.
    func input(now: Double) -> ShowInput {
        var x = latest
        x.time = now
        x.sinceBeat = now - lastBeat
        return x
    }

    private func begin() {
        do {
            let session = AVAudioSession.sharedInstance()
            // mixWithOthers: Spotify / YouTube terus main masa kita mendengar.
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                message = "Mic tengah diguna app lain."
                return
            }
            let detector = LiveDetector(sampleRate: format.sampleRate)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                guard let data = buffer.floatChannelData else { return }
                let now = ProcessInfo.processInfo.systemUptime
                guard let result = detector.push(data[0], count: Int(buffer.frameLength), now: now) else { return }
                DispatchQueue.main.async { [weak self] in self?.accept(result) }
            }
            engine.prepare()
            try engine.start()
            self.engine = engine
            observer = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
            ) { [weak self] _ in
                // Contoh: AirPods baru connect. Bina semula dengan format baru.
                self?.teardown()
                self?.begin()
            }
            isOn = true
        } catch {
            teardown()
            isOn = false
            message = "Mic tak dapat dimulakan: \(error.localizedDescription)"
        }
    }

    private func teardown() {
        if let observer = observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func accept(_ r: LiveDetector.Result) {
        guard isOn else { return }
        latest.level = r.level
        latest.bass = r.bass
        latest.energy = r.energy
        latest.colorIndex = r.colorIndex
        if let beat = r.beat { lastBeat = beat }
    }
}

/// Beat detection langsung. Hanya disentuh oleh thread tap.
final class LiveDetector {
    struct Result {
        var level: Double
        var bass: Double
        var energy: Double
        var colorIndex: Int
        var beat: Double?
    }

    private let analyzer: SpectrumAnalyzer
    private let sampleRate: Double
    private var pending: [Float] = []
    private var history: [Float] = []
    private var levelPeak: Float = 0.01
    private var bassPeak: Float = 0.1
    private var energy: Double = 0
    private var smoothLevel: Double = 0
    private var lastBeat: Double = -10
    private var colorIndex = 0
    private var held = 0

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        analyzer = SpectrumAnalyzer(sampleRate: sampleRate)
    }

    func push(_ samples: UnsafePointer<Float>, count: Int, now: Double) -> Result? {
        pending.append(contentsOf: UnsafeBufferPointer(start: samples, count: count))
        var result: Result?
        var beat: Double?
        var offset = 0
        while offset + SpectrumAnalyzer.size <= pending.count {
            let frame = pending.withUnsafeBufferPointer { analyzer.process($0.baseAddress! + offset) }
            offset += SpectrumAnalyzer.hop
            let time = now - Double(pending.count - offset) / sampleRate
            if step(frame, time: time) { beat = time }
            result = Result(level: min(1, smoothLevel),
                            bass: Double(min(1, frame.bass / bassPeak)),
                            energy: energy, colorIndex: colorIndex, beat: beat)
        }
        pending.removeFirst(offset)
        return result
    }

    private func step(_ frame: AudioFrame, time: Double) -> Bool {
        levelPeak = max(0.004, frame.level, levelPeak * 0.9985)
        bassPeak = max(0.05, frame.bass, bassPeak * 0.9985)
        let relative = Double(frame.level / levelPeak)
        energy += (relative - energy) * 0.02
        smoothLevel += (relative - smoothLevel) * 0.2

        let mean = history.isEmpty ? 0 : history.reduce(0, +) / Float(history.count)
        let variance = history.isEmpty ? 0 : history.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(history.count)
        let threshold = mean + 1.4 * variance.squareRoot() + 0.3
        history.append(frame.flux)
        if history.count > 55 { history.removeFirst() }

        // Bunyi terlalu perlahan dikira senyap.
        guard history.count > 20, frame.level > 0.003, frame.flux > threshold,
              time - lastBeat >= BeatTracker.minGap else { return false }
        lastBeat = time
        let every = energy > 0.55 ? 1 : (energy > 0.35 ? 2 : 4)
        if held >= every {
            colorIndex += 1
            held = 0
        }
        held += 1
        return true
    }
}
