import Foundation

public struct WidgetPanels: Codable, Equatable, Sendable {
    public var updated: Date
    public var sleep: Sleep?
    public var steps: Steps?
    public var vitals: Vitals?
    public var weight: Weight?
    public var training: Training?
    public var goal: Goal?
    public var nutrition: Nutrition?
    public var water: Water?
    public var stacks: Stacks?

    public init(updated: Date, sleep: Sleep? = nil, steps: Steps? = nil, vitals: Vitals? = nil,
                weight: Weight? = nil, training: Training? = nil, goal: Goal? = nil, nutrition: Nutrition? = nil,
                water: Water? = nil, stacks: Stacks? = nil) {
        self.updated = updated
        self.sleep = sleep
        self.steps = steps
        self.vitals = vitals
        self.weight = weight
        self.training = training
        self.goal = goal
        self.nutrition = nutrition
        self.water = water
        self.stacks = stacks
    }

    public struct Stacks: Codable, Equatable, Sendable {
        public struct Capsule: Codable, Equatable, Sendable, Identifiable {

            public var id: String
            public var name: String
            public var dose: String

            public var slot: String

            public var color: UInt32
            public var taken: Bool
            public init(id: String, name: String, dose: String, slot: String, color: UInt32, taken: Bool) {
                self.id = id
                self.name = name
                self.dose = dose
                self.slot = slot
                self.color = color
                self.taken = taken
            }
        }

        public var capsules: [Capsule]

        public var minutes: [String: Int]
        public init(capsules: [Capsule], minutes: [String: Int]) {
            self.capsules = capsules
            self.minutes = minutes
        }

        public static let slots = ["morning", "midday", "evening"]

        public var filled: [String] { Self.slots.filter { slot in capsules.contains { $0.slot == slot } } }

        public func due(at date: Date, calendar: Calendar = .current) -> String? {
            let filled = filled
            guard !filled.isEmpty else { return nil }
            let comps = calendar.dateComponents([.hour, .minute], from: date)
            let now = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
            let started = filled.filter { (minutes[$0] ?? 0) <= now }
            if let open = started.last(where: { slot in capsules.contains { $0.slot == slot && !$0.taken } }) { return open }
            return filled.first { (minutes[$0] ?? 0) > now } ?? filled.last
        }

        public var allTaken: Bool { !capsules.isEmpty && capsules.allSatisfy(\.taken) }
    }

    public struct Water: Codable, Equatable, Sendable {

        public var drank: Int
        public var goal: Int

        public var glass: Int

        public var behind: Int

        public var stale: Int
        public init(drank: Int, goal: Int, glass: Int, behind: Int, stale: Int) {
            self.drank = drank
            self.goal = goal
            self.glass = glass
            self.behind = behind
            self.stale = stale
        }
        public var fraction: Double { goal > 0 ? Double(drank) / Double(goal) : 0 }
    }

    public struct Nutrition: Codable, Equatable, Sendable {
        public var goal: Int
        public var eaten: Int
        public var protein: Int
        public var proteinGoal: Int
        public init(goal: Int, eaten: Int, protein: Int, proteinGoal: Int) {
            self.goal = goal
            self.eaten = eaten
            self.protein = protein
            self.proteinGoal = proteinGoal
        }
        public var left: Int { goal - eaten }
        public var proteinLeft: Int { max(0, proteinGoal - protein) }
        public var fraction: Double { goal > 0 ? Double(eaten) / Double(goal) : 0 }
    }

    public struct Sleep: Codable, Equatable, Sendable {
        public struct Run: Codable, Equatable, Sendable {

            public var stage: Int

            public var from: Double
            public var to: Double
            public init(stage: Int, from: Double, to: Double) {
                self.stage = stage
                self.from = from
                self.to = to
            }
        }

        public var endedAt: Date
        public var asleepMin: Double
        public var deepMin: Double
        public var remMin: Double
        public var lightMin: Double
        public var awakeMin: Double

        public var window: String

        public var needMin: Double?

        public var needCalibrating: Bool

        public var runs: [Run]?

