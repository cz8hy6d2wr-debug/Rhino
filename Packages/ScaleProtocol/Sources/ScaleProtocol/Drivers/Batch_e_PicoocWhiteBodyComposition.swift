import Foundation

enum BatchEMath {
    private static func saturate<T: BinaryFloatingPoint>(_ value: T) -> Int {
        if value.isNaN { return 0 }
        if value >= T(Int32.max) { return Int(Int32.max) }
        if value <= T(Int32.min) { return Int(Int32.min) }
        return Int(value)
    }

    static func truncate(_ value: Float) -> Int { saturate(value.rounded(.towardZero)) }
    static func truncate(_ value: Double) -> Int { saturate(value.rounded(.towardZero)) }

    static func round(_ value: Float) -> Int {
        let floor = value.rounded(.down)
        return saturate(value - floor >= 0.5 ? floor + 1 : floor)
    }

    static func round(_ value: Double) -> Int {
        let floor = value.rounded(.down)
        return saturate(value - floor >= 0.5 ? floor + 1 : floor)
    }

    static func clamp<T: Comparable>(_ value: T, _ low: T, _ high: T) -> T { min(max(value, low), high) }
}

enum PicoocWhiteBodyComposition {
    struct Input {
        var male: Bool
        var heightCm: Float
        var age: Int
        var weightKg: Float
        var correctedImpedanceOhm: Int
        var anchorWeightKg: Int
        var anchorBeta: Int
        var hour: Int = 0
        var previousMeasurementAnchor: Int = 0
    }

    struct Result: Equatable {
        var bodyFatPercent: Float

        var totalMusclePercent: Float
        var boneMassKg: Float
        var waterPercent: Float
        var basalMetabolicRateKcal: Int
        var proteinPercent: Float
        var bmi: Float
        var visceralFatLevel: Int
        var leanBodyMassKg: Float
        var metabolicAge: Int
        var skeletalMusclePercent: Float
        var fatReferencePercent: Float
        var anchorBeta: Int
        var measurementAnchor: Int
    }

    static func calculate(_ input: Input) -> Result? {
        let h: Float = input.heightCm < 3 ? input.heightCm * 100 : input.heightCm
        let w = input.weightKg
        let r = input.correctedImpedanceOhm
        guard h > 0, w > 0, r >= 50, input.age >= 16, input.anchorWeightKg > 0 else { return nil }

        let sex = input.male ? 1 : 0
        let reference = fatReference(h, w, sex, input.age, r, input.anchorWeightKg)
        let beta: Int
        if input.anchorBeta >= 19 {
            beta = input.anchorBeta
        } else {
            let hm: Float = h / 100
            let bmiTimesTen: Float = w / square(hm) * 10
            beta = initialAnchorBeta(sex: sex, age: input.age, bmiTimesTen: BatchEMath.round(bmiTimesTen),
                                     referenceFatTimesTen: BatchEMath.round(reference * 10), impedance: r, hour: input.hour)
        }

        let initialCoefficient: Float = input.male ? 0.495 : 0.515
        var fat = fatFormula(h, w, initialCoefficient, sex, input.age, r, input.anchorWeightKg, beta)
        var anchorPart = 0

        let previousPart = input.previousMeasurementAnchor > 100 ? input.previousMeasurementAnchor % 10 : 0
        let thresholds: [Float] = input.male
            ? shiftedThresholds([5, 6, 7, 8, 9], previousPart)
            : shiftedThresholds([6, 7, 8, 9, 10, 11], previousPart)
        let coefficients: [Float] = input.male
            ? [0.435, 0.445, 0.455, 0.465, 0.475]
            : [0.475, 0.4825, 0.49, 0.495, 0.5, 0.505]
        for index in thresholds.indices where fat <= thresholds[index] {
            anchorPart = index + 1
            fat = fatFormula(h, w, coefficients[index], sex, input.age, r, input.anchorWeightKg, beta)
            break
        }

        let lean: Float = w * (1 - fat / 100)
        let waterValue = water(h, w, sex, input.age, r)
        let bone: Float = input.male ? lean * 0.05 + w * 0.00237 : lean * 0.0868 - w * 0.02085
        let bonePercent: Float = bone / w * 100
        let totalMuscle: Float = 100 - fat - bonePercent
        let protein: Float = 100 - fat - waterValue - bonePercent
        let bmrValue = bmr(h, w, lean, fat, sex, input.age)
        let bmi: Float = w / square(h / 100)
        let visceral = visceralFat(h, w, input.age, r)
        let rawAge = rawBodyAge(w, h, fat, sex, input.age)
        let metabolicAge = adjustedBodyAge(input.age, sex, bmrValue, w, rawAge)
        let skeletal = skeletalMuscle(h, w, sex, input.age, r)

        return Result(bodyFatPercent: fat, totalMusclePercent: totalMuscle, boneMassKg: bone, waterPercent: waterValue,
                      basalMetabolicRateKcal: bmrValue, proteinPercent: protein, bmi: bmi, visceralFatLevel: visceral,
                      leanBodyMassKg: lean, metabolicAge: metabolicAge, skeletalMusclePercent: skeletal,
                      fatReferencePercent: reference, anchorBeta: beta, measurementAnchor: beta * 10 + anchorPart)
    }

