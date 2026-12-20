import Foundation

private func clamp<T: Comparable>(_ v: T, _ low: T, _ high: T) -> T { min(max(v, low), high) }

public struct MiScaleBodyComposition: Sendable {
    let sex: Int, age: Int, height: Float
    private var a: Float { Float(age) }
    public init(sex: Int, age: Int, height: Float) { self.sex = sex; self.age = age; self.height = height }

    private func lbmCoefficient(_ weight: Float, _ impedance: Float) -> Float {
        var lbm: Float = (height * 9.058 / 100) * (height / 100)
        lbm += weight * 0.32 + 12.226
        lbm -= impedance * 0.0068
        lbm -= a * 0.0542
        return lbm
    }

    public func bmi(_ weight: Float) -> Float { weight / (((height * height) / 100) / 100) }

    public func lbm(_ weight: Float, _ impedance: Float) -> Float {
        var lean: Float = weight - ((bodyFat(weight, impedance) * 0.01) * weight) - boneMass(weight, impedance)
        if sex == 0 && lean >= 84 { lean = 120 } else if sex == 1 && lean >= 93.5 { lean = 120 }
        return lean
    }

    public func muscle(_ weight: Float, _ impedance: Float) -> Float {
        if weight <= 0 { return 0 }
        let smm: Float
        if impedance > 0 {
            let h2OverR: Float = (height * height) / impedance
            let sexTerm: Float = 3.825 * Float(sex)
            smm = 0.401 * h2OverR + sexTerm - 0.071 * a + 5.102
        } else {
            smm = lbm(weight, impedance) * (sex == 1 ? 0.52 : 0.46)
        }
        return clamp((smm / weight) * 100, 10, 60)
    }

    public func water(_ weight: Float, _ impedance: Float) -> Float {
        let w: Float = (100 - bodyFat(weight, impedance)) * 0.7
        return (w < 50 ? 1.02 : 0.98) * w
    }

    public func boneMass(_ weight: Float, _ impedance: Float) -> Float {
        let base: Float = sex == 0 ? 0.245691014 : 0.18016894
        var bone: Float = (base - (lbmCoefficient(weight, impedance) * 0.05158)) * -1
        bone = bone > 2.2 ? bone + 0.1 : bone - 0.1
        if sex == 0 && bone > 5.1 { bone = 8 } else if sex == 1 && bone > 5.2 { bone = 8 }
        return bone
    }

    public func visceralFat(_ weight: Float) -> Float {
        let h = height
        if sex == 0 {
            if weight > (13 - (h * 0.5)) * -1 {
                let subsub: Float = ((h * 1.45) + (h * 0.1158) * h) - 120
                let sub: Float = weight * 500 / subsub
                return (sub - 6) + (a * 0.07)
            }
            let sub: Float = 0.691 + (h * -0.0024) + (h * -0.0024)
            let inner: Float = ((h * 0.027) - (sub * weight)) * -1
            return inner + (a * 0.07) - a
        }
        if h < weight * 1.6 {
            let sub: Float = ((h * 0.4) - (h * (h * 0.0826))) * -1
            let first: Float = (weight * 305) / (sub + 48)
            return first - 2.9 + (a * 0.15)
        }
        let sub: Float = 0.765 + h * -0.0015
        let inner: Float = ((h * 0.143) - (weight * sub)) * -1
        return inner + (a * 0.15) - 5
    }

    public func bodyFat(_ weight: Float, _ impedance: Float) -> Float {
        var lbmSub: Float = 0.8
        if sex == 0 && age <= 49 { lbmSub = 9.25 } else if sex == 0 && age > 49 { lbmSub = 7.25 }
        let coefficient = lbmCoefficient(weight, impedance)
        var coeff: Float = 1
        if sex == 1 && weight < 61 {
            coeff = 0.98
        } else if sex == 0 && weight > 60 {
            coeff = 0.96
            if height > 160 { coeff *= 1.03 }
        } else if sex == 0 && weight < 50 {
            coeff = 1.02
            if height > 160 { coeff *= 1.03 }
        }
        let fat: Float = (1 - (((coefficient - lbmSub) * coeff) / weight)) * 100
        return fat > 63 ? 75 : fat
    }
}

public struct BodyMiScaleBodyComposition: Sendable {
    let male: Bool, age: Int, height: Float
    private var a: Float { Float(age) }
    public init(male: Bool, age: Int, height: Float) { self.male = male; self.age = age; self.height = height }

