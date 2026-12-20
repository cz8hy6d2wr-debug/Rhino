import Foundation

public struct RankedEffect: Equatable, Sendable {

    public let behavior: String

    public let outcome: String

    public let lag: Int

    public let effect: BehaviorEffect

    public let confidence: ScoreConfidence

    public let adjustedP: Double?

    public let fdrSignificant: Bool

    public init(behavior: String, outcome: String, lag: Int,
                effect: BehaviorEffect, confidence: ScoreConfidence,
                adjustedP: Double? = nil, fdrSignificant: Bool? = nil) {
        self.behavior = behavior
        self.outcome = outcome
        self.lag = lag
        self.effect = effect
        self.confidence = confidence
        self.adjustedP = adjustedP
        self.fdrSignificant = fdrSignificant ?? effect.significant
    }

    public var leadLagText: String {
        switch lag {
        case 0: return "same day"
        case 1: return "next morning"
        default: return "\(lag) mornings later"
        }
    }

    public func sentence() -> String {
        let base = BehaviorInsights.sentence(effect)

        let trimmed = base.hasSuffix(".") ? String(base.dropLast()) : base
        return "\(trimmed) (\(leadLagText))."
    }
}

public enum EffectRanker {

    public static let lagSet: [Int] = [0, 1, 2]

    public static let calibratingBelow: Int = BehaviorInsights.minGroupForSignificance

    public static let solidPairs: Int = 10

    public static let fdrQ: Double = 0.10

    public static func rank(behaviors: [String: Set<String>],
                            controls: [String: Set<String>],
                            outcomeByDay: [String: Double],
                            outcome: String) -> [RankedEffect] {

        var perBehavior: [(name: String, cands: [(lag: Int, effect: BehaviorEffect)])] = []
        var familyP: [Double] = []

        for name in behaviors.keys.sorted() {

            let cands = lagCandidates(behaviorDays: behaviors[name]!, controlDays: controls[name] ?? [],
                                      outcomeByDay: outcomeByDay, behavior: name, outcome: outcome)
            perBehavior.append((name, cands))
            familyP.append(contentsOf: cands.map { $0.effect.pApprox })
        }
        let adjusted = benjaminiHochbergAdjusted(familyP)
        let passes = benjaminiHochberg(pValues: familyP, q: fdrQ)
        var rows: [RankedEffect] = []
        var offset = 0
        for (name, cands) in perBehavior {
            defer { offset += cands.count }
            guard let best = pickBest(cands),
                  let idx = cands.firstIndex(where: { $0.lag == best.lag }) else { continue }
            let pairs = Swift.min(best.effect.nWith, best.effect.nWithout)
            rows.append(RankedEffect(behavior: name, outcome: outcome, lag: best.lag,
                                     effect: best.effect, confidence: confidence(forPairs: pairs),
                                     adjustedP: adjusted[offset + idx],
                                     fdrSignificant: passes[offset + idx]))
        }
        return sorted(rows)
    }

    public static func rank(responses: [String: [String: Bool]],
                            outcomeByDay: [String: Double],
                            outcome: String) -> [RankedEffect] {
        var rows: [RankedEffect] = []
        for name in responses.keys.sorted() {
            guard let answers = responses[name],
                  let row = bestLag(responsesByDay: answers,
                                    outcomeByDay: outcomeByDay,
                                    behavior: name,
                                    outcome: outcome) else { continue }
            rows.append(row)
        }
        return sorted(rows)
    }

    public static func benjaminiHochberg(pValues: [Double], q: Double) -> [Bool] {
        let m = pValues.count
        guard m > 0 else { return [] }
        let order = pValues.indices.sorted { pValues[$0] < pValues[$1] }
        var cutoff = -1
        for (pos, i) in order.enumerated() where pValues[i].isFinite {
            if pValues[i] <= Double(pos + 1) / Double(m) * q { cutoff = pos }
        }
        var out = [Bool](repeating: false, count: m)
        guard cutoff >= 0 else { return out }
        let cutP = pValues[order[cutoff]]
        for i in pValues.indices where pValues[i].isFinite && pValues[i] <= cutP { out[i] = true }
        return out
    }

    public static func benjaminiHochbergAdjusted(_ pValues: [Double]) -> [Double] {
        let m = pValues.count
        guard m > 0 else { return [] }
        let order = pValues.indices.sorted { pValues[$0] < pValues[$1] }
        var out = [Double](repeating: 1, count: m)
        var running = 1.0
        for pos in stride(from: m - 1, through: 0, by: -1) {
            let i = order[pos]
            guard pValues[i].isFinite else { continue }
            running = Swift.min(running, pValues[i] * Double(m) / Double(pos + 1))
            out[i] = Swift.min(1, running)
        }
        return out
    }

