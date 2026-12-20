import Foundation
import WhoopStore

public enum LiftMetrics {

    public static func isPerformed(reps: Int?) -> Bool {
        reps != 0
    }

    public static func volumeLoadKg(_ sets: [LiftSetRow]) -> Double? {
        let total = sets.reduce(into: 0.0) { sum, s in
            guard !s.isWarmup, let w = s.weightKg, let r = s.reps, w > 0, r > 0 else { return }
            sum += w * Double(r)
        }
        return total > 0 ? total : nil
    }

    public static func sessionLoad(sessionRpe: Double?, durationSec: Int) -> Double? {
        guard let rpe = sessionRpe, rpe > 0, durationSec > 0 else { return nil }
        return rpe * (Double(durationSec) / 60.0)
    }

    public static let oneRepMaxRepCeiling = 12

    public static func estimatedOneRepMaxKg(weightKg: Double?, reps: Int?) -> Double? {
        guard let w = weightKg, let r = reps, w > 0, r > 0, r <= oneRepMaxRepCeiling else { return nil }
        guard r > 1 else { return w }
        return w * (1.0 + Double(r) / 30.0)
    }

    public struct ExerciseSummary: Equatable {
        public let exercise: String

        public let workingSets: Int
        public let warmupSets: Int
        public let volumeKg: Double?

        public let bestWeightKg: Double?
        public let bestReps: Int?
        public let bestEstimatedOneRepMaxKg: Double?

        public init(exercise: String, workingSets: Int, warmupSets: Int, volumeKg: Double?,
                    bestWeightKg: Double?, bestReps: Int?, bestEstimatedOneRepMaxKg: Double?) {
            self.exercise = exercise
            self.workingSets = workingSets
            self.warmupSets = warmupSets
            self.volumeKg = volumeKg
            self.bestWeightKg = bestWeightKg
            self.bestReps = bestReps
            self.bestEstimatedOneRepMaxKg = bestEstimatedOneRepMaxKg
        }
    }

    public static func perExercise(_ sets: [LiftSetRow]) -> [ExerciseSummary] {
        var order: [String] = []
        var grouped: [String: [LiftSetRow]] = [:]
        for s in sets.sorted(by: { $0.ord < $1.ord }) where isPerformed(reps: s.reps) {
            if grouped[s.exercise] == nil { order.append(s.exercise) }
            grouped[s.exercise, default: []].append(s)
        }
        return order.map { name in
            let rows = grouped[name] ?? []
            let working = rows.filter { !$0.isWarmup }

            let best = working.max { a, b in
                let ea = estimatedOneRepMaxKg(weightKg: a.weightKg, reps: a.reps)
                let eb = estimatedOneRepMaxKg(weightKg: b.weightKg, reps: b.reps)
                if let ea, let eb { return ea < eb }
                if ea != nil { return false }
                if eb != nil { return true }
                return (a.weightKg ?? 0) < (b.weightKg ?? 0)
            }
            return ExerciseSummary(
                exercise: name,
                workingSets: working.count,
                warmupSets: rows.count - working.count,
                volumeKg: volumeLoadKg(rows),
                bestWeightKg: best?.weightKg,
                bestReps: best?.reps,
                bestEstimatedOneRepMaxKg: estimatedOneRepMaxKg(weightKg: best?.weightKg,
                                                               reps: best?.reps))
        }
    }

    public struct RpeProfile: Equatable {
        public let mean: Double?
        public let ratedSets: Int
        public let unratedSets: Int
        public let setsAtOrAboveThreshold: Int
        public let threshold: Double

        public init(mean: Double?, ratedSets: Int, unratedSets: Int,
                    setsAtOrAboveThreshold: Int, threshold: Double) {
            self.mean = mean
            self.ratedSets = ratedSets
            self.unratedSets = unratedSets
            self.setsAtOrAboveThreshold = setsAtOrAboveThreshold
            self.threshold = threshold
        }
    }

    public static let hardSetRpeThreshold = 8.0

    public static func rpeProfile(_ sets: [LiftSetRow],
                                  threshold: Double = hardSetRpeThreshold) -> RpeProfile {
        let working = sets.filter { !$0.isWarmup && isPerformed(reps: $0.reps) }
        let rated = working.compactMap(\.rpe)
        let mean = rated.isEmpty ? nil : rated.reduce(0, +) / Double(rated.count)
        return RpeProfile(mean: mean,
                          ratedSets: rated.count,
                          unratedSets: working.count - rated.count,
                          setsAtOrAboveThreshold: rated.filter { $0 >= threshold }.count,
                          threshold: threshold)
    }

    public struct MuscleCounts: Equatable {

        public let fractional: [LiftMuscle: Double]
        public let direct: [LiftMuscle: Int]
        public let indirect: [LiftMuscle: Int]

        public init(fractional: [LiftMuscle: Double], direct: [LiftMuscle: Int],
                    indirect: [LiftMuscle: Int]) {
            self.fractional = fractional
            self.direct = direct
            self.indirect = indirect
        }
    }

    public static func muscleCounts(_ sets: [LiftSetRow]) -> MuscleCounts {
        var fractional: [LiftMuscle: Double] = [:]
        var direct: [LiftMuscle: Int] = [:]
        var indirect: [LiftMuscle: Int] = [:]
        for s in sets where !s.isWarmup && isPerformed(reps: s.reps) {
            if let p = s.primaryMuscle {
                direct[p, default: 0] += 1
                fractional[p, default: 0] += LiftMuscle.directSetCredit
            }
            for m in s.secondaryMuscles where m != s.primaryMuscle {
                indirect[m, default: 0] += 1
                fractional[m, default: 0] += LiftMuscle.indirectSetCredit
            }
        }
        return MuscleCounts(fractional: fractional, direct: direct, indirect: indirect)
    }

    public enum ReferenceDose {

        public static let hypertrophyMinimumSetsPerWeek = 4.0

        public static let strengthMinimumSetsPerWeek = 1.0

        public static let strengthPlateauSetsPerWeek = 4.0
    }
}
