import Foundation

public struct QNTrisaBodyAnalyzeLib: Sendable {
    let isMale: Bool, age: Float, heightCm: Float
    public init(male: Bool, age: Int, heightCm: Float) {
        self.isMale = male; self.age = Float(age); self.heightCm = heightCm
    }

    public func bmi(_ w: Float) -> Float { w * 1e4 / (heightCm * heightCm) }

    public func water(_ w: Float, _ imp: Float) -> Float {
        let b = bmi(w)
        return isMale ? 87.51 + (-1.162 * b - 0.00813 * imp + 0.07594 * age)
                      : 77.721 + (-1.148 * b - 0.00573 * imp + 0.06448 * age)
    }

    public func fat(_ w: Float, _ imp: Float) -> Float {
        let b = bmi(w)
        return isMale ? b * (1.479 + 4.4e-4 * imp) + 0.1 * age - 21.764
                      : b * (1.506 + 3.908e-4 * imp) + 0.1 * age - 12.834
    }

    public func muscle(_ w: Float, _ imp: Float) -> Float {
        let b = bmi(w)
        return isMale ? 74.627 + (-0.811 * b - 0.00565 * imp - 0.367 * age)
                      : 57.0 + (-0.694 * b - 0.00344 * imp - 0.255 * age)
    }

    public func bone(_ w: Float, _ imp: Float) -> Float {
        let b = bmi(w)
        return isMale ? 7.829 + (-0.0855 * b - 5.92e-4 * imp - 0.0389 * age)
                      : 7.98 + (-0.0973 * b - 4.84e-4 * imp - 0.036 * age)
    }
}

public enum QNRenphoBodyComposition {
    private static func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(max(v, lo), hi) }

    public static func waterPercent(_ bf: Float, male: Bool) -> Float {
        clamp(male ? 72.202 - 0.72223 * bf : 68.651 - 0.68725 * bf, 20, 80)
    }

    public static func skeletalMusclePercent(_ bf: Float, male: Bool) -> Float {
        clamp(male ? 64.713 - 0.65508 * bf : 58.390 - 0.58654 * bf, 17.5, 70)
    }

    public static func boneMass(_ w: Float, _ bf: Float, male: Bool) -> Float {
        let softLeanPct = clamp(male ? 94.992 - 0.94969 * bf : 93.988 - 0.93960 * bf, 0, 100)
        let softLeanKg = clamp(w * softLeanPct / 100, 3.75, 110)
        return clamp(w - softLeanKg - bf * w / 100, 1, 7)
    }

    public static func proteinPercent(_ bf: Float, male: Bool) -> Float {
        clamp(male ? 22.787 - 0.22735 * bf : 25.340 - 0.30245 * bf, 5, 24)
    }

    public static func basalMetabolicRate(_ boneKg: Float, male: Bool) -> Int {
        clamp(Int((male ? 372.7023 + 430.9015 * boneKg : 370.5818 + 359.6167 * boneKg).rounded()), 900, 2500)
    }

    public static func totalMusclePercent(_ w: Float, _ bf: Float, bone: Float) -> Float {
        100 - bf - bone * 100 / w
    }
}

public struct QNDriver: ScaleGattDriver {
    public let id = "qn", displayName = "QN Scale"

    private static let t1Notify = "FFE1", t1Misc = "FFE2", t1Config = "FFE3", t1Time = "FFE4"
    private static let t2Notify = "FFF1", t2Shared = "FFF2"
    private static let t1Service = "FFE0", t2Service = "FFF0"

    private static let epochOffset = 946_702_800
    private static let maxQueries = 10
    private static let retryDelay: TimeInterval = 5
    private static let maxStoredAge = 90

    private let displayInPounds: Bool
    private let athlete: Bool
    private var isRenpho = false
    private var usesEncryptedResistance = false

    private var published = false
    private var factor: Double = 100
    private var protocolType: UInt8 = 0
    private var configSent = false
    private var queryAttempts = 0
    private var isConnected = false
    private var sessionStart = 0

    public init(displayInPounds: Bool = false, athlete: Bool = false) {
        self.displayInPounds = displayInPounds; self.athlete = athlete
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        if let d = ad.manufacturerData[0xFFFF], d.count >= 2, d[0] == 0xAA, d[1] == 0xBB { return false }
        let name = ad.name.lowercased(), uuids = BatchCAd.services(ad)
        let hasQN = uuids.contains("FFE0") || uuids.contains("FFF0")
        let family = name.contains("qn-scale") || name.contains("renpho-scale") || name.contains("seb-scale") || name == "fit plus"
        return hasQN && (family || uuids.contains("AE00"))
    }

    public mutating func prepare(advertisement ad: ScaleAdvertisement) {
        isRenpho = ad.name.lowercased() == "renpho-scale"
        let payload = ad.manufacturerData.keys.min().flatMap { ad.manufacturerData[$0] }
        usesEncryptedResistance = (payload?.count ?? 0) > 15 && payload![15] & 0x04 != 0
    }