        public var week: [Double?]
        public var weekLetters: [String]

        public init(endedAt: Date, asleepMin: Double, deepMin: Double, remMin: Double, lightMin: Double,
                    awakeMin: Double, window: String, needMin: Double?, needCalibrating: Bool,
                    runs: [Run]?, week: [Double?], weekLetters: [String]) {
            self.endedAt = endedAt
            self.asleepMin = asleepMin
            self.deepMin = deepMin
            self.remMin = remMin
            self.lightMin = lightMin
            self.awakeMin = awakeMin
            self.window = window
            self.needMin = needMin
            self.needCalibrating = needCalibrating
            self.runs = runs
            self.week = week
            self.weekLetters = weekLetters
        }
    }

    public struct Steps: Codable, Equatable, Sendable {

        public var today: Int?

        public var source: String?

        public var week: [Int?]
        public var weekLetters: [String]

        public var goal: Int?

        public init(today: Int?, source: String?, week: [Int?], weekLetters: [String], goal: Int?) {
            self.today = today
            self.source = source
            self.week = week
            self.weekLetters = weekLetters
            self.goal = goal
        }

        public var priorAverage: Int? {
            let done = week.dropLast().compactMap { $0 }
            guard done.count >= 3 else { return nil }
            return Int((Double(done.reduce(0, +)) / Double(done.count)).rounded())
        }
    }

    public struct Vitals: Codable, Equatable, Sendable {
        public struct Item: Codable, Equatable, Sendable, Identifiable {

            public var id: String
            public var name: String
            public var short: String
            public var unit: String
            public var decimals: Int
            public var value: Double

            public var low: Double
            public var high: Double

            public var scaleLow: Double
            public var scaleHigh: Double

            public var baseline: Double?
            public var outside: Bool

            public init(id: String, name: String, short: String, unit: String, decimals: Int, value: Double,
                        low: Double, high: Double, scaleLow: Double, scaleHigh: Double,
                        baseline: Double?, outside: Bool) {
                self.id = id
                self.name = name
                self.short = short
                self.unit = unit
                self.decimals = decimals
                self.value = value
                self.low = low
                self.high = high
                self.scaleLow = scaleLow
                self.scaleHigh = scaleHigh
                self.baseline = baseline
                self.outside = outside
            }

            public func fraction(_ x: Double) -> Double {
                let span = max(scaleHigh - scaleLow, 1e-6)
                return min(1, max(0, (x - scaleLow) / span))
            }
        }

        public var measuredAt: Date?
        public var items: [Item]

        public init(measuredAt: Date?, items: [Item]) {
            self.measuredAt = measuredAt
            self.items = items
        }

        public var outsideCount: Int { items.filter(\.outside).count }
    }

    public struct Weight: Codable, Equatable, Sendable {
        public struct Point: Codable, Equatable, Sendable {
            public var at: Date
            public var value: Double
            public init(at: Date, value: Double) {
                self.at = at
                self.value = value
            }
        }

        public var unit: String

        public var latest: Double
        public var latestAt: Date

        public var trend: Double
        public var trendReliable: Bool

        public var change30: Double?

        public var readings: [Point]
        public var trendLine: [Point]

        public init(unit: String, latest: Double, latestAt: Date, trend: Double, trendReliable: Bool,
                    change30: Double?, readings: [Point], trendLine: [Point]) {
            self.unit = unit
            self.latest = latest
            self.latestAt = latestAt
            self.trend = trend
            self.trendReliable = trendReliable
            self.change30 = change30
            self.readings = readings
            self.trendLine = trendLine
        }
    }

    public struct Training: Codable, Equatable, Sendable {
        public struct Session: Codable, Equatable, Sendable {
            public var title: String
            public var strength: Bool

            public var symbol: String
            public var start: Date
            public var minutes: Int
            public init(title: String, strength: Bool, symbol: String, start: Date, minutes: Int) {
                self.title = title
                self.strength = strength
                self.symbol = symbol
                self.start = start
                self.minutes = minutes
            }
        }

