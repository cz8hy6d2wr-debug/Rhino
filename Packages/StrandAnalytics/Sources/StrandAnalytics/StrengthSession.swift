import Foundation
import WhoopStore

public enum OneRepMax {

    public static let maxRepsForEstimate = 12

    public static func epley(weightKg: Double, reps: Int) -> Double? {
        guard weightKg > 0, reps >= 1, reps <= maxRepsForEstimate else { return nil }
        if reps == 1 { return weightKg }
        return weightKg * (1.0 + Double(reps) / 30.0)
    }

    public static func epley(weightKg: Double, reps: Int, rir: Double) -> Double? {
        guard weightKg > 0, reps >= 1, rir.isFinite, (0...4).contains(rir) else { return nil }
        let effectiveReps = Double(reps) + rir
        guard effectiveReps <= Double(maxRepsForEstimate) else { return nil }
        if effectiveReps == 1 { return weightKg }
        return weightKg * (1.0 + effectiveReps / 30.0)
    }

    public static func forSet(_ set: HevySet, template: HevyExerciseTemplate?) -> Double? {
        guard set.type.countsAsWork else { return nil }
        if let template, !template.isWeightAndReps { return nil }
        guard let w = set.weightKg, let r = set.reps else { return nil }
        if let rpe = set.rpe, rpe.isFinite, (6...10).contains(rpe) {
            return epley(weightKg: w, reps: r, rir: 10 - rpe)
        }
        return epley(weightKg: w, reps: r)
    }
}

public struct StrengthSessionSummary: Equatable, Sendable {
    public let workoutId: String
    public let title: String
    public let startTs: Int
    public let durationS: Double?

    public let exerciseCount: Int

    public let workingSetCount: Int

    public let totalReps: Int

    public let volumeLoadKg: Double
    public let volumeSetCount: Int

    public let heaviestSetKg: Double?

    public let meanRpe: Double?
    public let rpeSetCount: Int

    public let hardSetsByMuscle: [HevyMuscleGroup: Int]

    public let secondarySetsByMuscle: [HevyMuscleGroup: Int]

    public let unattributedSetCount: Int

    public init(workoutId: String, title: String, startTs: Int, durationS: Double?,
                exerciseCount: Int, workingSetCount: Int, totalReps: Int,
                volumeLoadKg: Double, volumeSetCount: Int, heaviestSetKg: Double?,
                meanRpe: Double?, rpeSetCount: Int,
                hardSetsByMuscle: [HevyMuscleGroup: Int],
                secondarySetsByMuscle: [HevyMuscleGroup: Int],
                unattributedSetCount: Int) {
        self.workoutId = workoutId
        self.title = title
        self.startTs = startTs
        self.durationS = durationS
        self.exerciseCount = exerciseCount
        self.workingSetCount = workingSetCount
        self.totalReps = totalReps
        self.volumeLoadKg = volumeLoadKg
        self.volumeSetCount = volumeSetCount
        self.heaviestSetKg = heaviestSetKg
        self.meanRpe = meanRpe
        self.rpeSetCount = rpeSetCount
        self.hardSetsByMuscle = hardSetsByMuscle
        self.secondarySetsByMuscle = secondarySetsByMuscle
        self.unattributedSetCount = unattributedSetCount
    }

    public var rpeCoverage: Double {
        workingSetCount > 0 ? Double(rpeSetCount) / Double(workingSetCount) : 0
    }
}

public struct ExercisePerformancePoint: Equatable, Sendable {
    public let day: String
    public let startTs: Int
    public let workoutId: String

    public let bestE1RMKg: Double?

    public let heaviestSetKg: Double?
    public let workingSetCount: Int
    public let totalReps: Int
    public let volumeLoadKg: Double

    public let meanRpe: Double?
    public let rpeSetCount: Int

    public init(day: String, startTs: Int, workoutId: String, bestE1RMKg: Double?,
                heaviestSetKg: Double?, workingSetCount: Int, totalReps: Int,
                volumeLoadKg: Double, meanRpe: Double?, rpeSetCount: Int) {
        self.day = day
        self.startTs = startTs
        self.workoutId = workoutId
        self.bestE1RMKg = bestE1RMKg
        self.heaviestSetKg = heaviestSetKg
        self.workingSetCount = workingSetCount
        self.totalReps = totalReps
        self.volumeLoadKg = volumeLoadKg
        self.meanRpe = meanRpe
        self.rpeSetCount = rpeSetCount
    }
}

public enum StrengthSession {

