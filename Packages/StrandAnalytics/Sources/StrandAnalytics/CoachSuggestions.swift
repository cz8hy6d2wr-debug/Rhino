import Foundation
import WhoopStore

public enum CoachSuggestions {

    public static let fallback: [String] = [
        "How's my recovery trending this week?",
        "What should today's training look like?",
        "Analyse my sleep",
        "Why am I run down?",
    ]

    private static let stableGeneric = "Analyse my sleep"

    private static let chargeRedCutoff: Double = 34
    private static let chargeGreenCutoff: Double = 67

    private static let hrvDownRatio: Double = 0.85

    private static let poorSleepMin: Double = 360

    private static let highStrain: Double = 14

    private static let maxChips: Int = 4

    public static func suggestions(for today: DailyMetric?, recent: [DailyMetric]) -> [String] {
        guard let today else { return fallback }
        let charge = today.recovery
        let hrv = today.avgHrv
        let sleep = today.totalSleepMin
        let strain = today.strain

        guard charge != nil || hrv != nil || sleep != nil || strain != nil else { return fallback }

        var chips: [String] = []

        if let c = charge {
            if c < chargeRedCutoff {
                chips.append("Active recovery only today — what should I do?")
            } else if c < chargeGreenCutoff {
                chips.append("Quality over volume today — plan my session")
            } else {
                chips.append("Green light — how hard can I push today?")
            }
        }

        if let h = hrv {
            let baseline = hrvBaseline(recent, excluding: today.day)
            if let avg = baseline, avg > 0, h < hrvDownRatio * avg {
                chips.append("Why is my HRV trending down?")
            }
        }

        if let s = sleep, s < poorSleepMin {
            chips.append("I slept poorly — how do I recover today?")
        }

        if let st = strain, st >= StrainScorer.effortValue(fromWhoopStrain: highStrain) {
            chips.append("Have I done enough today, or push more?")
        }

        guard !chips.isEmpty else { return fallback }

        return Array(chips.prefix(maxChips - 1)) + [stableGeneric]
    }

    private static func hrvBaseline(_ recent: [DailyMetric], excluding day: String) -> Double? {
        let values = recent.suffix(30).filter { $0.day != day }.compactMap { $0.avgHrv }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
}
