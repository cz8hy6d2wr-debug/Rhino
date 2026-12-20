#if os(iOS)
import Foundation
import ActivityKit

public struct NOOPActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var bpm: Int?
        public var recovery: Int?
        public var bonded: Bool

        public var effort: Int?

        public var sampledAt: Date?
        public var lastBPM: Int?
        public var lastSampledAt: Date?
        public var zoneNumber: Int?
        public var ceilingBPM: Int?

        public var workout: Workout?

        public var charging: Bool?

        public var batteryPct: Int?

        public var focus: Focus?

        public var recent: [Int]?

        public var source: String?

        public init(bpm: Int?, recovery: Int?, bonded: Bool, effort: Int? = nil,
                    sampledAt: Date? = nil, lastBPM: Int? = nil,
                    lastSampledAt: Date? = nil, zoneNumber: Int? = nil,
                    ceilingBPM: Int? = nil, workout: Workout? = nil,
                    charging: Bool? = nil, batteryPct: Int? = nil, focus: Focus? = nil, recent: [Int]? = nil,
                    source: String? = nil) {
            self.bpm = bpm
            self.recovery = recovery
            self.bonded = bonded
            self.effort = effort
            self.sampledAt = sampledAt
            self.lastBPM = lastBPM
            self.lastSampledAt = lastSampledAt
            self.zoneNumber = zoneNumber
            self.ceilingBPM = ceilingBPM
            self.workout = workout
            self.charging = charging
            self.batteryPct = batteryPct
            self.focus = focus
            self.recent = recent
            self.source = source
        }
    }

    public struct Focus: Codable, Hashable {
        public var timer: Countdown?
        public var sync: SyncActivityAttributes.ContentState?
        public var water: WaterActivityAttributes.ContentState?
        public var streak: StreakActivityAttributes.ContentState?
        public var fast: FastActivityAttributes.ContentState?

        public init(timer: Countdown? = nil, sync: SyncActivityAttributes.ContentState? = nil,
                    water: WaterActivityAttributes.ContentState? = nil,
                    streak: StreakActivityAttributes.ContentState? = nil,
                    fast: FastActivityAttributes.ContentState? = nil) {
            self.timer = timer
            self.sync = sync
            self.water = water
            self.streak = streak
            self.fast = fast
        }
    }

    public struct Countdown: Codable, Hashable {

        public var label: String
        public var endsAt: Date

        public var pausedRemaining: Int?

        public var done: Bool

        public init(label: String, endsAt: Date, pausedRemaining: Int? = nil, done: Bool = false) {
            self.label = label
            self.endsAt = endsAt
            self.pausedRemaining = pausedRemaining
            self.done = done
        }
    }

    public struct Workout: Codable, Hashable {
        public var sport: String

        public var symbol: String

        public var clockStart: Date

        public var pausedElapsed: Int?

        public var goalSeconds: Int?

        public var goalFraction: Double?

        public var goalLabel: String?
        public var goalReached: Bool?

        public var kind: Kind?

        public var meters: Double?

        public var secPerKm: Double?
        public var avgBpm: Int?
        public var peakBpm: Int?

        public var strain: Double?

        public init(sport: String, symbol: String, clockStart: Date, pausedElapsed: Int?,
                    goalSeconds: Int? = nil, goalFraction: Double? = nil, goalLabel: String? = nil,
                    goalReached: Bool? = nil, kind: Kind? = nil, meters: Double? = nil, secPerKm: Double? = nil,
                    avgBpm: Int? = nil, peakBpm: Int? = nil, strain: Double? = nil) {
            self.sport = sport
            self.symbol = symbol
            self.clockStart = clockStart
            self.pausedElapsed = pausedElapsed
            self.goalSeconds = goalSeconds
            self.goalFraction = goalFraction
            self.goalLabel = goalLabel
            self.goalReached = goalReached
            self.kind = kind
            self.meters = meters
            self.secPerKm = secPerKm
            self.avgBpm = avgBpm
            self.peakBpm = peakBpm
            self.strain = strain
        }

        public var edges: Workout {
            var w = self
            w.meters = nil; w.secPerKm = nil; w.avgBpm = nil; w.peakBpm = nil; w.strain = nil
            if goalSeconds == nil { w.goalFraction = nil; w.goalLabel = nil }
            return w
        }

        public var hasGoal: Bool { goalSeconds != nil || goalFraction != nil }

        public var isPaused: Bool { pausedElapsed != nil }

        public enum Kind: String, Codable, Hashable, Sendable {

            case foot

            case glide

            case swim

            case paddle

            case steady

            case burst

            case strength

            case calm

            public var usesRoute: Bool { [.foot, .glide, .swim, .paddle].contains(self) }

            public static func of(sport: String, routed: Bool) -> Kind {
                let s = sport.lowercased()
                func has(_ words: String...) -> Bool { words.contains { s.contains($0) } }
                if routed {
                    if has("swim") { return .swim }
                    if has("row", "kayak", "paddle", "canoe") { return .paddle }
                    if has("cycl", "bik", "ride", "skat", "ski", "snowboard", "sail", "wheelchair") { return .glide }
                    if has("run", "jog", "walk", "hik", "ruck", "snowshoe") { return .foot }
                }
                if has("yoga", "pilates", "stretch", "meditat", "mobility", "breath", "tai chi") { return .calm }
                if has("strength", "weight", "lift", "bodybuild", "calisthenics") { return .strength }
                if has("treadmill", "indoor", "spin", "ellip", "stair", "row machine", "swim", "walk", "run",
                       "cycl", "bik", "hik", "ruck") { return .steady }
                return .burst
            }
        }
    }

    public var title: String

    public init(title: String = "Live HR") {
        self.title = title
    }
}
#endif
