import Foundation
import Combine
import CoreBluetooth
import PolarProtocol
import WhoopProtocol
import WhoopStore

@MainActor
public final class StandardHRSource: NSObject, ObservableObject {

    public struct DiscoveredStrap: Identifiable, Equatable {
        public let id: UUID
        public let name: String
        public let rssi: Int
    }

    @Published public private(set) var discovered: [DiscoveredStrap] = []

    nonisolated static func upsertByProximity(_ list: [DiscoveredStrap], _ strap: DiscoveredStrap) -> [DiscoveredStrap] {
        var out = list
        if let idx = out.firstIndex(where: { $0.id == strap.id }) {
            out[idx] = strap
        } else {
            out.append(strap)
        }

        return out.sorted { $0.rssi > $1.rssi }
    }

    @Published public private(set) var scanning: Bool = false

    @Published public private(set) var batteryPct: Int? = nil

    private static let heartRateService = CBUUID(string: "180D")
    private static let heartRateMeasurement = CBUUID(string: "2A37")

    private static let batteryService = CBUUID(string: "180F")
    private static let batteryLevel = CBUUID(string: "2A19")

    private static let rscService = CBUUID(string: "1814")
    private static let rscMeasurement = CBUUID(string: "2A53")
    private static let cscService = CBUUID(string: "1816")
    private static let cscMeasurement = CBUUID(string: "2A5B")
    private static let cpsService = CBUUID(string: "1818")
    private static let cpsMeasurement = CBUUID(string: "2A63")

    private static let fitnessSensorChars: [(CBUUID, String)] = [
        (rscMeasurement, "2A53"), (cscMeasurement, "2A5B"), (cpsMeasurement, "2A63"),
    ]
    private static func fitnessSensorUUID16(for uuid: CBUUID) -> String? {
        fitnessSensorChars.first(where: { $0.0 == uuid })?.1
    }

    private var rateComputer = FitnessRateComputer()

    private var loggedFirstSensor = false

    private let live: LiveState
    private let persist: (Streams) -> Void
    private let deviceId: String

    private let onBattery: (Int) -> Void

    private let log: (String) -> Void

    private let polarDebug: () -> Bool

    private var loggedFirstHR = false

    private var loggedPolarIdentity = false

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?

    private var pendingConnectID: UUID?

    private var seenPeripherals: [UUID: CBPeripheral] = [:]

    private var buffer: [(hr: Int, rr: [Int], contact: StandardHRContact, ts: Int)] = []
    private var lastFlush: Date = .init()

    private let flushCount = 30
    private let flushInterval: TimeInterval = 30

    public init(live: LiveState,
                deviceId: String,
                persist: @escaping (Streams) -> Void,
                log: @escaping (String) -> Void = { _ in },
                onBattery: @escaping (Int) -> Void = { _ in },
                polarDebug: @escaping () -> Bool = { false }) {
        self.live = live
        self.deviceId = deviceId
        self.persist = persist
        self.log = log
        self.onBattery = onBattery
        self.polarDebug = polarDebug
        super.init()

        self.central = CBCentralManager(delegate: self, queue: nil)
    }

