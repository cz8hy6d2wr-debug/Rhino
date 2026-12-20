import Foundation

enum OneByoneFrame {
    static func xor(_ b: [UInt8], _ count: Int) -> UInt8 { b.prefix(count).reduce(0, ^) }

    static func isLiveFrame(_ b: [UInt8]) -> Bool { b.count >= 11 && b[10] == xor(b, 10) }

    static func isFinalReading(_ b: [UInt8]) -> Bool { b.count >= 11 && (b[9] == 0x00 || b[9] == 0x36) }

    static func hasHistoryTimestamp(_ b: [UInt8]) -> Bool {
        guard b.count >= 18 else { return false }
        return !(isLiveFrame(b) && b[11] == 0xCF)
    }

    static func isClassicName(_ name: String) -> Bool { name.lowercased().contains("health scale") }

    static func isEufyName(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains("t9146") || n.contains("t9147") || n.contains("t9120")
    }

    static func weightRaw(_ b: [UInt8]) -> Int { ScaleBytes.u16le(b, 3) ?? 0 }
    static func impedanceRaw(_ b: [UInt8]) -> Int { (Int(b[2]) << 8) + Int(b[1]) }

    static func timestamp(_ b: [UInt8]) -> Date? {
        guard b.count >= 18 else { return nil }
        let year = Int(b[11]) << 8 | Int(b[12]), month = min(max(Int(b[13]), 1), 12), day = max(Int(b[14]), 1)
        let hour = Int(b[15]), minute = Int(b[16]), second = Int(b[17])
        let cal = Calendar(identifier: .gregorian)
        let wanted = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        guard let date = cal.date(from: wanted) else { return nil }
        let back = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        guard back.year == year, back.month == month, back.day == day, back.hour == hour,
              back.minute == minute, back.second == second else { return nil }
        return date
    }
}

struct OneByoneSession: Sendable {
    static let service = "FFF0", notify = "FFF4", command = "FFF1"
    static let lastHistoryKey = "1byone.lastHistory"
    let classic: Bool
    private var waitClockAck = false, historic = false, publishedLive = false
    private var lastHistory = 0

    init(classic: Bool) { self.classic = classic }

    private func write(_ bytes: [UInt8]) -> ScaleGattCommand {
        .write(service: Self.service, characteristic: Self.command, bytes: bytes, withResponse: true)
    }

    mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        historic = false; publishedLive = false; waitClockAck = true
        lastHistory = Int(context.saved[Self.lastHistoryKey] ?? "") ?? 0
        return ScaleGattOutput(commands: [
            .subscribe(service: Self.service, characteristic: Self.notify),
            write(Self.modeUnit()),
            write(Self.clock(context.now)),
        ])
    }

    static func modeUnit() -> [UInt8] {
        var p: [UInt8] = [0xFD, 0x37, 0x00, 0x01, 0, 0, 0, 0, 0, 0, 0]
        p[10] = OneByoneFrame.xor(p, 10)
        return p
    }

    static func clock(_ now: Date) -> [UInt8] {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        let year = c.year ?? 0
        return [0xF1, UInt8(truncatingIfNeeded: year >> 8), UInt8(truncatingIfNeeded: year),
                UInt8(truncatingIfNeeded: c.month ?? 0), UInt8(truncatingIfNeeded: c.day ?? 0),
                UInt8(truncatingIfNeeded: c.hour ?? 0), UInt8(truncatingIfNeeded: c.minute ?? 0),
                UInt8(truncatingIfNeeded: c.second ?? 0)]
    }

    mutating func received(characteristic: String, bytes d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        guard characteristic.uppercased() == Self.notify else { return out }
        if d.count == 2 {
            if waitClockAck, d[0] == 0xF1, d[1] == 0x00 {
                waitClockAck = false
                historic = true
                out.commands.append(write([0xF2, 0x00]))
                return out
            }
            if d[0] == 0xF2, d[1] == 0x00 {
                historic = false
                return out
            }
        }
        if d.count >= 11, d[0] == 0xCF { parse(d, context, &out) }
        return out
    }

    private mutating func parse(_ b: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        let raw = OneByoneFrame.weightRaw(b), impedanceRaw = OneByoneFrame.impedanceRaw(b)
        let hasTimestamp = OneByoneFrame.hasHistoryTimestamp(b)
        if historic && !hasTimestamp { return }
        if classic {
            if !historic && !OneByoneFrame.isFinalReading(b) {
                if raw > 0 { out.liveKg = Double(raw) / 100 }
                return
            }
        } else if b[9] == 1 || impedanceRaw == 0 {
            if !historic, raw > 0 { out.liveKg = Double(raw) / 100 }
            return
        }
        guard raw > 0 else { return }
        if !historic && publishedLive { return }

        var date: Date?
        if hasTimestamp {
            guard let parsed = OneByoneFrame.timestamp(b) else { return }
            date = parsed
        }
        if historic, let date {
            lastHistory = max(lastHistory, Int(context.saved[Self.lastHistoryKey] ?? "") ?? 0)
            let seconds = Int(date.timeIntervalSince1970)
            if seconds <= lastHistory { return }
            lastHistory = seconds
            out.save[Self.lastHistoryKey] = String(seconds)
        }
        var m = ScaleMeasurement(weightKg: Double(raw) / 100)
        m.timestamp = date
        if impedanceRaw != 0 {
            let u = context.user, w = Float(raw) / 100, impedance: Float = Float(impedanceRaw) * 0.1
            let lib = OneByoneBodyComposition(sex: u.male ? 1 : 0, age: u.age, height: Float(u.heightCm), peopleType: 0)
            let fat = lib.bodyFat(w, impedance)
            m.resistanceOhm = Double(impedance)
            m.bodyFatPercent = Double(fat)
            m.waterPercent = Double(lib.water(bodyFat: fat))
            m.boneKg = Double(lib.boneMass(w, impedance))
            m.visceralFat = Double(lib.visceralFat(w))
            m.musclePercent = Double(lib.muscle(w, impedance))
            m.fatFreeMassKg = Double(lib.lbm(w, bodyFat: fat))
        }
        if !historic { publishedLive = true }
        out.measurements.append(m)
    }
}

public struct OneByoneDriver: ScaleGattDriver {
    public let id = "1byone-classic", displayName = "1byone (classic)"
    private var session = OneByoneSession(classic: true)
    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        OneByoneFrame.isClassicName(ad.name) && !OneByoneFrame.isEufyName(ad.name)
    }
    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput { session.connected(context) }
    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        session.received(characteristic: characteristic, bytes: bytes, context)
    }
}

public struct EufyC1P1A1Driver: ScaleGattDriver {
    public let id = "eufy-c1-p1-a1", displayName = "Eufy C1 / P1 / A1"
    private var session = OneByoneSession(classic: false)
    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool { OneByoneFrame.isEufyName(ad.name) }
    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput { session.connected(context) }
    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        session.received(characteristic: characteristic, bytes: bytes, context)
    }
}

