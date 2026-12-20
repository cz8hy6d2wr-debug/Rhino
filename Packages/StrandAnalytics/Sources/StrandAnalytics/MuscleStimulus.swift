import Foundation
import WhoopStore

public enum MuscleStimulus {

    public static let minimumRelativeLoad = 0.30

    public static let fullRelativeLoad = 0.70

    public static let unratedProximity = 0.75

    public static let secondaryShare = 0.5

    public static let referenceWindowDays = 84

    public static func intensityFactor(relativeLoad r: Double) -> Double {
        guard r > minimumRelativeLoad else { return 0 }
        guard r < fullRelativeLoad else { return 1 }
        return (r - minimumRelativeLoad) / (fullRelativeLoad - minimumRelativeLoad)
    }

    public static func proximityFactor(rpe: Double?) -> Double {
        guard let rpe else { return unratedProximity }
        if rpe >= 10 { return 1 }
        if rpe <= 5 { return 0.2 }
        return 0.2 + (rpe - 5) / 5 * 0.8
    }

    public struct StrengthReference {

        private let points: [String: [(ts: Int, e1rm: Double)]]

        public init(workouts: [HevyWorkout], templates: [String: HevyExerciseTemplate]) {
            var byTemplate: [String: [(ts: Int, e1rm: Double)]] = [:]
            for workout in workouts {
                for exercise in workout.exercises {
                    guard let id = exercise.templateId else { continue }
                    var best: Double?
                    for set in exercise.workingSets {
                        if let e = OneRepMax.forSet(set, template: templates[id]) {
                            best = max(best ?? 0, e)
                        }
                    }
                    if let best {
                        byTemplate[id, default: []].append((workout.startTs, best))
                    }
                }
            }
            points = byTemplate.mapValues { $0.sorted { $0.ts < $1.ts } }
        }

        public func best(templateId: String, asOf ts: Int) -> Double? {
            guard let series = points[templateId] else { return nil }
            let floor = ts - referenceWindowDays * 86_400
            var best: Double?
            for point in series where point.ts >= floor && point.ts <= ts {
                best = max(best ?? 0, point.e1rm)
            }
            return best
        }
    }

    public static func setStimulus(_ set: HevySet,
                                   templateId: String?,
                                   template: HevyExerciseTemplate?,
                                   at ts: Int,
                                   reference: StrengthReference) -> Double {
        guard set.type.countsAsWork else { return 0 }
        guard template?.title.localizedCaseInsensitiveContains("stretch") != true else { return 0 }
        let proximity = proximityFactor(rpe: set.rpe)
        guard let templateId,
              let weight = set.weightKg, weight > 0,
              let oneRepMax = reference.best(templateId: templateId, asOf: ts), oneRepMax > 0,
              template.map(\.isWeightAndReps) ?? true else {
            return proximity
        }
        return intensityFactor(relativeLoad: weight / oneRepMax) * proximity
    }

    public struct Result: Equatable, Sendable {
        public let byMuscle: [HevyMuscleGroup: Double]
        public let workingSetCount: Int
        public let ratedSetCount: Int

        public var ratedShare: Double {
            workingSetCount > 0 ? Double(ratedSetCount) / Double(workingSetCount) : 0
        }

        public init(byMuscle: [HevyMuscleGroup: Double], workingSetCount: Int, ratedSetCount: Int) {
            self.byMuscle = byMuscle
            self.workingSetCount = workingSetCount
            self.ratedSetCount = ratedSetCount
        }
    }

    public static func stimulus(for workouts: [HevyWorkout],
                                templates: [String: HevyExerciseTemplate],
                                reference: StrengthReference) -> Result {
        var byMuscle: [HevyMuscleGroup: Double] = [:]
        var sets = 0
        var rated = 0
        for workout in workouts {
            let session = price(workout, templates: templates, reference: reference,
                                tzOffsetSeconds: 0)
            for (group, value) in session.byMuscle { byMuscle[group, default: 0] += value }
            sets += session.workingSetCount
            rated += session.ratedSetCount
        }
        return Result(byMuscle: byMuscle, workingSetCount: sets, ratedSetCount: rated)
    }

    static func price(_ workout: HevyWorkout,
                      templates: [String: HevyExerciseTemplate],
                      reference: StrengthReference,
                      tzOffsetSeconds: Int) -> SessionStimulusIndex.Session {
        var byMuscle: [HevyMuscleGroup: Double] = [:]
        var sets = 0
        var rated = 0
        for exercise in workout.exercises {
            let template = exercise.templateId.flatMap { templates[$0] }
            for set in exercise.workingSets {
                sets += 1
                if set.rpe != nil { rated += 1 }
                let value = setStimulus(set, templateId: exercise.templateId, template: template,
                                        at: workout.startTs, reference: reference)
                guard value > 0, let template else { continue }
                byMuscle[template.primaryMuscleGroup, default: 0] += value

                for secondary in Set(template.secondaryMuscleGroups) {
                    byMuscle[secondary, default: 0] += value * secondaryShare
                }
            }
        }
        return SessionStimulusIndex.Session(
            workoutId: workout.id,
            startTs: workout.startTs,
            day: AnalyticsEngine.dayString(workout.startTs, offsetSec: tzOffsetSeconds),
            byMuscle: byMuscle, workingSetCount: sets, ratedSetCount: rated)
    }

