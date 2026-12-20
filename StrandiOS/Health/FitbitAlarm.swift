import Foundation
import Combine
import CoreBluetooth

@MainActor
final class FitbitAlarm: NSObject {
    static let shared = FitbitAlarm()

    private static let wakeKey = "noop.fitbit.alarm.wake"
    private static let firedKey = "noop.fitbit.alarm.fired"
    private static let heartRate = CBUUID(string: "180D")
    private static let measurement = CBUUID(string: "2A37")
    private static let lead: TimeInterval = 16 * 3600

    static func buzzes(strapBuzzes: Bool) -> Bool { !strapBuzzes && FitbitAirLink.available && FitbitLiveLink.bluetoothOn }

    static func pending(wake: Date?, fired: Date?) -> Date? {
        guard let wake else { return nil }
        if let fired, abs(fired.timeIntervalSince(wake)) < 1 { return nil }
        return wake
    }

    static var plannedWake: Date? {
        let d = UserDefaults.standard
        return pending(wake: d.object(forKey: wakeKey) as? Date, fired: d.object(forKey: firedKey) as? Date)
    }

    private var wake: Date? {
        let d = UserDefaults.standard
        return Self.pending(wake: d.object(forKey: Self.wakeKey) as? Date, fired: d.object(forKey: Self.firedKey) as? Date)
    }

    private var active = true
    private var timer: Timer?
    private var central: CBCentralManager?
    private var air: CBPeripheral?
    private var keeping = false
    private var ringing: AnyCancellable?

    func plan(wake: Date?) {
        let d = UserDefaults.standard
        let old = d.object(forKey: Self.wakeKey) as? Date
        if let wake { d.setIfChanged(wake, forKey: Self.wakeKey) } else { d.removeIfPresent(forKey: Self.wakeKey) }
        if old != wake { d.removeIfPresent(forKey: Self.firedKey) }
        refresh()
    }

    func scene(active on: Bool) {
        active = on
        if on, FitbitAirLink.shared.status == .working(.wake) { FitbitAirLink.shared.stopWake() }
        refresh()
    }

    func stopRinging() {
        if FitbitAirLink.shared.status == .working(.wake) { FitbitAirLink.shared.stopWake() }
    }

    private func refresh() {
        timer?.invalidate(); timer = nil
        guard let wake, wake.timeIntervalSinceNow < Self.lead else { release(); return }
        if active {
            release()
            timer = Timer.scheduledTimer(withTimeInterval: max(0, wake.timeIntervalSinceNow), repeats: false) { _ in
                Task { @MainActor in FitbitAlarm.shared.fireIfDue() }
            }
        } else {
            keepAwake()
        }
    }

    private func fireIfDue() {
        guard let wake, Date() >= wake else { return }
        UserDefaults.standard.setIfChanged(wake, forKey: Self.firedKey)
        timer?.invalidate(); timer = nil
        FitbitAirLink.shared.wake()

        ringing = FitbitAirLink.shared.$status.dropFirst().sink { status in
            if case .working = status { return }
            Task { @MainActor in
                FitbitAlarm.shared.ringing = nil
                FitbitAlarm.shared.refresh()
            }
        }
    }

    private func keepAwake() {
        guard !keeping else { return }
        keeping = true
        if let central, central.state == .poweredOn { connect() }
        else if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
    }

    private func release() {
        guard keeping, ringing == nil else { return }
        keeping = false
        if let air { central?.cancelPeripheralConnection(air) }
        air = nil
    }

    private func connect() {
        guard keeping, air == nil,
              let id = UserDefaults.standard.string(forKey: FitbitLiveLink.peripheralKey).flatMap(UUID.init(uuidString:)),
              let p = central?.retrievePeripherals(withIdentifiers: [id]).first else { return }
        air = p
        p.delegate = self
        central?.connect(p)
    }
}

extension FitbitAlarm: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn { connect() } else { air = nil }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.heartRate])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if keeping { central.connect(peripheral) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {

        if keeping, peripheral == air { central.connect(peripheral) }
    }
}

extension FitbitAlarm: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = peripheral.services?.first(where: { $0.uuid == Self.heartRate }) else { return }
        peripheral.discoverCharacteristics([Self.measurement], for: s)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let ch = service.characteristics?.first(where: { $0.uuid == Self.measurement }) else { return }
        peripheral.setNotifyValue(true, for: ch)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == Self.measurement, ringing == nil else { return }
        fireIfDue()
    }
}
