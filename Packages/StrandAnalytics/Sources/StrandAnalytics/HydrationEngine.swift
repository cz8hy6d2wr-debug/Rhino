import Foundation

public enum HydrationEngine {

    public struct Window: Equatable, Sendable {
        public var start: Double
        public var end: Double
        public init(start: Double, end: Double) { self.start = start; self.end = end }
        public var length: Double { end - start }
    }

    public static let defaultWakeHour = 7.0
    public static let defaultBedHour = 23.0

    public static let stopBeforeBedHours = 2.0

    public static let minimumWindowHours = 8.0

    public static func window(todayWake: Double?, recentWakes: [Double], recentBeds: [Double]) -> Window {
        let wake = todayWake ?? median(recentWakes) ?? defaultWakeHour
        let bed = median(recentBeds) ?? defaultBedHour
        let end = max(bed - stopBeforeBedHours, wake + minimumWindowHours)
        return Window(start: wake, end: end)
    }

    public struct Body: Equatable, Sendable {
        public var age: Double

        public var maleShare: Double
        public var weightKg: Double

        public var fatFreeKg: Double?
        public init(age: Double, sex: String, weightKg: Double, fatFreeKg: Double? = nil) {
            switch sex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "male", "m": maleShare = 1
            case "female", "f": maleShare = 0
            default: maleShare = 0.5
            }
            self.age = age; self.weightKg = weightKg; self.fatFreeKg = fatFreeKg
        }
    }

    public struct Weather: Equatable, Sendable {
        public var meanC: Double
        public var humidity: Double
        public var altitudeM: Double
        public init(meanC: Double, humidity: Double, altitudeM: Double) {
            self.meanC = meanC; self.humidity = humidity; self.altitudeM = altitudeM
        }
    }

    public struct Need: Equatable, Sendable {
        public var baseML: Int
        public var activityML: Int
        public var weatherML: Int

        public var foodCreditML: Int = 0

        public var ownBase = false

        public var workedBaseML = 0

        public var totalML: Int { max(0, baseML - foodCreditML + activityML + weatherML + 25) / 50 * 50 }
    }

    public static let foodShareOfTotal = 0.2

    public static let intakeShareOfTurnover = 0.85

    public static let ownBaseRange = 1000...6000
    public static let referencePAL = 1.5
    public static let referenceWeather = Weather(meanC: 15, humidity: 60, altitudeM: 0)

    public static let palRange = 1.2...2.5

    public static func turnoverML(body b: Body, pal: Double, weather w: Weather) -> Double {
        if let ffm = b.fatFreeKg, ffm > 0 {
            return 861.9 * pal + 37.34 * ffm + 4.288 * w.humidity + 0.5140 * w.altitudeM
                - 0.3625 * b.age * b.age + 29.42 * b.age + 1.937 * w.meanC * w.meanC - 23.15 * w.meanC - 984.8
        }
        return 1076 * pal + 14.34 * b.weightKg + 374.9 * b.maleShare + 5.823 * w.humidity + 0.4726 * w.altitudeM
            - 0.3529 * b.age * b.age + 24.78 * b.age + 1.865 * w.meanC * w.meanC - 19.66 * w.meanC - 713.1
    }

    public static func need(body: Body, pal: Double?, weather: Weather?, ownBaseML: Int? = nil,
                            foodLogged: Bool = true) -> Need {
        let p = min(palRange.upperBound, max(palRange.lowerBound, pal ?? referencePAL))
        let w = weather ?? referenceWeather
        let ref = turnoverML(body: body, pal: referencePAL, weather: referenceWeather)
        let k = intakeShareOfTurnover
        let worked = Int((ref * k).rounded())
        let own = ownBaseML.map { min(ownBaseRange.upperBound, max(ownBaseRange.lowerBound, $0)) }
        let base = own ?? worked
        return Need(baseML: base,
                    activityML: Int(((turnoverML(body: body, pal: p, weather: referenceWeather) - ref) * k).rounded()),
                    weatherML: Int(((turnoverML(body: body, pal: referencePAL, weather: w) - ref) * k).rounded()),
                    foodCreditML: own == nil && !foodLogged ? Int((Double(base) * foodShareOfTotal).rounded()) : 0,
                    ownBase: own != nil, workedBaseML: worked)
    }

    static let nonSweatGramsPerKcal = 0.2

    public static func measuredSweatRate(kgBefore: Double, kgAfter: Double, drankML: Double, kcal: Double) -> Double? {
        guard kcal > 50 else { return nil }
        let sweatML = (kgBefore - kgAfter) * 1000 + drankML - nonSweatGramsPerKcal * kcal
        let rate = sweatML / kcal
        return (0.2...4).contains(rate) ? rate : nil
    }

    public static func learnSweatRate(previous: Double?, measured: Double) -> Double {
        guard let previous else { return measured }
        return previous * 0.75 + measured * 0.25
    }

    public struct Portion: Sendable {
        public var grams: Double
        public var waterG: Double?
        public var proteinG: Double?
        public var carbsG: Double?
        public var fatG: Double?
        public var fiberG: Double?
        public var alcoholG: Double?
        public var isDrink: Bool

        public var carbsIncludeFiber: Bool
        public init(grams: Double, waterG: Double? = nil, proteinG: Double? = nil, carbsG: Double? = nil, fatG: Double? = nil,
                    fiberG: Double? = nil, alcoholG: Double? = nil, isDrink: Bool, carbsIncludeFiber: Bool = false) {
            self.grams = grams; self.waterG = waterG; self.proteinG = proteinG; self.carbsG = carbsG
            self.fatG = fatG; self.fiberG = fiberG; self.alcoholG = alcoholG; self.isDrink = isDrink
            self.carbsIncludeFiber = carbsIncludeFiber
        }
    }

    public static func foodWaterML(_ p: Portion) -> Double? {
        guard p.grams.isFinite, p.grams > 0 else { return nil }
        let water: Double
        if let measured = p.waterG {
            water = measured
        } else {
            guard let protein = p.proteinG, let carbs = p.carbsG, let fat = p.fatG else { return nil }
            let ash = p.grams * (p.isDrink ? 0.005 : 0.015)
            let fiber = p.carbsIncludeFiber ? 0 : (p.fiberG ?? 0)
            water = p.grams - protein - carbs - fat - fiber - (p.alcoholG ?? 0) - ash
        }
        return max(0, min(p.grams, water)) * alcoholFactor(p)
    }

    public static func creditedFoodWaterML(waterG: Double, alcoholG: Double, solidsG: Double) -> Double {
        guard waterG > 0 else { return 0 }
        let share = alcoholG / max(1e-9, waterG + alcoholG + max(0, solidsG))
        return waterG * (share < 0.01 ? 1 : share < 0.08 ? 0.5 : 0)
    }

    static func alcoholFactor(_ p: Portion) -> Double {
        let share = (p.alcoholG ?? 0) / p.grams
        return share < 0.01 ? 1 : share < 0.08 ? 0.5 : 0
    }

    public static let defaultShape: [Double] = [0.13, 0.12, 0.11, 0.11, 0.10, 0.10, 0.09, 0.09, 0.08, 0.07]

    static let shapeHalfTrustDays = 14.0

    public static func learnedShape(days: [[Double]]) -> [Double] {
        let used = days.filter { $0.count >= 3 }
        guard !used.isEmpty else { return defaultShape }
        var own = [Double](repeating: 0, count: 10)
        for day in used {
            for x in day { own[min(9, max(0, Int(x * 10)))] += 1 / Double(day.count) }
        }
        let n = Double(used.count), trust = n / (n + shapeHalfTrustDays)
        let mixed = (0..<10).map { defaultShape[$0] * (1 - trust) + own[$0] / n * trust }
        let sum = mixed.reduce(0, +)
        return mixed.map { $0 / sum }
    }

    public static func paceShare(hour: Double, window: Window, shape: [Double] = defaultShape) -> Double {
        guard window.length > 0 else { return 1 }
        let x = (hour - window.start) / window.length
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        let slice = Int(x * 10), into = x * 10 - Double(slice)
        return shape.prefix(slice).reduce(0, +) + shape[slice] * into
    }

    public enum Freshness: String, Sendable { case fresh, dull, murky }

    public struct Status: Equatable, Sendable {
        public var paceML: Double

        public var deficitML: Double
        public var freshness: Freshness
        public var goalMet: Bool
    }

    public static let onPaceToleranceML = 60.0

    public static func status(totalML: Double, needML: Int, hour: Double, window: Window,
                              shape: [Double] = defaultShape, glassML: Double = 330) -> Status {
        let pace = Double(needML) * paceShare(hour: hour, window: window, shape: shape)
        let deficit = pace - totalML
        let met = totalML >= Double(needML)
        let fresh: Freshness = met || deficit <= onPaceToleranceML ? .fresh : deficit <= glassML ? .dull : .murky
        return Status(paceML: pace, deficitML: deficit, freshness: fresh, goalMet: met)
    }

    public static let maxRemindersPerDay = 3

    public static let reminderGapHours = 2.0

    public static func reminderHours(totalML: Double, needML: Int, hour: Double, window: Window,
                                     shape: [Double] = defaultShape, glassML: Double = 330,
                                     sentHours: [Double] = []) -> [Double] {
        let left = maxRemindersPerDay - sentHours.count
        guard left > 0, totalML < Double(needML) else { return [] }
        let last = window.end - 0.5
        var h = max(hour, window.start, (sentHours.max() ?? -.infinity) + reminderGapHours)

        while h <= last, Double(needML) * paceShare(hour: h, window: window, shape: shape) - totalML <= glassML {
            h += 1.0 / 12
        }
        var out: [Double] = []
        while h <= last, out.count < left {
            out.append(h)
            h += reminderGapHours
        }
        return out
    }

    public static let dayHitShare = 0.8

    public static func dayHit(totalML: Double, needML: Int) -> Bool {
        needML > 0 && totalML >= Double(needML) * dayHitShare
    }

    public static func perfectDay(drinks: [(hour: Double, ml: Double)], baseML: Double, needML: Int, window: Window,
                                  shape: [Double] = defaultShape, glassML: Double, untilHour: Double) -> Bool {
        var total = baseML
        func behind(_ h: Double) -> Bool { Double(needML) * paceShare(hour: h, window: window, shape: shape) - total > glassML }
        for d in drinks.sorted(by: { $0.hour < $1.hour }) where d.hour <= untilHour {
            if behind(d.hour) { return false }
            total += d.ml
        }
        return !behind(untilHour) && dayHit(totalML: total, needML: needML)
    }

    static func median(_ xs: [Double]) -> Double? {
        let s = xs.filter(\.isFinite).sorted()
        guard !s.isEmpty else { return nil }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}
