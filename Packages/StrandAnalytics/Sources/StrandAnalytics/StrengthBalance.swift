import Foundation
import WhoopStore

public enum StrengthBalance {

    public enum Axis: String, CaseIterable, Sendable, Codable {
        case pushPull, upperLower, quadsPosterior

        public var sideLabels: (a: String, b: String) {
            switch self {
            case .pushPull:       return ("Push", "Pull")
            case .upperLower:     return ("Upper body", "Lower body")
            case .quadsPosterior: return ("Quads", "Hips & hamstrings")
            }
        }

        public var sides: (a: Set<HevyMuscleGroup>, b: Set<HevyMuscleGroup>) {
            switch self {
            case .pushPull:
                return ([.chest, .shoulders, .triceps],
                        [.lats, .upperBack, .biceps])
            case .upperLower:
                return ([.chest, .shoulders, .triceps, .biceps, .lats, .upperBack, .traps, .forearms],
                        [.quadriceps, .hamstrings, .glutes, .calves, .abductors, .adductors,
                         .hipFlexors, .shins])
            case .quadsPosterior:
                return ([.quadriceps],
                        [.hamstrings, .glutes])
            }
        }
    }

    public struct Reading: Equatable, Sendable {
        public let axis: Axis
        public let setsA: Int
        public let setsB: Int

        public let ratio: Double?

        public init(axis: Axis, setsA: Int, setsB: Int) {
            self.axis = axis
            self.setsA = setsA
            self.setsB = setsB
            self.ratio = (setsA > 0 && setsB > 0) ? Double(setsA) / Double(setsB) : nil
        }

        public var total: Int { setsA + setsB }

        public var shareA: Double? { total > 0 ? Double(setsA) / Double(total) : nil }
    }

    public static func readings(setsByMuscle: [HevyMuscleGroup: Int]) -> [Reading] {
        Axis.allCases.map { axis in
            let (a, b) = axis.sides
            return Reading(axis: axis,
                           setsA: a.reduce(0) { $0 + (setsByMuscle[$1] ?? 0) },
                           setsB: b.reduce(0) { $0 + (setsByMuscle[$1] ?? 0) })
        }
    }

    public static func typicalRatios(_ workouts: [HevyWorkout],
                                     templates: [String: HevyExerciseTemplate],
                                     endingBefore anchorDay: String,
                                     weeks: Int = 8,
                                     tzOffsetSeconds: Int = 0) -> [Axis: ClosedRange<Double>] {
        guard let thisMonday = WeeklyDigestEngine.mondayOfWeek(containing: anchorDay) else { return [:] }
        var byAxis: [Axis: [Double]] = [:]
        var monday = WeeklyDigestEngine.addDays(thisMonday, -7)
        for _ in 0..<max(weeks, 1) {
            let week = StrengthSession.week(containing: monday, workouts: workouts,
                                            templates: templates, tzOffsetSeconds: tzOffsetSeconds)
            if week.sessionCount > 0 {
                for reading in readings(setsByMuscle: week.setsByMuscle) {
                    if let ratio = reading.ratio { byAxis[reading.axis, default: []].append(ratio) }
                }
            }
            monday = WeeklyDigestEngine.addDays(monday, -7)
        }

        var out: [Axis: ClosedRange<Double>] = [:]
        for (axis, values) in byAxis where values.count >= 3 {
            let sorted = values.sorted()
            let lo = StrengthSession.percentile(sorted, 0.25)
            let hi = StrengthSession.percentile(sorted, 0.75)
            out[axis] = min(lo, hi)...max(lo, hi)
        }
        return out
    }

    public static func setsOffAxis(setsByMuscle: [HevyMuscleGroup: Int])
        -> (sets: Int, groups: [HevyMuscleGroup]) {
        var covered: Set<HevyMuscleGroup> = []
        for axis in Axis.allCases {
            let (a, b) = axis.sides
            covered.formUnion(a)
            covered.formUnion(b)
        }
        var sets = 0
        var groups: [HevyMuscleGroup] = []
        for group in HevyMuscleGroup.allCases where !covered.contains(group) {
            let count = setsByMuscle[group] ?? 0
            guard count > 0 else { continue }
            sets += count
            groups.append(group)
        }
        return (sets, groups)
    }

    public static func untrainedGroups(setsByMuscle: [HevyMuscleGroup: Int]) -> [HevyMuscleGroup] {
        HevyMuscleGroup.allCases
            .filter { $0 != .cardio && $0 != .fullBody && $0 != .other }
            .filter { (setsByMuscle[$0] ?? 0) == 0 }
    }
}