    static func correctedImpedance(rawOhm: Int, weightKg: Float, timestampMs: Int64, previousRawOhm: Int?,
                                   previousWeightKg: Float?, previousTimestampMs: Int64?, previousCorrectedOhm: Int?) -> Int {
        var reusableRaw: Int?
        if let previousRawOhm, let previousWeightKg, let previousTimestampMs,
           (0...600_000).contains(timestampMs &- previousTimestampMs),
           abs(weightKg - previousWeightKg) <= 1, abs(rawOhm - previousRawOhm) < 10 {
            reusableRaw = previousRawOhm
        }
        if reusableRaw != nil, let previousCorrectedOhm, previousCorrectedOhm > 0 { return previousCorrectedOhm }
        let source = reusableRaw ?? rawOhm
        return BatchEMath.truncate(Double(source) / 10.0 + 0.5) * 10
    }

    static func anchorWeight(weightKg: Float, previousAnchorWeightKg: Int?) -> Int {
        guard let previous = previousAnchorWeightKg, previous > 0 else { return BatchEMath.truncate(weightKg) }
        let tenths = BatchEMath.round(weightKg * 10)
        if tenths >= (previous + 2) * 10 || tenths < (previous - 1) * 10 { return BatchEMath.truncate(weightKg) }
        return previous
    }

    private static func fatReference(_ h: Float, _ w: Float, _ sex: Int, _ age: Int, _ r: Int, _ anchorWeight: Int) -> Float {
        let hd = Double(h), wd = Double(w), rd = Double(r), ad = Double(age)

        func youngerLean() -> Double {
            let intercept = sex == 1 ? 9.28 : 10.985
            let offset = sex == 1 ? 0.7335 : 0.7785
            let coefficient = sex == 1 ? 0.495 : 0.515
            let anchorTerm: Double = (hd * -0.0767 + intercept + ad * 0.0635) / Double(anchorWeight)
            let divisor: Float = Float(r) * w
            let impedanceTerm: Double = coefficient * hd * hd / Double(divisor)
            let tail: Double = rd * 0.00001732 - rd * 0.01 / wd
            let fatRatio: Double = anchorTerm + offset - impedanceTerm + tail
            return wd * (1.0 - fatRatio)
        }

        let leanKg: Double
        if age < 51 {
            leanKg = youngerLean()
        } else {
            let olderLean: Double
            if sex == 1 {
                let a: Double = hd * 0.499 * hd / rd
                olderLean = a + 15.229 + wd * 0.134
            } else {
                let a: Double = hd * 0.45954 * hd / rd
                let b: Double = a - 2.66775 + wd * 0.204
                olderLean = b + hd * 0.05113 + rd * 0.00667 - ad * 0.04233
            }
            if age < 61 {
                let young: Double = Double(60 - age) * youngerLean() / 10.0
                let old: Double = Double(age - 50) * olderLean / 10.0
                leanKg = young + old
            } else {
                leanKg = olderLean
            }
        }
        return boundedFat(Float((wd - leanKg) / wd * 100.0), sex)
    }

