import Foundation
import Combine
import CoreBluetooth
import WhoopProtocol
import WhoopStore

@MainActor
public final class HuamiHRSource: NSObject, ObservableObject {

    public struct DiscoveredDevice: Identifiable, Equatable {
        public let id: UUID
        public let name: String
        public let rssi: Int
    }

    @Published public private(set) var discovered: [DiscoveredDevice] = []
    @Published public private(set) var scanning: Bool = false
    @Published public private(set) var batteryPct: Int? = nil

    @Published public private(set) var needsPairing: String? = nil

    private static let stdHeartRateService = CBUUID(string: "180D")
    private static let stdHeartRateMeasurement = CBUUID(string: "2A37")

    private static let huamiService = CBUUID(string: "0000FEE0-0000-1000-8000-00805F9B34FB")
    private static let huamiHeartRateMeasurement = CBUUID(string: "00002A37-0000-3512-2118-0009AF100700")

    private static let batteryService = CBUUID(string: "180F")
    private static let batteryLevel = CBUUID(string: "2A19")

    private let live: LiveState
    private let persist: (Streams) -> Void
    private let deviceId: String
    private let log: (String) -> Void
    private let onBattery: (Int) -> Void

    private let feedsLive: Bool

    private var loggedFirstHR = false

    private var enabledAnyHR = false

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var pendingConnectID: UUID?
    private var seenPeripherals: [UUID: CBPeripheral] = [:]

    private var buffer: [(hr: Int, ts: Int)] = []
    private var lastFlush: Date = .init()
    private let flushCount = 30
    private let flushInterval: TimeInterval = 30

