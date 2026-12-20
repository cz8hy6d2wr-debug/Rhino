import Foundation

public struct EtekcityLib: Sendable {
    public let male: Bool, age: Int, weightKg: Double, heightM: Double, impedance: Double

    public init(male: Bool, age: Int, weightKg: Double, heightM: Double, impedance: Double) {
        self.male = male; self.age = age; self.weightKg = weightKg; self.heightM = heightM; self.impedance = impedance
    }

    private func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(max(v, lo), hi) }

    public var bmi: Double { weightKg / (heightM * heightM) }

    public var bodyFatPercentage: Double {
        let raw = (((male ? 0.103 : 0.097) * Double(age) + (male ? 1.524 : 1.545) * bmi - 500.0 / impedance - (male ? 22.0 : 12.7)) * 10).rounded(.down) / 10.0
        return clamp(raw, 5, 75)
    }

    public var fatFreeWeight: Double { weightKg * (1 - bodyFatPercentage / 100) }

    public var visceralFat: Double {
        clamp((male ? 0.8666 : 0.8895) * bmi + (male ? 0.0082 : 0.0943) * bodyFatPercentage
              + (male ? 0.026 : -0.0534) * (weightKg - fatFreeWeight) - (male ? 14.2692 : 16.215), 1, 30)
    }

    public var boneMass: Double { max(1.0, (male ? 0.05 : 0.06) * fatFreeWeight) }

    public var water: Double { clamp((male ? 0.76 : 0.73) * (fatFreeWeight - boneMass) / weightKg * 100.0, 10, 80) }

    public var basalMetabolicRate: Double { clamp(fatFreeWeight * 21.6 + 370, 900, 2500) }

    public var skeletalMusclePercentage: Double { (male ? 0.68 : 0.62) * (fatFreeWeight - boneMass) / weightKg * 100.0 }

    public var subcutaneousFat: Double { (male ? 0.965 : 0.983) * bodyFatPercentage - (male ? 0.22 : 0.303) * visceralFat }

    public var muscleMass: Double { weightKg - boneMass - 0.01 * bodyFatPercentage * weightKg }

    public var proteinPercentage: Double {
        max(5.0, 100 - (male ? 1.0 : 1.05) * bodyFatPercentage - boneMass / weightKg * 100 - water)
    }

    public var weightScore: Int {
        let res = (male ? 0.7 : 0.45) * ((male ? 100.0 : 137.0) * heightM - (male ? 80.0 : 110.0))
        if res <= weightKg {
            if 1.3 * res < weightKg { return 50 }
            return Int(100 - 50 * (weightKg - res) / (0.3 * res))
        }
        if res * 0.7 < weightKg { return Int(100 - 50 * (res - weightKg) / (0.3 * res)) }
        for x in 0..<6 where res * Double(x) / 10 > weightKg { return x * 10 }
        return 0
    }

    public var fatScore: Int {
        let c = male ? 16.0 : 26.0, f = bodyFatPercentage
        if c < f { return f >= 45 ? 50 : Int(100 - 50 * (f - c) / (45 - c)) }
        return Int(100 - 50 * (c - f) / (c - 5))
    }

    public var bmiScore: Int {
        let b = bmi
        if b >= 35 { return 50 }
        if b >= 22 { return Int(100 - 3.85 * (b - 22)) }
        if b >= 15 { return Int(100 - 3.85 * (22 - b)) }
        if b >= 10 { return 40 }
        if b >= 5 { return 30 }
        return 20
    }

    public var healthScore: Int { (weightScore + fatScore + bmiScore) / 3 }

    public var metabolicAge: Int {
        let limits = [50, 60, 65, 68, 70, 73, 75, 80, 85, 88, 90, 93, 95, 97, 98, 99]
        let adjust = limits.firstIndex { healthScore < $0 } ?? 16
        return max(18, age + 8 - adjust)
    }
}

public struct EtekcityESF551Driver: ScaleGattDriver {
    public let id = "etekcity-esf551", displayName = "Etekcity ESF-551"
    private static let service = "FFF0", notify = "FFF1", write = "FFF2"

    private let displayUnit: UInt8?

    public init(displayUnit: UInt8? = nil) { self.displayUnit = displayUnit }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        ad.name.lowercased().hasPrefix("etekcity smart fitness scale")
    }

    public static func unitCommand(_ unit: UInt8) -> [UInt8] {
        [0xA5, 0x22, 0x03, 0x05, 0x00, 43 &- unit, 0x01, 0x63, 0xA1, 0x00, unit]
    }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        var c: [ScaleGattCommand] = []
        if let displayUnit {
            c.append(.write(service: Self.service, characteristic: Self.write, bytes: Self.unitCommand(displayUnit), withResponse: false))
        }
        c.append(.subscribe(service: Self.service, characteristic: Self.notify))
        return ScaleGattOutput(commands: c)
    }

    public mutating func received(characteristic: String, bytes d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        guard characteristic == Self.notify, d.count == 22, d[0] == 0xA5, d[1] == 0x02, d[3] == 0x10, d[4] == 0x00,
              d[6] == 0x01, d[7] == 0x61, d[8] == 0xA1, d[9] == 0x00 else { return ScaleGattOutput() }
        let grams = Int(d[10]) | Int(d[11]) << 8 | Int(d[12]) << 16
        guard grams > 0 else { return ScaleGattOutput() }
        let kg = Double(grams) / 1000
        let impedance = Double(ScaleBytes.u16le(d, 13)!)
        guard d[20] == 1, impedance > 0 else { return ScaleGattOutput(liveKg: kg) }

        var m = ScaleMeasurement(weightKg: kg)
        m.resistanceOhm = impedance
        if impedance < 1500 { StandardImpedance.apply(to: &m, resistance: impedance, user: context.user) }
        return ScaleGattOutput(measurements: [m], finished: true)
    }
}
