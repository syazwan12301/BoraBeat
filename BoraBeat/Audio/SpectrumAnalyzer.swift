import Accelerate
import Foundation

struct AudioFrame {
    var flux: Float   // seberapa banyak bunyi "naik" berbanding frame sebelum
    var bass: Float
    var level: Float
}

/// FFT 2048 -> 24 band. Diguna untuk fail lagu dan juga mic.
final class SpectrumAnalyzer {
    static let size = 2048
    static let hop = 1024
    static let bandCount = 24

    private let half = SpectrumAnalyzer.size / 2
    private let log2n: vDSP_Length = 11
    private let setup: FFTSetup
    private var window = [Float](repeating: 0, count: SpectrumAnalyzer.size)
    private var windowed = [Float](repeating: 0, count: SpectrumAnalyzer.size)
    private var real = [Float](repeating: 0, count: SpectrumAnalyzer.size / 2)
    private var imag = [Float](repeating: 0, count: SpectrumAnalyzer.size / 2)
    private var power = [Float](repeating: 0, count: SpectrumAnalyzer.size / 2)
    private var previous = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var bands: [Range<Int>] = []
    private var bassBands = 0
    private var primed = false

    init(sampleRate: Double) {
        setup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
        vDSP_hann_window(&window, vDSP_Length(SpectrumAnalyzer.size), Int32(vDSP_HANN_NORM))
        let binWidth = sampleRate / Double(SpectrumAnalyzer.size)
        let low = 35.0
        let high = min(10_000.0, sampleRate * 0.45)
        var start = 1
        for i in 1...SpectrumAnalyzer.bandCount {
            let edge = low * pow(high / low, Double(i) / Double(SpectrumAnalyzer.bandCount))
            let end = min(half, max(start + 1, Int((edge / binWidth).rounded())))
            bands.append(start..<end)
            if Double(end) * binWidth <= 170 { bassBands = i }
            start = min(end, half - 1)
        }
        bassBands = max(1, bassBands)
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    /// `samples` mesti ada sekurang-kurangnya 2048 nilai mono.
    func process(_ samples: UnsafePointer<Float>) -> AudioFrame {
        let n = SpectrumAnalyzer.size
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(n))
        vDSP_vmul(samples, 1, window, 1, &windowed, 1, vDSP_Length(n))

        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { cp in
                        vDSP_ctoz(cp, 2, &split, 1, vDSP_Length(n / 2))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
                vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(n / 2))
            }
        }

        var flux: Float = 0
        var bass: Float = 0
        let scale = 1 / Float(n)
        for (i, band) in bands.enumerated() {
            var sum: Float = 0
            for k in band { sum += power[k] }
            let magnitude = (sum / Float(band.count)).squareRoot() * scale
            let value = log1p(1000 * magnitude)
            let rise = value - previous[i]
            if primed && rise > 0 { flux += i < bassBands ? rise * 1.5 : rise }
            if i < bassBands { bass += value }
            previous[i] = value
        }
        primed = true
        return AudioFrame(flux: flux, bass: bass / Float(bassBands), level: rms)
    }
}