    public func scan() {
        discovered.removeAll()
        seenPeripherals.removeAll()
        scanning = true
        log("HR-strap: scanning for standard heart-rate straps (0x180D)…")
        guard central.state == .poweredOn else {
            log("HR-strap: Bluetooth not powered on (state=\(central.state.rawValue)) — scan deferred until ready")
            return
        }
        central.scanForPeripherals(withServices: [Self.heartRateService],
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
            log("HR-strap: connect to \(id) deferred - Bluetooth not powered on (state=\(central.state.rawValue))")
            return
        }

        let p = seenPeripherals[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first
        guard let p else {

            pendingConnectID = id
            log("HR-strap: strap \(id) not cached yet — scanning to find it")
            scan()
            return
        }
        seenPeripherals[id] = p
        peripheral = p
        p.delegate = self
        log("HR-strap: connecting to \(id)")
        central.connect(p, options: nil)
    }

    public func stop() {
        stopScan()
        pendingConnectID = nil
        if let p = peripheral {
            central.cancelPeripheralConnection(p)
        }
        peripheral = nil
        loggedFirstHR = false
        loggedFirstSensor = false
        batteryPct = nil
        flush()
        live.clearSensorMetrics()
        rateComputer.reset()
        live.connected = false
    }

    private func enqueue(hr: Int, rr: [Int], contact: StandardHRContact) {
        buffer.append((hr: hr, rr: rr, contact: contact, ts: Int(Date().timeIntervalSince1970)))
        if buffer.count >= flushCount || Date().timeIntervalSince(lastFlush) >= flushInterval {
            flush()
        }
    }

    private func flush() {
        guard !buffer.isEmpty else { lastFlush = Date(); return }
        for sample in buffer {
            persist(StandardHRMapping.samples(fromHR: sample.hr, rr: sample.rr,
                                               contact: sample.contact, at: sample.ts))
        }
        buffer.removeAll()
        lastFlush = Date()
    }

    private func ingestFitnessSensor(uuid16: String, bytes: [UInt8]) {
        guard let reading = FitnessSensorDecode.decode(uuid16: uuid16, bytes) else { return }
        if !loggedFirstSensor {
            loggedFirstSensor = true
            log("HR-strap: receiving \(reading.kind.displayName) data — first reading")
        }

        if let kmh = reading.speedKmh { live.sensorSpeedKmh = kmh }
        if let spm = reading.runningCadenceSpm { live.sensorCadence = Double(spm) }

        if let w = reading.instantaneousPowerWatts { live.sensorPowerWatts = w }

        let rates = rateComputer.update(reading)
        if let kmh = rates.speedKmh { live.sensorSpeedKmh = kmh }
        if let rpm = rates.crankRpm { live.sensorCadence = rpm }
    }

}

extension StandardHRSource: @preconcurrency CBCentralManagerDelegate {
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
                    log("HR-strap: connecting to \(id) - targeted (the radio was not up when it was asked for)")
                    central.connect(p, options: nil)
                }
            case .scan:
                central.scanForPeripherals(withServices: [Self.heartRateService],
                                           options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            case .discover:

                if let id = parked { log("HR-strap: \(id) is not resolvable yet - discovering to find it") }
                scan()
            case .idle:
                break
            }
        default:

            live.connected = false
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
        let name = advName ?? peripheral.name ?? "Heart Rate Strap"
        if firstSight { log("HR-strap: found \(LiveState.logSafeDeviceName(name)) (\(id)) rssi \(RSSI.intValue)") }
        let strap = DiscoveredStrap(id: id, name: name, rssi: RSSI.intValue)
        discovered = Self.upsertByProximity(discovered, strap)

        if pendingConnectID == id {
            pendingConnectID = nil
            connect(id)
        }
    }

    private func logPolarIdentityOnce(_ peripheral: CBPeripheral) {
        guard !loggedPolarIdentity, polarDebug(),
              let line = PolarModel.debugIdentification(advertisedName: peripheral.name) else { return }
        loggedPolarIdentity = true
        log("HR-strap: \(line)")
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("HR-strap: connected — discovering services")
        logPolarIdentityOnce(peripheral)
        peripheral.delegate = self

        peripheral.discoverServices([Self.heartRateService, Self.batteryService,
                                     Self.rscService, Self.cscService, Self.cpsService])
    }

    public func centralManager(_ central: CBCentralManager,
                               didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("HR-strap: WARNING failed to connect — \(error?.localizedDescription ?? "unknown error")")
        live.connected = false
    }

    public func centralManager(_ central: CBCentralManager,
                               didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if let error = error {
            log("HR-strap: disconnected — \(error.localizedDescription)")
        } else {
            log("HR-strap: disconnected (clean)")
        }
        loggedFirstHR = false
        loggedPolarIdentity = false
        loggedFirstSensor = false
        batteryPct = nil
        flush()
        live.clearSensorMetrics()
        rateComputer.reset()
        live.connected = false
        if self.peripheral?.identifier == peripheral.identifier {
            self.peripheral = nil
        }
    }
}

