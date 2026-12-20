import Foundation

public struct SleepDebtNight: Equatable, Sendable {

    public let day: String

    public let sleptMin: Double

    public let deltaMin: Double

    public init(day: String, sleptMin: Double, deltaMin: Double) {
        self.day = day; self.sleptMin = sleptMin; self.deltaMin = deltaMin
    }
}

public struct SleepDebtLedger: Equatable, Sendable {

    public let balanceMin: Double

    public let nights: [SleepDebtNight]

    public let needMin: Double

    public init(balanceMin: Double, nights: [SleepDebtNight], needMin: Double) {
        self.balanceMin = balanceMin; self.nights = nights; self.needMin = needMin
    }

    public var nightCount: Int { nights.count }

    public var isDebt: Bool { balanceMin < 0 }

    public var magnitudeMin: Double { abs(balanceMin) }
}

public enum SleepDebt {

    public static let defaultWindowNights: Int = 14

    public static let debtCarryFactor: Double = 0.55

    public static let minimumDebtMin: Double = 10.0

    public static let onTargetBandMin: Double = minimumDebtMin

    public static func creditedSleepMin(mainSleepMin: Double?, napSleepMin: Double = 0) -> Double? {
        guard let mainSleepMin, mainSleepMin > 0 else { return nil }
        return mainSleepMin + max(napSleepMin, 0)
    }

    public static func debtSeries(
        series: [(day: String, totalSleepMin: Double?)],
        needHours: Double = AnalyticsEngine.Rest.defaultNeedHours,
        importedDebtMin: [String: Double] = [:],
        adjustMinByDay: [String: Double] = [:],
        window: Int = defaultWindowNights
    ) -> [(day: String, value: Double)] {
        let cap = max(window, 1)
        var usableHistory: [(day: String, totalSleepMin: Double?)] = []
        usableHistory.reserveCapacity(cap)
        var result: [(day: String, value: Double)] = []
        result.reserveCapacity(series.count)

        for row in series {
            let sleptMin = row.totalSleepMin.flatMap { $0 > 0 ? $0 : nil }
            if let sleptMin {
                usableHistory.append((row.day, sleptMin))
                if usableHistory.count > cap { usableHistory.removeFirst() }
            }

            if let imported = importedDebtMin[row.day] {
                result.append((row.day, imported))
            } else if sleptMin != nil {
                let debt = ledger(series: usableHistory, needHours: needHours,
                                  adjustMinByDay: adjustMinByDay, window: cap).magnitudeMin
                result.append((row.day, debt))
            }
        }
        return result
    }

    public static func ledger(series: [(day: String, totalSleepMin: Double?)],
                              needHours: Double = AnalyticsEngine.Rest.defaultNeedHours,
                              adjustMinByDay: [String: Double] = [:],
                              window: Int = defaultWindowNights) -> SleepDebtLedger {
        let needMin = max(needHours, 0.0) * 60.0
        let cap = max(window, 1)

        let usable = series.filter { ($0.totalSleepMin ?? 0) > 0 }
        let windowed = usable.suffix(cap)

        var nights: [SleepDebtNight] = []
        nights.reserveCapacity(windowed.count)
        var debt = 0.0
        for row in windowed {
            let slept = row.totalSleepMin ?? 0
            let delta = slept - needMin
            let calculatedDebt = debtCarryFactor * max(0, needMin + (adjustMinByDay[row.day] ?? 0) + debt - slept)
            debt = calculatedDebt < minimumDebtMin ? 0 : calculatedDebt
            nights.append(SleepDebtNight(day: row.day, sleptMin: slept, deltaMin: delta))
        }
        return SleepDebtLedger(balanceMin: round1(-debt), nights: nights, needMin: needMin)
    }

    static func round1(_ v: Double) -> Double { (v * 10.0).rounded() / 10.0 }
}
