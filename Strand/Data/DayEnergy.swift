import Foundation
import StrandAnalytics
import WhoopStore

enum DayEnergy {

    static let wornSecondsKey = "strap_worn_s"

    static let dayWornSecondsKey = "worn_day_s"

    struct Sources: Equatable, Sendable {

        var activeKcalDays: Set<String> = []

        var wornSecondsByDay: [String: Double] = [:]
    }

    static func inputs(_ row: DailyMetric, sources: Sources) -> EnergyEngine.DayInputs {
        if sources.activeKcalDays.contains(row.day) {
            return .init(day: row.day, appleActiveKcal: row.activeKcalEst, steps: row.steps)
        }
        return .init(day: row.day, strapTotalKcal: row.activeKcalEst,
                     strapCoverageSeconds: sources.wornSecondsByDay[row.day].map { Int($0.rounded()) },
                     steps: row.steps)
    }

    static func pastDay(_ row: DailyMetric, sources: Sources, profile: UserProfile) -> DailyEnergySummary {
        EnergyEngine.summarize(inputs(row, sources: sources), profile: profile)
    }

    static func activeKcal(_ row: DailyMetric, sources: Sources, profile: UserProfile) -> Double? {
        guard row.activeKcalEst != nil else { return nil }
        return pastDay(row, sources: sources, profile: profile).activeBurnedSoFar
    }

    static func totalKcal(_ row: DailyMetric, sources: Sources, profile: UserProfile) -> Double? {
        guard row.activeKcalEst != nil else { return nil }
        return pastDay(row, sources: sources, profile: profile).totalBurnedSoFar
    }
}

extension Repository {

    var energySources: DayEnergy.Sources {
        DayEnergy.Sources(activeKcalDays: activeKcalDays, wornSecondsByDay: strapWornSecondsByDay)
    }
}
