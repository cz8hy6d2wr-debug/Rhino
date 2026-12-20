import Foundation

public struct MiScaleDriver: ScaleGattDriver {
    public enum Composition: Sendable { case xiaomi, bodyMiScale }

    public let id = "mi-scale", displayName = "Xiaomi Mi Scale"
    enum Variant: Equatable { case v1, v2 }

    static let serviceBodyComposition = "181B", serviceWeight = "181D"
    static let currentTime = "2A2B", weightMeasurement = "2A9D", bodyCompositionMeasurement = "2A9C"
    static let history = "00002A2F-0000-3512-2118-0009AF100700"
    static let enableHistory: [UInt8] = [0x01, 0x96, 0x8A, 0xBD, 0x62]
    static let historyIdKey = "mi-scale.historyId", lastImportedKey = "mi-scale.lastImported"

    private let composition: Composition
    private(set) var variant: Variant?
    private var historyId: Int?
    private var historyBuffer: [UInt8] = []
    private var historyMode = false
    private var pendingCount = -1
    private var lastImported = 0

    public init(composition: Composition = .xiaomi) { self.composition = composition }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        let name = ad.name.uppercased()
        return name.hasPrefix("MIBCS") || name.hasPrefix("MIBFS") || name == "MI SCALE2" || name.hasPrefix("MI_SCALE")
    }

    static func detectVariant(_ characteristics: Set<String>) -> Variant? {
        let c = Set(characteristics.map { $0.uppercased() })
        if c.contains(bodyCompositionMeasurement) { return .v2 }
        if c.contains(history) || c.contains(currentTime) || c.contains(weightMeasurement) { return .v1 }
        return nil
    }

    private var service: String { variant == .v2 ? Self.serviceBodyComposition : Self.serviceWeight }

    private func write(_ bytes: [UInt8]) -> ScaleGattCommand {
        .write(service: service, characteristic: Self.history, bytes: bytes, withResponse: true)
    }

    private func idBytes() -> [UInt8] {
        let v = historyId ?? 0
        return [UInt8(truncatingIfNeeded: v >> 8), UInt8(truncatingIfNeeded: v)]
    }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        guard let detected = Self.detectVariant(context.characteristics) else { return ScaleGattOutput(finished: true) }
        variant = detected
        historyBuffer = []
        pendingCount = -1
        historyMode = true
        lastImported = Int(context.saved[Self.lastImportedKey] ?? "") ?? 0

        var out = ScaleGattOutput()
        if let saved = Int(context.saved[Self.historyIdKey] ?? ""), (1...0xFFFE).contains(saved) {
            historyId = saved
        } else {
            let fresh = Int.random(in: 1...0xFFFE)
            historyId = fresh
            out.save[Self.historyIdKey] = String(fresh)
        }

        let available = Set(context.characteristics.map { $0.uppercased() })
        let hasHistory = available.contains(Self.history)
        if available.contains(Self.currentTime) {
            out.commands.append(.write(service: service, characteristic: Self.currentTime,
                                       bytes: Self.currentTimePayload(context.now), withResponse: true))
        }
        let onlyLast: [UInt8] = [0x01, 0xFF, 0xFF] + idBytes()
        if detected == .v1 {
            if hasHistory {
                out.commands.append(write(Self.enableHistory))
                out.commands.append(.subscribe(service: service, characteristic: Self.history))
            }
            if available.contains(Self.weightMeasurement) {
                out.commands.append(.subscribe(service: service, characteristic: Self.weightMeasurement))
            }
        } else if hasHistory {
            out.commands.append(.subscribe(service: service, characteristic: Self.history))
            out.commands.append(write(Self.enableHistory))
        }
        if hasHistory {
            out.commands.append(write(onlyLast))
            out.commands.append(write([0x02]))
            out.wakeAfter = 1
        }
        return out
    }

    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput {
        guard historyMode, pendingCount < 0, variant != nil else { return ScaleGattOutput() }
        return ScaleGattOutput(commands: [write(Self.enableHistory), write([0x01, 0x00, 0x00] + idBytes()), write([0x02])])
    }

    public mutating func received(characteristic: String, bytes d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        guard !d.isEmpty else { return out }
        switch characteristic.uppercased() {
        case Self.history: handleHistory(d, context, &out)
        case Self.weightMeasurement:
            if variant == .v1, d.count == 10 { parseHistory10(d[...], context, &out) }
        default: break
        }
        return out
    }

    private mutating func handleHistory(_ d: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        if d.count == 1, d[0] == 0x03 {
            flush(context, &out)
            out.commands.append(write([0x03]))
            out.commands.append(write([0x04, 0xFF, 0xFF] + idBytes()))
            historyMode = false
            return
        }
        if d.count >= 6, d[0] == 0x01 {
            let marker = Int(d[2]) << 8 | Int(d[3])
            if marker == 0xFFFF || marker == 0 {
                pendingCount = Int(d[1])
                historyBuffer = []
            }
            return
        }
        if d.count == 13 { parseLive13(d[...], context, &out); return }
        if d.count == 26 {
            parseLive13(d[0..<13], context, &out)
            parseLive13(d[13..<26], context, &out)
            return
        }
        guard d.count >= 2 else { return }
        historyBuffer += d
        let full = historyBuffer.count / 10 * 10
        guard full >= 10 else { return }
        for off in stride(from: 0, to: full, by: 10) {
            parseHistory10(historyBuffer[off..<off + 10], context, &out)
        }
        historyBuffer = Array(historyBuffer[full...])
    }

    private mutating func flush(_ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        if !historyBuffer.isEmpty, historyBuffer.count % 10 == 0 {
            for off in stride(from: 0, to: historyBuffer.count, by: 10) {
                parseHistory10(historyBuffer[off..<off + 10], context, &out)
            }
        }
        historyBuffer = []
    }

    static func kilograms(raw: Int, pounds: Bool, catty: Bool) -> Double {
        if pounds { return Double(Float(raw) / 100 / 2.20462) }
        if catty { return Double(raw) / 100 * 0.5 }
        return Double(raw) / 200
    }

    private mutating func parseLive13(_ frame: ArraySlice<UInt8>, _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        let d = Array(frame)
        guard d.count == 13 else { return }
        let stable = d[1] & 0x20 != 0, removed = d[1] & 0x80 != 0, hasImpedance = d[1] & 0x02 != 0
        let kg = Self.kilograms(raw: Int(d[12]) << 8 | Int(d[11]), pounds: d[0] & 0x01 != 0, catty: d[1] & 0x40 != 0)
        guard stable, !removed else {
            if !removed, kg > 0 { out.liveKg = kg }
            return
        }
        guard let date = Self.minuteDate(Int(d[3]) << 8 | Int(d[2]), Int(d[4]), Int(d[5]), Int(d[6]), Int(d[7])),
              isNew(date, context) else { return }
        var m = ScaleMeasurement(weightKg: kg)
        m.timestamp = date
        let impedance = Int(d[10]) << 8 | Int(d[9])
        if hasImpedance, impedance > 0 {
            m.resistanceOhm = Double(impedance)
            applyComposition(&m, impedance: Float(impedance), user: context.user)
        }
        publish(m, date, &out)
    }

    private mutating func parseHistory10(_ frame: ArraySlice<UInt8>, _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        let d = Array(frame)
        guard d.count == 10 else { return }
        let status = d[0]
        guard status & 0x20 != 0, status & 0x80 == 0 else { return }
        let kg = Self.kilograms(raw: Int(d[2]) << 8 | Int(d[1]), pounds: status & 0x01 != 0, catty: status & 0x10 != 0)
        guard let date = Self.minuteDate(Int(d[4]) << 8 | Int(d[3]), Int(d[5]), Int(d[6]), Int(d[7]), Int(d[8])),
              Self.plausible(date, now: context.now), isNew(date, context) else { return }
        var m = ScaleMeasurement(weightKg: kg)
        m.timestamp = date
        publish(m, date, &out)
    }

    private mutating func isNew(_ date: Date, _ context: ScaleGattContext) -> Bool {
        lastImported = max(lastImported, Int(context.saved[Self.lastImportedKey] ?? "") ?? 0)
        return Int(date.timeIntervalSince1970) > lastImported
    }

    private mutating func publish(_ m: ScaleMeasurement, _ date: Date, _ out: inout ScaleGattOutput) {
        lastImported = Int(date.timeIntervalSince1970)
        out.measurements.append(m)
        out.save[Self.lastImportedKey] = String(lastImported)
    }

    private func applyComposition(_ m: inout ScaleMeasurement, impedance: Float, user: ScaleUser) {
        let w = Float(m.weightKg), height = Float(user.heightCm)
        switch composition {
        case .xiaomi:
            let lib = MiScaleBodyComposition(sex: user.male ? 1 : 0, age: user.age, height: height)
            m.waterPercent = Double(lib.water(w, impedance))
            m.visceralFat = Double(lib.visceralFat(w))
            m.bodyFatPercent = Double(lib.bodyFat(w, impedance))
            m.musclePercent = Double(lib.muscle(w, impedance))
            m.fatFreeMassKg = Double(lib.lbm(w, impedance))
            m.boneKg = Double(lib.boneMass(w, impedance))
        case .bodyMiScale:
            let lib = BodyMiScaleBodyComposition(male: user.male, age: user.age, height: height)
            let lbm = lib.lbm(w, impedance)
            let fat = lib.fat(w, lbm: lbm)
            let bone = lib.boneMass(lbm: lbm)
            let muscle = lib.muscleMass(w, fatPercent: fat, boneMass: bone)
            m.bodyFatPercent = Double(fat)
            m.waterPercent = Double(lib.water(fatPercent: fat))
            m.musclePercent = w > 0 ? Double(muscle / w * 100) : 0
            m.fatFreeMassKg = Double(lbm)
            m.boneKg = Double(bone)
            m.basalMetabolismKcal = Double(lib.bmr(w))
            m.visceralFat = Double(lib.visceralFat(w))
        }
    }

    static func currentTimePayload(_ now: Date) -> [UInt8] {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        let year = c.year ?? 0
        return [UInt8(truncatingIfNeeded: year), UInt8(truncatingIfNeeded: year >> 8),
                UInt8(truncatingIfNeeded: c.month ?? 0), UInt8(truncatingIfNeeded: c.day ?? 0),
                UInt8(truncatingIfNeeded: c.hour ?? 0), UInt8(truncatingIfNeeded: c.minute ?? 0),
                UInt8(truncatingIfNeeded: c.second ?? 0), 0, 0, 1]
    }

    static func minuteDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date? {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))
    }

    static func plausible(_ date: Date, now: Date) -> Bool {
        let cal = Calendar(identifier: .gregorian)
        guard let low = cal.date(byAdding: .year, value: -20, to: now),
              let high = cal.date(byAdding: .year, value: 20, to: now) else { return false }
        return date > low && date < high
    }
}
