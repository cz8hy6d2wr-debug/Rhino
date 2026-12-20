import Foundation

struct YunmaiXLib {
    enum ActivityLevel: Sendable { case sedentary, mild, moderate, heavy, extreme }

    let sex: Int, height: Float
    private let fitnessBodyType: Bool

    init(sex: Int, height: Float, activityLevel: ActivityLevel) {
        self.sex = sex; self.height = height
        fitnessBodyType = Self.toYunmaiActivityLevel(activityLevel) == 1
    }

    static func toYunmaiActivityLevel(_ level: ActivityLevel) -> Int {
        level == .heavy || level == .extreme ? 1 : 0
    }

    func water(bodyFat: Float) -> Float { ((100 - bodyFat) * 0.726 * 100 + 0.5) / 100 }

    func fat(age: Int, weight: Float, resistance: Int) -> Float {
        var r = (Float(resistance) - 100) / 100
        let h = height / 100
        if r >= 1 { r = Float(Double(r).squareRoot()) }
        var fat = (weight * 1.5 / h / h) + (Float(age) * 0.08)
        if sex == 1 { fat -= 10.8 }
        fat = (fat - 7.4) + r
        return fat < 5 || fat > 75 ? 0 : fat
    }

    func muscle(bodyFat: Float) -> Float {
        let m = (100 - bodyFat) * (fitnessBodyType ? 0.7 : 0.67)
        return ((m * 100) + 0.5) / 100
    }

    func skeletalMuscle(bodyFat: Float) -> Float {
        let m = (100 - bodyFat) * (fitnessBodyType ? 0.6 : 0.53)
        return ((m * 100) + 0.5) / 100
    }

    func boneMass(muscle: Float, weight: Float) -> Float {
        let h = height - 170
        let bone: Float
        if sex == 1 {
            bone = ((weight * (muscle / 100) * 4) / 7 * 0.22 * 0.6) + (h / 100)
        } else {
            bone = ((weight * (muscle / 100) * 4) / 7 * 0.34 * 0.45) + (h / 100)
        }
        return ((bone * 10) + 0.5) / 10
    }

    func leanBodyMass(weight: Float, bodyFat: Float) -> Float { weight * (100 - bodyFat) / 100 }

    func visceralFat(bodyFat: Float, age: Int) -> Float {
        var f = bodyFat
        let a = age < 18 || age > 120 ? 18 : age
        if !fitnessBodyType {
            if sex == 1 {
                f -= a < 40 ? 21 : a < 60 ? 22 : 24
            } else {
                f -= a < 40 ? 34 : a < 60 ? 35 : 36
            }
            let d: Float = f > 0 ? 1.1 : sex == 1 ? 1.4 : 1.8
            return min(max((f / d) + 9.5, 1), 30)
        }
        let vf: Float = bodyFat > 15 ? (bodyFat - 15) / 1.1 + 12 : -1 * (15 - bodyFat) / 1.4 + 12
        return min(max(vf, 1), 9)
    }
}

enum YunmaiXAdv {
    static let stateLive = 0x01, stateStable = 0x02, stateFinal = 0x03

    struct Frame: Equatable { let state: Int, weightKg: Double, impedanceOhm: Int }

    static func parse(manufacturerId: UInt16, payload p: [UInt8]?, address: String? = nil) -> Frame? {
        guard let p, p.count == 14 else { return nil }
        let signature = Array(p[4...6])
        guard signature == [0x0B, 0x74, 0x17] || signature == [0x06, 0x52, 0x11] else { return nil }
        guard p[7...12].reduce(0, ^) == p[13] else { return nil }
        if let octets = address?.split(separator: ":").compactMap({ UInt8($0, radix: 16) }), octets.count == 6 {
            guard manufacturerId == UInt16(octets[4]) << 8 | UInt16(octets[5]),
                  p[0] == octets[3], p[1] == octets[2], p[2] == octets[1], p[3] == octets[0] else { return nil }
        }
        return Frame(state: Int(p[8]), weightKg: Double(Int(p[9]) << 8 | Int(p[10])) / 100,
                     impedanceOhm: Int(p[11]) << 8 | Int(p[12]))
    }
}

public struct YunmaiXDriver: ScaleBroadcastDriver {
    public let id = "yunmai-x", displayName = "Yunmai X"
    private let activityLevel: YunmaiXLib.ActivityLevel
    private var armed = true

    public init() { activityLevel = .moderate }
    init(activityLevel: YunmaiXLib.ActivityLevel) { self.activityLevel = activityLevel }

    private func frame(in ad: ScaleAdvertisement) -> YunmaiXAdv.Frame? {
        for record in ad.batchASortedRecords {
            if let f = YunmaiXAdv.parse(manufacturerId: record.key, payload: record.value) { return f }
        }
        return nil
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        frame(in: ad) != nil || ad.batchAAdvertises(service: "1320")
    }

    public mutating func handle(_ ad: ScaleAdvertisement, user: ScaleUser) -> ScaleBroadcastResult {
        guard let f = frame(in: ad) else { return .ignored }
        switch f.state {
        case YunmaiXAdv.stateLive, YunmaiXAdv.stateStable:
            armed = true
            return .measuring(liveKg: f.weightKg > 0 ? f.weightKg : nil)
        case YunmaiXAdv.stateFinal:
            guard armed else { return .measuring(liveKg: nil) }
            guard f.weightKg > 0 else { return .ignored }
            armed = false
            return .finished(measurement(f, user: user))
        default:
            return .ignored
        }
    }

    private func measurement(_ f: YunmaiXAdv.Frame, user: ScaleUser) -> ScaleMeasurement {
        var m = ScaleMeasurement(weightKg: f.weightKg)
        guard f.impedanceOhm > 0 else { return m }
        m.resistanceOhm = Double(f.impedanceOhm)
        let lib = YunmaiXLib(sex: user.male ? 1 : 0, height: Float(user.heightCm), activityLevel: activityLevel)
        let w = Float(f.weightKg), fat = lib.fat(age: user.age, weight: w, resistance: f.impedanceOhm)
        guard fat > 0, fat.isFinite else { return m }
        let muscle = lib.muscle(bodyFat: fat)
        m.bodyFatPercent = Double(fat)
        m.musclePercent = Double(muscle)
        m.waterPercent = Double(lib.water(bodyFat: fat))
        m.boneKg = Double(lib.boneMass(muscle: muscle, weight: w))
        m.fatFreeMassKg = Double(lib.leanBodyMass(weight: w, bodyFat: fat))
        m.visceralFat = Double(lib.visceralFat(bodyFat: fat, age: user.age))
        return m
    }
}
