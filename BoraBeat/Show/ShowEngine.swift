import Foundation

/// Apa yang lampu perlu tahu tentang lagu pada satu saat.
struct ShowInput {
    var time: Double
    var level: Double = 0
    var bass: Double = 0
    var energy: Double = 0
    var colorIndex: Int = 0
    var sinceBeat: Double = 10
    /// Jarak ke pukulan seterusnya (saat) dan kuatnya. Pukulan jarang = lampu malap perlahan.
    var spacing: Double = 0.55
    var strength: Double = 1
    /// Kalau ada, ganti pukulan dengan ombak licin (0...1).
    var swell: Double?
}

enum ShowMode: String, CaseIterable, Identifiable {
    case concert, pulse, wave, soft
    var id: String { rawValue }
    var label: String {
        switch self {
        case .concert: return "Konsert"
        case .pulse: return "Degup"
        case .wave: return "Ombak"
        case .soft: return "Lembut"
        }
    }
    var detail: String {
        switch self {
        case .concert: return "Tukar warna ikut beat, makin meriah masa chorus"
        case .pulse: return "Satu warna, berdegup ikut beat"
        case .wave: return "Warna bertukar perlahan-lahan"
        case .soft: return "Satu warna, terang ikut kuat lagu"
        }
    }
}

enum Palette: String, CaseIterable, Identifiable {
    case purple, seven, fire, ocean, custom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .purple: return "Ungu"
        case .seven: return "7 Warna"
        case .fire: return "Api"
        case .ocean: return "Laut"
        case .custom: return "Sendiri"
        }
    }
    func colors(custom: RGB) -> [RGB] {
        switch self {
        case .purple: return [RGB(0.55, 0, 1), RGB(0.85, 0.1, 1), RGB(0.3, 0.05, 1), RGB(1, 0.2, 0.75)]
        case .seven: return [RGB(1, 0.2, 0.55), RGB(1, 1, 1), RGB(1, 0, 0), RGB(0, 0.2, 1),
                             RGB(1, 0.75, 0), RGB(0, 1, 0.2), RGB(0.55, 0, 1)]
        case .fire: return [RGB(1, 0, 0), RGB(1, 0.3, 0), RGB(1, 0.65, 0), RGB(1, 0.1, 0.1)]
        case .ocean: return [RGB(0, 0.15, 1), RGB(0, 0.7, 1), RGB(0, 1, 0.65), RGB(0.2, 0.2, 1)]
        case .custom: return [custom]
        }
    }
}

enum ShowEngine {
    static func color(mode: ShowMode, colors: [RGB], input x: ShowInput) -> RGB {
        guard let first = colors.first else { return .black }
        let pulse = x.swell ?? x.strength * exp(-2.5 * max(0, x.sinceBeat) / max(0.3, x.spacing))
        switch mode {
        case .concert:
            let base = colors[x.colorIndex % colors.count]
            let hit = pulse * (0.5 + 0.5 * x.bass)
            let brightness = 0.12 + 0.33 * x.level + 0.55 * hit
            let sparkle = x.energy > 0.7 ? 0.3 * pulse : 0
            return base.mixed(with: .white, sparkle).scaled(brightness)
        case .pulse:
            return first.scaled(0.10 + 0.20 * x.level + 0.70 * pulse)
        case .wave:
            let position = x.time / 3
            let i = Int(position.rounded(.down))
            let a = colors[wrap(i, colors.count)]
            let b = colors[wrap(i + 1, colors.count)]
            return a.mixed(with: b, position - Double(i)).scaled(0.35 + 0.65 * x.level)
        case .soft:
            return first.scaled(0.20 + 0.80 * x.level)
        }
    }

    /// Lampu tenang masa lagu berhenti.
    static func resting(_ color: RGB, time: Double) -> RGB {
        color.scaled(0.28 + 0.12 * sin(time * 1.2))
    }

    private static func wrap(_ i: Int, _ n: Int) -> Int { ((i % n) + n) % n }
}