    public static func bestLag(behaviorDays: Set<String>,
                               controlDays: Set<String>,
                               outcomeByDay: [String: Double],
                               behavior: String,
                               outcome: String) -> RankedEffect? {
        let cands = lagCandidates(behaviorDays: behaviorDays, controlDays: controlDays,
                                  outcomeByDay: outcomeByDay, behavior: behavior, outcome: outcome)
        guard let chosen = pickBest(cands) else { return nil }
        let pairs = Swift.min(chosen.effect.nWith, chosen.effect.nWithout)
        return RankedEffect(behavior: behavior, outcome: outcome, lag: chosen.lag,
                            effect: chosen.effect, confidence: confidence(forPairs: pairs))
    }

    static func lagCandidates(behaviorDays: Set<String>, controlDays: Set<String>,
                              outcomeByDay: [String: Double], behavior: String,
                              outcome: String) -> [(lag: Int, effect: BehaviorEffect)] {
        var out: [(lag: Int, effect: BehaviorEffect)] = []
        for lag in lagSet {
            let shifted = shiftedOutcome(outcomeByDay, byLag: lag)
            guard let e = BehaviorInsights.effect(behaviorDays: behaviorDays,
                                                  controlDays: controlDays,
                                                  outcomeByDay: shifted,
                                                  behavior: behavior,
                                                  outcome: outcome) else { continue }
            guard Swift.min(e.nWith, e.nWithout) >= BehaviorInsights.minGroupForSignificance else { continue }
            out.append((lag, e))
        }
        return out
    }

    static func pickBest(_ cands: [(lag: Int, effect: BehaviorEffect)]) -> (lag: Int, effect: BehaviorEffect)? {
        var best: (lag: Int, effect: BehaviorEffect)?
        for c in cands {
            if let cur = best {
                let better = abs(c.effect.cohensD) > abs(cur.effect.cohensD)
                    || (abs(c.effect.cohensD) == abs(cur.effect.cohensD) && c.lag < cur.lag)
                if better { best = c }
            } else { best = c }
        }
        return best
    }

    public static func bestLag(responsesByDay: [String: Bool],
                               outcomeByDay: [String: Double],
                               behavior: String,
                               outcome: String) -> RankedEffect? {
        let yesDays = Set(responsesByDay.compactMap { $0.value ? $0.key : nil })
        let noDays = Set(responsesByDay.compactMap { $0.value ? nil : $0.key })
        var best: (lag: Int, effect: BehaviorEffect)?

        for lag in lagSet {
            var alignedOutcome: [String: Double] = [:]
            alignedOutcome.reserveCapacity(responsesByDay.count)
            for day in responsesByDay.keys {
                guard let outcomeDay = CorrelationEngine.shiftDay(day, by: lag),
                      let value = outcomeByDay[outcomeDay] else { continue }
                alignedOutcome[day] = value
            }
            guard let effect = BehaviorInsights.effect(behaviorDays: yesDays,
                                                        controlDays: noDays,
                                                        outcomeByDay: alignedOutcome,
                                                        behavior: behavior,
                                                        outcome: outcome),
                  Swift.min(effect.nWith, effect.nWithout) >= BehaviorInsights.minGroupForSignificance
            else { continue }

            if let current = best {
                let better = abs(effect.cohensD) > abs(current.effect.cohensD)
                    || (abs(effect.cohensD) == abs(current.effect.cohensD) && lag < current.lag)
                if better { best = (lag, effect) }
            } else {
                best = (lag, effect)
            }
        }

        guard let chosen = best else { return nil }
        let pairs = Swift.min(chosen.effect.nWith, chosen.effect.nWithout)
        return RankedEffect(behavior: behavior, outcome: outcome, lag: chosen.lag,
                            effect: chosen.effect, confidence: confidence(forPairs: pairs))
    }

    static func shiftedOutcome(_ outcomeByDay: [String: Double], byLag lag: Int) -> [String: Double] {
        if lag == 0 { return outcomeByDay }
        var out: [String: Double] = [:]
        out.reserveCapacity(outcomeByDay.count)
        for (day, value) in outcomeByDay {

            if let behaviourKey = CorrelationEngine.shiftDay(day, by: -lag) {
                out[behaviourKey] = value
            }
        }
        return out
    }

    static func confidence(forPairs pairs: Int) -> ScoreConfidence {
        if pairs < calibratingBelow { return .calibrating }
        return pairs >= solidPairs ? .solid : .building
    }

    static func sorted(_ rows: [RankedEffect]) -> [RankedEffect] {
        rows.sorted { a, b in
            if a.fdrSignificant != b.fdrSignificant { return a.fdrSignificant }
            let la = abs(a.effect.cohensD), lb = abs(b.effect.cohensD)
            if la != lb { return la > lb }
            return a.behavior < b.behavior
        }
    }
}