    public static func summarize(_ workout: HevyWorkout,
                                 templates: [String: HevyExerciseTemplate]) -> StrengthSessionSummary {
        var workingSets = 0, totalReps = 0, volumeSets = 0, rpeSets = 0, unattributed = 0
        var volume = 0.0, rpeSum = 0.0
        var heaviest: Double?
        var primary: [HevyMuscleGroup: Int] = [:]
        var secondary: [HevyMuscleGroup: Int] = [:]

        for exercise in workout.exercises {
            let template = exercise.templateId.flatMap { templates[$0] }
            let sets = exercise.workingSets
            workingSets += sets.count

            if let template {
                primary[template.primaryMuscleGroup, default: 0] += sets.count

                for group in Set(template.secondaryMuscleGroups) {
                    secondary[group, default: 0] += sets.count
                }
            } else {
                unattributed += sets.count
            }

            for set in sets {
                if let r = set.reps { totalReps += r }
                if let v = set.volumeLoadKg { volume += v; volumeSets += 1 }
                if let w = set.weightKg, w > 0 { heaviest = max(heaviest ?? 0, w) }
                if let rpe = set.rpe { rpeSum += rpe; rpeSets += 1 }
            }
        }

        return StrengthSessionSummary(
            workoutId: workout.id, title: workout.title, startTs: workout.startTs,
            durationS: workout.durationS,
            exerciseCount: workout.exercises.count,
            workingSetCount: workingSets, totalReps: totalReps,
            volumeLoadKg: volume, volumeSetCount: volumeSets,
            heaviestSetKg: heaviest,
            meanRpe: rpeSets > 0 ? rpeSum / Double(rpeSets) : nil, rpeSetCount: rpeSets,
            hardSetsByMuscle: primary, secondarySetsByMuscle: secondary,
            unattributedSetCount: unattributed)
    }

    public static func exerciseHistory(templateId: String,
                                       workouts: [HevyWorkout],
                                       templates: [String: HevyExerciseTemplate],
                                       tzOffsetSeconds: Int = 0) -> [ExercisePerformancePoint] {
        let template = templates[templateId]
        var points: [ExercisePerformancePoint] = []

        for workout in workouts {
            let sets = workout.exercises
                .filter { $0.templateId == templateId }
                .flatMap(\.workingSets)
            guard !sets.isEmpty else { continue }

            var bestE1RM: Double?
            var heaviest: Double?
            var reps = 0
            var volume = 0.0
            var rpeSum = 0.0
            var rpeCount = 0
            for set in sets {
                if let e = OneRepMax.forSet(set, template: template) { bestE1RM = max(bestE1RM ?? 0, e) }
                if let w = set.weightKg, w > 0 { heaviest = max(heaviest ?? 0, w) }
                if let r = set.reps { reps += r }
                if let v = set.volumeLoadKg { volume += v }
                if let rpe = set.rpe { rpeSum += rpe; rpeCount += 1 }
            }

            points.append(ExercisePerformancePoint(
                day: AnalyticsEngine.dayString(workout.startTs, offsetSec: tzOffsetSeconds),
                startTs: workout.startTs, workoutId: workout.id,
                bestE1RMKg: bestE1RM, heaviestSetKg: heaviest,
                workingSetCount: sets.count, totalReps: reps, volumeLoadKg: volume,
                meanRpe: rpeCount > 0 ? rpeSum / Double(rpeCount) : nil, rpeSetCount: rpeCount))
        }
        return points.sorted { $0.startTs < $1.startTs }
    }

    public static func exerciseFrequency(_ workouts: [HevyWorkout]) -> [(templateId: String, sessions: Int)] {
        var counts: [String: Int] = [:]
        for workout in workouts {
            for id in Set(workout.exercises.compactMap(\.templateId)) {
                counts[id, default: 0] += 1
            }
        }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map { (templateId: $0.key, sessions: $0.value) }
    }

    public static func hardSetsByMuscle(_ workouts: [HevyWorkout],
                                        templates: [String: HevyExerciseTemplate])
        -> (primary: [HevyMuscleGroup: Int], secondary: [HevyMuscleGroup: Int], unattributed: Int) {
        var primary: [HevyMuscleGroup: Int] = [:]
        var secondary: [HevyMuscleGroup: Int] = [:]
        var unattributed = 0
        for workout in workouts {
            let s = summarize(workout, templates: templates)
            for (group, n) in s.hardSetsByMuscle { primary[group, default: 0] += n }
            for (group, n) in s.secondarySetsByMuscle { secondary[group, default: 0] += n }
            unattributed += s.unattributedSetCount
        }
        return (primary, secondary, unattributed)
    }

