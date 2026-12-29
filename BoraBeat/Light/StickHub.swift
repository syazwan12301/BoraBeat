import Combine
import CoreBluetooth
import Foundation

/// Lightstick yang nampak masa scan tapi belum disambung.
struct FoundStick: Identifiable {
    let peripheral: CBPeripheral
    let name: String
    /// Kekuatan isyarat (dBm). Nil kalau iPhone dah pegang sambungan ke lampu tu.
    let rssi: Int?
    var id: UUID { peripheral.identifier }
}

/// Cari dan pegang sambungan ke banyak lightstick serentak. Semua atas main queue.
final class StickHub: NSObject, ObservableObject {
    @Published private(set) var sticks: [LightStick] = []
    @Published private(set) var found: [FoundStick] = []
    @Published private(set) var isScanning = false
    @Published private(set) var problem: String?

    private var central: CBCentralManager?
    private var wantsScan = false
    private var scanTimeout: DispatchWorkItem?
    private var watchers: [UUID: AnyCancellable] = [:]

    var readyCount: Int { sticks.filter { $0.state == .ready }.count }

    // MARK: Scan

    func scan() {
        wantsScan = true
        problem = nil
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

    func stopScan() {
        wantsScan = false
        isScanning = false
        scanTimeout?.cancel()
        if central?.state == .poweredOn { central?.stopScan() }
    }

    // MARK: Sambungan

    func connect(_ item: FoundStick) {
        guard let central = central, central.state == .poweredOn, stickWith(item.id) == nil else { return }
        found.removeAll { $0.id == item.id }
        let used = Set(sticks.map(\.number))
        let number = (1...).first { !used.contains($0) } ?? sticks.count + 1
        let stick = LightStick(peripheral: item.peripheral, name: item.name, number: number)
        stick.onRejected = { [weak self] in self?.central?.cancelPeripheralConnection($0.peripheral) }
        // Skrin ringkasan ikut perubahan setiap lampu.
        watchers[stick.id] = stick.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        sticks.append(stick)
        sticks.sort { $0.number < $1.number }
        central.connect(item.peripheral, options: nil)
    }

    func connectAll() {
        for item in found { connect(item) }
    }

    func retry(_ stick: LightStick) {
        guard let central = central, central.state == .poweredOn else { return }
        stick.prepare(stick.peripheral)
        central.connect(stick.peripheral, options: nil)
    }

    func disconnect(_ stick: LightStick) {
        watchers[stick.id] = nil
        sticks.removeAll { $0.id == stick.id }
        if central?.state == .poweredOn { central?.cancelPeripheralConnection(stick.peripheral) }
    }

    func disconnectAll() {
        for stick in sticks { disconnect(stick) }
    }

    /// Warna sama ke semua lampu yang dah sedia.
    func show(_ color: RGB) {
        for stick in sticks { stick.show(color) }
    }

    // MARK: Dalaman

    private func stickWith(_ id: UUID) -> LightStick? { sticks.first { $0.id == id } }

    private func startScan() {
        guard let central = central else { return }
        found = central
            .retrieveConnectedPeripherals(withServices: [StickFamily.v4Service, StickFamily.fanService])
            .filter { stickWith($0.identifier) == nil }
            .map { FoundStick(peripheral: $0, name: $0.name ?? "ARMY Bomb", rssi: nil) }
        isScanning = true
        // Ver.4 tak iklankan service UUID, jadi scan semua dan tapis ikut nama.
        central.scanForPeripherals(withServices: nil, options: nil)
        scanTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.isScanning else { return }
            self.stopScan()
            if self.found.isEmpty && self.sticks.isEmpty {
                self.problem = "Tak jumpa. Pastikan lampu kelip biru dan app rasmi dah tutup."
            }
        }
        scanTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: work)
    }

    private func reportBluetooth(_ s: CBManagerState) {
        switch s {
        case .poweredOff:
            problem = "Bluetooth iPhone tengah off."
        case .unauthorized:
            problem = "Izinkan Bluetooth di Settings > BoraBeat."
        case .unsupported:
            problem = "Peranti ni takde Bluetooth LE. Simulator pun tak boleh."
        default:
            break
        }
    }
}

extension StickHub: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            // Semua sambungan mati bila Bluetooth off; sambung balik bila on semula.
            scanTimeout?.cancel()
            isScanning = false
            found = []
            for stick in sticks { stick.prepare(stick.peripheral) }
            reportBluetooth(central.state)
            return
        }
        problem = nil
        for p in central.retrievePeripherals(withIdentifiers: sticks.map(\.id)) {
            stickWith(p.identifier)?.prepare(p)
            central.connect(p, options: nil)
        }
        if wantsScan { startScan() }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard isScanning else { return }
        let advertised = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advertised ?? peripheral.name ?? ""
        let id = peripheral.identifier
        guard StickFamily.looksLikeStick(name), stickWith(id) == nil,
              !found.contains(where: { $0.id == id }) else { return }
        // 127 maksudnya bacaan RSSI tak ada.
        let rssi = RSSI.intValue == 127 ? nil : RSSI.intValue
        found.append(FoundStick(peripheral: peripheral, name: name, rssi: rssi))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard let stick = stickWith(peripheral.identifier) else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        stick.didConnect()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        stickWith(peripheral.identifier)?.fail("Gagal connect. Off dan on balik lightstick, lepas tu cuba lagi.")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard let stick = stickWith(peripheral.identifier) else {
            // Diputuskan dari app: mula scan semula supaya lampu tu muncul balik dalam senarai.
            if isScanning { central.scanForPeripherals(withServices: nil, options: nil) }
            return
        }
        if case .failed = stick.state { return }
        // Putus tanpa disuruh (jauh, atau lepas stopBlinking): tunggu dan sambung balik.
        stick.prepare(peripheral)
        central.connect(peripheral, options: nil)
    }
}
