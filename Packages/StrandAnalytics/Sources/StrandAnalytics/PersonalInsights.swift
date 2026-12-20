import Foundation

public struct InsightInput: Equatable, Sendable {

    public let name: String
    public let withDays: Set<String>
    public let controlDays: Set<String>

    public let tags: Set<String>

    public init(name: String, withDays: Set<String>, controlDays: Set<String>, tags: Set<String> = []) {
        self.name = name
        self.withDays = withDays
        self.controlDays = controlDays.subtracting(withDays)
        self.tags = tags
    }
}

public struct InsightOutcome: Equatable, Sendable {
    public let name: String

    public let unit: String
    public let byDay: [String: Double]

    public let higherIsBetter: Bool
    public let tags: Set<String>

    public init(name: String, unit: String, byDay: [String: Double], higherIsBetter: Bool, tags: Set<String> = []) {
        self.name = name
        self.unit = unit
        self.byDay = byDay
        self.higherIsBetter = higherIsBetter
        self.tags = tags
    }
}

public struct PersonalInsight: Equatable, Codable, Sendable {
    public let input: String
    public let outcome: String
    public let unit: String
    public let lag: Int
    public let meanWith: Double
    public let meanWithout: Double
    public let delta: Double
    public let nWith: Int
    public let nWithout: Int
    public let cohensD: Double
    public let adjustedP: Double
    public let higherIsBetter: Bool

    public let tags: [String]

    public init(input: String, outcome: String, unit: String, lag: Int, meanWith: Double, meanWithout: Double,
                delta: Double, nWith: Int, nWithout: Int, cohensD: Double, adjustedP: Double,
                higherIsBetter: Bool, tags: [String]) {
        self.input = input; self.outcome = outcome; self.unit = unit; self.lag = lag
        self.meanWith = meanWith; self.meanWithout = meanWithout; self.delta = delta
        self.nWith = nWith; self.nWithout = nWithout; self.cohensD = cohensD; self.adjustedP = adjustedP
        self.higherIsBetter = higherIsBetter; self.tags = tags
    }

    public var isGood: Bool { (delta > 0) == higherIsBetter }

    public func sentence() -> String {
        let size = Self.format(abs(delta), unit: unit)
        let direction = delta < 0 ? "lower" : "higher"
        let when = lag == 1 ? "the next morning" : "two mornings later"
        return "On days with \(input.lowercasedFirst), \(outcome.lowercasedFirst) \(when) is \(size) \(direction) "
            + "(\(Self.format(meanWith, unit: unit)) against \(Self.format(meanWithout, unit: unit)); "
            + "\(nWith) days with, \(nWithout) without; a link, not proof of cause)."
    }

    public static func format(_ value: Double, unit: String) -> String {
        let rounded = abs(value) >= 10 || unit == "min" || unit == "bpm" || unit == "%"
            ? String(Int(value.rounded()))
            : String(format: "%.1f", value)
        switch unit {
        case "": return rounded
        case "%": return rounded + "%"
        default: return rounded + " " + unit
        }
    }
}

public enum PersonalInsights {
    public static let lags: [Int] = [1, 2]
    public static let fdrQ: Double = EffectRanker.fdrQ

    public static let minPairs: Int = EffectRanker.solidPairs

    public static let minEffect: Double = 0.3
    public static let defaultLimit = 10