    public func lbm(_ weight: Float, _ impedance: Float) -> Float {
        let first: Float = (height * 9.058 / 100) * (height / 100)
        var value: Float = first + weight * 0.32 + 12.226 - impedance * 0.0068 - a * 0.0542
        if !male { value *= 0.84 }
        return min(value, weight * 0.98)
    }

    public func fat(_ weight: Float, lbm: Float) -> Float {
        clamp((weight - lbm) / weight * 100, male ? 5 : 10, 75)
    }

    public func water(fatPercent: Float) -> Float { clamp((100 - fatPercent) * 0.73, 35, 73) }

    public func protein(_ weight: Float, lbm: Float) -> Float { clamp(lbm * 0.195 / weight * 100, 5, 32) }

    public func boneMass(lbm: Float) -> Float {
        let base: Float = male ? 0.18016894 : 0.245691014
        var bone: Float = (base - lbm * 0.05158) * -1
        bone = bone > 2.2 ? bone + 0.1 : bone - 0.1
        if (male && bone > 5.2) || (!male && bone > 5.1) { bone = 8 }
        return clamp(bone, 0.5, 8)
    }

    public func muscleMass(_ weight: Float, fatPercent: Float, boneMass: Float) -> Float {
        let fatKg: Float = fatPercent * 0.01 * weight
        return clamp(weight - fatKg - boneMass, 10, 120)
    }

    public func bmr(_ weight: Float) -> Float {
        let table: [(Float, Float)] = male
            ? [(59.512, -30.4), (22.706, 504.3), (17.686, 658.2), (15.057, 692.2), (11.472, 873.1), (11.711, 587.7)]
            : [(58.317, -31.1), (20.315, 485.9), (13.384, 692.6), (14.818, 486.6), (8.126, 845.6), (9.082, 658.5)]
        let row: (Float, Float)
        switch age {
        case ..<3: row = table[0]
        case ..<10: row = table[1]
        case ..<18: row = table[2]
        case ..<30: row = table[3]
        case ..<60: row = table[4]
        default: row = table[5]
        }
        return clamp(row.0 * weight + row.1, 500, 5000)
    }

    public func visceralFat(_ w: Float) -> Float {
        let h = height
        let value: Float
        if male {
            if h < w * 1.6 + 63 {
                let d: Float = (h * 0.0826 * h - h * 0.4) + 48
                let part: Float = (w * 305) / d - 2.9
                value = a * 0.15 + part
            } else {
                let part: Float = w * (h * -0.0015 + 0.765) - h * 0.143
                value = a * 0.15 + part - 5
            }
        } else {
            if w <= h * 0.5 - 13 {
                let part: Float = w * (h * -0.0024 + 0.691) - h * 0.027
                value = a * 0.07 + part - 10.5
            } else {
                let d: Float = (h * 1.45 + h * 0.1158 * h) - 120
                let part: Float = (w * 500) / d - 6
                value = a * 0.07 + part
            }
        }
        return clamp(value, 1, 50)
    }
}

public enum RenphoES26BodyComposition {
    public static func bodyFatPercent(weightKg: Float, heightM: Float, age: Int, male: Bool, resistance: Int) -> Float {
        let bmi: Float = weightKg / (heightM * heightM)
        let a = Float(age), r: Float = 500 / Float(resistance)
        let raw: Float = male ? 1.524 * bmi + 0.103 * a - 21.992 - r : 1.545 * bmi + 0.097 * a - 12.689 - r
        return clamp(raw, 1, 60)
    }

    public static func waterPercent(_ bf: Float, male: Bool) -> Float {
        clamp(male ? 72.202 - 0.72223 * bf : 68.651 - 0.68725 * bf, 20, 80)
    }

    public static func skeletalMusclePercent(_ bf: Float, male: Bool) -> Float {
        clamp(male ? 64.713 - 0.65508 * bf : 58.390 - 0.58654 * bf, 17.5, 70)
    }

    public static func boneMass(weightKg: Float, bf: Float, male: Bool) -> Float {
        let softLeanPct: Float = clamp(male ? 94.992 - 0.94969 * bf : 93.988 - 0.93960 * bf, 0, 100)
        let softLeanKg: Float = clamp(weightKg * softLeanPct / 100, 3.75, 110)
        let bfKg: Float = bf * weightKg / 100
        return clamp(weightKg - softLeanKg - bfKg, 1, 7)
    }
}

public struct OneByoneBodyComposition: Sendable {
    let sex: Int, age: Int, height: Float, peopleType: Int
    private var a: Float { Float(age) }
    public init(sex: Int, age: Int, height: Float, peopleType: Int) {
        self.sex = sex; self.age = age; self.height = height; self.peopleType = peopleType
    }

