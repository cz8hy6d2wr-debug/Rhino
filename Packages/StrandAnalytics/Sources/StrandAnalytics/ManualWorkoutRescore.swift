import Foundation
import WhoopProtocol

public enum ManualWorkoutRescore {

    public struct Scored: Equatable {
        public let avgHr: Int
        public let maxHr: Int
        public let strain: Double?
        public let kcal: Double?
        public init(avgHr: Int, maxHr: Int, strain: Double?, kcal: Double?) {
            self.avgHr = avgHr; self.maxHr = maxHr; self.strain = strain; self.kcal = kcal
        }
    }

    public static let underScoredKcalThreshold = 5.0

    public static let improvementMarginKcal = 1.0

    public static func looksUnderScored(currentKcal: Double?) -> Bool {
        (currentKcal ?? 0) <= underScoredKcalThreshold
    }

    public static func scored(windowSamples: [HRSample], profile: UserProfile, hrMax: Double,
                              restingHR: Double? = nil,

                              effortMethod: StrainScorer.Method = .edwards) -> Scored? {
        guard windowSamples.count >= 2 else { return nil }
        let bpms = windowSamples.map(\.bpm)
        let avg = Int((Double(bpms.reduce(0, +)) / Double(bpms.count)).rounded())
        let peak = bpms.max() ?? 0
        let strain = StrainScorer.strain(windowSamples, maxHR: hrMax,
                                         restingHR: restingHR ?? StrainScorer.defaultRestingHR,
                                         method: effortMethod.forWorkout, sex: profile.sex)
        let kcalRaw = Calories.estimateBoutCalories(windowSamples, profile: profile,
                                                    hrmax: hrMax, restingHR: restingHR).0
        return Scored(avgHr: avg, maxHr: peak, strain: strain, kcal: kcalRaw > 0 ? kcalRaw : nil)
    }

    public static func improves(_ scored: Scored, over currentKcal: Double?,
                                currentStrain: Double? = nil, allowStrainOnlyFill: Bool = false) -> Bool {
        if let newK = scored.kcal, newK > (currentKcal ?? 0) + improvementMarginKcal { return true }

        return allowStrainOnlyFill && currentStrain == nil && scored.strain != nil
    }
}
