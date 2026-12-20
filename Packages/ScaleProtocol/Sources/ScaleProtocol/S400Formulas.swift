import Foundation

public struct S400Inputs: Equatable, Sendable {
    public let age: Int
    public let male: Bool
    public let heightCm: Double
    public let weightKg: Double
    public let lowOhm: Double
    public let highOhm: Double?

    public init(age: Int, male: Bool, heightCm: Double, weightKg: Double, lowOhm: Double, highOhm: Double?) {
        self.age = age; self.male = male; self.heightCm = heightCm; self.weightKg = weightKg
        self.lowOhm = lowOhm; self.highOhm = highOhm
    }

    public var bmi: Double { weightKg / pow(heightCm / 100, 2) }
}

public struct S400Composition: Equatable, Sendable {
    public var bodyFatPercent: Double?
    public var fatMassKg: Double?
    public var fatFreeMassKg: Double?
    public var waterKg: Double?
    public var waterPercent: Double?
    public var skeletalMuscleKg: Double?
    public var softLeanMassKg: Double?
    public var proteinKg: Double?
    public var proteinPercent: Double?
    public var boneKg: Double?
    public var visceralFatLevel: Double?
    public var basalMetabolismKcal: Double?
    public var standardWeightKg: Double?
    public var bodyAge: Double?
    public var score: Double?
    public var waistHipRatio: Double?
}

public extension S400Composition {

    static var empty: S400Composition { S400Composition() }
}

public enum S400XiaomiFit {

    public static func compute(_ i: S400Inputs) -> S400Composition? {
        guard let high = i.highOhm, (18...80).contains(i.age), (150...200).contains(i.heightCm),
              (40...150).contains(i.weightKg), (300...700).contains(i.lowOhm), high > 200, high < i.lowOhm
        else { return nil }
        let f = features(i, high: high)
        func v(_ c: [Double]) -> Double { zip(c, f).reduce(0) { $0 + $1.0 * $1.1 } }
        typealias C = S400FitCoefficients
        return S400Composition(
            bodyFatPercent: v(C.bfp), fatMassKg: v(C.bfm), fatFreeMassKg: v(C.ffm),
            waterKg: v(C.bwm), waterPercent: v(C.bwp), skeletalMuscleKg: v(C.smm),
            softLeanMassKg: v(C.slm), proteinKg: v(C.pm), proteinPercent: v(C.pp), boneKg: v(C.bmc),
            visceralFatLevel: v(C.vfl), basalMetabolismKcal: v(C.bmr), standardWeightKg: v(C.swt),
            bodyAge: v(C.ma), score: v(C.sbc), waistHipRatio: v(C.whr))
    }

    static func features(_ i: S400Inputs, high: Double) -> [Double] {
        let a = Double(i.age), s = i.male ? 1.0 : 0.0, h = i.heightCm, w = i.weightKg, l = i.lowOhm
        let b = i.bmi, d = l - high, r = d / l
        var base = [1, a, h, w, l, high, d, b, h * h / l, h * h / high, w / l, 1 / b, log(l), r, log(max(d, 1))]
        base += [0.02, 0.05, 0.08, 0.11, 0.14, 0.18].map { max(0, r - $0) }
        base += [50.0, 60, 70, 80, 90, 100].map { max(0, w - $0) }
        base += [20.0, 25, 30].map { max(0, b - $0) }
        var x = base + base.map { s * $0 }
        let core = [a, h, w, l, d, b, h * h / l, r, max(0, r - 0.05), max(0, r - 0.11)]
        for p in core.indices {
            for q in p..<core.count {
                let t = core[p] * core[q] / 1000
                x.append(t)
                x.append(s * t)
            }
        }
        return x
    }
}

public enum S400PublishedFormulas {
    public static func compute(_ i: S400Inputs) -> S400Composition? {
        guard (18...120).contains(i.age), (100...230).contains(i.heightCm), (20...250).contains(i.weightKg),
              (200...1500).contains(i.lowOhm), (12...60).contains(i.bmi) else { return nil }
        let w = i.weightKg, h = i.heightCm, a = Double(i.age), sex = i.male ? 1.0 : 0.0
        var low = i.lowOhm
        if let high = i.highOhm {
            low = max(low, high)

            if abs(i.lowOhm - high) / min(i.lowOhm, high) < 0.01 { return bodyOnly(i) }
        }
        let index = h * h / low
        let ffm = 0.340 * index + 15.34 * (h / 100) + 0.273 * w - 0.127 * a + 4.56 * sex - 12.44
        let water = 0.732 * ffm
        let fromBmi = 1.20 * i.bmi + 0.23 * a - 10.8 * sex - 5.4
        let fat = (w - ffm) / w * 100
        let range = i.male ? (0.38 * w)...(0.68 * w) : (0.35 * w)...(0.63 * w)
        guard range.contains(water), abs(fat - fromBmi) <= 12 else { return bodyOnly(i) }

        var c = bodyOnly(i)
        c.bodyFatPercent = fat
        c.fatMassKg = w - ffm
        c.fatFreeMassKg = ffm
        c.waterKg = water
        c.waterPercent = water / w * 100
        c.skeletalMuscleKg = min(75, max(8, 0.401 * index + 3.825 * sex - 0.071 * a + 5.102))
        c.basalMetabolismKcal = min(4000, max(800, 370 + 21.6 * ffm))
        return c
    }

    private static func bodyOnly(_ i: S400Inputs) -> S400Composition {
        var c = S400Composition()
        c.boneKg = (i.male ? 0.041 : 0.036) * i.weightKg
        c.basalMetabolismKcal = min(4000, max(800, 10 * i.weightKg + 6.25 * i.heightCm - 5 * Double(i.age) + (i.male ? 5 : -161)))
        return c
    }
}
