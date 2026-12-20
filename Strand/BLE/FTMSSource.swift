import Foundation
import Combine
import CoreBluetooth
import WhoopProtocol
import WhoopStore

@MainActor
public final class FTMSSource: NSObject, ObservableObject {

    public struct DiscoveredMachine: Identifiable, Equatable {
        public let id: UUID
        public let name: String
        public let rssi: Int
    }

    @Published public private(set) var discovered: [DiscoveredMachine] = []

    @Published public private(set) var scanning: Bool = false

    @Published public private(set) var latest: FTMSReading?

    @Published public private(set) var batteryPct: Int?

    private static let fitnessMachineService = CBUUID(string: "1826")
    private static let batteryService = CBUUID(string: "180F")
    private static let batteryLevel = CBUUID(string: "2A19")

    private static let machineCharKinds: [(CBUUID, FTMSMachineKind)] = [
        (CBUUID(string: "2ACD"), .treadmill),
        (CBUUID(string: "2AD2"), .indoorBike),
        (CBUUID(string: "2AD1"), .rower),
        (CBUUID(string: "2ACE"), .crossTrainer),
    ]
    private static let machineChars: [CBUUID] = machineCharKinds.map { $0.0 }

    private static func machineKind(for uuid: CBUUID) -> FTMSMachineKind? {
        machineCharKinds.first(where: { $0.0 == uuid })?.1
    }

    private let live: LiveState
    private let log: (String) -> Void
    private let onBattery: (Int) -> Void

    private let feedsLive: Bool

    private var loggedFirstReading = false

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var pendingConnectID: UUID?
    private var seenPeripherals: [UUID: CBPeripheral] = [:]

    public init(live: LiveState,
                log: @escaping (String) -> Void = { _ in },
                onBattery: @escaping (Int) -> Void = { _ in },
                feedsLive: Bool = true) {
        self.live = live
        self.log = log
        self.onBattery = onBattery
        self.feedsLive = feedsLive
        super.init()
        self.central = CBCentralManager(delegate: self, queue: nil)
    }