    private static func fatFormula(_ h: Float, _ w: Float, _ coefficient: Float, _ sex: Int, _ age: Int, _ r: Int,
                                   _ anchorWeight: Int, _ beta: Int) -> Float {
        let hd = Double(h), rd = Double(r)
        let intercept = sex == 1 ? 9.28 : 10.985
        let offset = sex == 1 ? 0.7335 : 0.7785
        let anchorTerm: Double = (hd * -0.0767 + intercept + Double(age) * 0.0635) / Double(anchorWeight)
        let divisor: Float = Float(r) * w
        let impedanceTerm: Float = coefficient * h * h / divisor
        let betaTerm: Double = Double(beta) / 100_000_000.0 * rd * rd
        let ratio: Double = anchorTerm + offset - Double(impedanceTerm) + rd * 0.00001732 - betaTerm
        return boundedFat(Float(ratio * 100.0), sex)
    }

    private static func boundedFat(_ value: Float, _ sex: Int) -> Float {
        sex == 1 ? BatchEMath.clamp(value, 5, 62.2) : BatchEMath.clamp(value, 5, 66.7)
    }

    private static func initialAnchorBeta(sex: Int, age: Int, bmiTimesTen: Int, referenceFatTimesTen: Int,
                                          impedance: Int, hour: Int) -> Int {
        let lowBmi = bmiTimesTen < 250
        let lowReferenceFat = referenceFatTimesTen < 290
        let daytime = (4...11).contains(hour)
        let band: Int
        if lowBmi {
            switch impedance {
            case ..<500: band = 0
            case ..<550: band = 1
            case ..<600: band = 2
            case ..<650: band = 3
            case ..<700: band = 4
            default: band = 5
            }
        } else {
            switch impedance {
            case ..<400: band = 0
            case ..<500: band = 1
            case ..<550: band = 2
            case ..<600: band = 3
            case ..<650: band = 4
            case ..<700: band = 5
            default: band = 6
            }
        }

        let normal: [Int], day: [Int]
        switch (age < 51, sex == 1, lowReferenceFat, lowBmi) {
        case (true, true, true, true):
            (normal, day) = ([35, 33, 31, 30, 29, 28], [35, 35, 33, 31, 30, 29])
        case (true, true, true, false):
            (normal, day) = ([35, 34, 32, 30, 29, 28, 27], [35, 35, 34, 32, 30, 29, 28])
        case (true, true, false, true):
            (normal, day) = ([25, 24, 23, 22, 21, 20], [25, 25, 24, 23, 22, 21])
        case (true, true, false, false):
            (normal, day) = ([25, 24, 23, 22, 21, 20, 19], [25, 25, 24, 23, 22, 21, 20])
        case (true, false, true, true):
            (normal, day) = ([38, 36, 35, 34, 33, 32], [38, 38, 36, 35, 34, 33])
        case (true, false, true, false):
            (normal, day) = ([38, 37, 35, 34, 33, 32, 31], [38, 38, 37, 35, 34, 33, 32])
        case (true, false, false, true):
            (normal, day) = ([31, 30, 29, 28, 27, 26], [31, 31, 30, 29, 28, 27])
        case (true, false, false, false):
            (normal, day) = ([31, 30, 29, 28, 27, 26, 25], [31, 31, 30, 29, 28, 27, 26])
        case (false, true, true, true):
            (normal, day) = ([36, 35, 34, 33, 31, 29], [36, 36, 35, 34, 33, 31])
        case (false, true, true, false):
            (normal, day) = ([36, 35, 34, 33, 32, 30, 28], [36, 36, 35, 34, 33, 32, 30])
        case (false, true, false, true):
            (normal, day) = ([25, 24, 23, 22, 21, 20], [25, 25, 24, 23, 22, 21])
        case (false, true, false, false):
            (normal, day) = ([25, 24, 23, 22, 21, 20, 19], [25, 25, 24, 23, 22, 21, 20])
        case (false, false, true, true):
            (normal, day) = ([41, 39, 37, 35, 34, 33], [41, 41, 39, 37, 35, 34])
        case (false, false, true, false):
            (normal, day) = ([41, 38, 37, 36, 34, 33, 32], [41, 41, 38, 37, 36, 34, 33])
        case (false, false, false, true):
            (normal, day) = ([30, 29, 28, 27, 26, 25], [30, 30, 29, 28, 27, 26])
        case (false, false, false, false):
            (normal, day) = ([30, 29, 28, 27, 26, 25, 24], [30, 30, 29, 28, 27, 26, 25])
        }
        return (daytime ? day : normal)[band]
    }

