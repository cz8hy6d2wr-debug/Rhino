import Foundation
import Combine
import CoreBluetooth

@MainActor
final class FitbitLiveLink: NSObject, ObservableObject {
    static let shared = FitbitLiveLink()

    @Published private(set) var streaming = false

    static let firmwareKey = "noop.fitbit.firmware"
    static let peripheralKey = "noop.fitbit.peripheral"

    static var firmware: String? { UserDefaults.standard.string(forKey: firmwareKey) }

    private static let heartRate = CBUUID(string: "180D")
    private static let measurement = CBUUID(string: "2A37")
    private static let deviceInfo = CBUUID(string: "180A")
    private static let firmwareRevision = CBUUID(string: "2A26")
    private static let scanSeconds: TimeInterval = 30

    private weak var live: LiveState?
    private var central: CBCentralManager?
    private var device: CBPeripheral?
    private var active = false
    private var held = false
    private var strapWatch: AnyCancellable?

    nonisolated static func isFitbit(name: String?) -> Bool {
        (name ?? "").lowercased().contains("fitbit")
    }

    nonisolated static func firmware(from data: Data) -> String? {
        let text = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
        return text.isEmpty ? nil : text
    }

    static let bluetoothKey = "noop.fitbit.bluetooth"

    static var bluetoothOn: Bool {
        get {
            let d = UserDefaults.standard
            return d.object(forKey: bluetoothKey) as? Bool ?? !strapHasConnected
        }
        set { UserDefaults.standard.set(newValue, forKey: bluetoothKey) }
    }

    static var strapHasConnected: Bool {
        UserDefaults.standard.string(forKey: BLEManager.lastConnectedPeripheralKey) != nil
    }

    static var wanted: Bool {
        bluetoothOn && (NoopStraps.hasFitbit || UserDefaults.standard.string(forKey: peripheralKey) != nil)
    }

    @Published private(set) var bluetoothSwitch = FitbitLiveLink.bluetoothOn

    func setBluetooth(_ on: Bool) {
        Self.bluetoothOn = on
        bluetoothSwitch = on
        if Self.wanted { start() } else { stop() }
        if !on { FitbitAlarm.shared.plan(wake: nil) }
    }

    func attach(live: LiveState) {
        guard self.live !== live else { return }
        self.live = live

        strapWatch = live.$connected.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] connected in
            guard let self else { return }
            if connected { self.stop() } else if self.active { self.start() }
        }
    }

    func setActive(_ on: Bool) {
        active = on
        if on { start() } else { stop() }
    }

    func hold(_ on: Bool) {
        held = on
        if on { stop() } else { start() }
    }

    private func start() {
        guard active, !held, Self.wanted, live?.connected != true else { return }
        guard let central else {
            central = CBCentralManager(delegate: self, queue: .main)
            return
        }
        guard central.state == .poweredOn, device == nil else { return }
        if let saved = UserDefaults.standard.string(forKey: Self.peripheralKey).flatMap(UUID.init(uuidString:)),
           let known = central.retrievePeripherals(withIdentifiers: [saved]).first {
            connect(known)
        } else {
            central.scanForPeripherals(withServices: [Self.heartRate])
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.scanSeconds) { [weak self] in
                guard let self, self.device == nil else { return }
                self.central?.stopScan()
            }
        }
    }

    private func stop() {
        central?.stopScan()
        if let device { central?.cancelPeripheralConnection(device) }
        device = nil
        stopFeeding()
    }

    private func connect(_ p: CBPeripheral) {
        central?.stopScan()
        device = p
        p.delegate = self
        central?.connect(p)
    }

    private func stopFeeding() {
        guard streaming else { return }
        streaming = false
        if live?.connected != true { live?.clearLiveHeartRate() }
    }

    func receive(measurement bytes: [UInt8]) {
        guard let live, !live.connected, let reading = StandardHeartRate.parse(bytes),
              reading.hr >= 30, reading.hr <= 220 else { return }
        live.heartRate = reading.hr
        live.noteReadableHeartRate()
        if !streaming { streaming = true }
    }
}

extension FitbitLiveLink: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn { start() } else { device = nil; stopFeeding() }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String
        guard device == nil, Self.isFitbit(name: name) else { return }
        connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.peripheralKey)
        peripheral.discoverServices([Self.heartRate, Self.deviceInfo])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        device = nil
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral == device else { return }
        stopFeeding()

        if active, live?.connected != true { central.connect(peripheral) } else { device = nil }
    }
}

extension FitbitLiveLink: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] {
            if service.uuid == Self.heartRate {
                peripheral.discoverCharacteristics([Self.measurement], for: service)
            } else if service.uuid == Self.deviceInfo {
                peripheral.discoverCharacteristics([Self.firmwareRevision], for: service)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for ch in service.characteristics ?? [] {
            if ch.uuid == Self.measurement { peripheral.setNotifyValue(true, for: ch) }
            if ch.uuid == Self.firmwareRevision { peripheral.readValue(for: ch) }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let value = characteristic.value else { return }
        if characteristic.uuid == Self.measurement {
            receive(measurement: [UInt8](value))
        } else if characteristic.uuid == Self.firmwareRevision, let firmware = Self.firmware(from: value) {
            UserDefaults.standard.set(firmware, forKey: Self.firmwareKey)
        }
    }
}
