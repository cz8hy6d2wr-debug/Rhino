import Foundation

public struct YunmaiLib: Sendable {
    public enum Activity: Sendable { case sedentary, mild, moderate, heavy, extreme }

    private let male: Bool, height: Float, fitness: Bool

    public init(male: Bool, heightCm: Float, activity: Activity) {
        self.male = male; self.height = heightCm; self.fitness = Self.level(activity) == 1
    }

    public static func level(_ a: Activity) -> UInt8 { a == .heavy || a == .extreme ? 1 : 0 }

    public func water(_ bodyFat: Float) -> Float { ((100 - bodyFat) * 0.726 * 100 + 0.5) / 100 }

    public func fat(age: Int, weight: Float, resistance: Int) -> Float {
        var r = (Float(resistance) - 100) / 100
        let h = height / 100
        if r >= 1 { r = r.squareRoot() }
        var f = weight * 1.5 / h / h + Float(age) * 0.08
        if male { f -= 10.8 }
        f = f - 7.4 + r
        return f < 5 || f > 75 ? 0 : f
    }

    public func muscle(_ bodyFat: Float) -> Float {
        let m = (100 - bodyFat) * (fitness ? 0.7 : 0.67)
        return (m * 100 + 0.5) / 100
    }

    public func skeletalMuscle(_ bodyFat: Float) -> Float {
        let m = (100 - bodyFat) * (fitness ? 0.6 : 0.53)
        return (m * 100 + 0.5) / 100
    }

    public func boneMass(muscle: Float, weight: Float) -> Float {
        let h = height - 170
        let b = male ? weight * (muscle / 100) * 4 / 7 * 0.22 * 0.6 + h / 100
                     : weight * (muscle / 100) * 4 / 7 * 0.34 * 0.45 + h / 100
        return (b * 10 + 0.5) / 10
    }

    public func leanBodyMass(weight: Float, bodyFat: Float) -> Float { weight * (100 - bodyFat) / 100 }

    public func visceralFat(bodyFat: Float, age: Int) -> Float {
        let a = age < 18 || age > 120 ? 18 : age
        if fitness {
            let vf = bodyFat > 15 ? (bodyFat - 15) / 1.1 + 12 : -1 * (15 - bodyFat) / 1.4 + 12
            return min(max(vf, 1), 9)
        }
        var f = bodyFat
        if male { f -= a < 40 ? 21 : a < 60 ? 22 : 24 } else { f -= a < 40 ? 34 : a < 60 ? 35 : 36 }
        let d: Float = f > 0 ? 1.1 : male ? 1.4 : 1.8
        return min(max(f / d + 9.5, 1), 30)
    }
}

struct YunmaiCore: Sendable {
    let isMini: Bool
    let activity: YunmaiLib.Activity
    var uid: Int?
    private var last: (at: Date, m: ScaleMeasurement)?

    private static let measService = "FFE0", measChar = "FFE4", cmdService = "FFE5", cmdChar = "FFE9"
    static let uidKey = "yunmai/uid"
    private static let earliestPlausible = 315_532_800

    init(isMini: Bool, activity: YunmaiLib.Activity, uid: Int?) {
        self.isMini = isMini; self.activity = activity; self.uid = uid
    }

    static func sealed(_ bytes: [UInt8]) -> [UInt8] {
        var b = bytes
        b[b.count - 1] = b[1..<(b.count - 1)].reduce(0, ^)
        return b
    }

    func userPacket(uid: Int, user: ScaleUser) -> [UInt8] {
        Self.sealed([0x0D, 0x12, 0x10, 0x01, 0x00, 0x00, UInt8(uid >> 8 & 0xFF), UInt8(uid & 0xFF),
                     UInt8(truncatingIfNeeded: Int(user.heightCm)), user.male ? 0x01 : 0x02,
                     UInt8(truncatingIfNeeded: user.age), 0x55, 0x5A, 0x00, 0x00, 0x01, YunmaiLib.level(activity), 0])
    }

    static func timePacket(_ now: Date) -> [UInt8] {
        sealed([0x0D, 0x0D, 0x11] + BatchCAd.be32(Int(now.timeIntervalSince1970)) + [0, 0, 0, 0, 0, 0])
    }

    static let startPacket: [UInt8] = [0x0D, 0x05, 0x13, 0x00, 0x16]

    mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        var o = ScaleGattOutput()
        let id: Int
        if let uid { id = uid } else if let s = context.saved[Self.uidKey].flatMap({ Int($0) }), (1...0xFFFF).contains(s) { id = s } else {
            id = Int.random(in: 1...0xFFFF)
            o.save[Self.uidKey] = String(id)
        }
        uid = id; last = nil
        func write(_ b: [UInt8]) -> ScaleGattCommand { .write(service: Self.cmdService, characteristic: Self.cmdChar, bytes: b, withResponse: true) }
        o.commands = [write(userPacket(uid: id, user: context.user)), write(Self.timePacket(context.now)),
                      .subscribe(service: Self.measService, characteristic: Self.measChar), write(Self.startPacket)]
        return o
    }

    mutating func received(characteristic: String, bytes d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        guard characteristic == Self.measChar, d.count >= 18, d[3] == 0x02,
              ScaleBytes.u32be(d, 9) == uid, let m = parse(d, context) else { return ScaleGattOutput() }
        let at = m.timestamp ?? context.now
        if let last, Self.isDuplicate(m, at, last.m, last.at) { return ScaleGattOutput() }
        last = (at, m)
        return ScaleGattOutput(measurements: [m])
    }

    private func parse(_ d: [UInt8], _ context: ScaleGattContext) -> ScaleMeasurement? {
        let seconds = ScaleBytes.u32be(d, 5)!
        let kg = Double(ScaleBytes.u16be(d, 13)!) / 100
        guard kg > 0 else { return nil }
        var m = ScaleMeasurement(weightKg: kg)
        if seconds >= Self.earliestPlausible { m.timestamp = Date(timeIntervalSince1970: TimeInterval(seconds)) }
        guard isMini else { return m }

        let w = Float(kg), user = context.user
        let lib = YunmaiLib(male: user.male, heightCm: Float(user.heightCm), activity: activity)
        let fat: Float
        if d[1] >= 0x1E {
            fat = Float(ScaleBytes.u16be(d, 17) ?? 0) / 100
        } else {
            fat = lib.fat(age: user.age, weight: w, resistance: ScaleBytes.u16be(d, 15)!)
        }
        if fat > 0, fat.isFinite {
            let muscle = lib.muscle(fat)
            m.bodyFatPercent = Double(fat)
            m.musclePercent = Double(muscle)
            m.waterPercent = Double(lib.water(fat))
            m.boneKg = Double(lib.boneMass(muscle: muscle, weight: w))
            m.fatFreeMassKg = Double(lib.leanBodyMass(weight: w, bodyFat: fat))
            m.visceralFat = Double(lib.visceralFat(bodyFat: fat, age: user.age))
        }
        return m
    }

    private static func isDuplicate(_ a: ScaleMeasurement, _ aAt: Date, _ b: ScaleMeasurement, _ bAt: Date) -> Bool {
        guard abs(aAt.timeIntervalSince(bAt)) <= 2 else { return false }
        func close(_ x: Double?, _ y: Double?) -> Bool { abs((x ?? 0) - (y ?? 0)) <= 0.01 }
        return close(a.weightKg, b.weightKg) && close(a.bodyFatPercent, b.bodyFatPercent) && close(a.waterPercent, b.waterPercent)
            && close(a.musclePercent, b.musclePercent) && close(a.boneKg, b.boneKg) && close(a.visceralFat, b.visceralFat)
    }
}

public struct YunmaiMiniDriver: ScaleGattDriver {
    public let id = "yunmai-mini", displayName = "Yunmai Mini"
    private var core: YunmaiCore

    public init(activity: YunmaiLib.Activity = .moderate, uid: Int? = nil) {
        core = YunmaiCore(isMini: true, activity: activity, uid: uid)
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        let n = ad.name
        return n.hasPrefix("YUNMAI-SIGNAL") || n.hasPrefix("YUNMAI-ISM") || n.hasPrefix("YUNMAI-ISC2P") || n == "YUNMAI-Scale-3"
    }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput { core.connected(context) }

    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        core.received(characteristic: characteristic, bytes: bytes, context)
    }
}

public struct YunmaiSEDriver: ScaleGattDriver {
    public let id = "yunmai-se", displayName = "Yunmai SE"
    private var core: YunmaiCore

    public init(activity: YunmaiLib.Activity = .moderate, uid: Int? = nil) {
        core = YunmaiCore(isMini: false, activity: activity, uid: uid)
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool { ad.name.hasPrefix("YUNMAI-ISSE") }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput { core.connected(context) }

    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        core.received(characteristic: characteristic, bytes: bytes, context)
    }
}
