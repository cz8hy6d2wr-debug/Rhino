import Foundation

struct OkOkV2Lib {
    let age: Int, sex: Int, height: Float

    private var a: Float { Float(age) }
    private var male: Bool { sex == 1 }
    private func clamp(_ v: Float, _ lo: Float, _ hi: Float) -> Float { min(max(v, lo), hi) }

    func lbm(_ w: Float, _ r: Float) -> Float { w - fatMass(w, r) }

    func muscle(_ w: Float, _ r: Float) -> Float {
        let sexTerm: Float = Float(sex) * 2.4269
        let first: Float = (height * 0.2573) + (w * 0.1745) - (a * 0.0161)
        let smm: Float = first + sexTerm - (r * 0.017) - 20.2165
        return clamp(smm, 20, 70) * 100 / w
    }

    private func muscleMass(_ w: Float, _ r: Float) -> Float {
        let fat = bodyFat(w, r)
        if fat > 45 { return (w - (w * 0.05)) - 4 }
        if fat < 5 { return (w - (w * 0.05)) - 1 }
        let raw: Float
        if male {
            let first: Float = (height * 0.2867) + (w * 0.3894) - (a * 0.0408)
            raw = first - (r * 0.01235) - 15.7665
        } else {
            let first: Float = (height * 0.3186) + (w * 0.1934) - (a * 0.0206)
            raw = first - (r * 0.0132) - 16.4556
        }
        return clamp(raw, 20, 70)
    }

    func water(_ w: Float, _ r: Float) -> Float {
        guard age > 17 else { return 0 }
        let kg: Float
        if male {
            let first: Float = (height * 0.0939) + (w * 0.3758) - (a * 0.0032)
            kg = first - (r * 6.925E-3) + 0.097
        } else {
            let first: Float = (height * 0.0877) + (w * 0.2973) - (a * 0.0128)
            kg = first - (r * 0.00603) + 0.5175
        }
        return clamp(kg / w * 100, 20, 85)
    }

    func waterMass(_ w: Float, _ r: Float) -> Float {
        guard age > 17 else { return 0 }
        return (water(w, r) / 100) * w
    }

    func boneMass(_ w: Float, _ r: Float) -> Float {
        clamp(w - fatMass(w, r) - muscleMass(w, r), 1, 4)
    }

    func visceralFat(_ w: Float, _ r: Float) -> Float {
        guard age > 17 else { return 0 }
        let f: Float
        if male {
            let first: Float = (height * -0.2675) + (w * 0.42) + (a * 0.1462)
            f = first + (r * 0.0123) + 13.9871
        } else {
            let first: Float = (height * -0.1651) + (w * 0.2628) + (a * 0.0649)
            f = first + (r * 0.0024) + 12.3445
        }
        return clamp(f, 1, 60)
    }

    private func fatMass(_ w: Float, _ r: Float) -> Float {
        if male {
            let first: Float = (height * -0.3315) + (w * 0.6216) + (a * 0.0183)
            return first + (r * 0.0085) + 22.554
        }
        let first: Float = (height * -0.3332) + (w * 0.7509) + (a * 0.0196)
        return first + (r * 0.0072) + 22.7193
    }

    func bodyFat(_ w: Float, _ r: Float) -> Float { clamp(fatMass(w, r) / w * 100, 5, 45) }

    func bmr(_ w: Float) -> Float {
        if male {
            let first: Float = 66 + (w * 13.7) + (height * 5)
            return first - (a * 6.8)
        }
        let first: Float = 655 + (w * 9.6) + (height * 1.8)
        return first - (a * 4.7)
    }

    func protein(_ w: Float, _ r: Float) -> Float {
        guard age > 17 else { return 0 }
        return (muscleMass(w, r) - waterMass(w, r)) / w * 100
    }

    func bodyAge(_ w: Float, _ r: Float) -> Int {
        guard age > 17 else { return 0 }
        let value: Float
        if male {
            let first: Float = (height * -0.7471) + (w * 0.9161) + (a * 0.4184)
            value = first + (r * 0.0517) + 54.2267
        } else {
            let first: Float = (height * -1.1165) + (w * 1.5784) + (a * 0.4615)
            value = first + (r * 0.0415) + 83.2548
        }
        return min(max(Int(value), 18), 80)
    }
}

public struct OkOkDriver: ScaleBroadcastDriver {
    public let id = "okok", displayName = "OKOK scale"
    private static let v20: UInt16 = 0x20CA, v11: UInt16 = 0x11CA, vf0: UInt16 = 0xF0FF
    private var published = false
    public init() {}

    private static func c0Record(_ ad: ScaleAdvertisement) -> [UInt8]? {
        ad.batchASortedRecords.first { $0.key & 0xFF == 0xC0 }?.value
    }