    private static func shiftedThresholds(_ base: [Float], _ previousPart: Int) -> [Float] {
        var values = base
        if (1...values.count).contains(previousPart) { values[previousPart - 1] += 1 }
        return values
    }

    private static func water(_ h: Float, _ w: Float, _ sex: Int, _ age: Int, _ r: Int) -> Float {
        let hd = Double(h), wd = Double(w)
        let a: Double = hd * 0.3674 * hd / Double(r)
        let sum: Double = a + 6.53 + wd * 0.17531 - Double(age) * 0.11 + Double(sex) * 2.83
        let value = Float(sum / wd * 100.0)
        return min(value, sex == 1 ? 73.8 : 72.8)
    }

    private static func bmr(_ h: Float, _ w: Float, _ lean: Float, _ fat: Float, _ sex: Int, _ age: Int) -> Int {
        let hd = Double(h), wd = Double(w), leanD = Double(lean), ad = Double(age)
        let equationOne: Double
        if sex == 1 {
            switch age {
            case ..<4: equationOne = wd * 28.2 + hd * 8.59 - 371.0
            case ..<11: equationOne = wd * 15.1 + hd * 3.13 + 306.0
            case ..<18: equationOne = wd * 15.6 + hd * 2.66 + 299.0
            case ..<31: equationOne = wd * 14.4 + hd * 3.13 + 113.0
            case ..<61: equationOne = wd * 11.4 + hd * 5.41 - 137.0
            default: equationOne = wd * 11.4 + hd * 5.41 - 256.0
            }
        } else {
            switch age {
            case ..<4: equationOne = wd * 30.4 + hd * 7.03 - 287.0
            case ..<11: equationOne = wd * 15.9 + hd * 2.1 + 349.0
            case ..<18: equationOne = wd * 9.4 + hd * 2.49 + 462.0
            case ..<31: equationOne = wd * 10.4 + hd * 6.15 - 282.0
            case ..<61: equationOne = wd * 8.18 + hd * 5.02 - 11.6
            default: equationOne = wd * 8.52 + hd * 4.21 + 10.7
            }
        }
        let fatKg: Float = w * fat / 100
        let fatD = Double(fatKg)
        let bmi: Float = w / square(h / 100)
        let inner: Double, divisor: Double
        if bmi <= 18.5 {
            inner = leanD * 0.08961 + fatD * 0.05662 + 0.667
            divisor = 4.184
        } else if bmi <= 25 {
            inner = leanD * 0.0455 + fatD * 0.0278 - ad * 0.01291 + (sex == 1 ? 4.513 : 3.634)
            divisor = 4.184
        } else if bmi <= 30 {
            inner = leanD * 0.03776 + fatD * 0.03013 - ad * 0.01196 + (sex == 1 ? 4.858 : 3.928)
            divisor = 4.814
        } else {
            inner = leanD * 0.05685 + fatD * 0.04022 - ad * 0.01402 + (sex == 1 ? 3.626 : 2.818)
            divisor = 4.814
        }
        let equationTwo: Double = inner * 1000 / divisor
        let averaged = BatchEMath.round((equationOne + equationTwo) / 2.0)
        let leanFloor = BatchEMath.truncate(leanD * 21.6 + 370.0)
        return max(averaged, leanFloor)
    }

