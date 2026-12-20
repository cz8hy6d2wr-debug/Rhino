import Foundation

public enum SleepNeed {

    public static let strainAddOnFloorEffort = 30.0

    public static let strainAddOnCapMinutes = 60.0

    public static let repaymentShare = 1.0

    public static let maxRepaymentMinutes = 120.0

    public static func nightAdjustments(strainByDay: [String: Double],
                                        napMinByDay: [String: Double] = [:]) -> [String: Double] {
        var out: [String: Double] = [:]
        for (day, strain) in strainByDay {
            guard let night = CorrelationEngine.shiftDay(day, by: 1) else { continue }
            out[night, default: 0] += strainAddOn(strain: strain)
        }
        for (day, nap) in napMinByDay where nap > 0 {
            guard let night = CorrelationEngine.shiftDay(day, by: 1) else { continue }
            out[night, default: 0] -= nap
        }
        return out.filter { $0.value != 0 }
    }

    public static func dayBefore(_ day: String) -> String? { CorrelationEngine.shiftDay(day, by: -1) }

    public static func nightNeedHours(series: [(day: String, totalSleepMin: Double?)],
                                      baseMinutes: Double,
                                      adjustMinByDay: [String: Double],
                                      baseMinutesByDay: [String: Double] = [:],
                                      window: Int = SleepDebt.defaultWindowNights) -> [String: Double] {
        let usable = series.filter { ($0.totalSleepMin ?? 0) > 0 }
        var out: [String: Double] = [:]
        out.reserveCapacity(usable.count)
        for (index, row) in usable.enumerated() {
            let base = baseMinutesByDay[row.day] ?? baseMinutes
            let carried = SleepDebt.ledger(series: Array(usable[max(0, index - window)..<index]),
                                           needHours: base / 60,
                                           adjustMinByDay: adjustMinByDay,
                                           window: window).magnitudeMin
            let minutes = base + (adjustMinByDay[row.day] ?? 0)
                + min(carried * repaymentShare, maxRepaymentMinutes)
            out[row.day] = max(minutes, 0) / 60
        }
        return out
    }

    public struct Tonight: Equatable, Sendable {

        public let baseMin: Double

        public let strainAddOnMin: Double

        public let repaymentMin: Double

        public let napCreditMin: Double

        public var totalMin: Double {
            max(0, baseMin + strainAddOnMin + repaymentMin - napCreditMin)
        }

        public init(baseMin: Double, strainAddOnMin: Double, repaymentMin: Double, napCreditMin: Double) {
            self.baseMin = baseMin
            self.strainAddOnMin = strainAddOnMin
            self.repaymentMin = repaymentMin
            self.napCreditMin = napCreditMin
        }
    }

    public static func strainAddOn(strain: Double?) -> Double {
        guard let strain else { return 0 }
        let clamped = min(max(strain, strainAddOnFloorEffort), 100.0)
        let share = (clamped - strainAddOnFloorEffort) / (100.0 - strainAddOnFloorEffort)
        return share * strainAddOnCapMinutes
    }

    public static func tonight(baseMinutes: Double,
                               strain: Double?,
                               ledgerDebtBalanceMin: Double?,
                               napMinutesNotInLedger: Double = 0) -> Tonight {
        let debt = ledgerDebtBalanceMin ?? 0
        let owed = debt < 0 ? -debt : 0
        let repayment = min(owed * repaymentShare, maxRepaymentMinutes)
        let nap = max(napMinutesNotInLedger, 0)
        return Tonight(baseMin: baseMinutes,
                       strainAddOnMin: strainAddOn(strain: strain),
                       repaymentMin: repayment,
                       napCreditMin: nap)
    }
}
