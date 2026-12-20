import Foundation

public struct OuraHRPoint: Sendable, Equatable {
    public let ts: Int
    public let bpm: Int
    public init(ts: Int, bpm: Int) { self.ts = ts; self.bpm = bpm }
}

public struct OuraSleepPeriod: Sendable, Equatable {
    public var session: WearableSleepSession
    public var movement30s: [Int]
    public var hr: [OuraHRPoint]
    public init(session: WearableSleepSession, movement30s: [Int], hr: [OuraHRPoint]) {
        self.session = session; self.movement30s = movement30s; self.hr = hr
    }
}

public struct OuraDailyExtra: Sendable, Equatable {
    public let day: String
    public let key: String
    public let value: Double
    public init(day: String, key: String, value: Double) { self.day = day; self.key = key; self.value = value }
}

public struct OuraWorkout: Sendable, Equatable {
    public let start: Date
    public let end: Date
    public let activity: String
    public let source: String
    public let energyKcal: Double?
    public let distanceM: Double?
    public init(start: Date, end: Date, activity: String, source: String, energyKcal: Double?, distanceM: Double?) {
        self.start = start; self.end = end; self.activity = activity; self.source = source
        self.energyKcal = energyKcal; self.distanceM = distanceM
    }
}
