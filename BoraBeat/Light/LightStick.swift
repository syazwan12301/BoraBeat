import Combine
import CoreBluetooth
import Foundation
import QuartzCore

/// Sambungan Bluetooth ke lightstick. Semua kerja jalan atas main queue.
final class LightStick: NSObject, ObservableObject {
    enum State: Equatable {
        case idle
        case scanning
        case connecting
        case ready
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var name: String = ""
    @Published private(set) var battery: Int?
    @Published private(set) var family: StickFamily?
    @Published private(set) var canStopBlinking = false

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var colorChar: CBCharacteristic?
    private var sessionChar: CBCharacteristic?
    private var wantsConnection = false
    private var scanTimeout: DispatchWorkItem?

    private var writing = false
    private var lastWrite: CFTimeInterval = 0
    private var lastSent: RGB?
    private var gap: CFTimeInterval = 0.03

    // MARK: Butang dalam app

    func connect() {
        wantsConnection = true
        state = .scanning
        if let central = central {
            if central.state == .poweredOn {
                startScan()
            } else {
                reportBluetooth(central.state)
            }
        } else {
            // Prompt izin Bluetooth keluar di sini, bukan masa app baru buka.
            central = CBCentralManager(delegate: self, queue: .main)
        }
    }

    func disconnect() {
        wantsConnection = false
        scanTimeout?.cancel()
        central?.stopScan()
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        clearLink()
        peripheral = nil
        state = .idle
    }

    /// Ver.4 sahaja: kalau lampu masih kelip biru lepas connect. Lightstick akan
    /// putus sekejap lalu app sambung balik sendiri. Jangan guna untuk setiap warna.
    func stopBlinking() {
        guard state == .ready, let p = peripheral, let s = sessionChar else { return }
        p.writeValue(Data([0x01]), for: s, type: .withoutResponse)
    }

    // MARK: Hantar warna

    /// Boleh panggil 30 kali sesaat. Warna yang lapuk dibuang, jadi lampu tak ketinggalan.
    func show(_ color: RGB) {
        guard state == .ready, let p = peripheral, let c = colorChar, let family = family else { return }
        let now = CACurrentMediaTime()
        if writing && now - lastWrite > 1 { writing = false }
        guard !writing, now - lastWrite >= gap else { return }
        if color == lastSent && now - lastWrite < 2 { return }

        // Naik terang = terus; turun atau tukar warna = biar lampu fade sikit.
        let jump = color.luma - (lastSent?.luma ?? 0)
        let fade: UInt8 = jump > 0.12 ? 0 : 1
        let data = family.packet(r: RGB.byte(color.r), g: RGB.byte(color.g), b: RGB.byte(color.b), fade: fade)

        if c.properties.contains(.write) && family == .v4 {
            writing = true
            p.writeValue(data, for: c, type: .withResponse)
        } else {
            guard p.canSendWriteWithoutResponse else { return }
            p.writeValue(data, for: c, type: .withoutResponse)
        }
        lastWrite = now
        lastSent = color
    }

    // MARK: Dalaman

    private func startScan() {
        guard let central = central else { return }
        let known = central.retrieveConnectedPeripherals(withServices: [StickFamily.v4Service, StickFamily.fanService])
        if let p = known.first {
            attach(p)
            return
        }
        state = .scanning
        // Ver.4 tak iklankan service UUID, jadi scan semua dan tapis ikut nama.
        central.scanForPeripherals(withServices: nil, options: nil)
        scanTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.state == .scanning else { return }
            self.central?.stopScan()
            self.wantsConnection = false
            self.state = .failed("Tak jumpa. Pastikan lampu kelip biru dan app rasmi dah tutup.")
        }
        scanTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
    }

    private func attach(_ p: CBPeripheral) {
        scanTimeout?.cancel()
        central?.stopScan()
        peripheral = p
        p.delegate = self
        name = p.name ?? name
        state = .connecting
        central?.connect(p, options: nil)
    }

    private func clearLink() {
        colorChar = nil
        sessionChar = nil
        canStopBlinking = false
        writing = false
        lastSent = nil
        battery = nil
        gap = 0.03
    }

    private func reportBluetooth(_ s: CBManagerState) {
        switch s {
        case .poweredOff:
            state = .failed("Bluetooth iPhone tengah off.")
        case .unauthorized:
            state = .failed("Izinkan Bluetooth di Settings > BoraBeat.")
        case .unsupported:
            state = .failed("Peranti ni takde Bluetooth LE. Simulator pun tak boleh.")
        default:
            break
        }
    }
}

extension LightStick: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            if wantsConnection { startScan() }
        } else {
            clearLink()
            if wantsConnection { reportBluetooth(central.state) }
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard state == .scanning else { return }
        let advertised = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let found = advertised ?? peripheral.name ?? ""
        guard StickFamily.looksLikeStick(found) else { return }
        name = found
        attach(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([
            StickFamily.v4Service, StickFamily.v4SessionService,
            StickFamily.fanService, StickFamily.batteryService
        ])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        clearLink()
        state = .failed("Gagal connect. Off dan on balik lightstick, lepas tu cuba lagi.")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral == self.peripheral else { return }
        clearLink()
        if wantsConnection {
            // Putus tanpa disuruh (jauh, atau lepas stopBlinking): tunggu dan sambung balik.
            state = .connecting
            central.connect(peripheral, options: nil)
        } else {
            state = .idle
        }
    }
}

extension LightStick: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let services = peripheral.services ?? []
        let isStick = services.contains { $0.uuid == StickFamily.v4Service || $0.uuid == StickFamily.fanService }
        guard error == nil, isStick else {
            disconnect()
            state = .failed("Peranti ni bukan ARMY Bomb yang app ni kenal.")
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