        public var weekMinutes: [Int?]
        public var weekSessions: [Int]
        public var weekLetters: [String]
        public var todayIndex: Int
        public var last: Session?

        public var grid: [Int?]

        public var trained28: Int

        public struct Start: Codable, Equatable, Sendable {
            public var title: String
            public var symbol: String

            public var key: String
            public var strength: Bool
            public init(title: String, symbol: String, key: String, strength: Bool) {
                self.title = title
                self.symbol = symbol
                self.key = key
                self.strength = strength
            }
        }

        public var starts: [Start]?
        public var streakWeeks: Int?

        public var streakDays: Int?
        public var weekStrengthMinutes: Int?
        public var weekCardioMinutes: Int?

        public init(weekMinutes: [Int?], weekSessions: [Int], weekLetters: [String], todayIndex: Int,
                    last: Session?, grid: [Int?], trained28: Int, starts: [Start]? = nil, streakWeeks: Int? = nil,
                    weekStrengthMinutes: Int? = nil, weekCardioMinutes: Int? = nil, streakDays: Int? = nil) {
            self.starts = starts
            self.streakWeeks = streakWeeks
            self.streakDays = streakDays
            self.weekStrengthMinutes = weekStrengthMinutes
            self.weekCardioMinutes = weekCardioMinutes
            self.weekMinutes = weekMinutes
            self.weekSessions = weekSessions
            self.weekLetters = weekLetters
            self.todayIndex = todayIndex
            self.last = last
            self.grid = grid
            self.trained28 = trained28
        }

        public var weekCount: Int { weekSessions.reduce(0, +) }
        public var weekTotalMinutes: Int { weekMinutes.compactMap { $0 }.reduce(0, +) }
        public var hasAnyRecord: Bool { grid.contains { $0 != nil } }
    }

    public struct Goal: Codable, Equatable, Sendable {
        public struct Action: Codable, Equatable, Sendable {
            public var label: String
            public var done: Bool
            public init(label: String, done: Bool) {
                self.label = label
                self.done = done
            }
        }

        public var title: String
        public var kind: String

        public var symbol: String

        public var progress: Double?

        public var health: String
        public var healthRank: Int
        public var reason: String
        public var deadline: Date?

        public var current: String?
        public var target: String?
        public var nextMilestone: String?
        public var streakWeeks: Int

        public var streakDays: Int?

        public var today: [Action]

        public var measured: Bool?

        public init(title: String, kind: String, symbol: String, progress: Double?, health: String,
                    healthRank: Int, reason: String, deadline: Date?, current: String?, target: String?,
                    nextMilestone: String?, streakWeeks: Int, today: [Action], measured: Bool? = nil, streakDays: Int? = nil) {
            self.streakDays = streakDays
            self.title = title
            self.kind = kind
            self.symbol = symbol
            self.progress = progress
            self.health = health
            self.healthRank = healthRank
            self.reason = reason
            self.deadline = deadline
            self.current = current
            self.target = target
            self.nextMilestone = nextMilestone
            self.streakWeeks = streakWeeks
            self.today = today
            self.measured = measured
        }
    }

    public static let storageKey = "noop.widget.panels.v1"

    public static let kinds = ["SleepWidget", "StepsWidget", "VitalsWidget", "WeightWidget",
                               "WorkoutsWidget", "TrainWidget", "ConsistencyWidget", "GoalWidget", "FoodWidget",
                               "WaterWidget", "StacksWidget"]

    public static func load() -> WidgetPanels? {
        guard let defaults = UserDefaults(suiteName: WidgetSnapshot.suiteName) else { return nil }
        WidgetSnapshot.noteWidgetRead(defaults)
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(WidgetPanels.self, from: data)
    }

    @discardableResult
    public func saveIfChanged(previous: WidgetPanels?) -> Bool {
        var comparable = self
        comparable.updated = previous?.updated ?? updated
        guard comparable != previous,
              let defaults = UserDefaults(suiteName: WidgetSnapshot.suiteName),
              let data = try? JSONEncoder().encode(self) else { return false }
        defaults.set(data, forKey: Self.storageKey)
        return true
    }
}