    public func scan() {
        discovered.removeAll()
        seenPeripherals.removeAll()
        scanning = true
        log("FTMS: scanning for gym equipment (0x1826)…")
        guard central.state == .poweredOn else {
            log("FTMS: Bluetooth not powered on (state=\(central.state.rawValue)) — scan deferred until ready")
            return
        }
        central.scanForPeripherals(withServices: [Self.fitnessMachineService],
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    public func stopScan() {
        scanning = false
        if central.state == .poweredOn { central.stopScan() }
    }

    public func connect(_ id: UUID) {
        stopScan()

        guard central.state == .poweredOn else {
            pendingConnectID = id
            log("FTMS: connect to \(id) deferred - Bluetooth not powered on (state=\(central.state.rawValue))")
            return
        }
        let p = seenPeripherals[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first
        guard let p else {
            pendingConnectID = id
            log("FTMS: machine \(id) not cached yet — scanning to find it")
            scan()
            return
        }
        seenPeripherals[id] = p
        peripheral = p
        p.delegate = self
        log("FTMS: connecting to \(id)")
        central.connect(p, options: nil)
    }

    public func stop() {
        stopScan()
        pendingConnectID = nil
        if let p = peripheral {
            central.cancelPeripheralConnection(p)
        }
        peripheral = nil
        loggedFirstReading = false
        latest = nil
        batteryPct = nil
        if feedsLive { live.connected = false }
    }

    private func ingest(_ reading: FTMSReading) {
        latest = reading
        guard feedsLive else { return }
        if let hr = reading.heartRate, hr >= 30, hr <= 220 {
            live.heartRate = hr
        }
        live.connected = true
    }
}

extension FTMSSource: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:

            let parked = pendingConnectID
            let held = parked.flatMap { seenPeripherals[$0] }
            let fresh = held == nil
                ? parked.flatMap { central.retrievePeripherals(withIdentifiers: [$0]).first }
                : nil
            switch PendingConnect.replay(isPending: parked != nil,
                                         isHeld: held != nil,
                                         didRetrieve: fresh != nil,
                                         isScanning: scanning) {
            case .connect:
                if let id = parked, let p = held ?? fresh {
                    pendingConnectID = nil
                    seenPeripherals[id] = p
                    peripheral = p
                    p.delegate = self
                    log("FTMS: connecting to \(id) - targeted (the radio was not up when it was asked for)")
                    central.connect(p, options: nil)
                }
            case .scan:
                central.scanForPeripherals(withServices: [Self.fitnessMachineService],
                                           options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            case .discover:

                if let id = parked { log("FTMS: \(id) is not resolvable yet - discovering to find it") }
                scan()
            case .idle:
                break
            }
        default:
            if feedsLive { live.connected = false }
        }
    }

    public func centralManager(_ central: CBCentralManager,
                               didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any],
                               rssi RSSI: NSNumber) {
        let id = peripheral.identifier
        let firstSight = seenPeripherals[id] == nil
        seenPeripherals[id] = peripheral
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advName ?? peripheral.name ?? "Gym Equipment"
        if firstSight { log("FTMS: found \(LiveState.logSafeDeviceName(name)) (\(id)) rssi \(RSSI.intValue)") }
        let machine = DiscoveredMachine(id: id, name: name, rssi: RSSI.intValue)
        if let idx = discovered.firstIndex(where: { $0.id == id }) {
            discovered[idx] = machine
        } else {
            discovered.append(machine)
        }
        if pendingConnectID == id {
            pendingConnectID = nil
            connect(id)
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("FTMS: connected — discovering services")
        peripheral.delegate = self
        peripheral.discoverServices([Self.fitnessMachineService, Self.batteryService])
    }

    public func centralManager(_ central: CBCentralManager,
                               didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("FTMS: WARNING failed to connect — \(error?.localizedDescription ?? "unknown error")")
        if feedsLive { live.connected = false }
    }

    public func centralManager(_ central: CBCentralManager,
                               didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if let error = error {
            log("FTMS: disconnected — \(error.localizedDescription)")
        } else {
            log("FTMS: disconnected (clean)")
        }
        loggedFirstReading = false
        latest = nil
        batteryPct = nil
        if feedsLive { live.connected = false }
        if self.peripheral?.identifier == peripheral.identifier { self.peripheral = nil }
    }
}

extension FTMSSource: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error = error {
            log("FTMS: WARNING service discovery failed — \(error.localizedDescription)")
            return
        }
        guard let services = peripheral.services else {
            log("FTMS: services discovered but the list was empty")
            return
        }
        for svc in services where svc.uuid == Self.fitnessMachineService {
            log("FTMS: 0x1826 fitness machine service FOUND — discovering machine-data characteristics")
            peripheral.discoverCharacteristics(Self.machineChars, for: svc)
        }
        for svc in services where svc.uuid == Self.batteryService {
            peripheral.discoverCharacteristics([Self.batteryLevel], for: svc)
        }
        if !services.contains(where: { $0.uuid == Self.fitnessMachineService }) {
            log("FTMS: 0x1826 service NOT FOUND — this device isn't a fitness machine")
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error = error {
            log("FTMS: WARNING characteristic discovery failed — \(error.localizedDescription)")
            return
        }
        guard let chars = service.characteristics else { return }

        for ch in chars {
            guard let kind = Self.machineKind(for: ch.uuid) else { continue }
            log("FTMS: \(kind.displayName) data characteristic found — enabling notifications")
            peripheral.setNotifyValue(true, for: ch)
        }

        for ch in chars where ch.uuid == Self.batteryLevel {
            peripheral.readValue(for: ch)
            if ch.properties.contains(.notify) { peripheral.setNotifyValue(true, for: ch) }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let value = characteristic.value else { return }

        if characteristic.uuid == Self.batteryLevel {
            if let pct = StandardBattery.parse([UInt8](value)) {
                log("FTMS: battery \(pct)%")
                batteryPct = pct
                onBattery(pct)
            }
            return
        }

        guard let kind = Self.machineKind(for: characteristic.uuid),
              let reading = FTMSDecode.decode(uuid16: kind.characteristicUUID16, [UInt8](value)) else { return }
        if !loggedFirstReading {
            loggedFirstReading = true
            log("FTMS: receiving \(reading.kind.displayName) data — first reading\(reading.heartRate.map { " HR \($0) bpm" } ?? "")")
        }
        ingest(reading)
    }
}
