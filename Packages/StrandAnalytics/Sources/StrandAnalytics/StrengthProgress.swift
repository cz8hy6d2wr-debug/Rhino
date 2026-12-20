import Foundation
import WhoopStore

public struct StrengthRecordPoint: Equatable, Sendable {

    public let value: Double
    public let day: String
    public let startTs: Int
    public let workoutId: String

    public let reps: Int?

    public init(value: Double, day: String, startTs: Int, workoutId: String, reps: Int?) {
        self.value = value
        self.day = day
        self.startTs = startTs
        self.workoutId = workoutId
        self.reps = reps
    }
}

public enum StrengthRepBand: String, CaseIterable, Sendable, Codable {
    case oneToThree, fourToSix, sevenToTwelve, thirteenPlus

    public static func of(reps: Int) -> StrengthRepBand? {
        switch reps {
        case ..<1:   return nil
        case 1...3:  return .oneToThree
        case 4...6:  return .fourToSix
        case 7...12: return .sevenToTwelve
        default:     return .thirteenPlus
        }
    }

    public var label: String {
        switch self {
        case .oneToThree:    return "1–3"
        case .fourToSix:     return "4–6"
        case .sevenToTwelve: return "7–12"
        case .thirteenPlus:  return "13+"
        }
    }
}

public struct ExerciseRecords: Equatable, Sendable {
    public let templateId: String

    public let heaviestSet: StrengthRecordPoint?

    public let bestSessionVolume: StrengthRecordPoint?

    public let bestByRepBand: [StrengthRepBand: StrengthRecordPoint]

    public let bestE1RM: StrengthRecordPoint?

    public init(templateId: String, heaviestSet: StrengthRecordPoint?,
                bestSessionVolume: StrengthRecordPoint?,
                bestByRepBand: [StrengthRepBand: StrengthRecordPoint],
                bestE1RM: StrengthRecordPoint?) {
        self.templateId = templateId
        self.heaviestSet = heaviestSet
        self.bestSessionVolume = bestSessionVolume
        self.bestByRepBand = bestByRepBand
        self.bestE1RM = bestE1RM
    }

    public var isEmpty: Bool {
        heaviestSet == nil && bestSessionVolume == nil && bestByRepBand.isEmpty && bestE1RM == nil
    }
}

public struct StrengthTrendLine: Equatable, Sendable {

    public let slopePerWeek: Double

    public let slopeSpread: ClosedRange<Double>
    public let pointCount: Int
    public let spanDays: Int

    public let firstValue: Double
    public let lastValue: Double

    public init(slopePerWeek: Double, slopeSpread: ClosedRange<Double>, pointCount: Int,
                spanDays: Int, firstValue: Double, lastValue: Double) {
        self.slopePerWeek = slopePerWeek
        self.slopeSpread = slopeSpread
        self.pointCount = pointCount
        self.spanDays = spanDays
        self.firstValue = firstValue
        self.lastValue = lastValue
    }

    public var directionIsUnclear: Bool {
        slopeSpread.lowerBound <= 0 && slopeSpread.upperBound >= 0
    }

    public var changeOverSpan: Double {
        slopePerWeek * Double(spanDays) / 7.0
    }
}

public enum StrengthProgress {

    public static let minimumTrendPoints = 4

    public static func records(templateId: String,
                               workouts: [HevyWorkout],
                               templates: [String: HevyExerciseTemplate],
                               tzOffsetSeconds: Int = 0) -> ExerciseRecords {
        let template = templates[templateId]
        var heaviest: StrengthRecordPoint?
        var bestVolume: StrengthRecordPoint?
        var bestE1RM: StrengthRecordPoint?
        var byBand: [StrengthRepBand: StrengthRecordPoint] = [:]

        for workout in workouts.sorted(by: { $0.startTs < $1.startTs }) {
            let sets = workout.exercises
                .filter { $0.templateId == templateId }
                .flatMap(\.workingSets)
            guard !sets.isEmpty else { continue }
            let day = AnalyticsEngine.dayString(workout.startTs, offsetSec: tzOffsetSeconds)

            func point(_ value: Double, reps: Int?) -> StrengthRecordPoint {
                StrengthRecordPoint(value: value, day: day, startTs: workout.startTs,
                                    workoutId: workout.id, reps: reps)
            }

            var sessionVolume = 0.0
            for set in sets {
                if let volume = set.volumeLoadKg { sessionVolume += volume }
                if let weight = set.weightKg, weight > 0 {
                    if weight > (heaviest?.value ?? 0) { heaviest = point(weight, reps: set.reps) }
                    if let reps = set.reps, let band = StrengthRepBand.of(reps: reps),
                       weight > (byBand[band]?.value ?? 0) {
                        byBand[band] = point(weight, reps: reps)
                    }
                }
                if let estimate = OneRepMax.forSet(set, template: template),
                   estimate > (bestE1RM?.value ?? 0) {
                    bestE1RM = point(estimate, reps: set.reps)
                }
            }
            if sessionVolume > (bestVolume?.value ?? 0) {
                bestVolume = point(sessionVolume, reps: nil)
            }
        }

        return ExerciseRecords(templateId: templateId, heaviestSet: heaviest,
                               bestSessionVolume: bestVolume, bestByRepBand: byBand,
                               bestE1RM: bestE1RM)
    }

    public static func daysSinceHeaviestSet(_ records: ExerciseRecords, today: String) -> Int? {
        guard let record = records.heaviestSet else { return nil }
        return StrengthSession.daysBetween(record.day, and: today)
    }

    public static func trend(_ points: [ExercisePerformancePoint],
                             value: (ExercisePerformancePoint) -> Double?,
                             minimumPoints: Int = minimumTrendPoints) -> StrengthTrendLine? {
        let series: [(ts: Int, value: Double)] = points
            .compactMap { point in value(point).map { (point.startTs, $0) } }
            .sorted { $0.ts < $1.ts }
        guard series.count >= max(minimumPoints, 2) else { return nil }

        var slopes: [Double] = []
        slopes.reserveCapacity(series.count * (series.count - 1) / 2)
        for i in 0..<series.count {
            for j in (i + 1)..<series.count {
                let weeks = Double(series[j].ts - series[i].ts) / (7 * 86_400)
                guard weeks > 0 else { continue }
                slopes.append((series[j].value - series[i].value) / weeks)
            }
        }
        guard !slopes.isEmpty else { return nil }
        let sorted = slopes.sorted()
        let slope = StrengthSession.percentile(sorted, 0.5)
        let low = StrengthSession.percentile(sorted, 0.25)
        let high = StrengthSession.percentile(sorted, 0.75)

        let spanDays = (series[series.count - 1].ts - series[0].ts) / 86_400
        return StrengthTrendLine(slopePerWeek: slope,
                                 slopeSpread: min(low, high)...max(low, high),
                                 pointCount: series.count,
                                 spanDays: spanDays,
                                 firstValue: series[0].value,
                                 lastValue: series[series.count - 1].value)
    }

    public static func e1rmTrend(_ points: [ExercisePerformancePoint]) -> StrengthTrendLine? {
        trend(points, value: { $0.bestE1RMKg })
    }

    public static func volumeTrend(_ points: [ExercisePerformancePoint]) -> StrengthTrendLine? {
        trend(points, value: { $0.volumeLoadKg > 0 ? $0.volumeLoadKg : nil })
    }
}