extension StandardHRSource: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error = error {
            log("HR-strap: WARNING service discovery failed — \(error.localizedDescription)")
            return
        }
        guard let services = peripheral.services else {
            log("HR-strap: services discovered but the list was empty")
            return
        }
        log("HR-strap: services discovered")
        if services.contains(where: { $0.uuid == Self.heartRateService }) {
            log("HR-strap: 0x180D heart-rate service FOUND")
        } else {
            log("HR-strap: 0x180D heart-rate service NOT FOUND — this strap may not expose standard HR")
        }
        for svc in services where svc.uuid == Self.heartRateService {
            peripheral.discoverCharacteristics([Self.heartRateMeasurement], for: svc)
        }

        for svc in services where svc.uuid == Self.batteryService {
            log("HR-strap: 0x180F battery service found — reading level")
            peripheral.discoverCharacteristics([Self.batteryLevel], for: svc)
        }

        for svc in services where svc.uuid == Self.rscService {
            log("HR-strap: 0x1814 running speed/cadence service found")
            peripheral.discoverCharacteristics([Self.rscMeasurement], for: svc)
        }
        for svc in services where svc.uuid == Self.cscService {
            log("HR-strap: 0x1816 cycling speed/cadence service found")
            peripheral.discoverCharacteristics([Self.cscMeasurement], for: svc)
        }
        for svc in services where svc.uuid == Self.cpsService {
            log("HR-strap: 0x1818 cycling power service found")
            peripheral.discoverCharacteristics([Self.cpsMeasurement], for: svc)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error = error {
            log("HR-strap: WARNING characteristic discovery failed — \(error.localizedDescription)")
            return
        }
        guard let chars = service.characteristics else {
            log("HR-strap: characteristics discovered but the list was empty")
            return
        }

        for ch in chars where ch.uuid == Self.batteryLevel {
            peripheral.readValue(for: ch)
            if ch.properties.contains(.notify) { peripheral.setNotifyValue(true, for: ch) }
        }
        if chars.contains(where: { $0.uuid == Self.heartRateMeasurement }) {
            log("HR-strap: 0x2A37 measurement characteristic found — enabling notifications on 0x2A37")
        } else if service.uuid == Self.heartRateService {
            log("HR-strap: 0x2A37 measurement characteristic NOT FOUND — cannot read HR from this strap")
        }
        for ch in chars where ch.uuid == Self.heartRateMeasurement {
            peripheral.setNotifyValue(true, for: ch)
        }

        for ch in chars where Self.fitnessSensorUUID16(for: ch.uuid) != nil {
            log("HR-strap: fitness-sensor characteristic \(ch.uuid) found — enabling notifications")
            peripheral.setNotifyValue(true, for: ch)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didUpdateNotificationStateFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard characteristic.uuid == Self.heartRateMeasurement else { return }
        if let error = error {
            log("HR-strap: WARNING enabling notifications FAILED — \(error.localizedDescription) — strap will send no HR data")
        } else {
            log("HR-strap: notifications enabled (isNotifying=\(characteristic.isNotifying))")
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let value = characteristic.value else { return }

        if characteristic.uuid == Self.batteryLevel {
            if let pct = StandardBattery.parse([UInt8](value)) {
                log("HR-strap: battery \(pct)%")
                batteryPct = pct
                onBattery(pct)
            }
            return
        }

        if let uuid16 = Self.fitnessSensorUUID16(for: characteristic.uuid) {
            ingestFitnessSensor(uuid16: uuid16, bytes: [UInt8](value))
            return
        }
        guard characteristic.uuid == Self.heartRateMeasurement else { return }
        guard let parsed = StandardHeartRate.parse([UInt8](value)) else { return }

        if !loggedFirstHR {
            loggedFirstHR = true
            log("HR-strap: receiving data — first sample \(parsed.hr) bpm (rr beats: \(parsed.rr.count))")
        }
        live.heartRate = parsed.hr
        live.setRRIntervals(parsed.rr)
        live.connected = true
        enqueue(hr: parsed.hr, rr: parsed.rr, contact: parsed.contact)
    }
}