    public func bmi(_ weight: Float) -> Float { weight / (((height * height) / 100) / 100) }

    public func lbm(_ weight: Float, bodyFat: Float) -> Float { weight - (bodyFat / 100 * weight) }

    public func muscle(_ weight: Float, _ impedance: Float) -> Float {
        let hr = Double(height * height / impedance)
        let smm: Double = (hr * 0.401) + (Double(sex) * 3.825) - (Double(age) * 0.071) + 5.102
        return Float(smm) / weight * 100
    }

    public func water(bodyFat: Float) -> Float {
        let w: Float = (100 - bodyFat) * 0.7
        return (w < 50 ? 1.02 : 0.98) * w
    }

    public func boneMass(_ weight: Float, _ impedance: Float) -> Float {
        var peopleCoeff: Float = 0
        switch peopleType {
        case 0: peopleCoeff = 1
        case 1: peopleCoeff = 1.0427
        case 2: peopleCoeff = 1.0958
        default: break
        }
        let hm: Float = height / 100
        let first: Float = 9.058 * hm * hm + 12.226 + (0.32 * weight)
        var bone: Float = first - (0.0068 * impedance)
        let sexConst: Float = sex == 1 ? 3.49305 : 4.76325
        let agePart: Float = (a * 0.0542) * peopleCoeff
        bone = bone - sexConst - agePart
        bone = bone <= 2.2 ? bone - 0.1 : bone + 0.1
        bone *= 0.05158
        if 0.5 > bone { return 0.5 }
        if bone > 8 { return 8 }
        return bone
    }

    public func visceralFat(_ weight: Float) -> Float {
        let h = height
        let value: Float
        if sex == 1 {
            if h < (1.6 * weight) + 63 {
                let d: Float = 0.0826 * h * h - (0.4 * h) + 48
                let part: Float = ((weight * 305) / d) - 2.9
                value = part + (a * 0.15)
            } else {
                let part: Float = (weight * (-0.0015 * h + 0.765)) - h * 0.143
                value = ((a * 0.15) + part) - 5
            }
        } else {
            if (0.5 * h) - 13 > weight {
                let part: Float = (weight * (-0.0024 * h + 0.691)) - (h * 0.027)
                value = ((a * 0.07) + part) - 10.5
            } else {
                let d: Float = ((1.45 * h) + 0.1158 * h * h) - 120
                let part: Float = (weight * 500) / d
                value = part - 6 + (a * 0.07)
            }
        }
        return peopleType == 0 ? value : subVisceralA(value)
    }

    private func subVisceralA(_ v: Float) -> Float {
        if peopleType != 0 { return 10 <= v ? subVisceralB(v) : v - 4 }
        return 10 > v ? v - 2 : subVisceralB(v)
    }

    private func subVisceralB(_ v: Float) -> Float {
        if v < 10 { return v * 0.85 }
        return 20 < v ? v * 0.85 : v * 0.8
    }

    public func bodyFat(_ weight: Float, _ impedance: Float) -> Float {
        var constant: Float = 0
        if impedance >= 1200 { constant = 8.16 } else if impedance >= 200 { constant = 0.0068 * impedance } else if impedance >= 50 { constant = 1.36 }
        let peopleCoeff: Float = peopleType == 0 ? 1 : (peopleType == 1 ? 1.0427 : 1.0958)
        var body: Float = (9.058 * height) / 100
        body *= height
        body = body / 100 + 12.226
        body += 0.32 * weight
        body -= constant
        if age > 0x31 { constant = sex == 1 ? 0.8 : 7.25 } else { constant = sex == 1 ? 0.8 : 9.25 }
        body -= constant
        body -= a * 0.0542
        body *= peopleCoeff
        if sex != 0 {
            if 61 > weight { body *= 0.98 }
        } else {
            if 50 > weight { body *= 1.02 }
            if weight > 60 { body *= 0.96 }
            if height > 160 { body *= 1.03 }
        }
        body /= weight
        let fat: Float = 100 * (1 - body)
        if 1 > fat { return 1 }
        return fat > 45 ? 45 : fat
    }
}

public struct OneByoneNewBodyComposition: Sendable {
    let sex: Int, age: Int, height: Float, peopleType: Int
    private var a: Float { Float(age) }
    public init(sex: Int, age: Int, height: Float, peopleType: Int) {
        self.sex = sex; self.age = age; self.height = height; self.peopleType = peopleType
    }

