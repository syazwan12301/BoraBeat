import CoreBluetooth

/// Dua keluarga ARMY Bomb yang ada Bluetooth. Nilai diambil daripada nota komuniti
/// (jjanisheck/army-light dan KarlaMedina97/lightstick-bts-concert-sync).
enum StickFamily: String {
    case v4      // Ver.4  ("BTS_V4 LS")
    case fanlight // Ver.3 dan SE ("BTS LIGHTSTICK3", "BTS LIGHTSTICK_SE", "multiM")

    static let v4Service = CBUUID(string: "0001FE01-0000-1000-8000-00805F9800C4")
    static let v4SessionService = CBUUID(string: "0001FE06-0000-1000-8000-00805F9800C4")
    static let v4Color = CBUUID(string: "0001FF01-0000-1000-8000-00805F9800C4")
    static let v4Session = CBUUID(string: "0001FF13-0000-1000-8000-00805F9800C4")
    static let fanService = CBUUID(string: "00010203-0405-0607-0809-0A0B0C0D1911")
    static let fanColor = CBUUID(string: "00010203-0405-0607-0809-0A0B0C0D2B19")
    static let batteryService = CBUUID(string: "180F")
    static let batteryLevel = CBUUID(string: "2A19")

    static func looksLikeStick(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains("bts_v4") || n.hasPrefix("bbomb-") || n.contains("bts lightstick") || n.contains("multim")
    }

    var label: String { self == .v4 ? "Ver.4" : "Ver.3 / SE" }

    /// V4: tepat 4 byte [R, G, B, fade]. Jangan hantar lebih; paket panjang boleh buat lightstick hang.
    /// Ver.3/SE: 11 byte dengan checksum.
    func packet(r: UInt8, g: UInt8, b: UInt8, fade: UInt8) -> Data {
        switch self {
        case .v4:
            return Data([r, g, b, fade])
        case .fanlight:
            let sum = 0x0B + Int(r) + Int(g) + Int(b)
            return Data([0x01, 0x01, 0x0B, 0x00, 0x00, r, g, b, 0x00, 0x00, UInt8(sum & 0xFF)])
        }
    }
}