    private var isUniversal: Bool { protocolType == 0xFF }
    private var isRenphoVa: Bool { isRenpho && isUniversal }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        published = false; factor = 100; protocolType = 0; configSent = false; queryAttempts = 0; isConnected = true
        sessionStart = Int(context.now.timeIntervalSince1970) - Self.epochOffset
        var c = ["2A29", "2A24", "2A26", "2A28"].filter(context.characteristics.contains)
            .map { ScaleGattCommand.read(service: "180A", characteristic: $0) }
        if context.characteristics.contains(Self.t1Notify) { c.append(.subscribe(service: Self.t1Service, characteristic: Self.t1Notify)) }
        if context.characteristics.contains(Self.t1Misc) { c.append(.subscribe(service: Self.t1Service, characteristic: Self.t1Misc)) }
        if context.characteristics.contains(Self.t2Notify) { c.append(.subscribe(service: Self.t2Service, characteristic: Self.t2Notify)) }
        return ScaleGattOutput(commands: c)
    }

    public mutating func received(characteristic: String, bytes d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        guard characteristic == Self.t1Notify || characteristic == Self.t2Notify, d.count >= 3 else { return ScaleGattOutput() }
        if protocolType == 0 { protocolType = d[2] }
        switch d[0] {
        case 0x10: return liveFrame(d, context)
        case 0x14:
            let t = Int(context.now.timeIntervalSince1970) - Self.epochOffset
            return ScaleGattOutput(commands: reply(Self.sealed([0x20, 0x08, protocolType] + BatchCAd.le32(t) + [0]), context))
        case 0x12: return scaleInfo(d, context)
        case 0x21:
            if isRenphoVa {
                var o = ScaleGattOutput(commands: reply(renphoGuestProfile(context.user), context))
                query(&o, context)
                return o
            }
            let first = Self.sealed([0xA0, 0x0D, 0x04, 0xFE, 0, 0, 0, 0, 0, 0, 0, 0, 0])
            let second = Self.sealed([0xA0, 0x0D, 0x02, 0x01, 0, 0x08, 0, 0x21, 0x06, 0xB8, 0x04, 0x02, 0])
            var o = ScaleGattOutput(commands: reply(first, context) + reply(second, context))
            query(&o, context)
            return o
        case 0x23: return storedFrame(d, context)
        default: return ScaleGattOutput()
        }
    }

    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput {
        var o = ScaleGattOutput()
        query(&o, context)
        return o
    }

    private mutating func liveFrame(_ d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        guard d.count > 4 else { return ScaleGattOutput() }
        let es30m = d[4] <= 0x02 && factor == 10
        let stable: Bool, raw: Int, r1: Float
        if es30m {
            guard d.count >= 11 else { return ScaleGattOutput() }
            stable = isUniversal ? d[4] == 0x02 : d[4] == 0x02 || d[4] == 0x01
            raw = ScaleBytes.u16be(d, 5)!
            r1 = resistance(d[7], d[8])
        } else {
            guard d.count >= 10 else { return ScaleGattOutput() }
            stable = d[5] == 1
            raw = ScaleBytes.u16be(d, 3)!
            r1 = Float(ScaleBytes.u16be(d, 6)!)
        }
        guard stable else { return ScaleGattOutput() }

        var o = ScaleGattOutput()
        if isUniversal { o.commands = reply(Self.sealed([0x1F, 0x05, protocolType, 0x10, 0]), context) }
        if published { return o }

        var kg = Double(raw) / factor
        if kg <= 5 || kg >= 250 { kg /= 10 }
        if kg > 0 {
            var fat: Float?
            if isRenphoVa, es30m, d.count >= 14 { fat = Self.validFat(ScaleBytes.u16be(d, 11)!) }
            o.measurements = [measurement(kg, r1, fat, context.user)]
            published = true
        }
        return o
    }

    private mutating func storedFrame(_ d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var o = ScaleGattOutput()
        if published { return o }
        guard d.count >= 17 else { retry(&o); return o }
        let kg = Double(ScaleBytes.u16be(d, 10)!) / 100
        let recordSeconds = ScaleBytes.u32le(d, 6)!
        if isRenphoVa, d.count < 19 || d[3] == 0 { retry(&o); return o }
        let r1 = isRenphoVa ? resistance(d[12], d[13]) : Float(ScaleBytes.u16le(d, 13)!)
        let fat = isRenphoVa ? Self.validFat(ScaleBytes.u16be(d, 16)!) : nil
        guard kg > 5, kg < 300, recordSeconds + Self.maxStoredAge >= sessionStart else { retry(&o); return o }
        o.measurements = [measurement(kg, r1, fat, context.user)]
        published = true
        return o
    }

    private mutating func scaleInfo(_ d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        guard d.count > 10 else { return ScaleGattOutput() }
        factor = d[10] == 1 ? 100 : 10
        guard !configSent else { return ScaleGattOutput() }
        configSent = true

        let cfg = Self.sealed([0x13, 0x09, protocolType, displayInPounds ? 0x02 : 0x01, 0x10, 0, 0, 0, 0])
        let t = Int(context.now.timeIntervalSince1970) - Self.epochOffset
        let time = [0x02] + BatchCAd.le32(t)
        var c: [ScaleGattCommand] = []
        if context.characteristics.contains(Self.t1Config) { c.append(write(Self.t1Service, Self.t1Config, cfg)) }
        if context.characteristics.contains(Self.t2Shared) { c.append(write(Self.t2Service, Self.t2Shared, cfg)) }
        if context.characteristics.contains(Self.t1Time) { c.append(write(Self.t1Service, Self.t1Time, time)) }
        if context.characteristics.contains(Self.t2Shared) { c.append(write(Self.t2Service, Self.t2Shared, time)) }
        return ScaleGattOutput(commands: c)
    }

    private mutating func query(_ o: inout ScaleGattOutput, _ context: ScaleGattContext) {
        guard isConnected, !published, queryAttempts < Self.maxQueries else { return }
        queryAttempts += 1
        o.commands += reply(Self.sealed([0x22, 0x06, protocolType, 0x00, 0x03, 0]), context)
    }

    private func retry(_ o: inout ScaleGattOutput) {
        if isConnected, !published, queryAttempts < Self.maxQueries { o.wakeAfter = Self.retryDelay }
    }

    private func reply(_ bytes: [UInt8], _ context: ScaleGattContext) -> [ScaleGattCommand] {
        if context.characteristics.contains(Self.t2Shared) { return [write(Self.t2Service, Self.t2Shared, bytes)] }
        if context.characteristics.contains(Self.t1Config) { return [write(Self.t1Service, Self.t1Config, bytes)] }
        return []
    }

    private func write(_ service: String, _ characteristic: String, _ bytes: [UInt8]) -> ScaleGattCommand {
        .write(service: service, characteristic: characteristic, bytes: bytes, withResponse: true)
    }

    private func renphoGuestProfile(_ user: ScaleUser) -> [UInt8] {
        let mm = min(max(Int(user.heightCm), 40), 240) * 10
        let age = UInt8(min(max(user.age, 0), 255))
        return Self.sealed([0xA0, 0x0D, 0x02, 0xFE, 0xFF, 0xEE, user.male ? 0 : 1, age,
                            UInt8(mm >> 8), UInt8(mm & 0xFF), athlete ? 0x0E : 0x04, 0x02, 0])
    }

    static func sealed(_ bytes: [UInt8]) -> [UInt8] {
        var b = bytes
        b[b.count - 1] = b.dropLast().reduce(0, &+)
        return b
    }

    private static func validFat(_ tenths: Int) -> Float? {
        let fat = Float(tenths) / 10
        return fat > 0 && fat < 100 ? fat : nil
    }

    private func resistance(_ high: UInt8, _ low: UInt8) -> Float {
        guard isRenphoVa, usesEncryptedResistance else { return Float(Int(high) << 8 | Int(low)) }
        func decode(_ v: UInt8) -> Int {
            let v = Int(v)
            return v & 0xC6 | (v & 0x01) << 4 | (v & 0x10) >> 4 | (v & 0x08) << 2 | (v & 0x20) >> 2
        }
        return Float(decode(high) << 8 | decode(low))
    }

    private func measurement(_ kg: Double, _ r1: Float, _ deviceFat: Float?, _ user: ScaleUser) -> ScaleMeasurement {
        var m = ScaleMeasurement(weightKg: kg)
        guard r1 > 0 else { return m }
        let ohm = isUniversal && !isRenphoVa ? r1 / 10 : r1
        m.resistanceOhm = Double(ohm)
        let w = Float(kg)

        if isRenphoVa {
            guard let fat = deviceFat else { return m }
            let bone = QNRenphoBodyComposition.boneMass(w, fat, male: user.male)
            m.bodyFatPercent = Double(fat)
            m.waterPercent = Double(QNRenphoBodyComposition.waterPercent(fat, male: user.male))
            m.musclePercent = Double(QNRenphoBodyComposition.skeletalMusclePercent(fat, male: user.male))
            m.boneKg = Double(bone)
            m.basalMetabolismKcal = Double(QNRenphoBodyComposition.basalMetabolicRate(bone, male: user.male))
            m.fatFreeMassKg = Double(w * (100 - fat) / 100)
            return m
        }

        let impedance: Float = isUniversal ? ohm : ohm < 410 ? 3 : 0.3 * (ohm - 400)
        let trisa = QNTrisaBodyAnalyzeLib(male: user.male, age: user.age, heightCm: Float(user.heightCm))
        m.bodyFatPercent = Double(trisa.fat(w, impedance))
        m.waterPercent = Double(trisa.water(w, impedance))
        m.musclePercent = Double(trisa.muscle(w, impedance))
        m.boneKg = Double(trisa.bone(w, impedance))
        return m
    }
}