    public init(live: LiveState,
                deviceId: String,
                persist: @escaping (Streams) -> Void = { _ in },
                log: @escaping (String) -> Void = { _ in },
                onBattery: @escaping (Int) -> Void = { _ in },
                feedsLive: Bool = true) {
        self.live = live
        self.deviceId = deviceId
        self.persist = persist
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
        needsPairing = nil
        log("Huami: scanning for Amazfit / Zepp / Mi Band devices…")
        guard central.state == .poweredOn else {
            log("Huami: Bluetooth not powered on (state=\(central.state.rawValue)) — scan deferred until ready")
            return
        }
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    public func stopScan() {
        scanning = false
        if central.state == .poweredOn { central.stopScan() }
    }

    public func connect(_ id: UUID) {
        stopScan()
        needsPairing = nil

        guard central.state == .poweredOn else {
            pendingConnectID = id
            log("Huami: connect to \(id) deferred - Bluetooth not powered on (state=\(central.state.rawValue))")
            return
        }
        let p = seenPeripherals[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first
        guard let p else {
            pendingConnectID = id
            log("Huami: device \(id) not cached yet — scanning to find it")
            scan()
            return
        }
        seenPeripherals[id] = p
        peripheral = p
        p.delegate = self
        log("Huami: connecting to \(id)")
        central.connect(p, options: nil)
    }

    public func stop() {
        stopScan()
        pendingConnectID = nil
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        peripheral = nil
        loggedFirstHR = false
        enabledAnyHR = false
        batteryPct = nil
        flush()
        if feedsLive { live.connected = false }
    }

    private func enqueue(hr: Int) {
        buffer.append((hr: hr, ts: Int(Date().timeIntervalSince1970)))
        if buffer.count >= flushCount || Date().timeIntervalSince(lastFlush) >= flushInterval {
            flush()
        }
    }

    private func flush() {
        guard !buffer.isEmpty else { lastFlush = Date(); return }
        for sample in buffer {

            persist(StandardHRMapping.samples(fromHR: sample.hr, rr: [], at: sample.ts))
        }
        buffer.removeAll()
        lastFlush = Date()
    }

    private func ingest(hr: Int) {
        guard hr >= 30, hr <= 220 else { return }
        if !loggedFirstHR {
            loggedFirstHR = true
            log("Huami: receiving data — first sample \(hr) bpm")
        }
        if feedsLive {
            live.heartRate = hr
            live.connected = true
        }
        enqueue(hr: hr)
    }
}

extension HuamiHRSource: @preconcurrency CBCentralManagerDelegate {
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
                    log("Huami: connecting to \(id) - targeted (the radio was not up when it was asked for)")
                    central.connect(p, options: nil)
                }
            case .scan:
                central.scanForPeripherals(withServices: nil,
                                           options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            case .discover:

                if let id = parked { log("Huami: \(id) is not resolvable yet - discovering to find it") }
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
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advName ?? peripheral.name ?? ""

        guard let brand = ExperimentalBrand.recognise(name: name),
              brand == .amazfit || brand == .miBand else { return }
        let id = peripheral.identifier
        let firstSight = seenPeripherals[id] == nil
        seenPeripherals[id] = peripheral
        if firstSight { log("Huami: found \(LiveState.logSafeDeviceName(name)) (\(id)) rssi \(RSSI.intValue)") }
        let dev = DiscoveredDevice(id: id, name: name.isEmpty ? brand.displayBrand : name, rssi: RSSI.intValue)
        if let idx = discovered.firstIndex(where: { $0.id == id }) {
            discovered[idx] = dev
        } else {
            discovered.append(dev)
        }
        if pendingConnectID == id {
            pendingConnectID = nil
            connect(id)
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("Huami: connected — discovering services")
        peripheral.delegate = self
        peripheral.discoverServices([Self.stdHeartRateService, Self.huamiService, Self.batteryService])
    }

    public func centralManager(_ central: CBCentralManager,
                               didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("Huami: WARNING failed to connect — \(error?.localizedDescription ?? "unknown error")")
        if feedsLive { live.connected = false }
    }

    public func centralManager(_ central: CBCentralManager,
                               didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        log("Huami: disconnected\(error.map { " — \($0.localizedDescription)" } ?? " (clean)")")
        loggedFirstHR = false
        enabledAnyHR = false
        batteryPct = nil
        flush()
        if feedsLive { live.connected = false }
        if self.peripheral?.identifier == peripheral.identifier { self.peripheral = nil }
    }
}

extension HuamiHRSource: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error = error {
            log("Huami: WARNING service discovery failed — \(error.localizedDescription)")
            return
        }
        guard let services = peripheral.services else { return }
        let hasStd = services.contains { $0.uuid == Self.stdHeartRateService }
        let hasHuami = services.contains { $0.uuid == Self.huamiService }

        if hasStd {
            log("Huami: standard 0x180D heart-rate service FOUND — using it (preferred)")
            for svc in services where svc.uuid == Self.stdHeartRateService {
                peripheral.discoverCharacteristics([Self.stdHeartRateMeasurement], for: svc)
            }
        } else if hasHuami {
            log("Huami: no standard 0x180D — trying the documented Huami custom HR characteristic")
            for svc in services where svc.uuid == Self.huamiService {
                peripheral.discoverCharacteristics([Self.huamiHeartRateMeasurement], for: svc)
            }
        } else {

            announceNeedsPairing()
        }
        for svc in services where svc.uuid == Self.batteryService {
            peripheral.discoverCharacteristics([Self.batteryLevel], for: svc)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error = error {
            log("Huami: WARNING characteristic discovery failed — \(error.localizedDescription)")
            return
        }
        guard let chars = service.characteristics else { return }
        for ch in chars where ch.uuid == Self.batteryLevel {
            peripheral.readValue(for: ch)
            if ch.properties.contains(.notify) { peripheral.setNotifyValue(true, for: ch) }
        }

        var subscribed = false
        for ch in chars where ch.uuid == Self.stdHeartRateMeasurement || ch.uuid == Self.huamiHeartRateMeasurement {

            if ch.properties.contains(.notify) || ch.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: ch)
                subscribed = true
                enabledAnyHR = true
                log("Huami: enabling notifications on \(ch.uuid == Self.stdHeartRateMeasurement ? "standard" : "Huami") HR characteristic")
            }
        }

        if !subscribed,
           service.uuid == Self.stdHeartRateService || service.uuid == Self.huamiService {
            announceNeedsPairing()
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didUpdateNotificationStateFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard characteristic.uuid == Self.stdHeartRateMeasurement ||
              characteristic.uuid == Self.huamiHeartRateMeasurement else { return }
        if let error = error {

            log("Huami: WARNING enabling notifications FAILED — \(error.localizedDescription)")
            announceNeedsPairing()
        } else {
            log("Huami: notifications enabled (isNotifying=\(characteristic.isNotifying))")
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let value = characteristic.value else { return }
        if characteristic.uuid == Self.batteryLevel {
            if let pct = StandardBattery.parse([UInt8](value)) {
                log("Huami: battery \(pct)%")
                batteryPct = pct
                onBattery(pct)
            }
            return
        }
        let bytes = [UInt8](value)
        let hr: Int?
        if characteristic.uuid == Self.stdHeartRateMeasurement {
            hr = StandardHeartRate.parse(bytes)?.hr
        } else if characteristic.uuid == Self.huamiHeartRateMeasurement {
            hr = HuamiHeartRate.parse(bytes)
        } else {
            return
        }
        guard let hr else { return }
        ingest(hr: hr)
    }

    private func announceNeedsPairing() {
        guard needsPairing == nil else { return }
        let msg = "This band needs a pairing handshake NOOP can't do yet. Live data isn't available - try " +
                  "exporting from the Zepp app and importing the file instead."
        needsPairing = msg
        log("Huami: \(msg)")
    }
}