public struct OneByoneNewDriver: ScaleGattDriver {
    public let id = "1byone-new", displayName = "1byone (new)"
    private static let service = "FFB0", notify = "FFB2", command = "FFB1"
    static let lastWeightKey = "1byone-new.lastKg", lastLeanKey = "1byone-new.lastLbm"
    private var pendingRaw: Int?
    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool { ad.name.lowercased() == "1byone scale" }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        pendingRaw = nil
        return ScaleGattOutput(commands: [
            .subscribe(service: Self.service, characteristic: Self.notify),
            .write(service: Self.service, characteristic: Self.command, bytes: Self.weightRequest(context), withResponse: true),
        ])
    }

    static func weightRequest(_ context: ScaleGattContext) -> [UInt8] {
        let u = context.user
        var msg = [UInt8](repeating: 0, count: 20)
        msg[0] = 0xAB; msg[1] = 0x2A
        let epoch = Int(context.now.timeIntervalSince1970)
        for i in 0..<4 { msg[2 + i] = UInt8(truncatingIfNeeded: epoch >> (24 - 8 * i)) }
        msg[6] = 0
        msg[7] = 0
        let lastKg = Float(context.saved[lastWeightKey] ?? "")
        let lastLean = Float(context.saved[lastLeanKey] ?? "")
        let weight = lastKg ?? 0
        var impedance = 0
        if lastKg != nil {
            let post: Float = (lastLean ?? 0) + Float(u.age) * 0.0542
            let hM = Float(u.heightCm) / 100
            let pre: Float = hM * hM * 9.058 + 12.226 + weight * 0.32
            let value: Float = (pre - post) / 0.0068
            if value.isFinite, abs(value) < 1e9 { impedance = Int(value.rounded()) }
        }
        let scaled = Int((weight * 10).rounded()) * 10
        msg[8] = 1
        msg[9] = UInt8(truncatingIfNeeded: Int(u.heightCm.rounded()))
        msg[10] = UInt8(truncatingIfNeeded: scaled >> 8)
        msg[11] = UInt8(truncatingIfNeeded: scaled)
        msg[12] = UInt8(truncatingIfNeeded: (u.male ? 0x80 : 0) | (u.age & 0x7F))
        msg[13] = UInt8(truncatingIfNeeded: impedance)
        msg[14] = UInt8(truncatingIfNeeded: impedance >> 8)
        msg[18] = 0xD7
        msg[19] = checksumD7(msg)
        return msg
    }

    static func checksumD7(_ msg: [UInt8]) -> UInt8 { msg[2..<19].reduce(0) { $0 &+ $1 } &- msg[14] }

    public mutating func received(characteristic: String, bytes d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        guard characteristic.uppercased() == Self.notify, d.count >= 20, d[0] == 0xAB, d[1] == 0x2A else { return out }
        func raw24(_ i: Int) -> Int { (Int(d[i]) << 16 | Int(d[i + 1]) << 8 | Int(d[i + 2])) & 0x03FFFF }
        switch d[2] {
        case 0x80:
            pendingRaw = raw24(3)
            if raw24(3) > 0 { out.liveKg = Double(raw24(3)) / 1000 }
        case 0x01:
            guard let raw = pendingRaw, raw > 0, let impedance = ScaleBytes.u16be(d, 4) else { return out }
            pendingRaw = nil
            let m = Self.measurement(raw, impedance, nil, context.user)
            out.measurements.append(m)
            out.save[Self.lastWeightKey] = String(Float(raw) / 1000)
            if let lean = m.fatFreeMassKg { out.save[Self.lastLeanKey] = String(lean) }
        case 0x00:
            guard d[7] == 0x80, let epoch = ScaleBytes.u32be(d, 3), let impedance = ScaleBytes.u16be(d, 15), raw24(8) > 0 else { return out }
            out.measurements.append(Self.measurement(raw24(8), impedance, Date(timeIntervalSince1970: Double(epoch)), context.user))
        default: break
        }
        return out
    }

    static func measurement(_ raw: Int, _ impedance: Int, _ date: Date?, _ u: ScaleUser) -> ScaleMeasurement {
        var m = ScaleMeasurement(weightKg: Double(raw) / 1000)
        m.timestamp = date
        let w = Float(raw) / 1000
        let lib = OneByoneNewBodyComposition(sex: u.male ? 1 : 0, age: u.age, height: Float(u.heightCm), peopleType: 0)
        m.bodyFatPercent = Double(lib.bodyFatPercentage(w, impedance: impedance))
        m.waterPercent = Double(lib.waterPercentage(w, impedance: impedance))
        m.boneKg = Double(lib.boneMass(w, impedance: impedance))
        m.visceralFat = Double(lib.visceralFat(w))
        m.musclePercent = Double(lib.skeletonMusclePercentage(w, impedance: impedance))
        m.fatFreeMassKg = Double(lib.lbm(w, impedance: impedance))
        if impedance > 0 { m.resistanceOhm = Double(impedance) }
        return m
    }
}