    public struct SessionStimulusIndex: Sendable {

        public struct Session: Equatable, Sendable {
            public let workoutId: String
            public let startTs: Int

            public let day: String
            public let byMuscle: [HevyMuscleGroup: Double]
            public let workingSetCount: Int
            public let ratedSetCount: Int

            public init(workoutId: String, startTs: Int, day: String,
                        byMuscle: [HevyMuscleGroup: Double],
                        workingSetCount: Int, ratedSetCount: Int) {
                self.workoutId = workoutId
                self.startTs = startTs
                self.day = day
                self.byMuscle = byMuscle
                self.workingSetCount = workingSetCount
                self.ratedSetCount = ratedSetCount
            }
        }

        public let sessions: [Session]

        public init(workouts: [HevyWorkout],
                    templates: [String: HevyExerciseTemplate],
                    tzOffsetSeconds: Int = 0) {
            let reference = StrengthReference(workouts: workouts, templates: templates)
            sessions = workouts
                .map { MuscleStimulus.price($0, templates: templates, reference: reference,
                                            tzOffsetSeconds: tzOffsetSeconds) }
                .sorted { $0.startTs < $1.startTs }
        }

        public func total(where include: (Session) -> Bool = { _ in true }) -> Result {
            var byMuscle: [HevyMuscleGroup: Double] = [:]
            var sets = 0
            var rated = 0
            for session in sessions where include(session) {
                for (group, value) in session.byMuscle { byMuscle[group, default: 0] += value }
                sets += session.workingSetCount
                rated += session.ratedSetCount
            }
            return Result(byMuscle: byMuscle, workingSetCount: sets, ratedSetCount: rated)
        }

        public func week(containing anchorDay: String) -> Result {
            guard let monday = WeeklyDigestEngine.mondayOfWeek(containing: anchorDay) else {
                return Result(byMuscle: [:], workingSetCount: 0, ratedSetCount: 0)
            }
            let sunday = WeeklyDigestEngine.addDays(monday, 6)
            return total { $0.day >= monday && $0.day <= sunday }
        }
    }

    public static func weeklyStimulus(containing anchorDay: String,
                                      workouts: [HevyWorkout],
                                      templates: [String: HevyExerciseTemplate],
                                      tzOffsetSeconds: Int = 0) -> Result {
        SessionStimulusIndex(workouts: workouts, templates: templates,
                             tzOffsetSeconds: tzOffsetSeconds)
            .week(containing: anchorDay)
    }

    public static func typicalWeeklyStimulus(index: SessionStimulusIndex,
                                             endingBefore anchorDay: String,
                                             weeks: Int = 8) -> [HevyMuscleGroup: Double] {
        guard var monday = WeeklyDigestEngine.mondayOfWeek(containing: anchorDay) else { return [:] }
        monday = WeeklyDigestEngine.addDays(monday, -7)

        var byGroup: [HevyMuscleGroup: [Double]] = [:]
        for _ in 0..<max(weeks, 1) {
            let week = index.week(containing: monday)
            if week.workingSetCount > 0 {
                for group in HevyMuscleGroup.allCases {
                    byGroup[group, default: []].append(week.byMuscle[group] ?? 0)
                }
            }
            monday = WeeklyDigestEngine.addDays(monday, -7)
        }

        var out: [HevyMuscleGroup: Double] = [:]
        for (group, values) in byGroup where values.count >= 3 {
            let median = median(values)

            if median > 0 { out[group] = median }
        }
        return out
    }

    public static func typicalWeeklyStimulus(_ workouts: [HevyWorkout],
                                             templates: [String: HevyExerciseTemplate],
                                             endingBefore anchorDay: String,
                                             weeks: Int = 8,
                                             tzOffsetSeconds: Int = 0) -> [HevyMuscleGroup: Double] {
        typicalWeeklyStimulus(index: SessionStimulusIndex(workouts: workouts, templates: templates,
                                                          tzOffsetSeconds: tzOffsetSeconds),
                              endingBefore: anchorDay, weeks: weeks)
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}

public enum MuscleRecovery {

    public enum Feeling: Int, Sendable, CaseIterable, Codable {
        case fresh = 0
        case slightlyTired = 1
        case clearlyTired = 2
        case stillWrecked = 3

