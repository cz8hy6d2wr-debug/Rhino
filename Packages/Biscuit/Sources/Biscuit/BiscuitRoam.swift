import Foundation

public enum BiscuitRoamAction: String, CaseIterable, Sendable {

    case wander

    case sway

    case pace

    case peekLeft, peekRight

    case roll

    case bump

    case lieDown

    case doze
}

public struct BiscuitRoamPlanner: Sendable {
    public private(set) var unanswered = 0
    private var random: BiscuitBehaviorScheduler.Random

    public static let boredAfter = 3

    public init(seed: UInt64) {
        random = .init(state: seed ^ 0x6A09E667F3BCC908)
    }

    public mutating func wait(liveliness: BiscuitLiveliness) -> Double {
        random.value(40...100) * liveliness.pace * min(3, 1 + 0.5 * Double(unanswered))
    }

    public mutating func answered() { unanswered = 0 }

    public mutating func next(mood: BiscuitMood, lying: Bool) -> BiscuitRoamAction? {
        if lying { return .doze }
        let pool = Self.pool(for: mood)
        defer { unanswered += 1 }
        if mood == .sleepy || mood == .overwhelmed { return .lieDown }
        if pool.isEmpty { return nil }
        if unanswered >= Self.boredAfter { return .lieDown }
        return pool[min(pool.count - 1, Int(random.unit() * Double(pool.count)))]
    }

    static func pool(for mood: BiscuitMood) -> [BiscuitRoamAction] {
        switch mood {
        case .happy, .delighted, .radiant, .playful, .affectionate, .surprised:
            [.wander, .sway, .roll, .bump, .peekLeft, .peekRight]
        case .curious: [.peekLeft, .peekRight, .wander]
        case .skeptical, .opinionated, .confident, .proud: [.wander, .sway, .peekLeft, .peekRight]
        case .worried, .annoyed: [.pace]
        case .calm, .neutral: [.wander, .sway, .peekLeft, .peekRight]
        case .sad, .embarrassed: [.wander]
        case .sleepy, .overwhelmed: [.lieDown]
        case .asleep, .angry, .focused, .scared, .listening: []
        }
    }
}
