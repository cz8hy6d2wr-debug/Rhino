import Foundation

public enum ExperimentLayout: Equatable, Hashable, Codable, Sendable {

    case alternating

    case blocks(nights: Int)

    case beforeAfter(baseline: Int)
}

public enum ExperimentDirection: String, Codable, Sendable {
    case higher, lower
}

public struct ExperimentOutcome: Equatable, Hashable, Codable, Sendable {

    public let key: String
    public let title: String
    public let unit: String
    public let better: ExperimentDirection

    public init(key: String, title: String, unit: String, better: ExperimentDirection) {
        self.key = key
        self.title = title
        self.unit = unit
        self.better = better
    }
}

public struct ExperimentPlan: Equatable, Codable, Identifiable, Sendable {
    public let id: String

    public let title: String

    public let itemID: String
    public let outcome: ExperimentOutcome
    public let layout: ExperimentLayout

    public let washout: Int
    public let minimumPerSide: Int
    public let plannedNights: Int

    public let startDay: String

    public init(id: String, title: String, itemID: String, outcome: ExperimentOutcome, layout: ExperimentLayout,
                washout: Int, minimumPerSide: Int, plannedNights: Int, startDay: String) {
        self.id = id
        self.title = title
        self.itemID = itemID
        self.outcome = outcome
        self.layout = layout
        self.washout = washout
        self.minimumPerSide = minimumPerSide
        self.plannedNights = plannedNights
        self.startDay = startDay
    }
}

public enum ExperimentSide: String, Codable, Sendable { case on, off }

public enum ExperimentNight: Equatable, Sendable {
    case on, off

    case washout(ExperimentSide)
    case outside

    public var side: ExperimentSide? {
        switch self {
        case .on, .washout(.on): .on
        case .off, .washout(.off): .off
        case .outside: nil
        }
    }
}

public enum ExperimentPlanError: Error, Equatable {
    case tooShort, washoutSwallowsBlock, sideBelowMinimum(ExperimentSide)
}

public enum ExperimentSchedule {

    public static func night(at index: Int, layout: ExperimentLayout, washout: Int) -> ExperimentNight {
        guard index >= 0 else { return .outside }
        let side: ExperimentSide
        let sinceSwitch: Int
        let firstSegment: Bool
        switch layout {
        case .alternating:
            side = index % 2 == 0 ? .on : .off
            sinceSwitch = 0
            firstSegment = index == 0
        case .blocks(let n):
            let length = max(1, n)
            side = (index / length) % 2 == 0 ? .on : .off
            sinceSwitch = index % length
            firstSegment = index < length
        case .beforeAfter(let baseline):
            side = index < baseline ? .off : .on
            sinceSwitch = index < baseline ? index : index - baseline
            firstSegment = index < baseline
        }

        if !firstSegment, sinceSwitch < washout { return .washout(side) }
        return side == .on ? .on : .off
    }

    public static func night(on day: String, plan: ExperimentPlan, stoppedAfter: String? = nil) -> ExperimentNight {
        guard let index = days(from: plan.startDay, to: day), index >= 0, index < plan.plannedNights else { return .outside }
        if let stop = stoppedAfter, let past = days(from: stop, to: day), past > 0 { return .outside }
        return night(at: index, layout: plan.layout, washout: plan.washout)
    }

    public static func countedNights(_ plan: ExperimentPlan) -> (on: Int, off: Int) {
        var on = 0, off = 0
        for i in 0..<max(0, plan.plannedNights) {
            switch night(at: i, layout: plan.layout, washout: plan.washout) {
            case .on: on += 1
            case .off: off += 1
            default: break
            }
        }
        return (on, off)
    }

    public static func validate(_ plan: ExperimentPlan) throws {
        guard plan.plannedNights >= 2, plan.minimumPerSide >= 1 else { throw ExperimentPlanError.tooShort }
        if case .blocks(let n) = plan.layout, plan.washout >= n { throw ExperimentPlanError.washoutSwallowsBlock }
        if case .alternating = plan.layout, plan.washout > 0 { throw ExperimentPlanError.washoutSwallowsBlock }
        let counted = countedNights(plan)
        if counted.on < plan.minimumPerSide { throw ExperimentPlanError.sideBelowMinimum(.on) }
        if counted.off < plan.minimumPerSide { throw ExperimentPlanError.sideBelowMinimum(.off) }
    }

