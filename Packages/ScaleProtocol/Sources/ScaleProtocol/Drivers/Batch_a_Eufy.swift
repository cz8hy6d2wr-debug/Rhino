import Foundation

struct MiScaleLib {
    let sex: Int, age: Int, height: Float

    private var a: Float { Float(age) }
    private var s: Float { Float(sex) }

    private func lbmCoefficient(_ weight: Float, _ impedance: Float) -> Float {
        var lbm = (height * 9.058 / 100) * (height / 100)
        lbm += weight * 0.32 + 12.226
        lbm -= impedance * 0.0068
        lbm -= a * 0.0542
        return lbm
    }

    func bmi(_ weight: Float) -> Float { weight / (((height * height) / 100) / 100) }

    func lbm(_ weight: Float, _ impedance: Float) -> Float {
        let value = weight - ((bodyFat(weight, impedance) * 0.01) * weight) - boneMass(weight, impedance)
        if (sex == 0 && value >= 84) || (sex == 1 && value >= 93.5) { return 120 }
        return value
    }

    func muscle(_ weight: Float, _ impedance: Float) -> Float {
        guard weight > 0 else { return 0 }
        let smm: Float
        if impedance > 0 {
            let h2OverR = (height * height) / impedance
            let sexTerm: Float = 3.825 * s, ageTerm: Float = 0.071 * a
            smm = 0.401 * h2OverR + sexTerm - ageTerm + 5.102
        } else {
            smm = lbm(weight, impedance) * (sex == 1 ? 0.52 : 0.46)
        }
        return min(max((smm / weight) * 100, 10), 60)
    }

    func water(_ weight: Float, _ impedance: Float) -> Float {
        let value = (100 - bodyFat(weight, impedance)) * 0.7
        return (value < 50 ? 1.02 : 0.98) * value
    }

    func boneMass(_ weight: Float, _ impedance: Float) -> Float {
        let base: Float = sex == 0 ? 0.245691014 : 0.18016894
        var bone = (base - (lbmCoefficient(weight, impedance) * 0.05158)) * -1
        bone = bone > 2.2 ? bone + 0.1 : bone - 0.1
        if (sex == 0 && bone > 5.1) || (sex == 1 && bone > 5.2) { bone = 8 }
        return bone
    }

    func visceralFat(_ weight: Float) -> Float {
        if sex == 0 {
            if weight > (13 - (height * 0.5)) * -1 {
                let subsub = ((height * 1.45) + (height * 0.1158) * height) - 120
                let sub = weight * 500 / subsub
                return (sub - 6) + (a * 0.07)
            }
            let sub: Float = 0.691 + (height * -0.0024) + (height * -0.0024)
            return (((height * 0.027) - (sub * weight)) * -1) + (a * 0.07) - a
        }
        if height < weight * 1.6 {
            let sub = ((height * 0.4) - (height * (height * 0.0826))) * -1
            return ((weight * 305) / (sub + 48)) - 2.9 + (a * 0.15)
        }
        let sub: Float = 0.765 + height * -0.0015
        return (((height * 0.143) - (weight * sub)) * -1) + (a * 0.15) - 5
    }

    func bodyFat(_ weight: Float, _ impedance: Float) -> Float {
        var lbmSub: Float = 0.8
        if sex == 0 && age <= 49 { lbmSub = 9.25 } else if sex == 0 && age > 49 { lbmSub = 7.25 }
        let coefficient = lbmCoefficient(weight, impedance)
        var c: Float = 1
        if sex == 1 && weight < 61 {
            c = 0.98
        } else if sex == 0 && weight > 60 {
            c = 0.96
            if height > 160 { c *= 1.03 }
        } else if sex == 0 && weight < 50 {
            c = 1.02
            if height > 160 { c *= 1.03 }
        }
        let fat = (1 - (((coefficient - lbmSub) * c) / weight)) * 100
        return fat > 63 ? 75 : fat
    }
}

public struct EufyC20Driver: ScaleBroadcastDriver {
    public let id = "eufy-c20", displayName = "Eufy C20 (T9130)"
    private static let company: UInt16 = 48228
    private var weight: Double?, impedance: Double?, heartRate: Int?
    private var published = false
    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        if ad.manufacturerData[Self.company] != nil { return true }
        let name = ad.name.uppercased()
        return name.hasPrefix("EUFY") && (name.contains("C20") || name.contains("T9130"))
    }

    public mutating func handle(_ ad: ScaleAdvertisement, user: ScaleUser) -> ScaleBroadcastResult {
        guard !published, let p = ad.batchASortedRecords.first(where: { $0.value.count >= 14 })?.value else { return .ignored }
        let flags = p[10]
        var kg: Double?, hr: Int?, ohm: Double?
        if flags & 0x01 != 0, let raw = ScaleBytes.u16le(p, 12), raw != 0 { kg = Double(raw) / 100 }
        if flags & 0x80 != 0, p.count >= 16, p[15] != 0 { hr = Int(p[15]) }
        if flags & 0x40 != 0, let raw = ScaleBytes.u16le(p, 17), raw != 0 { ohm = Double(raw) / 10 }
        guard kg != nil || hr != nil || ohm != nil else { return .ignored }

        weight = kg ?? weight
        impedance = impedance ?? ohm
        heartRate = heartRate ?? hr
        guard weight != nil, impedance != nil, heartRate != nil, let done = measurement(user: user) else {
            return .measuring(liveKg: weight)
        }
        published = true
        return .finished(done)
    }

    public mutating func flush(user: ScaleUser) -> ScaleMeasurement? {
        guard !published, let m = measurement(user: user) else { return nil }
        published = true
        return m
    }

    private func measurement(user: ScaleUser) -> ScaleMeasurement? {
        guard let weight else { return nil }
        var m = ScaleMeasurement(weightKg: weight)
        m.heartRate = heartRate
        if let impedance {
            let lib = MiScaleLib(sex: user.male ? 1 : 0, age: user.age, height: Float(user.heightCm))
            let w = Float(weight), r = Float(impedance)
            m.resistanceOhm = impedance
            m.bodyFatPercent = Double(lib.bodyFat(w, r))
            m.waterPercent = Double(lib.water(w, r))
            m.musclePercent = Double(lib.muscle(w, r))
            m.boneKg = Double(lib.boneMass(w, r))
            m.fatFreeMassKg = Double(lib.lbm(w, r))
            m.visceralFat = Double(lib.visceralFat(w))
        }
        return m
    }
}
