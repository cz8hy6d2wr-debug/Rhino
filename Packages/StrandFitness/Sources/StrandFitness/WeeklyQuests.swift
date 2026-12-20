import Foundation

public enum WeeklyQuests {
    public enum Area: String, Codable, CaseIterable, Sendable {
        case move, strength, sleep, recover, hydrate
    }

    public enum Tier: Int, Codable, CaseIterable, Comparable, Sendable {
        case bronze, silver, gold
        public static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }

        public var aim: Double { [0.9, 0.7, 0.4][rawValue] }

        var percentile: Double { [0.5, 0.7, 0.85][rawValue] }
    }

    public enum Kind: Codable, Hashable, Sendable {

        case sessions

        case minutes

        case distance(sport: String)

        case lifts

        case earlyNights(byMinute: Int)

        case longNights(minutes: Int)

        case stepDays(steps: Int)

        case easyAfterHard

        case waterDays

        public var area: Area {
            switch self {
            case .sessions, .minutes, .distance: .move
            case .lifts: .strength
            case .earlyNights, .longNights: .sleep
            case .stepDays, .easyAfterHard: .recover
            case .waterDays: .hydrate
            }
        }

        var isDayCount: Bool {
            switch self {
            case .earlyNights, .longNights, .stepDays, .easyAfterHard, .waterDays: true
            default: false
            }
        }

        var isLoad: Bool { area == .move || area == .strength }
    }

    public struct Quest: Codable, Equatable, Identifiable, Sendable {
        public var kind: Kind
        public var tier: Tier
        public var target: Double

        public var comeback: Bool

        public var eased: Bool
        public var id: Int { tier.rawValue }
        public var area: Area { kind.area }

        public init(kind: Kind, tier: Tier, target: Double, comeback: Bool = false, eased: Bool = false) {
            self.kind = kind; self.tier = tier; self.target = target; self.comeback = comeback; self.eased = eased
        }
    }

    public struct Week: Codable, Equatable, Sendable {
        public var start: Date
        public var quests: [Quest]
        public var swapUsed: Bool

        public var starter: Bool

        public init(start: Date, quests: [Quest], swapUsed: Bool = false, starter: Bool = false) {
            self.start = start; self.quests = quests; self.swapUsed = swapUsed; self.starter = starter
        }
    }

    public struct Outcome: Codable, Equatable, Sendable {
        public var weekStart: Date
        public var tier: Tier
        public var done: Bool
        public init(weekStart: Date, tier: Tier, done: Bool) { self.weekStart = weekStart; self.tier = tier; self.done = done }
    }

    public struct Night: Equatable, Sendable {

        public let onset: Date
        public let asleepMin: Double
        public init(onset: Date, asleepMin: Double) { self.onset = onset; self.asleepMin = asleepMin }
    }

    public struct Day: Equatable, Sendable {
        public let date: Date
        public let strain: Double?
        public let steps: Int?

        public var water: Double?
        public init(date: Date, strain: Double?, steps: Int?, water: Double? = nil) {
            self.date = date; self.strain = strain; self.steps = steps; self.water = water
        }
    }

    public static let waterDayShare = 0.8

    public struct Inputs: Sendable {
        public var sessions: [PeriodGoal.Session]

        public var liftSport: String
        public var nights: [Night]
        public var days: [Day]

        public var lowRecovery: Set<Date>

        public init(sessions: [PeriodGoal.Session], liftSport: String, nights: [Night], days: [Day], lowRecovery: Set<Date>) {
            self.sessions = sessions; self.liftSport = liftSport; self.nights = nights; self.days = days
            self.lowRecovery = lowRecovery
        }
    }

    static let historyWeeks = 8

    static let minWeeks = 3

    public static func plan(_ inputs: Inputs, now: Date, previous: Week?, outcomes: [Outcome],
                            firstEver: Bool, calendar cal: Calendar) -> Week {
        guard let week = cal.dateInterval(of: .weekOfYear, for: now) else { return Week(start: now, quests: []) }
        let candidates = candidates(inputs, before: week.start, calendar: cal)
        let bias = drift(outcomes)
        var quests: [Quest] = []
        var used: [Kind] = []
        var areas: [Area] = []
        let last = Dictionary((previous?.quests ?? []).map { ($0.tier, $0.kind) }, uniquingKeysWith: { a, _ in a })
        let seed = stableHash("\(Int(week.start.timeIntervalSince1970))")

        for tier in [Tier.gold, .silver, .bronze] {
            guard let pick = choose(candidates, tier: tier, bias: bias[tier] ?? 0, usedKinds: used, usedAreas: areas,
                                    lastKind: last[tier], seed: seed) else { continue }
            quests.append(pick)
            used.append(pick.kind)
            areas.append(pick.area)
        }
        guard quests.count == 3 else { return starterWeek(week, now: now, calendar: cal) }
        quests.sort { $0.tier < $1.tier }
        if firstEver { quests = quests.map { prorated($0, week: week, now: now, calendar: cal) } }
        return Week(start: week.start, quests: quests)
    }

    public static func swap(_ week: Week, tier: Tier, inputs: Inputs, outcomes: [Outcome], now: Date,
                            calendar cal: Calendar) -> Week {
        guard !week.swapUsed, let i = week.quests.firstIndex(where: { $0.tier == tier }) else { return week }
        let candidates = candidates(inputs, before: week.start, calendar: cal)
        let others = week.quests.enumerated().filter { $0.offset != i }.map(\.element)
        let seed = stableHash("swap-\(Int(week.start.timeIntervalSince1970))")
        let pick: Quest?
        if week.starter {
            pick = starterAlternates(tier).first { alt in !week.quests.contains { $0.kind == alt.kind && $0.target == alt.target } }
        } else {
            pick = choose(candidates, tier: tier, bias: drift(outcomes)[tier] ?? 0,
                          usedKinds: week.quests.map(\.kind), usedAreas: others.map(\.area), lastKind: nil, seed: seed)
        }
        var out = week
        out.swapUsed = true
        if let pick { out.quests[i] = pick }
        return out
    }

    public static func allThreeChest(weekStart: Date) -> RewardChest.Tier {
        stableHash("qa-\(Int(weekStart.timeIntervalSince1970))") % 4 == 0 ? .legendary : .epic
    }

    public static func done(_ q: Quest, weekStart: Date, inputs: Inputs, calendar cal: Calendar) -> Double {
        guard let week = cal.dateInterval(of: .weekOfYear, for: weekStart) else { return 0 }
        return value(q.kind, in: week, inputs, calendar: cal) ?? 0
    }

    public static func isComplete(_ q: Quest, done: Double) -> Bool { done >= q.target - 1e-9 }

    public static func eased(_ week: Week, inputs: Inputs, now: Date, calendar cal: Calendar) -> Week {
        guard let interval = cal.dateInterval(of: .weekOfYear, for: week.start) else { return week }
        let today = cal.startOfDay(for: now)
        let lowMornings = inputs.lowRecovery.filter { interval.contains($0) && $0 <= today }.count
        guard lowMornings >= 2 else { return week }
        var out = week
        for i in out.quests.indices {
            let q = out.quests[i]
            guard q.kind.isLoad, q.tier > .bronze, !q.eased else { continue }
            let d = value(q.kind, in: interval, inputs, calendar: cal) ?? 0
            guard !isComplete(q, done: d) else { continue }
            let lowered = rounded(max(q.target * 0.6, d), q.kind)
            guard lowered < q.target else { continue }
            out.quests[i].target = max(lowered, minimum(q.kind))
            out.quests[i].eased = true
        }
        return out
    }

    public static func outcomes(of week: Week, inputs: Inputs, calendar cal: Calendar) -> [Outcome] {
        week.quests.map { q in
            Outcome(weekStart: week.start, tier: q.tier,
                    done: isComplete(q, done: done(q, weekStart: week.start, inputs: inputs, calendar: cal)))
        }
    }

    struct Candidate {
        let kind: Kind

        let weeks: [Double]

        let slip: Double

        let spread: Double
    }

    static func candidates(_ inputs: Inputs, before start: Date, calendar cal: Calendar) -> [Candidate] {
        let weeks: [DateInterval] = (1...historyWeeks).reversed().compactMap { n in
            cal.date(byAdding: .weekOfYear, value: -n, to: start).flatMap { cal.dateInterval(of: .weekOfYear, for: $0) }
        }

        let firstSession = inputs.sessions.map(\.start).min()
        var kinds: [Kind] = [.sessions, .minutes, .lifts, .easyAfterHard]

        var distanceBySport: [String: Double] = [:]
        if let from = weeks.first?.start {
            for s in inputs.sessions where s.start >= from && s.start < start && s.distanceM > 0 {
                distanceBySport[s.sport, default: 0] += s.distanceM
            }
        }
        if let sport = distanceBySport.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value })?.key {
            kinds.append(.distance(sport: sport))
        }
        let nightsBefore = inputs.nights.filter { $0.onset < start && $0.onset >= (weeks.first?.start ?? start) }
        if let early = earlyThreshold(nightsBefore, calendar: cal) { kinds.append(.earlyNights(byMinute: early)) }
        if let long = longThreshold(nightsBefore) { kinds.append(.longNights(minutes: long)) }
        let stepsBefore = inputs.days.filter { $0.date < start && $0.date >= (weeks.first?.start ?? start) }.compactMap(\.steps)
        if let steps = stepThreshold(stepsBefore) { kinds.append(.stepDays(steps: steps)) }
        if inputs.days.contains(where: { $0.water != nil }) { kinds.append(.waterDays) }

        return kinds.compactMap { kind in
            let isSession: Bool = { switch kind { case .sessions, .minutes, .distance, .lifts: true; default: false } }()
            let values: [Double] = weeks.compactMap { w in
                if isSession { guard let firstSession, w.end > firstSession else { return nil } }
                return value(kind, in: w, inputs, calendar: cal)
            }
            guard values.count >= minWeeks, values.contains(where: { $0 > 0 }) else { return nil }

            if kind == .lifts, values.filter({ $0 > 0 }).count < 2 { return nil }
            let usual = quantile(values, 0.5)
            let recent = values.suffix(2).reduce(0, +) / Double(min(2, values.count))
            let slip = usual > 0 ? max(0, (usual - recent) / usual) : 0
            let mean = values.reduce(0, +) / Double(values.count)
            let sd = sqrt(values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count))
            return Candidate(kind: kind, weeks: values, slip: slip, spread: mean > 0 ? sd / mean : 9)
        }
    }

    static func choose(_ candidates: [Candidate], tier: Tier, bias: Double, usedKinds: [Kind], usedAreas: [Area],
                       lastKind: Kind?, seed: UInt64) -> Quest? {
        var options = candidates.compactMap { c -> (Candidate, Quest)? in
            guard !usedKinds.contains(c.kind) else { return nil }
            let comeback = tier == .gold && c.slip >= 1.0 / 6
            guard let target = target(c, tier: tier, bias: bias, comeback: comeback) else { return nil }
            return (c, Quest(kind: c.kind, tier: tier, target: target, comeback: comeback))
        }
        guard !options.isEmpty else { return nil }
        let fresh = options.filter { !usedAreas.contains($0.1.area) }
        if !fresh.isEmpty { options = fresh }
        let notRepeat = options.filter { $0.1.kind != lastKind }
        if !notRepeat.isEmpty { options = notRepeat }

        var rng = SplitMix64(seed: seed &+ UInt64(tier.rawValue + 1) &* 0x9E37)
        let scored = options.map { (candidate: $0.0, quest: $0.1, draw: rng.unit()) }
        switch tier {
        case .gold:

            return scored.max { a, b in
                (a.quest.comeback ? 1 + a.candidate.slip : a.draw) < (b.quest.comeback ? 1 + b.candidate.slip : b.draw)
            }?.quest
        case .silver:
            return scored.max { $0.draw < $1.draw }?.quest
        case .bronze:
            return scored.min { $0.candidate.spread + $0.draw * 0.05 < $1.candidate.spread + $1.draw * 0.05 }?.quest
        }
    }

    static func target(_ c: Candidate, tier: Tier, bias: Double, comeback: Bool) -> Double? {
        let p = min(0.95, max(0.3, (comeback ? 0.5 : tier.percentile) + bias))
        var t = rounded(quantile(c.weeks, p), c.kind)
        let best = c.weeks.max() ?? 0
        let cap = c.kind.isDayCount || isCount(c.kind) ? best + 1 : best * 1.1
        t = min(t, rounded(cap, c.kind))
        if c.kind.isDayCount { t = min(t, 7) }

        if tier > .bronze, !comeback {
            let below = rounded(quantile(c.weeks, min(0.95, max(0.3, Tier(rawValue: tier.rawValue - 1)!.percentile + bias))), c.kind)
            t = max(t, below + step(c.kind))
            if c.kind.isDayCount { t = min(t, 7) }
            guard t > below else { return nil }
        }
        t = max(t, minimum(c.kind))
        return t > 0 ? t : nil
    }

    static func drift(_ outcomes: [Outcome]) -> [Tier: Double] {
        var out: [Tier: Double] = [:]
        let recent = outcomes.sorted { $0.weekStart < $1.weekStart }.suffix(18)
        for tier in Tier.allCases {
            let mine = recent.filter { $0.tier == tier }.suffix(6)
            guard mine.count >= 3 else { continue }
            let rate = Double(mine.filter(\.done).count) / Double(mine.count)

            out[tier] = rate > min(tier.aim + 0.15, 0.95) ? 0.1 : rate < tier.aim - 0.2 ? -0.1 : 0
        }
        return out
    }

    static func value(_ kind: Kind, in week: DateInterval, _ inputs: Inputs, calendar cal: Calendar) -> Double? {
        let sessions = inputs.sessions.filter { week.contains($0.start) }
        switch kind {
        case .sessions: return Double(sessions.count)
        case .minutes: return sessions.reduce(0) { $0 + $1.durationS }
        case let .distance(sport): return sessions.filter { $0.sport == sport }.reduce(0) { $0 + $1.distanceM }
        case .lifts: return Double(sessions.filter { $0.sport == inputs.liftSport }.count)
        case let .earlyNights(by):
            let nights = nightsIn(week, inputs.nights, calendar: cal)
            guard nights.count >= 4 else { return nil }
            return Double(nights.filter { minuteAfterSix($0.onset, calendar: cal) <= by }.count)
        case let .longNights(minutes):
            let nights = nightsIn(week, inputs.nights, calendar: cal)
            guard nights.count >= 4 else { return nil }
            return Double(nights.filter { $0.asleepMin >= Double(minutes) }.count)
        case let .stepDays(steps):
            let days = inputs.days.filter { week.contains($0.date) && $0.steps != nil }
            guard days.count >= 4 else { return nil }
            return Double(days.filter { ($0.steps ?? 0) >= steps }.count)
        case .waterDays:

            let days = inputs.days.filter { $0.date >= week.start && $0.date < week.end && $0.water != nil }
            guard days.count >= 3 else { return nil }
            return Double(days.filter { ($0.water ?? 0) >= waterDayShare }.count)
        case .easyAfterHard:
            let all = inputs.days.filter { $0.strain != nil }.sorted { $0.date < $1.date }
            let strains = all.compactMap(\.strain)
            guard strains.count >= 14 else { return nil }
            let inWeek = all.filter { week.contains($0.date) }
            guard inWeek.count >= 4 else { return nil }
            let hard = quantile(strains, 0.75), easy = quantile(strains, 0.4)
            let byDay = Dictionary(all.map { (cal.startOfDay(for: $0.date), $0.strain ?? 0) }, uniquingKeysWith: { a, _ in a })
            return Double(inWeek.filter { d in
                guard let prev = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: d.date)),
                      let before = byDay[prev], before >= hard else { return false }
                return (d.strain ?? 0) <= easy
            }.count)
        }
    }

    static func nightsIn(_ week: DateInterval, _ nights: [Night], calendar cal: Calendar) -> [Night] {
        var best: [Date: Night] = [:]
        for n in nights {

            let evening = cal.startOfDay(for: n.onset.addingTimeInterval(-18 * 3600))
            guard week.contains(evening) else { continue }
            if (best[evening]?.asleepMin ?? -1) < n.asleepMin { best[evening] = n }
        }
        return Array(best.values)
    }

    static func minuteAfterSix(_ d: Date, calendar cal: Calendar) -> Int {
        let c = cal.dateComponents([.hour, .minute], from: d)
        return ((c.hour ?? 0) * 60 + (c.minute ?? 0) - 18 * 60 + 1440) % 1440
    }

    static func earlyThreshold(_ nights: [Night], calendar cal: Calendar) -> Int? {
        guard nights.count >= 14 else { return nil }
        let median = quantile(nights.map { Double(minuteAfterSix($0.onset, calendar: cal)) }, 0.5)
        return Int(median / 15) * 15
    }

    static func longThreshold(_ nights: [Night]) -> Int? {
        guard nights.count >= 14 else { return nil }
        let mins = nights.map(\.asleepMin)
        if quantile(mins, 0.75) >= 420 { return 420 }
        let own = Int((quantile(mins, 0.6) / 15).rounded()) * 15
        return own >= 300 ? own : nil
    }

    static func stepThreshold(_ steps: [Int]) -> Int? {
        guard steps.count >= 14 else { return nil }
        let t = Int((quantile(steps.map(Double.init), 0.5) / 1000).rounded()) * 1000
        return t >= 4000 ? t : nil
    }

    static func starterWeek(_ week: DateInterval, now: Date, calendar cal: Calendar) -> Week {
        let quests = [Quest(kind: .sessions, tier: .bronze, target: 1),
                      Quest(kind: .minutes, tier: .silver, target: 60 * 60),
                      Quest(kind: .sessions, tier: .gold, target: 3)]
        var cut = quests.map { prorated($0, week: week, now: now, calendar: cal) }

        cut[2].target = max(cut[2].target, cut[0].target + 1)
        return Week(start: week.start, quests: cut, starter: true)
    }

    static func starterAlternates(_ tier: Tier) -> [Quest] {
        switch tier {
        case .bronze: [Quest(kind: .minutes, tier: .bronze, target: 20 * 60)]
        case .silver: [Quest(kind: .sessions, tier: .silver, target: 2)]
        case .gold: [Quest(kind: .minutes, tier: .gold, target: 150 * 60)]
        }
    }

    static func prorated(_ q: Quest, week: DateInterval, now: Date, calendar cal: Calendar) -> Quest {
        let elapsed = cal.dateComponents([.day], from: week.start, to: cal.startOfDay(for: now)).day ?? 0
        let left = max(1, 7 - elapsed)
        guard left < 7 else { return q }
        var out = q
        out.target = max(minimum(q.kind), rounded(q.target * Double(left) / 7, q.kind))
        if q.kind.isDayCount { out.target = min(out.target, Double(left)) }
        return out
    }

    static func isCount(_ k: Kind) -> Bool { k == .sessions || k == .lifts }

    static func rounded(_ v: Double, _ k: Kind) -> Double {
        switch k {
        case .minutes: return (v / 300).rounded() * 300
        case .distance: return v < 5000 ? (v / 500).rounded() * 500 : (v / 1000).rounded() * 1000
        default: return v.rounded()
        }
    }

    static func step(_ k: Kind) -> Double {
        switch k {
        case .minutes: 600
        case .distance: 1000
        default: 1
        }
    }

    static func minimum(_ k: Kind) -> Double {
        switch k {
        case .minutes: 1200
        case .distance: 1000
        default: 1
        }
    }

    static func quantile(_ values: [Double], _ p: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let s = values.sorted()
        let x = p * Double(s.count - 1)
        let lo = Int(x.rounded(.down)), hi = min(s.count - 1, lo + 1)
        return s[lo] + (s[hi] - s[lo]) * (x - Double(lo))
    }

    static func stableHash(_ s: String) -> UInt64 { ChestRoll.stableHash(s) }
}