    public static func lastDay(_ plan: ExperimentPlan) -> String? {
        CorrelationEngine.shiftDay(plan.startDay, by: plan.plannedNights - 1)
    }

    static func days(from a: String, to b: String) -> Int? {
        let x = AnalyticsEngine.dayStartUtcSeconds(a), y = AnalyticsEngine.dayStartUtcSeconds(b)
        guard x > 0, y > 0 else { return nil }
        return (y - x) / 86_400
    }
}

public struct ExperimentNoise: Equatable, Sendable {
    public static let window = 28
    public static let minimumNights = 10
    public static let minimumPairs = 6

    public let spread: Double?
    public let nights: Int
    public let pairs: Int

    public var isReady: Bool { spread != nil }

    public static func measure(values: [String: Double], before startDay: String) -> ExperimentNoise {
        var byOffset: [Int: Double] = [:]
        for (day, value) in values where value.isFinite {
            guard let back = ExperimentSchedule.days(from: day, to: startDay), (1...window).contains(back) else { continue }
            byOffset[-back] = value
        }
        var differences: [Double] = []
        for offset in byOffset.keys.sorted() {
            if let previous = byOffset[offset - 1], let current = byOffset[offset] { differences.append(current - previous) }
        }
        guard byOffset.count >= minimumNights, differences.count >= minimumPairs else {
            return ExperimentNoise(spread: nil, nights: byOffset.count, pairs: differences.count)
        }
        return ExperimentNoise(spread: ExperimentMath.oneNightSpread(differences), nights: byOffset.count, pairs: differences.count)
    }
}

public enum ExperimentMath {
    public static func mean(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }

    public static func median(_ v: [Double]) -> Double? {
        guard !v.isEmpty else { return nil }
        let s = v.sorted(), m = s.count / 2
        return s.count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) / 2
    }

    public static func oneNightSpread(_ differences: [Double]) -> Double? {
        guard let centre = median(differences), let mad = median(differences.map { abs($0 - centre) }) else { return nil }
        if mad > 0 { return mad * 1.4826 / 2.0.squareRoot() }
        guard differences.count > 1, let m = mean(differences) else { return 0 }
        let variance = differences.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(differences.count - 1)
        return variance.squareRoot() / 2.0.squareRoot()
    }

    public struct Stream: RandomNumberGenerator, Sendable {
        private var x: UInt64
        public init(seed: UInt64) { x = seed }
        public mutating func next() -> UInt64 {
            x &+= 0x9E37_79B9_7F4A_7C15
            var z = x
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    public static func seed(_ id: String) -> UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01B3 }
        return h
    }

    public static func range(on: [Double], off: [Double], seed: UInt64, draws: Int = 2_000,
                             level: Double = 0.95) -> ClosedRange<Double>? {
        guard !on.isEmpty, !off.isEmpty, draws > 0 else { return nil }
        var stream = Stream(seed: seed)
        func resample(_ v: [Double]) -> Double {
            var total = 0.0
            for _ in v { total += v[Int(stream.next() % UInt64(v.count))] }
            return total / Double(v.count)
        }
        var d = (0..<draws).map { _ in resample(on) - resample(off) }
        d.sort()
        let tail = (1 - level) / 2
        let lo = max(0, min(draws - 1, Int((tail * Double(draws)).rounded(.down))))
        let hi = max(lo, min(draws - 1, Int(((1 - tail) * Double(draws)).rounded(.up)) - 1))
        return d[lo]...d[hi]
    }
}

public enum ExperimentVerdict: String, Codable, Sendable {
    case strong, clear, early, noChange, notCalled

    public var movedSomething: Bool { self == .strong || self == .clear || self == .early }
}

public enum ExperimentStatus: Equatable, Sendable {

    case noBaseline(nights: Int, pairs: Int)

    case running

    case tooFewNights
    case verdict(ExperimentVerdict)
}

public struct ExperimentSideSummary: Equatable, Sendable {
    public var counted: Int
    public var mean: Double?

