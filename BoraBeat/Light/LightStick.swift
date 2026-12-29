import Combine
import CoreBluetooth
import Foundation
import QuartzCore

/// Satu lightstick yang disambung. StickHub yang uruskan scan dan sambungan;
/// kelas ni urus servis, bateri dan hantar warna. Semua kerja jalan atas main queue.
final class LightStick: NSObject, ObservableObject, Identifiable {
    enum State: Equatable {
        case connecting
        case ready
        case failed(String)
    }

    let id: UUID
    /// Nombor dalam app, sebab semua lightstick versi sama guna nama Bluetooth yang sama.
    let number: Int
    let name: String

    @Published private(set) var state: State = .connecting
    @Published private(set) var battery: Int?
    @Published private(set) var family: StickFamily?
    @Published private(set) var canStopBlinking = false

    private(set) var peripheral: CBPeripheral
    /// Dipanggil bila peranti yang disambung rupanya bukan lightstick.
    var onRejected: ((LightStick) -> Void)?

    private var colorChar: CBCharacteristic?
    private var sessionChar: CBCharacteristic?

    // Setiap lampu ada rentak hantar sendiri, jadi yang perlahan tak tahan yang lain.
    private var writing = false
    private var lastWrite: CFTimeInterval = 0
    private var lastSent: RGB?
    private var gap: CFTimeInterval = 0.03
    private var identifyStart: CFTimeInterval?

    init(peripheral: CBPeripheral, name: String, number: Int) {
        self.id = peripheral.identifier
        self.peripheral = peripheral
        self.name = name
        self.number = number
        super.init()
        peripheral.delegate = self
    }

    // MARK: Dipanggil oleh StickHub

    /// Sedia untuk sambungan baru. Objek peripheral boleh bertukar lepas Bluetooth reset.
    func prepare(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        clearLink()
        state = .connecting
    }

    func didConnect() {
        peripheral.discoverServices([
            StickFamily.v4Service, StickFamily.v4SessionService,
            StickFamily.fanService, StickFamily.batteryService
        ])
    }

    func fail(_ reason: String) {
        clearLink()
        state = .failed(reason)
    }

    // MARK: Butang dalam app

    /// Kelip putih 3 kali supaya nampak lampu mana satu.
    func identify() {
        guard state == .ready else { return }
        identifyStart = CACurrentMediaTime()
    }

    /// Ver.4 sahaja: kalau lampu masih kelip biru lepas connect. Lightstick akan
    /// putus sekejap lalu app sambung balik sendiri. Jangan guna untuk setiap warna.
    func stopBlinking() {
        guard state == .ready, let s = sessionChar else { return }
        peripheral.writeValue(Data([0x01]), for: s, type: .withoutResponse)
    }

    // MARK: Hantar warna

    /// Boleh panggil 30 kali sesaat. Warna yang lapuk dibuang, jadi lampu tak ketinggalan.
    func show(_ showColor: RGB) {
        guard state == .ready, let c = colorChar, let family = family else { return }
        let now = CACurrentMediaTime()
        let color = identifyColor(now: now) ?? showColor
        if writing && now - lastWrite > 1 { writing = false }
        guard !writing, now - lastWrite >= gap else { return }
        if color == lastSent && now - lastWrite < 2 { return }

        // Naik terang = terus; turun atau tukar warna = biar lampu fade sikit.
        let jump = color.luma - (lastSent?.luma ?? 0)
        let fade: UInt8 = jump > 0.12 ? 0 : 1
        let data = family.packet(r: RGB.byte(color.r), g: RGB.byte(color.g), b: RGB.byte(color.b), fade: fade)

        if c.properties.contains(.write) && family == .v4 {
            writing = true
            peripheral.writeValue(data, for: c, type: .withResponse)
        } else {
            guard peripheral.canSendWriteWithoutResponse else { return }
            peripheral.writeValue(data, for: c, type: .withoutResponse)
        }
        lastWrite = now
        lastSent = color
    }

    // MARK: Dalaman

    private func identifyColor(now: CFTimeInterval) -> RGB? {
        guard let start = identifyStart else { return nil }
        let t = now - start
        guard t < 1.8 else {
            identifyStart = nil
            return nil
        }
        return t.truncatingRemainder(dividingBy: 0.6) < 0.3 ? .white : .black
    }

    private func clearLink() {
        colorChar = nil
        sessionChar = nil
        canStopBlinking = false
        writing = false
        lastSent = nil
        identifyStart = nil
        battery = nil
        gap = 0.03
    }
}

extension LightStick: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let services = peripheral.services ?? []
        let isStick = services.contains { $0.uuid == StickFamily.v4Service || $0.uuid == StickFamily.fanService }
        guard error == nil, isStick else {
            fail("Peranti ni bukan ARMY Bomb yang app ni kenal.")
            onRejected?(self)
            return
        }
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            switch c.uuid {
            case StickFamily.v4Color:
                colorChar = c
                family = .v4
                state = .ready
            case StickFamily.fanColor:
                colorChar = c
                family = .fanlight
                state = .ready
            case StickFamily.v4Session:
                sessionChar = c
                canStopBlinking = true
            case StickFamily.batteryLevel:
                peripheral.readValue(for: c)
                if c.properties.contains(.notify) { peripheral.setNotifyValue(true, for: c) }
            default:
                break
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == StickFamily.batteryLevel,
              let level = characteristic.value?.first, level <= 100 else { return }
        battery = Int(level)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == StickFamily.v4Color else { return }
        writing = false
        // Kalau ada ralat, perlahankan; lepas tu laju balik sikit-sikit.
        gap = error == nil ? max(0.03, gap * 0.9) : 0.12
    }
}