    public static func find(inputs: [InsightInput], outcomes: [InsightOutcome],
                            limit: Int = defaultLimit) -> [PersonalInsight] {
        struct Candidate { let input: InsightInput; let outcome: InsightOutcome; let lag: Int; let effect: BehaviorEffect }
        var family: [Candidate] = []
        for input in inputs.sorted(by: { $0.name < $1.name }) {

            for outcome in outcomes.sorted(by: { $0.name < $1.name }) where outcome.name != input.name {
                for lag in lags {
                    var aligned: [String: Double] = [:]
                    for day in input.withDays.union(input.controlDays) {
                        guard let wake = CorrelationEngine.shiftDay(day, by: lag),
                              let value = outcome.byDay[wake] else { continue }
                        aligned[day] = value
                    }
                    guard let effect = BehaviorInsights.effect(behaviorDays: input.withDays,
                                                               controlDays: input.controlDays,
                                                               outcomeByDay: aligned,
                                                               behavior: input.name,
                                                               outcome: outcome.name),
                          Swift.min(effect.nWith, effect.nWithout) >= minPairs,
                          effect.pApprox.isFinite, effect.cohensD.isFinite else { continue }
                    family.append(Candidate(input: input, outcome: outcome, lag: lag, effect: effect))
                }
            }
        }
        let adjusted = EffectRanker.benjaminiHochbergAdjusted(family.map(\.effect.pApprox))

        var best: [String: (Candidate, Double)] = [:]
        for (i, c) in family.enumerated() where adjusted[i] <= fdrQ && abs(c.effect.cohensD) >= minEffect {
            let key = c.input.name + "\u{1F}" + c.outcome.name
            if let current = best[key], abs(current.0.effect.cohensD) >= abs(c.effect.cohensD) { continue }
            best[key] = (c, adjusted[i])
        }
        let rows = best.values.map { c, p in
            PersonalInsight(input: c.input.name, outcome: c.outcome.name, unit: c.outcome.unit, lag: c.lag,
                            meanWith: c.effect.meanWith, meanWithout: c.effect.meanWithout, delta: c.effect.delta,
                            nWith: c.effect.nWith, nWithout: c.effect.nWithout, cohensD: c.effect.cohensD,
                            adjustedP: p, higherIsBetter: c.outcome.higherIsBetter,
                            tags: c.input.tags.union(c.outcome.tags).sorted())
        }
        return rows.sorted {
            abs($0.cohensD) != abs($1.cohensD) ? abs($0.cohensD) > abs($1.cohensD)
                : ($0.input, $0.outcome) < ($1.input, $1.outcome)
        }.prefix(limit).map { $0 }
    }

    public static func belowUsual(_ valueByDay: [String: Double], minDays: Int = 2 * minPairs)
        -> (with: Set<String>, control: Set<String>)? {
        guard valueByDay.count >= minDays, let median = median(Array(valueByDay.values)) else { return nil }
        let with = Set(valueByDay.filter { $0.value < median }.keys)
        let control = Set(valueByDay.filter { $0.value >= median }.keys)
        guard !with.isEmpty, !control.isEmpty else { return nil }
        return (with, control)
    }

    public static func topThird(_ valueByDay: [String: Double], minDays: Int = 2 * minPairs)
        -> (with: Set<String>, control: Set<String>)? {
        guard valueByDay.count >= minDays else { return nil }
        let sorted = valueByDay.values.sorted()
        let cut = sorted[(sorted.count * 2) / 3]
        let with = Set(valueByDay.filter { $0.value >= cut }.keys)
        let control = Set(valueByDay.filter { $0.value < cut }.keys)
        guard !with.isEmpty, !control.isEmpty else { return nil }
        return (with, control)
    }

    public static func lateBedtime(_ bedMinuteByEvening: [String: Int], marginMin: Int = 45,
                                   minDays: Int = 2 * minPairs) -> (with: Set<String>, control: Set<String>)? {
        guard bedMinuteByEvening.count >= minDays else { return nil }

        let fromNoon = bedMinuteByEvening.mapValues { Double((($0 - 720) % 1440 + 1440) % 1440) }
        guard let usual = median(Array(fromNoon.values)) else { return nil }
        let with = Set(fromNoon.filter { $0.value >= usual + Double(marginMin) }.keys)
        let control = Set(fromNoon.filter { $0.value < usual + Double(marginMin) }.keys)
        guard !with.isEmpty, !control.isEmpty else { return nil }
        return (with, control)
    }

    public static func lateLastMeal(lastMealTs: [String: Int], bedTs: [String: Int], withinMin: Int = 180)
        -> (with: Set<String>, control: Set<String>)? {
        var with = Set<String>(), control = Set<String>()
        for (evening, meal) in lastMealTs {
            guard let bed = bedTs[evening], meal <= bed, bed - meal <= 12 * 3600 else { continue }
            if bed - meal < withinMin * 60 { with.insert(evening) } else { control.insert(evening) }
        }
        guard !with.isEmpty, !control.isEmpty else { return nil }
        return (with, control)
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

private extension String {
    var lowercasedFirst: String {
        guard let first else { return self }

        if count > 1, self[index(after: startIndex)].isUppercase { return self }
        return first.lowercased() + dropFirst()
    }
}