    public static func lastWorkedByMuscle(_ workouts: [HevyWorkout],
                                          templates: [String: HevyExerciseTemplate],
                                          tzOffsetSeconds: Int = 0)
        -> [HevyMuscleGroup: (day: String, startTs: Int, exercise: String)] {
        var out: [HevyMuscleGroup: (day: String, startTs: Int, exercise: String)] = [:]

        for workout in workouts.sorted(by: { $0.startTs < $1.startTs }) {
            var setsPerMuscle: [HevyMuscleGroup: [String: Int]] = [:]
            for exercise in workout.exercises {
                guard let id = exercise.templateId, let template = templates[id] else { continue }
                let group = template.primaryMuscleGroup
                let count = exercise.workingSets.count
                guard count > 0 else { continue }
                setsPerMuscle[group, default: [:]][exercise.title, default: 0] += count
            }
            let day = AnalyticsEngine.dayString(workout.startTs, offsetSec: tzOffsetSeconds)
            for (group, byExercise) in setsPerMuscle {

                let top = byExercise.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
                guard let name = top.first?.key else { continue }
                out[group] = (day: day, startTs: workout.startTs, exercise: name)
            }
        }
        return out
    }

    public static func recentSetsByMuscle(_ workouts: [HevyWorkout],
                                          templates: [String: HevyExerciseTemplate],
                                          days: Int,
                                          now: Int) -> [HevyMuscleGroup: Int] {
        let cutoff = now - days * 86_400
        let recent = workouts.filter { $0.startTs > cutoff && $0.startTs <= now }
        return hardSetsByMuscle(recent, templates: templates).primary
    }

    public static func dailyTotals(_ workouts: [HevyWorkout], tzOffsetSeconds: Int = 0)
        -> (setsByDay: [String: Int], volumeByDay: [String: Double]) {
        var sets: [String: Int] = [:]
        var volume: [String: Double] = [:]
        for workout in workouts {
            let day = AnalyticsEngine.dayString(workout.startTs, offsetSec: tzOffsetSeconds)
            let working = workout.exercises.flatMap(\.workingSets)
            sets[day, default: 0] += working.count
            volume[day, default: 0] += working.compactMap(\.volumeLoadKg).reduce(0, +)
        }
        return (sets, volume)
    }

    public struct WeekSummary: Equatable, Sendable {

        public let mondayKey: String
        public let sessionCount: Int
        public let workingSetCount: Int
        public let volumeLoadKg: Double
        public let setsByMuscle: [HevyMuscleGroup: Int]
        public let secondarySetsByMuscle: [HevyMuscleGroup: Int]
        public let unattributedSetCount: Int

        public init(mondayKey: String, sessionCount: Int, workingSetCount: Int, volumeLoadKg: Double,
                    setsByMuscle: [HevyMuscleGroup: Int], secondarySetsByMuscle: [HevyMuscleGroup: Int],
                    unattributedSetCount: Int) {
            self.mondayKey = mondayKey
            self.sessionCount = sessionCount
            self.workingSetCount = workingSetCount
            self.volumeLoadKg = volumeLoadKg
            self.setsByMuscle = setsByMuscle
            self.secondarySetsByMuscle = secondarySetsByMuscle
            self.unattributedSetCount = unattributedSetCount
        }
    }

    public static func week(containing anchorDay: String,
                            workouts: [HevyWorkout],
                            templates: [String: HevyExerciseTemplate],
                            tzOffsetSeconds: Int = 0) -> WeekSummary {
        guard let monday = WeeklyDigestEngine.mondayOfWeek(containing: anchorDay) else {
            return WeekSummary(mondayKey: anchorDay, sessionCount: 0, workingSetCount: 0,
                               volumeLoadKg: 0, setsByMuscle: [:], secondarySetsByMuscle: [:],
                               unattributedSetCount: 0)
        }
        let sunday = WeeklyDigestEngine.addDays(monday, 6)
        let inWeek = workouts.filter { workout in
            let day = AnalyticsEngine.dayString(workout.startTs, offsetSec: tzOffsetSeconds)
            return day >= monday && day <= sunday
        }
        let tally = hardSetsByMuscle(inWeek, templates: templates)
        let summaries = inWeek.map { summarize($0, templates: templates) }
        return WeekSummary(
            mondayKey: monday,
            sessionCount: inWeek.count,
            workingSetCount: summaries.reduce(0) { $0 + $1.workingSetCount },
            volumeLoadKg: summaries.reduce(0) { $0 + $1.volumeLoadKg },
            setsByMuscle: tally.primary,
            secondarySetsByMuscle: tally.secondary,
            unattributedSetCount: tally.unattributed)
    }