    private static func visceralFat(_ h: Float, _ w: Float, _ age: Int, _ r: Int) -> Int {
        let weightPart: Float = w * 1_000_000 * 10 / (h * 100 * h) * 940
        let sum: Float = Float(r) * 31 + weightPart + Float(age) * 1049 - 210_772
        let raw = BatchEMath.clamp(BatchEMath.truncate(sum / 1000), 0, 0xFFFF)
        return BatchEMath.clamp(raw / 10 + 1, 1, 30)
    }

    private static func skeletalMuscle(_ h: Float, _ w: Float, _ sex: Int, _ age: Int, _ r: Int) -> Float {
        let hd = Double(h), wd = Double(w), rd = Double(r), ad = Double(age)
        let mass: Double
        if sex == 1 {
            let a: Double = hd * 0.3315 * hd / rd
            mass = a + wd * 0.119 - ad * 0.0355 + 4.4509
        } else {
            let a: Double = hd * 0.3475 * hd / rd
            mass = a + wd * 0.0778 - ad * 0.0355 + 3.1369
        }
        let value = Float(mass / wd * 100.0)
        return BatchEMath.clamp(value, sex == 1 ? 20.1 : 15.1, sex == 1 ? 70.1 : 68.1)
    }

    private static func rawBodyAge(_ w: Float, _ h: Float, _ fat: Float, _ sex: Int, _ age: Int) -> Int {
        if age < 18 { return 0 }
        let weightIndex = (BatchEMath.truncate(w * 10) - 50) / 10
        let heightIndex = (BatchEMath.truncate(h * 10) - 1000) / 5
        let weightFactor = weightTable[BatchEMath.clamp(weightIndex, 0, weightTable.count - 1)]
        let heightFactor = heightIndex < heightTableShort.count
            ? heightTableShort[max(heightIndex, 0)]
            : heightTableTall[BatchEMath.clamp(heightIndex - heightTableShort.count, 0, heightTableTall.count - 1)]
        let numerator: Float = (1000 - fat * 10) * w * 10 * 100_000
        let impedanceLike: Float = numerator / Float(weightFactor * heightFactor) / 8883
        let signal: Float = sex == 0
            ? fat * 10 * 10.3 + 6716 - impedanceLike * 313
            : fat * 10 * 3.86 + 3052 - impedanceLike * 100
        let estimate: Float = sex == 0
            ? Float(age) * 9 + abs(signal) * 0.05
            : Float(age) * 8 + abs(signal) * 0.1
        let value: Float = estimate / 10 + 0.5
        return BatchEMath.clamp(BatchEMath.truncate(value), 18, 80)
    }

