import Foundation
import CoreBluetooth

@MainActor
final class FitbitAirLink: NSObject, ObservableObject {
    static let shared = FitbitAirLink()

    enum Status: Equatable {
        case idle
        case working(Job)
        case done(Job)
        case failed(String)
    }

    enum Job: Equatable { case buzz, battery, wake }

    @Published private(set) var status = Status.idle

    static let batteryKey = "noop.fitbit.battery"
    static let chargingKey = "noop.fitbit.battery.charging"
    static let batteryAtKey = "noop.fitbit.battery.at"

    struct Battery: Equatable {
        var level: Int
        var charging: Bool
        var at: Date?

        var own: Bool
    }

    static func newest(google: Int?, googleAt: Date?, fitbit: Int?, fitbitCharging: Bool, fitbitAt: Date?) -> Battery? {
        let own = fitbit.map { Battery(level: $0, charging: fitbitCharging, at: fitbitAt, own: true) }
        let theirs = google.map { Battery(level: $0, charging: false, at: googleAt, own: false) }
        guard let own else { return theirs }
        guard let theirs else { return own }
        return (own.at ?? .distantPast) >= (theirs.at ?? .distantPast) ? own : theirs
    }

    static var battery: Battery? {
        let d = UserDefaults.standard
        return newest(google: GoogleHealthLink.shared.trackerBattery, googleAt: GoogleHealthLink.shared.trackerLastSync,
                      fitbit: d.object(forKey: batteryKey) as? Int, fitbitCharging: d.bool(forKey: chargingKey),
                      fitbitAt: d.object(forKey: batteryAtKey) as? Date)
    }

    static var available: Bool { UserDefaults.standard.string(forKey: FitbitLiveLink.peripheralKey) != nil }

    var isBusy: Bool { if case .working = status { return true } else { return false } }

    func buzz() { run(.buzz) }

    func wake() { stopPulses = false; run(.wake) }

    func stopWake() { stopPulses = true }
    private var stopPulses = false

    nonisolated static func wakePattern(own: Int, pulses: Int = 30) -> [Int] {
        let other = own == 2 ? 3 : 2
        var out = (0..<pulses).map { $0 % 2 == 0 ? other : own }
        if out.last != own { out.append(own) }
        return out
    }
    func readBattery() { run(.battery) }

    private enum Phase { case connecting, session, handBack }

    private static let tracker = CBUUID(string: "ABBAFF00-E56A-484C-B832-8B17CF6CBFE8")
    private static let trackerTX = CBUUID(string: "ABBAFF01-E56A-484C-B832-8B17CF6CBFE8")
    private static let trackerRX = CBUUID(string: "ABBAFF02-E56A-484C-B832-8B17CF6CBFE8")

    private var job: Job?
    private var phase = Phase.connecting
    private var outcome: Status = .idle
    private var runID = 0
    private var central: CBCentralManager?
    private var air: CBPeripheral?
    private var tx: CBCharacteristic?
    private var rx: CBCharacteristic?
    private var writes: [Data] = []
    private let gattlink = FitbitGattlink()
    private var dtls = FitbitDTLSServer(key: { _ in nil })
    private var stream = Data()
    private var ipID: UInt16 = 0
    private var attempts = 0
    private var raceRetry = false
    private var reconnected = false
    private var messageID = UInt16.random(in: 0...0xffff)
    private var waiting: [Data: (FitbitCoAP.Message?) -> Void] = [:]

    private func run(_ j: Job) {
        guard !isBusy, Self.available else { return }
        job = j
        runID += 1
        status = .working(j)
        phase = .connecting
        attempts = 0
        reconnected = false
        outcome = .failed(String(localized: "Your Fitbit didn\u{2019}t answer. Keep it close and try again."))
        FitbitLiveLink.shared.hold(true)
        wire()
        if let central, central.state == .poweredOn { connect() }
        else if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
        let thisRun = runID
        DispatchQueue.main.asyncAfter(deadline: .now() + (j == .wake ? 120 : 40)) { [weak self] in
            guard let self, self.runID == thisRun, self.isBusy else { return }
            if self.phase == .session { self.handBack() } else { self.finish() }
        }
    }