    public static func variant(_ ad: ScaleAdvertisement) -> String? {
        let hasC0 = c0Record(ad) != nil
        let name = ad.name, lower = name.lowercased()
        guard (name.isEmpty && hasC0) || name == "ADV" || name == "Chipsea-BLE"
                || lower.hasPrefix("yoda0") || lower.hasPrefix("yoda1") else { return nil }
        if ad.manufacturerData[v20] != nil { return "OKOK V20" }
        if ad.manufacturerData[v11] != nil { return "OKOK V11" }
        if ad.manufacturerData[vf0] != nil { return "OKOK VF0" }
        return hasC0 ? "OKOK C0" : nil
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool { Self.variant(ad) != nil }

    static func parseV20(_ d: [UInt8]) -> (kg: Double, ohm: Double)? {
        guard d.count == 19, d[6] & 0x01 != 0,
              d[0..<12].reduce(0x20, ^) == d[12],
              let weight = ScaleBytes.u16be(d, 8), let ohm = ScaleBytes.u16be(d, 10) else { return nil }
        return (Double(weight) / (d[6] & 0x04 != 0 ? 100 : 10), Double(ohm) / 10)
    }

    private static func divider(_ attributes: UInt8) -> Double {
        switch (attributes >> 1) & 3 {
        case 1: return 1
        case 2: return 100
        default: return 10
        }
    }

    static func parseV11(_ d: [UInt8]) -> Double? {
        guard d.count == 23, d[0..<16].reduce(0xCA ^ 0x11, ^) == d[16],
              let weight = ScaleBytes.u16be(d, 3) else { return nil }
        let div = divider(d[9])
        switch (d[9] >> 3) & 3 {
        case 0: return Double(weight) / div
        case 1: return Double(weight) / (div * 2)
        case 2: return (Double(weight) / div) / 2.204623
        default: return Double(weight >> 8) * 6.350293 + (Double(weight & 0xFF) / div) * 0.453592
        }
    }

    static func parseVF0(_ d: [UInt8]) -> Double? {
        guard d.count >= 4 else { return nil }
        return Double(Int(d[3]) << 8 | Int(d[2])) / 10
    }

    static func parseC0(_ d: [UInt8]) -> (kg: Double, ohm: Double)? {
        guard d.count >= 13, d[6] & 0x01 != 0, let raw = ScaleBytes.u16be(d, 0), let ohm = ScaleBytes.u16be(d, 2) else { return nil }
        let div = divider(d[6])
        let kg: Double
        switch (d[6] >> 3) & 3 {
        case 0: kg = Double(raw) / div
        case 1: kg = Double(raw) / div / 2
        case 2: kg = (Double(raw) / div) / 2.20462
        default: kg = Double(d[0]) * 6.350293 + (Double(d[1]) / div) * 0.453592
        }
        return (kg, Double(ohm) / 10)
    }

    public mutating func handle(_ ad: ScaleAdvertisement, user: ScaleUser) -> ScaleBroadcastResult {
        guard !published, let m = measurement(ad, user: user), m.weightKg > 0 else { return .ignored }
        published = true
        return .finished(m)
    }

    private func measurement(_ ad: ScaleAdvertisement, user: ScaleUser) -> ScaleMeasurement? {
        if let (kg, ohm) = ad.manufacturerData[Self.v20].flatMap(Self.parseV20) {
            var m = ScaleMeasurement(weightKg: kg)
            if ohm > 0 { m.resistanceOhm = ohm }
            return m
        }
        if let kg = ad.manufacturerData[Self.v11].flatMap(Self.parseV11) { return ScaleMeasurement(weightKg: kg) }
        if let kg = ad.manufacturerData[Self.vf0].flatMap(Self.parseVF0) { return ScaleMeasurement(weightKg: kg) }
        guard let (kg, ohm) = Self.c0Record(ad).flatMap(Self.parseC0) else { return nil }
        var m = ScaleMeasurement(weightKg: kg)
        guard user.age > 5, ohm != 0 else { return m }
        let lib = OkOkV2Lib(age: user.age, sex: user.male ? 1 : 0, height: Float(user.heightCm))
        let w = Float(kg), r = Float(ohm)
        m.waterPercent = Double(lib.water(w, r))
        m.visceralFat = Double(lib.visceralFat(w, r))
        m.bodyFatPercent = Double(lib.bodyFat(w, r))
        m.musclePercent = Double(lib.muscle(w, r))
        m.fatFreeMassKg = Double(lib.lbm(w, r))
        m.boneKg = Double(lib.boneMass(w, r))
        m.basalMetabolismKcal = Double(lib.bmr(w))
        m.resistanceOhm = ohm
        return m
    }
}