    public static func weightedSetsByDay(_ workouts: [HevyWorkout],
                                         tzOffsetSeconds: Int = 0) -> [String: Double] {
        let grouped = Dictionary(grouping: workouts) {
            AnalyticsEngine.dayString($0.startTs, offsetSec: tzOffsetSeconds)
        }
        var byDay: [String: Double] = [:]
        for day in grouped.keys.sorted() {
            let firstHistoryDay = WeeklyDigestEngine.addDays(day, -28)
            let historyRPEs = workouts.compactMap { workout -> [Double]? in
                let workoutDay = AnalyticsEngine.dayString(workout.startTs, offsetSec: tzOffsetSeconds)
                guard workoutDay >= firstHistoryDay, workoutDay < day else { return nil }
                return workout.exercises.flatMap(\.workingSets).compactMap(\.rpe)
            }.flatMap { $0 }
            let currentRPEs = (grouped[day] ?? []).flatMap { workout in
                workout.exercises.flatMap(\.workingSets).map(\.rpe)
            }
            byDay[day] = TrainingLoad.strengthLoad(setRpes: currentRPEs,
                                                   historicalRpes: historyRPEs).weightedSets
        }
        return byDay
    }

    public static func strengthLoad(_ workouts: [HevyWorkout]) -> StrengthLoad {
        let rpes = workouts.flatMap { $0.exercises.flatMap(\.workingSets).map(\.rpe) }
        return TrainingLoad.strengthLoad(setRpes: rpes, historicalRpes: rpes.compactMap { $0 })
    }

    public static func strengthLoadTrend(_ workouts: [HevyWorkout],
                                         asOf now: Date = Date(),
                                         tzOffsetSeconds: Int = 0) -> LoadTrend? {
        let byDay = weightedSetsByDay(workouts, tzOffsetSeconds: tzOffsetSeconds)
        let today = AnalyticsEngine.dayString(Int(now.timeIntervalSince1970), offsetSec: tzOffsetSeconds)
        return TrainingLoad.trend(dailyByDay: byDay, through: today)
    }

    public static func daysBetween(_ from: String, and to: String) -> Int {
        guard from < to,
              let (fy, fm, fd) = WeeklyDigestEngine.parseYMD(from),
              let (ty, tm, td) = WeeklyDigestEngine.parseYMD(to) else { return 0 }
        let delta = WeeklyDigestEngine.julianDayNumber(ty, tm, td)
            - WeeklyDigestEngine.julianDayNumber(fy, fm, fd)
        return max(0, delta)
    }

    public static func typicalWeeklySets(_ workouts: [HevyWorkout],
                                         templates: [String: HevyExerciseTemplate],
                                         endingBefore anchorDay: String,
                                         weeks: Int = 8,
                                         tzOffsetSeconds: Int = 0) -> [HevyMuscleGroup: ClosedRange<Double>] {
        guard let thisMonday = WeeklyDigestEngine.mondayOfWeek(containing: anchorDay) else { return [:] }
        var byGroup: [HevyMuscleGroup: [Double]] = [:]
        var monday = WeeklyDigestEngine.addDays(thisMonday, -7)
        for _ in 0..<max(weeks, 1) {
            let summary = week(containing: monday, workouts: workouts, templates: templates,
                               tzOffsetSeconds: tzOffsetSeconds)

            if summary.sessionCount > 0 {
                for group in HevyMuscleGroup.allCases {
                    byGroup[group, default: []].append(Double(summary.setsByMuscle[group] ?? 0))
                }
            }
            monday = WeeklyDigestEngine.addDays(monday, -7)
        }

        var out: [HevyMuscleGroup: ClosedRange<Double>] = [:]
        for (group, values) in byGroup where values.count >= 3 {
            let sorted = values.sorted()
            let lo = percentile(sorted, 0.25)
            let hi = percentile(sorted, 0.75)

            if hi > 0 { out[group] = lo...hi }
        }
        return out
    }

    static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        if sorted.count == 1 { return sorted[0] }
        let position = p * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = min(lower + 1, sorted.count - 1)
        let fraction = position - Double(lower)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * fraction
    }

    public static func dayKeys(_ workouts: [HevyWorkout], tzOffsetSeconds: Int = 0) -> Set<String> {
        Set(workouts.map { AnalyticsEngine.dayString($0.startTs, offsetSec: tzOffsetSeconds) })
    }
}