    private static func adjustedBodyAge(_ age: Int, _ sex: Int, _ bmr: Int, _ weight: Float, _ rawAge: Int) -> Int {
        var adjusted = age
        if age > 17 {
            let idealInt = idealBmr(weight, sex, age)
            let ideal = Float(idealInt), b = Float(bmr)
            if age < 26 {
                let lowRatio: Float = sex == 1 ? 0.9 : 0.95
                if bmr >= idealInt {
                    adjusted = age
                } else if b < ideal * 0.5 {
                    adjusted = age + (sex == 1 ? 5 : 8)
                } else if b < ideal * lowRatio {
                    adjusted = age + interpolate(bmr, ideal * 0.5, ideal * lowRatio, 7, 3)
                } else {
                    adjusted = age + interpolate(bmr, ideal * lowRatio, ideal, 3, 1)
                }
            } else if sex == 1 {
                if b >= ideal * 1.15 {
                    adjusted = age - 3
                } else if b >= ideal * 1.10 {
                    adjusted = age - interpolate(bmr, ideal * 1.10, ideal * 1.15, 1, 2)
                } else if bmr >= idealInt {
                    adjusted = age
                } else if b >= ideal * 0.9 {
                    adjusted = age + interpolate(bmr, ideal * 0.9, ideal, 4, 1)
                } else if b >= ideal * 0.5 {
                    adjusted = age + interpolate(bmr, ideal * 0.5, ideal * 0.9, 8, 4)
                } else {
                    adjusted = age + 9
                }
            } else {
                if b >= ideal * 1.10 {
                    adjusted = age - 3
                } else if b >= ideal * 1.05 {
                    adjusted = age - interpolate(bmr, ideal * 1.05, ideal * 1.10, 1, 2)
                } else if bmr >= idealInt {
                    adjusted = age
                } else if b >= ideal * 0.95 {
                    adjusted = age + interpolate(bmr, ideal * 0.95, ideal, 4, 1)
                } else if b >= ideal * 0.5 {
                    adjusted = age + interpolate(bmr, ideal * 0.5, ideal * 0.95, 8, 4)
                } else {
                    adjusted = age + 9
                }
            }
        }
        let half: Float = Float(rawAge - adjusted) / 2
        return adjusted + BatchEMath.truncate(half)
    }

    private static func idealBmr(_ weight: Float, _ sex: Int, _ age: Int) -> Int {
        let w = Double(weight), male = sex == 1
        let value: Double
        switch age {
        case ..<10: value = w * (male ? 42.48 : 40.176)
        case ..<13: value = w * (male ? 35.136 : 33.264)
        case ..<16: value = w * (male ? 29.52 : 27.936)
        case ..<20: value = male && weight > 73.5 ? w * 17.5 + 651 : w * (male ? 26.352 : 24.192)
        case ..<25: value = male && weight > 77.6 ? w * 15.3 + 679 : w * (male ? 24.048 : 23.328)
        case ..<30: value = male && weight > 89.4 ? w * 15.3 + 679 : w * (male ? 22.896 : 22.032)
        case ..<35: value = male && weight > 77.8 ? w * 11.6 + 879 : w * (male ? 22.896 : 22.032)
        case ..<55: value = male && weight > 83.1 ? w * 11.6 + 879 : w * (male ? 22.176 : 21.168)
        case ..<70: value = male && weight > 86.7 ? w * 11.6 + 879 : w * (male ? 21.744 : 20.736)
        default: value = w * (male ? 20.88 : 20.736)
        }
        return BatchEMath.truncate(value + 0.5)
    }

    private static func interpolate(_ value: Int, _ low: Float, _ high: Float, _ lowResult: Int, _ highResult: Int) -> Int {
        let clamped = BatchEMath.clamp(Float(value), low, high)
        let fraction: Float = (clamped - low) / (high - low)
        let result: Float = Float(lowResult) + fraction * Float(highResult - lowResult) + 0.5
        return BatchEMath.truncate(result)
    }

    private static func square(_ value: Float) -> Float { value * value }

    private static let weightTable: [Int] = [
        20,22,24,25,27,28,29,30,31,32,33,34,35,36,37,38,39,39,40,41,42,42,43,44,45,45,46,47,47,48,48,49,
        50,50,51,51,52,53,53,54,54,55,55,56,56,57,57,58,58,59,59,60,60,61,61,62,62,62,63,63,64,64,65,65,
        66,66,66,67,67,68,68,68,69,69,70,70,70,71,71,72,72,72,73,73,73,74,74,74,75,75,76,76,76,77,77,77,
        78,78,78,79,79,79,80,80,80,81,81,81,82,82,82,83,83,83,83,84,84,84,85,85,85,86,86,86,87,87,87,87,
        88,88,88,89,89,89,89,90,90,90,91,91,91,91,92,92,92,93,93,93,93,94,94,94,94,95,95,95,95,95,95,
    ]