    private func connect() {
        guard let id = UserDefaults.standard.string(forKey: FitbitLiveLink.peripheralKey).flatMap(UUID.init(uuidString:)),
              let p = central?.retrievePeripherals(withIdentifiers: [id]).first else { finish(); return }
        air = p
        p.delegate = self
        if p.state == .connected { p.discoverServices([Self.tracker]) } else { central?.connect(p) }
    }

    private func startSession() {
        guard isBusy, let air, phase != .handBack else { return }
        phase = .session
        attempts += 1
        raceRetry = false
        gattlink.maxPacket = air.maximumWriteValueLength(for: .withoutResponse)
        dtls = FitbitDTLSServer(key: { $0 == FitbitGoldenGate.bootstrapIdentity ? FitbitGoldenGate.bootstrapKey : nil })
        stream = Data()
        gattlink.reset()
        let attempt = attempts, thisRun = runID
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.runID == thisRun, self.attempts == attempt else { return }
            self.retry()
        }
    }

    private func retry() {
        guard phase == .session, !dtls.established else { return }
        if attempts < 3 { startSession() } else {
            outcome = .failed(String(localized: "Your Fitbit is busy with Google Health. Try again in a minute."))
            handBack()
        }
    }

    private func wire() {
        gattlink.write = { [weak self] packet in self?.write(packet) }
        gattlink.onReady = {}
        gattlink.onResetRequest = { [weak self] in
            guard let self else { return false }
            if self.phase == .handBack {

                DispatchQueue.main.async { self.finish() }
                return false
            }
            return true
        }
        gattlink.onData = { [weak self] data in
            guard let self else { return }
            self.stream += data
            for datagram in FitbitIP.take(from: &self.stream) { self.handle(self.dtls.receive(datagram)) }
        }
    }

    private func handle(_ events: [FitbitDTLSServer.Event]) {
        for event in events {
            switch event {
            case .send(let d):
                ipID &+= 1
                gattlink.send(FitbitIP.packet(d, id: ipID))
            case .established:
                if phase == .session { readBatteryThenBuzz() }
            case .app(let d):
                coap(d)
            case .failed where phase == .session && !dtls.established && dtls.identity != nil && !raceRetry:

                raceRetry = true
                let attempt = attempts, thisRun = runID
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let self, self.runID == thisRun, self.attempts == attempt else { return }
                    self.retry()
                }
            case .refused, .alert, .failed:
                break
            }
        }
    }

    private func coap(_ d: Data) {
        guard let m = FitbitCoAP.parse(d) else { return }
        if m.isRequest { sendApp(FitbitCoAP.answer(m)); return }
        if m.type == 0 { sendApp(FitbitCoAP.emptyAck(m.id)) }
        guard m.code != 0, let done = waiting.removeValue(forKey: m.token) else { return }
        done(m)
    }

    private func sendApp(_ coap: Data) {
        guard let record = dtls.send(app: coap) else { return }
        handle([.send(record)])
    }

    private func request(_ code: UInt8, _ path: [String], _ payload: Data = Data(),
                         done: @escaping (FitbitCoAP.Message?) -> Void) {
        messageID &+= 1
        let token = Data((0..<4).map { _ in UInt8.random(in: 0...255) })
        waiting[token] = done
        sendApp(FitbitCoAP.request(code, path: path, id: messageID, token: token, payload: payload))
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            self?.waiting.removeValue(forKey: token)?(nil)
        }
    }

    private func readBatteryThenBuzz() {
        request(FitbitCoAP.get, ["md", "606"]) { [weak self] m in
            guard let self else { return }
            if let m, m.code == 0x45, let b = FitbitAirResources.battery(m.payload), let level = b.level, (0...100).contains(level) {
                let d = UserDefaults.standard
                d.set(level, forKey: Self.batteryKey)
                d.set(b.onCharger ?? false, forKey: Self.chargingKey)
                d.set(Date(), forKey: Self.batteryAtKey)
                if self.job == .battery { self.outcome = .done(.battery) }
            }
            if self.job == .battery { self.handBack() } else { self.readStrength() }
        }
    }

    private func readStrength() {
        request(FitbitCoAP.put, ["settings"], FitbitAirResources.readHaptics) { [weak self] m in
            guard let self else { return }
            guard let strength = m.flatMap({ FitbitAirResources.hapticStrength($0.payload) }) else {
                self.outcome = .failed(String(localized: "Your Fitbit\u{2019}s vibration is off or unreadable, so Aura didn\u{2019}t buzz it."))
                self.handBack(); return
            }
            if self.job == .wake { self.pulse(Self.wakePattern(own: strength), own: strength); return }

            self.request(FitbitCoAP.post, ["settings"], FitbitAirResources.haptics([strength == 2 ? 3 : 2, strength])) { [weak self] m in
                guard let self else { return }
                guard m?.code == 0x44 else { self.handBack(); return }
                self.outcome = .done(.buzz)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.check(strength) }
            }
        }
    }

    private func pulse(_ steps: [Int], own: Int) {
        guard let next = steps.first, !stopPulses else { check(own); return }
        request(FitbitCoAP.post, ["settings"], FitbitAirResources.haptics([next])) { [weak self] m in
            guard let self else { return }
            if m?.code == 0x44 { self.outcome = .done(.wake) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.pulse(Array(steps.dropFirst()), own: own) }
        }
    }

    private func check(_ strength: Int) {
        request(FitbitCoAP.put, ["settings"], FitbitAirResources.readHaptics) { [weak self] m in
            guard let self else { return }
            if m.flatMap({ FitbitAirResources.hapticStrength($0.payload) }) == strength { self.handBack(); return }
            self.request(FitbitCoAP.post, ["settings"], FitbitAirResources.haptics([strength])) { [weak self] _ in
                self?.handBack()
            }
        }
    }

    private func handBack() {
        guard phase == .session else { finish(); return }
        phase = .handBack
        waiting = [:]
        dtls = FitbitDTLSServer(key: { _ in nil })
        stream = Data()
        gattlink.reset()
        let thisRun = runID
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, self.runID == thisRun, self.isBusy else { return }
            self.finish()
        }
    }

    private func finish() {
        guard isBusy else { return }
        gattlink.stop()
        writes = []
        if let air, let rx { air.setNotifyValue(false, for: rx) }
        if let air { central?.cancelPeripheralConnection(air) }
        air = nil; tx = nil; rx = nil
        status = outcome
        FitbitLiveLink.shared.hold(false)
        guard case .done = outcome else { return }
        let thisRun = runID
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.runID == thisRun, !self.isBusy else { return }
            self.status = .idle
        }
    }

    private func write(_ packet: Data) {
        guard isBusy else { return }
        writes.append(packet)
        drain()
    }

    private func drain() {
        guard let air, let tx else { return }
        while !writes.isEmpty {
            let p = writes[0]

            if p.first.map({ $0 & 0x80 != 0 }) == true, tx.properties.contains(.write) {
                writes.removeFirst()
                air.writeValue(p, for: tx, type: .withResponse)
                continue
            }
            guard air.canSendWriteWithoutResponse else { return }
            writes.removeFirst()
            air.writeValue(p, for: tx, type: .withoutResponse)
        }
    }
}

extension FitbitAirLink: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard isBusy, phase == .connecting else { return }
        if central.state == .poweredOn { connect() } else if central.state != .unknown, central.state != .resetting { finish() }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral == air else { return }
        peripheral.discoverServices([Self.tracker])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if peripheral == air { finish() }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral == air else { return }

        if phase == .connecting, !reconnected {
            reconnected = true
            central.connect(peripheral)
            return
        }
        finish()
    }
}

extension FitbitAirLink: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = peripheral.services?.first(where: { $0.uuid == Self.tracker }) else { finish(); return }
        peripheral.discoverCharacteristics([Self.trackerTX, Self.trackerRX], for: s)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        tx = service.characteristics?.first { $0.uuid == Self.trackerTX }
        rx = service.characteristics?.first { $0.uuid == Self.trackerRX }
        guard let rx, tx != nil else { finish(); return }
        peripheral.setNotifyValue(true, for: rx)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == Self.trackerRX, phase == .connecting, isBusy else { return }
        if error != nil { finish(); return }
        startSession()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == Self.trackerRX, let value = characteristic.value, !value.isEmpty,
              phase == .session || phase == .handBack else { return }
        gattlink.receive(value)
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) { drain() }
}