        var fatigueLevel: Double { Double(rawValue) / 3.0 }
    }

    public struct Observation: Equatable, Sendable {
        public let group: HevyMuscleGroup
        public let ts: Int
        public let feeling: Feeling

        public init(group: HevyMuscleGroup, ts: Int, feeling: Feeling) {
            self.group = group
            self.ts = ts
            self.feeling = feeling
        }
    }

    public static func defaultTauSeconds(for group: HevyMuscleGroup) -> Double {
        switch group {
        case .quadriceps, .hamstrings, .glutes, .lats, .upperBack, .lowerBack, .chest:
            return 72 * 3600
        default:
            return 48 * 3600
        }
    }

    static let tauGridSeconds: [Double] = stride(from: 12.0, through: 168.0, by: 6.0).map { $0 * 3600 }

    public static let observationsForFullTrust = 8

    public static func fatigue(index: MuscleStimulus.SessionStimulusIndex,
                               now: Int,
                               tau: (HevyMuscleGroup) -> Double = defaultTauSeconds)
        -> [HevyMuscleGroup: Double] {
        var out: [HevyMuscleGroup: Double] = [:]
        for session in index.sessions where session.startTs <= now {
            let age = Double(now - session.startTs)
            for (group, value) in session.byMuscle {
                out[group, default: 0] += value * exp(-age / tau(group))
            }
        }
        return out
    }

    public static func fatigue(workouts: [HevyWorkout],
                               templates: [String: HevyExerciseTemplate],
                               now: Int,
                               tau: (HevyMuscleGroup) -> Double = defaultTauSeconds)
        -> [HevyMuscleGroup: Double] {
        fatigue(index: MuscleStimulus.SessionStimulusIndex(workouts: workouts, templates: templates),
                now: now, tau: tau)
    }

    public static func typicalSessionStimulus(index: MuscleStimulus.SessionStimulusIndex)
        -> [HevyMuscleGroup: Double] {
        var byGroup: [HevyMuscleGroup: [Double]] = [:]
        for session in index.sessions {
            for (group, value) in session.byMuscle where value > 0 {
                byGroup[group, default: []].append(value)
            }
        }
        return byGroup.compactMapValues { values in
            let m = MuscleStimulus.median(values)
            return m > 0 ? m : nil
        }
    }

    public static func typicalSessionStimulus(_ workouts: [HevyWorkout],
                                              templates: [String: HevyExerciseTemplate])
        -> [HevyMuscleGroup: Double] {
        typicalSessionStimulus(index: MuscleStimulus.SessionStimulusIndex(workouts: workouts,
                                                                          templates: templates))
    }

    public static func fittedTauSeconds(for group: HevyMuscleGroup,
                                        observations: [Observation],
                                        index: MuscleStimulus.SessionStimulusIndex,
                                        typicalSession: [HevyMuscleGroup: Double]) -> Double {
        let fallback = defaultTauSeconds(for: group)
        let mine = observations.filter { $0.group == group }.sorted { $0.ts < $1.ts }
        guard mine.count >= 2 else { return fallback }

        guard let scale = typicalSession[group], scale > 0 else { return fallback }

        let sessions: [(ts: Int, load: Double)] = index.sessions.compactMap { session in
            let value = session.byMuscle[group] ?? 0
            return value > 0 ? (session.startTs, value) : nil
        }
        let lookbacks: [(ages: [Double], loads: [Double], target: Double)] = mine.map { observation in
            let past = sessions.filter { $0.ts <= observation.ts }
            return (past.map { Double(observation.ts - $0.ts) },
                    past.map(\.load),
                    observation.feeling.fatigueLevel)
        }

        func error(_ tau: Double) -> Double {
            lookbacks.reduce(0.0) { sum, item in
                var predicted = 0.0
                for (age, load) in zip(item.ages, item.loads) {
                    predicted += load * exp(-age / tau)
                }
                let delta = min(1, predicted / scale) - item.target
                return sum + delta * delta
            }
        }

        let best = tauGridSeconds
            .map { (tau: $0, error: error($0)) }
            .min { $0.error < $1.error }?.tau ?? fallback

        let trust = min(1, Double(mine.count) / Double(observationsForFullTrust))
        return fallback + (best - fallback) * trust
    }

    public static func fittedTauSeconds(for group: HevyMuscleGroup,
                                        observations: [Observation],
                                        workouts: [HevyWorkout],
                                        templates: [String: HevyExerciseTemplate]) -> Double {
        let index = MuscleStimulus.SessionStimulusIndex(workouts: workouts, templates: templates)
        return fittedTauSeconds(for: group, observations: observations, index: index,
                                typicalSession: typicalSessionStimulus(index: index))
    }
}