    public var skipped: Int

    public var unmeasured: Int
    public var washout: Int
}

public struct ExperimentReport: Equatable, Sendable {
    public let status: ExperimentStatus
    public let on: ExperimentSideSummary
    public let off: ExperimentSideSummary

    public let difference: Double?
    public let range: ClosedRange<Double>?
    public let noise: ExperimentNoise

    public let better: Bool?
    public let nightsDone: Int
}

public enum ExperimentEngine {
    public static let strongNoiseMultiple = 2.0
    public static let strongNightsMultiple = 2

    public static func verdict(difference: Double, range: ClosedRange<Double>, noise: Double, onNights: Int,
                               offNights: Int, minimumPerSide: Int, stoppedEarly: Bool) -> ExperimentVerdict {
        if range.lowerBound >= -noise, range.upperBound <= noise { return .noChange }
        guard abs(difference) > noise else { return .notCalled }
        if stoppedEarly { return .early }
        let outside = range.lowerBound > noise || range.upperBound < -noise
        guard outside else { return .early }
        let cautious = range.lowerBound > noise ? range.lowerBound : -range.upperBound
        if cautious >= strongNoiseMultiple * noise, min(onNights, offNights) >= strongNightsMultiple * minimumPerSide {
            return .strong
        }
        return .clear
    }

    public static func report(plan: ExperimentPlan, outcomes: [String: Double], logged: Set<String>, lastNight: String,
                              stoppedAfter: String? = nil) -> ExperimentReport {
        var on = ExperimentSideSummary(counted: 0, mean: nil, skipped: 0, unmeasured: 0, washout: 0)
        var off = on
        var onValues: [Double] = [], offValues: [Double] = []
        var done = 0
        for i in 0..<max(0, plan.plannedNights) {
            guard let day = CorrelationEngine.shiftDay(plan.startDay, by: i),
                  let past = ExperimentSchedule.days(from: day, to: lastNight), past >= 0 else { break }
            let night = ExperimentSchedule.night(on: day, plan: plan, stoppedAfter: stoppedAfter)
            if night == .outside { continue }
            done += 1
            switch night {
            case .washout(.on): on.washout += 1
            case .washout(.off): off.washout += 1
            case .on:
                if !logged.contains(day) { on.skipped += 1 }
                else if let v = outcomes[day] { onValues.append(v) } else { on.unmeasured += 1 }
            case .off:
                if let v = outcomes[day] { offValues.append(v) } else { off.unmeasured += 1 }
            case .outside: break
            }
        }
        on.counted = onValues.count
        off.counted = offValues.count
        on.mean = ExperimentMath.mean(onValues)
        off.mean = ExperimentMath.mean(offValues)
        let difference = on.mean.flatMap { a in off.mean.map { a - $0 } }
        let better = difference.flatMap { $0 == 0 ? nil : ($0 > 0) == (plan.outcome.better == .higher) }
        let noise = ExperimentNoise.measure(values: outcomes, before: plan.startDay)
        let stopped = stoppedAfter != nil
        let over = stopped || (ExperimentSchedule.lastDay(plan).flatMap { ExperimentSchedule.days(from: $0, to: lastNight) }.map { $0 >= 0 } ?? false)

        var range: ClosedRange<Double>?
        let status: ExperimentStatus
        if noise.spread == nil {
            status = .noBaseline(nights: noise.nights, pairs: noise.pairs)
        } else if !over {
            status = .running
        } else if on.counted < plan.minimumPerSide || off.counted < plan.minimumPerSide {
            status = .tooFewNights
        } else if let spread = noise.spread, let difference,
                  let r = ExperimentMath.range(on: onValues, off: offValues, seed: ExperimentMath.seed(plan.id)) {
            range = r
            status = .verdict(verdict(difference: difference, range: r, noise: spread, onNights: on.counted,
                                      offNights: off.counted, minimumPerSide: plan.minimumPerSide, stoppedEarly: stopped))
        } else {
            status = .tooFewNights
        }
        return ExperimentReport(status: status, on: on, off: off, difference: difference, range: range, noise: noise,
                                better: better, nightsDone: done)
    }
}
