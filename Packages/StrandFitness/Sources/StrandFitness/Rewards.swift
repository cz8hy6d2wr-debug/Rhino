import Foundation

public struct RewardChest: Codable, Equatable, Identifiable, Sendable {
    public enum Tier: Int, Codable, CaseIterable, Comparable, Sendable {
        case common, rare, epic, legendary
        public static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
    }

    public var id: String
    public var tier: Tier

    public var reason: String
    public var earnedAt: Date
    public var openedAt: Date?
    public var reward: Reward?

    public init(id: String, tier: Tier, reason: String, earnedAt: Date) {
        self.id = id; self.tier = tier; self.reason = reason; self.earnedAt = earnedAt
    }

    public static func tier(forLeg base: Int, target: Int) -> Tier {
        if target <= StreakChallenge.comeback { return .common }
        let rungs = StreakChallenge.ladder.filter { $0 > base && $0 <= target }.count
        let size: Tier = rungs >= 2 ? .epic : .rare
        let landmark = target % 365 == 0 || target % 100 == 0
        return landmark ? Tier(rawValue: min(Tier.legendary.rawValue, size.rawValue + 1)) ?? size : size
    }
}

public enum Reward: Codable, Equatable, Sendable {

    case freeze(Int)

    case item(String)
}

public struct RewardItem: Equatable, Sendable {
    public let id: String
    public let rarity: RewardChest.Tier
    public init(id: String, rarity: RewardChest.Tier) { self.id = id; self.rarity = rarity }
}

public enum ChestRoll {

    public static let freezeCap = 2

    public static let weights: [[Double]] = [[70, 25, 5, 0], [30, 50, 18, 2], [0, 40, 45, 15], [0, 0, 50, 50]]

    public static func roll(_ chest: RewardChest, catalog: [RewardItem], owned: Set<String>, freezesHeld: Int) -> Reward {
        var rng = SplitMix64(seed: stableHash(chest.id))
        let room = freezesHeld < freezeCap
        let freezeOdds: Double = [0.3, 0.3, 0.35, 0.3][chest.tier.rawValue]
        let freezeCount = chest.tier >= .epic ? 2 : 1
        if room, rng.unit() < freezeOdds { return .freeze(min(freezeCount, freezeCap - freezesHeld)) }

        let unowned = catalog.filter { !owned.contains($0.id) }
        guard !unowned.isEmpty else { return .freeze(freezeCount) }
        let w = weights[chest.tier.rawValue]
        var pick = rng.unit() * w.reduce(0, +)
        var rarity = RewardChest.Tier.legendary
        for t in RewardChest.Tier.allCases {
            if pick < w[t.rawValue] { rarity = t; break }
            pick -= w[t.rawValue]
        }

        let order = RewardChest.Tier.allCases.sorted {
            let da = abs($0.rawValue - rarity.rawValue), db = abs($1.rawValue - rarity.rawValue)
            return da == db ? $0 > $1 : da < db
        }
        for t in order {
            let pool = unowned.filter { $0.rarity == t }
            if !pool.isEmpty { return .item(pool[Int(rng.unit() * Double(pool.count)) % pool.count].id) }
        }
        return .freeze(freezeCount)
    }

    static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return h
    }
}

public enum SurpriseChest {

    static let lowMornings = 3

    public static func isHardWeek(_ week: DateInterval, lowRecovery: Set<Date>, sessions: [PeriodGoal.Session]) -> Bool {
        lowRecovery.filter { week.contains($0) }.count >= lowMornings && sessions.contains { week.contains($0.start) }
    }

    public static func tier(weekStart: Date) -> RewardChest.Tier {
        ChestRoll.stableHash("hw-\(Int(weekStart.timeIntervalSince1970))") % 4 == 0 ? .epic : .rare
    }
}

struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