    public func bmi(_ weight: Float) -> Float { clamp(weight / (((height * height) / 100) / 100), 10, 90) }

    public func lbm(_ weight: Float, impedance: Int) -> Float {
        var c: Float = height / 100 * height / 100 * 9.058
        c += Float(12.226 as Double)
        c += Float(Double(weight) * 0.32)
        c -= Float(Double(impedance) * 0.0068)
        c -= Float(Double(age) * 0.0542)
        return c
    }

    public func bmmrCoeff() -> Float {
        var c = 20
        if sex == 1 {
            c = 21
            if age < 0xd { c = 36 } else if age < 0x10 { c = 30 } else if age < 0x12 { c = 26 } else if age < 0x1e { c = 23 } else if age >= 0x32 { c = 20 }
        } else {
            if age < 0xd { c = 34 } else if age < 0x10 { c = 29 } else if age < 0x12 { c = 24 } else if age < 0x1e { c = 22 } else if age >= 0x32 { c = 19 }
        }
        return Float(c)
    }

    public func bmmr(_ weight: Float) -> Float {
        var v: Float
        if sex == 1 {
            v = (weight * 14.916 + 877.8) - height * 0.726
            v -= Float(Double(age) * 8.976)
        } else {
            v = (weight * 10.2036 + 864.6) - height * 0.39336
            v -= Float(Double(age) * 6.204)
        }
        return clamp(v, 500, 1000)
    }

    public func bodyFatPercentage(_ weight: Float, impedance: Int) -> Float {
        var body = lbm(weight, impedance: impedance)
        let constant: Float = sex == 0 ? (age < 0x32 ? 9.25 : 7.25) : 0.8
        body -= constant
        if sex == 0 {
            if weight < 50 { body *= Float(1.02 as Double) } else if weight > 60 { body *= Float(0.96 as Double) }
            if height > 160 { body *= Float(1.03 as Double) }
        } else if weight < 61 {
            body *= Float(0.98 as Double)
        }
        return 100 * (1 - body / weight)
    }

    public func boneMass(_ weight: Float, impedance: Int) -> Float {
        let base: Float = sex == 1 ? 0.18016894 : 0.245691014
        let c: Float = lbm(weight, impedance: impedance) * 0.05158 - base
        let bone: Float = Double(c) <= 2.2 ? c - 0.1 : c + 0.1
        return clamp(bone, 0.5, 8)
    }

    public func muscleMass(_ weight: Float, impedance: Int) -> Float {
        let fatKg: Float = bodyFatPercentage(weight, impedance: impedance) * 0.01 * weight
        return clamp(weight - fatKg - boneMass(weight, impedance: impedance), 10, 120)
    }

    public func skeletonMusclePercentage(_ weight: Float, impedance: Int) -> Float {
        var s = waterPercentage(weight, impedance: impedance)
        s *= weight
        let factor: Float = 0.8422 * 0.01
        s *= factor
        s -= Float(2.9903 as Double)
        s /= weight
        return s * 100
    }

    public func visceralFat(_ weight: Float) -> Float {
        let h = height
        let value: Float
        if sex == 1 {
            if Double(h) < Double(weight) * 1.6 + 63 {
                let d: Float = (h * 0.0826 * h - h * 0.4) + 48
                let part: Float = (weight * 305) / d - 2.9
                value = a * 0.15 + part
            } else {
                let part: Float = weight * (h * -0.0015 + 0.765) - h * 0.143
                value = a * 0.15 + part - 5
            }
        } else {
            if Double(weight) <= Double(h) * 0.5 - 13 {
                let part: Float = weight * (h * -0.0024 + 0.691) - h * 0.027
                value = a * 0.07 + part - 10.5
            } else {
                let d: Float = (h * 1.45 + h * 0.1158 * h) - 120
                let part: Float = (weight * 500) / d - 6
                value = a * 0.07 + part
            }
        }
        return clamp(value, 1, 50)
    }

    public func waterPercentage(_ weight: Float, impedance: Int) -> Float {
        var w: Float = (100 - bodyFatPercentage(weight, impedance: impedance)) * 0.7
        w *= w > 50 ? Float(0.98 as Double) : Float(1.02 as Double)
        return clamp(w, 35, 75)
    }

    public func proteinPercentage(_ weight: Float, impedance: Int) -> Float {
        let fatFree: Float = 100 - bodyFatPercentage(weight, impedance: impedance)
        let water: Float = waterPercentage(weight, impedance: impedance) * 1.08
        let bone: Float = (boneMass(weight, impedance: impedance) / weight) * 100
        return fatFree - water - bone
    }
}
