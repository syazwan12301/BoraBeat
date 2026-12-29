import SwiftUI
import UIKit

/// Warna 0...1.
struct RGB: Equatable, Codable {
    var r: Double
    var g: Double
    var b: Double

    init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(_ color: Color) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(RGB.clamp(Double(r)), RGB.clamp(Double(g)), RGB.clamp(Double(b)))
    }

    static let black = RGB(0, 0, 0)
    static let white = RGB(1, 1, 1)
    static let purple = RGB(0.55, 0.0, 1.0)

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
    var luma: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    func scaled(_ k: Double) -> RGB {
        RGB(RGB.clamp(r * k), RGB.clamp(g * k), RGB.clamp(b * k))
    }

    func mixed(with other: RGB, _ t: Double) -> RGB {
        let k = RGB.clamp(t)
        return RGB(r + (other.r - r) * k, g + (other.g - g) * k, b + (other.b - b) * k)
    }

    static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    static func byte(_ x: Double) -> UInt8 { UInt8((clamp(x) * 255).rounded()) }
}
