import Foundation

public enum FitnessMuscleGroup: String, CaseIterable, Sendable, Codable {
    case chest, shoulders, biceps, triceps, forearms
    case lats, upperBack, traps, lowerBack
    case abs, obliques
    case quads, hamstrings, glutes, adductors, abductors, hipFlexors, calves, tibialis
    case neck

    public var title: String {
        switch self {
        case .chest: "Chest"
        case .shoulders: "Shoulders"
        case .biceps: "Biceps"
        case .triceps: "Triceps"
        case .forearms: "Forearms"
        case .lats: "Lats"
        case .upperBack: "Upper back"
        case .traps: "Traps"
        case .lowerBack: "Lower back"
        case .abs: "Abs"
        case .obliques: "Obliques"
        case .quads: "Quads"
        case .hamstrings: "Hamstrings"
        case .glutes: "Glutes"
        case .adductors: "Adductors"
        case .abductors: "Abductors"
        case .hipFlexors: "Hip flexors"
        case .calves: "Calves"
        case .tibialis: "Shins"
        case .neck: "Neck"
        }
    }

    public var halfLifeHours: Double {
        switch self {
        case .quads, .hamstrings, .glutes, .lowerBack, .adductors: 36
        case .chest, .lats, .upperBack, .traps: 30
        case .shoulders, .biceps, .triceps, .forearms, .abductors, .hipFlexors: 24
        case .abs, .obliques, .calves, .tibialis, .neck: 18
        }
    }

    public static func forMuscleId(_ id: String) -> FitnessMuscleGroup? {
        switch id {
        case "chest", "upper_chest", "lower_chest": .chest
        case "shoulders", "front_delts", "side_delts", "rear_delts", "rotator_cuff",
             "frontDelts", "sideDelts", "rearDelts": .shoulders
        case "biceps": .biceps
        case "triceps": .triceps
        case "forearms": .forearms
        case "lats": .lats
        case "back", "upper_back", "rhomboids", "upperBack": .upperBack
        case "traps", "upper_traps", "lower_traps": .traps
        case "lower_back", "lowerBack": .lowerBack
        case "core", "abdominals", "upper_abs", "lower_abs", "serratus", "abs": .abs
        case "obliques": .obliques
        case "legs", "quadriceps", "inner_quadriceps", "outer_quadriceps", "quads": .quads
        case "hamstrings": .hamstrings
        case "glutes": .glutes
        case "adductors": .adductors
        case "abductors": .abductors
        case "hip_flexors": .hipFlexors
        case "calves": .calves
        case "tibialis": .tibialis
        case "neck": .neck
        default: nil
        }
    }
}

public enum MuscleFreshness {
    public enum Status: String, Sendable, CaseIterable { case calibrating, recovered, fatigued, depleted }

    public struct Reading: Equatable, Sendable {
        public let group: FitnessMuscleGroup
        public let percent: Double
        public let status: Status

        public let provisionalStatus: Status

        public var untracked: Bool { status == .calibrating && percent >= 100 }
    }

    public static let windowDays = 42
    public static let minimumTrainingDays = 3
    public static let defaultCapacity = 6 * MuscularLoad.pointsPerSet

    public static let capacityReading = 0.4
    static let capacityPercentile = 0.9
    static let capacityRecencyDays = 28.0

    static func heavyDayLoad(_ days: [Date: Double], asOf now: Date) -> Double? {
        let items = days.map { (load: $0.value, weight: exp(-abs(now.timeIntervalSince($0.key)) / 86_400 / capacityRecencyDays)) }
            .sorted { $0.load < $1.load }
        let total = items.reduce(0) { $0 + $1.weight }
        var sum = 0.0
        for i in items {
            sum += i.weight
            if sum >= capacityPercentile * total { return i.load }
        }
        return items.last?.load
    }

    public static func status(percent: Double) -> Status {
        percent >= 75 ? .recovered : percent >= 40 ? .fatigued : .depleted
    }

    public struct Soreness: Equatable, Sendable, Codable {
        public enum Level: Int, Codable, Sendable, CaseIterable { case none, little, sore, verySore }
        public let group: FitnessMuscleGroup
        public let level: Level
        public let date: Date
        public init(group: FitnessMuscleGroup, level: Level, date: Date) {
            self.group = group; self.level = level; self.date = date
        }

        var target: Double {
            switch level { case .none: 90; case .little: 65; case .sore: 40; case .verySore: 20 }
        }
    }

    public static let sorenessFadeHours = 48.0
    public static let sorenessWeight = 0.5

    public static func applying(_ soreness: [Soreness], to readings: [Reading], asOf now: Date) -> [Reading] {
        var newest: [FitnessMuscleGroup: Soreness] = [:]
        for s in soreness where s.date <= now {
            if let old = newest[s.group], old.date >= s.date { continue }
            newest[s.group] = s
        }
        return readings.map { r in
            guard let s = newest[r.group] else { return r }
            let age = now.timeIntervalSince(s.date) / 3600
            guard age < sorenessFadeHours else { return r }
            let w = sorenessWeight * (1 - age / sorenessFadeHours)
            let pct = min(100, max(1, r.percent * (1 - w) + s.target * w))
            let provisional = status(percent: pct)
            return Reading(group: r.group, percent: pct,
                           status: r.status == .calibrating ? .calibrating : provisional,
                           provisionalStatus: provisional)
        }
    }

    public static func readings(events: [(date: Date, muscleLoad: [String: Double])], asOf now: Date,
                                calendar: Calendar = .current) -> [Reading] {
        let windowStart = now.addingTimeInterval(-Double(windowDays) * 86_400)
        var fatigue: [FitnessMuscleGroup: Double] = [:]
        var dayLoad: [FitnessMuscleGroup: [Date: Double]] = [:]
        for e in events where e.date <= now {
            for (id, load) in e.muscleLoad {
                guard let g = FitnessMuscleGroup.forMuscleId(id), load > 0 else { continue }
                let hours = now.timeIntervalSince(e.date) / 3600
                fatigue[g, default: 0] += load * pow(0.5, hours / g.halfLifeHours)
                if e.date >= windowStart { dayLoad[g, default: [:]][calendar.startOfDay(for: e.date), default: 0] += load }
            }
        }
        return FitnessMuscleGroup.allCases.map { g in
            let days = dayLoad[g] ?? [:]
            let calibrated = days.count >= minimumTrainingDays
            let earlier = days.keys.max().map { latest in days.filter { $0.key < latest } } ?? [:]
            let capacity = calibrated
                ? max(defaultCapacity, heavyDayLoad(earlier, asOf: now) ?? defaultCapacity)
                : defaultCapacity
            let pct = min(100, max(1, 100 * pow(capacityReading, (fatigue[g] ?? 0) / capacity)))
            let provisional = status(percent: pct)
            return Reading(group: g, percent: pct, status: calibrated ? provisional : .calibrating,
                           provisionalStatus: provisional)
        }
    }
}