    private static let heightTableShort: [Int] = [
        2118,2125,2132,2139,2146,2153,2160,2167,2174,2181,2188,2195,2202,2209,2216,2222,2229,2236,2243,2250,
        2257,2263,2270,2277,2284,2290,2297,2304,2311,2317,2324,2331,2337,2344,2351,2357,2364,2371,2377,2384,
        2391,2397,2404,2410,2417,2423,2430,2437,2443,2450,2456,2463,2469,2476,2482,2489,2495,2502,2508,2514,
        2521,2527,2534,2540,2546,2553,2559,2566,2572,2578,2585,2591,2597,2604,2610,2616,2623,2629,2635,2642,
        2648,2654,2660,2667,2673,2679,2685,2691,2698,2704,2710,2716,2722,2729,2735,2741,2747,2753,2759,2766,
        2772,2778,2784,2790,2796,2802,2808,2814,2821,2827,2833,2839,2845,2851,2857,2863,2869,2875,2881,2887,2893,
    ]

    private static let heightTableTall: [Int] = [
        2899,2905,2911,2917,2923,2929,2935,2941,2947,2953,2958,2964,2970,2976,2982,2988,2994,3000,3006,3012,
        3017,3023,3029,3035,3041,3047,3052,3058,3064,3070,3076,3082,3087,3093,3099,3105,3111,3116,3122,3128,
        3134,3139,3145,3151,3157,3162,3168,3174,3179,3185,3191,3197,3202,3208,3214,3219,3225,3231,3236,3242,
        3248,3253,3259,3265,3270,3276,3281,3287,3293,3298,3304,3310,3315,3321,3326,3332,3337,3343,3349,3354,
        3360,3365,3371,3376,3382,3387,3393,3398,3404,3410,3415,3421,3426,3432,3437,3443,3448,3453,3459,3464,
        3470,3475,3481,3486,3492,3497,3503,3508,3513,3519,3524,3530,3535,3541,3546,3551,3557,3562,3568,3573,
    ]
}

enum PicoocAnchorLearner {
    private static let maxClusterDistanceGrams = 3_000
    private static let secondRecordDistanceGrams = 4_000
    private static let secondRecordMaxResistanceDiffOhm = 60
    static let requiredMeasurements = 4

    struct Cluster: Equatable {
        var beta: Int
        var count: Int
        var sumWeightGrams: Int
        var minWeightGrams: Int
        var maxWeightGrams: Int
        var lastWeightGrams: Int
        var lastRawOhm: Int
        var averageWeightGrams: Double { Double(sumWeightGrams) / Double(count) }
    }

    struct State: Equatable {
        var processedCount = 0
        var clusters: [Cluster] = []
        var progress: Int { min(clusters.map(\.count).max() ?? 0, requiredMeasurements) }
    }

    struct Decision: Equatable {
        var beta: Int
        var clusterIndex: Int?
    }

    struct Update: Equatable {
        var state: State
        var fixedBeta: Int?
        var progress: Int
    }

    static func decide(_ state: State, weightKg: Float, rawOhm: Int) -> Decision {
        let weightGrams = BatchEMath.round(weightKg * 1_000)
        let groups = state.clusters
        guard let first = groups.first else { return Decision(beta: 0, clusterIndex: nil) }

        let index: Int?
        if state.processedCount == 1 {
            let weightDiff = abs(weightGrams - first.lastWeightGrams)
            let near = weightDiff <= maxClusterDistanceGrams
                || (weightDiff <= secondRecordDistanceGrams && abs(rawOhm - first.lastRawOhm) <= secondRecordMaxResistanceDiffOhm)
            index = near ? 0 : nil
        } else if state.processedCount == 2 && groups.count == 1 {
            let near = weightGrams >= first.minWeightGrams - maxClusterDistanceGrams
                && weightGrams <= first.maxWeightGrams + maxClusterDistanceGrams
            index = near ? 0 : nil
        } else {
            index = closestCluster(groups, weightGrams)
        }
        guard let index else { return Decision(beta: 0, clusterIndex: nil) }
        return Decision(beta: groups[index].beta, clusterIndex: index)
    }

