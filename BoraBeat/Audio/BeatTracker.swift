import Foundation

/// Cari beat untuk satu lagu penuh: anggar tempo, lepas tu pilih rantaian beat
/// terbaik (dynamic programming, kaedah Ellis 2007).
enum BeatTracker {
    /// Had 170 BPM dan jarak minimum ini memastikan lampu kelip bawah 3 kali sesaat.
    static let minGap = 0.335

    static func track(_ flux: [Float], fps: Double) -> [Int] {
        let n = flux.count
        guard n > Int(fps * 4) else { return [] }
        let onset = normalise(flux, radius: Int(fps * 0.5))
        guard onset.contains(where: { $0 > 0 }) else { return [] }
        let period = tempoPeriod(onset, fps: fps)

        let tightness = 100.0
        var score = [Double](repeating: 0, count: n)
        var back = [Int](repeating: -1, count: n)
        let near = max(1, Int((period * 0.5).rounded()))
        let far = Int((period * 2).rounded())
        var penalty = [Double](repeating: 0, count: far + 1)
        for d in near...far {
            let x = log(Double(d) / period)
            penalty[d] = -tightness * x * x
        }
        for t in 0..<n {
            var best = 0.0
            var bestIndex = -1
            if t >= near {
                for d in near...min(far, t) {
                    let s = score[t - d] + penalty[d]
                    if s > best {
                        best = s
                        bestIndex = t - d
                    }
                }
            }
            score[t] = onset[t] + best
            back[t] = bestIndex
        }

        let tail = max(0, n - Int(period.rounded()))
        var t = tail
        for i in tail..<n where score[i] > score[t] { t = i }
        var beats: [Int] = []
        while t >= 0 {
            beats.append(t)
            t = back[t]
        }
        beats.reverse()

        var kept: [Int] = []
        for b in beats {
            if let last = kept.last, Double(b - last) / fps < minGap { continue }
            kept.append(b)
        }
        return kept
    }

    static func normalise(_ x: [Float], radius: Int) -> [Double] {
        let n = x.count
        var prefix = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { prefix[i + 1] = prefix[i] + Double(x[i]) }
        var out = [Double](repeating: 0, count: n)
        var energy = 0.0
        for i in 0..<n {
            let a = max(0, i - radius)
            let b = min(n, i + radius + 1)
            let mean = (prefix[b] - prefix[a]) / Double(b - a)
            out[i] = max(0, Double(x[i]) - mean)
            energy += out[i] * out[i]
        }
        let scale = (energy / Double(n)).squareRoot()
        guard scale > 1e-9 else { return [Double](repeating: 0, count: n) }
        return out.map { $0 / scale }
    }

    /// Panjang satu beat dalam unit frame.
    static func tempoPeriod(_ onset: [Double], fps: Double) -> Double {
        let n = onset.count
        let shortest = max(2, Int((fps * 60 / 170).rounded(.up)))
        let longest = min(n / 2, Int(fps * 60 / 60))
        guard longest > shortest else { return fps * 0.5 }
        func correlation(_ lag: Int) -> Double {
            guard lag < n else { return 0 }
            var sum = 0.0
            for i in lag..<n { sum += onset[i] * onset[i - lag] }
            return sum / Double(n - lag)
        }
        var values = [Double](repeating: 0, count: longest + 2)
        for lag in (shortest - 1)...(longest + 1) { values[lag] = correlation(lag) }
        var bestLag = shortest
        var bestValue = -Double.infinity
        for lag in shortest...longest {
            let octaves = log2(Double(lag) / (fps * 0.5))
            let weighted = values[lag] * exp(-0.5 * octaves * octaves)
            if weighted > bestValue {
                bestValue = weighted
                bestLag = lag
            }
        }
        let a = values[bestLag - 1], b = values[bestLag], c = values[bestLag + 1]
        let curve = a - 2 * b + c
        let shift = curve < 0 ? min(0.5, max(-0.5, 0.5 * (a - c) / curve)) : 0
        return Double(bestLag) + shift
    }
}
