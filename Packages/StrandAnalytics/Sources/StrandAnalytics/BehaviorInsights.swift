import Foundation

public struct BehaviorEffect: Equatable, Sendable {

    public let behavior: String

    public let outcome: String

    public let meanWith: Double

    public let meanWithout: Double

    public let delta: Double

    public let pctChange: Double?

    public let nWith: Int

    public let nWithout: Int

    public let cohensD: Double

    public let pApprox: Double

    public let significant: Bool

    public init(behavior: String, outcome: String, meanWith: Double, meanWithout: Double,
                delta: Double, pctChange: Double?, nWith: Int, nWithout: Int,
                cohensD: Double, pApprox: Double, significant: Bool) {
        self.behavior = behavior
        self.outcome = outcome
        self.meanWith = meanWith
        self.meanWithout = meanWithout
        self.delta = delta
        self.pctChange = pctChange
        self.nWith = nWith
        self.nWithout = nWithout
        self.cohensD = cohensD
        self.pApprox = pApprox
        self.significant = significant
    }
}

public enum BehaviorInsights {

    public static let minGroupForSignificance: Int = 5

    public static let alpha: Double = 0.05

    public static func effect(behaviorDays: Set<String>,
                              controlDays: Set<String>,
                              outcomeByDay: [String: Double],
                              behavior: String,
                              outcome: String) -> BehaviorEffect? {
        var withVals: [Double] = []
        var withoutVals: [Double] = []
        for (day, value) in outcomeByDay {
            if behaviorDays.contains(day) { withVals.append(value) }
            else if controlDays.contains(day) { withoutVals.append(value) }

        }

        let n1 = withVals.count
        let n2 = withoutVals.count

        guard n1 >= 1, n2 >= 1, n1 + n2 >= 3 else { return nil }

        let m1 = withVals.reduce(0, +) / Double(n1)
        let m2 = withoutVals.reduce(0, +) / Double(n2)
        let delta = m1 - m2

        let pct: Double? = m2 != 0 ? (delta / abs(m2) * 100.0) : nil

        let v1 = sampleVariance(withVals, mean: m1)
        let v2 = sampleVariance(withoutVals, mean: m2)

        let d = cohensD(m1: m1, m2: m2, n1: n1, v1: v1, n2: n2, v2: v2)
        let p = welchP(m1: m1, v1: v1, n1: n1, m2: m2, v2: v2, n2: n2)

        let sig = p < alpha && Swift.min(n1, n2) >= minGroupForSignificance

        return BehaviorEffect(behavior: behavior, outcome: outcome,
                              meanWith: m1, meanWithout: m2, delta: delta,
                              pctChange: pct, nWith: n1, nWithout: n2,
                              cohensD: d, pApprox: p, significant: sig)
    }

    public static func rank(behaviors: [String: Set<String>],
                            controls: [String: Set<String>],
                            outcomeByDay: [String: Double],
                            outcome: String) -> [BehaviorEffect] {
        var effects: [BehaviorEffect] = []
        for (name, days) in behaviors {

            if let e = effect(behaviorDays: days, controlDays: controls[name] ?? [],
                              outcomeByDay: outcomeByDay,
                              behavior: name, outcome: outcome) {
                effects.append(e)
            }
        }
        return effects.sorted { a, b in
            if a.significant != b.significant { return a.significant }
            let la = abs(a.cohensD), lb = abs(b.cohensD)
            if la != lb { return la > lb }
            return a.behavior < b.behavior
        }
    }

    public static func sentence(_ e: BehaviorEffect) -> String {
        let directionWord: String
        if e.delta > 0 { directionWord = "higher" }
        else if e.delta < 0 { directionWord = "lower" }
        else { directionWord = "unchanged" }

        let magnitude: String
        if e.delta == 0 {
            magnitude = "no different"
        } else if let pct = e.pctChange {
            magnitude = "\(roundedInt(abs(pct)))% \(directionWord)"
        } else {
            magnitude = "\(round1(abs(e.delta))) \(directionWord)"
        }

        let avgWith = roundedInt(e.meanWith)
        let avgWithout = roundedInt(e.meanWithout)

        return "On days you logged ‘\(e.behavior)’, \(e.outcome) was \(magnitude) "
            + "(avg \(avgWith) vs \(avgWithout), n=\(e.nWith) vs \(e.nWithout))."
    }

    static func sampleVariance(_ values: [Double], mean: Double) -> Double {
        let n = values.count
        guard n >= 2 else { return 0 }
        var ss = 0.0
        for v in values { let d = v - mean; ss += d * d }
        return ss / Double(n - 1)
    }

    static func cohensD(m1: Double, m2: Double, n1: Int, v1: Double,
                        n2: Int, v2: Double) -> Double {
        let df = n1 + n2 - 2
        guard df > 0 else { return 0 }
        let pooledVar = (Double(n1 - 1) * v1 + Double(n2 - 1) * v2) / Double(df)
        let sp = pooledVar.squareRoot()
        guard sp > 0 else { return 0 }
        return (m1 - m2) / sp
    }

    static func welchP(m1: Double, v1: Double, n1: Int,
                       m2: Double, v2: Double, n2: Int) -> Double {
        let se2 = v1 / Double(n1) + v2 / Double(n2)
        guard se2 > 0 else {

            return m1 == m2 ? 1.0 : 0.0
        }
        let t = (m1 - m2) / se2.squareRoot()
        return 2.0 * (1.0 - CorrelationEngine.normalCDF(abs(t)))
    }

    static func roundedInt(_ x: Double) -> Int { Int((x).rounded()) }

    static func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }
}