    static func accept(_ state: State, decision: Decision, weightKg: Float, rawOhm: Int, calculatedBeta: Int) -> Update {
        if calculatedBeta < 19 {
            return Update(state: skip(state), fixedBeta: nil, progress: state.progress)
        }
        let weightGrams = BatchEMath.round(weightKg * 1_000)
        var groups = state.clusters
        let updated: Cluster
        if let index = decision.clusterIndex, groups.indices.contains(index) {
            var old = groups[index]
            old.count += 1
            old.sumWeightGrams = old.sumWeightGrams &+ weightGrams
            old.minWeightGrams = min(old.minWeightGrams, weightGrams)
            old.maxWeightGrams = max(old.maxWeightGrams, weightGrams)
            old.lastWeightGrams = weightGrams
            old.lastRawOhm = rawOhm
            updated = old
            groups[index] = old
        } else {
            updated = Cluster(beta: calculatedBeta, count: 1, sumWeightGrams: weightGrams, minWeightGrams: weightGrams,
                              maxWeightGrams: weightGrams, lastWeightGrams: weightGrams, lastRawOhm: rawOhm)
            groups.append(updated)
        }
        let next = State(processedCount: state.processedCount + 1, clusters: groups)
        return Update(state: next, fixedBeta: updated.count >= requiredMeasurements ? calculatedBeta : nil, progress: next.progress)
    }

    static func skip(_ state: State) -> State {
        State(processedCount: state.processedCount + 1, clusters: state.clusters)
    }

    static func encode(_ state: State) -> String {
        let groups = state.clusters.map {
            "\($0.beta),\($0.count),\($0.sumWeightGrams),\($0.minWeightGrams),\($0.maxWeightGrams),\($0.lastWeightGrams),\($0.lastRawOhm)"
        }
        return "\(state.processedCount)|" + groups.joined(separator: ";")
    }

    static func decode(_ value: String?) -> State {
        guard let value, !value.allSatisfy(\.isWhitespace) else { return State() }
        let pieces = value.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard let processed = Int32(pieces[0]) else { return State() }
        var groups: [Cluster] = []
        if pieces.count > 1 {
            for encoded in pieces[1].split(separator: ";", omittingEmptySubsequences: false)
            where !encoded.allSatisfy(\.isWhitespace) {
                let fields = encoded.split(separator: ",", omittingEmptySubsequences: false)
                guard fields.count == 7,
                      let beta = Int32(fields[0]), let count = Int32(fields[1]), let sum = Int64(fields[2]),
                      let minGrams = Int32(fields[3]), let maxGrams = Int32(fields[4]),
                      let lastGrams = Int32(fields[5]), let lastOhm = Int32(fields[6]),
                      beta >= 19, count > 0, sum > 0
                else { return State() }
                groups.append(Cluster(beta: Int(beta), count: Int(count), sumWeightGrams: Int(sum), minWeightGrams: Int(minGrams),
                                      maxWeightGrams: Int(maxGrams), lastWeightGrams: Int(lastGrams), lastRawOhm: Int(lastOhm)))
            }
        }
        let total = groups.reduce(0) { $0 &+ $1.count }
        return State(processedCount: max(max(Int(processed), 0), total), clusters: groups)
    }

    private static func closestCluster(_ groups: [Cluster], _ weightGrams: Int) -> Int? {
        var bestIndex: Int?
        var bestDistance = Double.infinity
        var bestCount = -1
        for (index, group) in groups.enumerated() {
            let distance = abs(Double(weightGrams) - group.averageWeightGrams)
            if distance > Double(maxClusterDistanceGrams) { continue }
            if distance < bestDistance || (distance == bestDistance && group.count > bestCount) {
                bestIndex = index
                bestDistance = distance
                bestCount = group.count
            }
        }
        return bestIndex
    }
}
