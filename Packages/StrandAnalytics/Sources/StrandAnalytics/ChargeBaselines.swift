import Foundation
import WhoopStore

public enum ChargeBaselines {

    public static let windowDays: Int = 90

    public static let earlySpreadHalfLife: Double = 3.0

    public static func cfg(_ base: MetricCfg) -> MetricCfg {
        MetricCfg(minVal: base.minVal, maxVal: base.maxVal, floorSpread: base.floorSpread,
                  halfLifeB: base.halfLifeB, halfLifeS: base.halfLifeS, earlyHalfLifeS: earlySpreadHalfLife)
    }

    public static var hrvCfg: MetricCfg { cfg(Baselines.hrvCfg) }
    public static var restingHRCfg: MetricCfg { cfg(Baselines.restingHRCfg) }
    public static var respCfg: MetricCfg { cfg(Baselines.respCfg) }
    public static var skinTempCfg: MetricCfg { cfg(Baselines.metricCfg["skin_temp"]!) }

    public static func anchorDay(forScoredDay day: String) -> String? {
        dayKey(day, plus: -1)
    }

    public static func dayKey(_ day: String, plus: Int) -> String? {
        guard let e = Baselines.isoEpochDay(day) else { return nil }
        let z = e + plus + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    public struct History: Equatable, Sendable {

        public let dayKeys: [String]

        public let values: [Double?]

        public let seededByImport: Bool

        public let ownValidNights: Int

        public let importedNights: Int

        public init(dayKeys: [String], values: [Double?], seededByImport: Bool,
                    ownValidNights: Int, importedNights: Int) {
            self.dayKeys = dayKeys
            self.values = values
            self.seededByImport = seededByImport
            self.ownValidNights = ownValidNights
            self.importedNights = importedNights
        }
    }

    public static func history(imported: [(day: String, value: Double?)],
                               own: [(day: String, value: Double?)],
                               anchorDay: String,
                               cfg: MetricCfg,
                               baselineEpoch: Double,
                               windowDays: Int = ChargeBaselines.windowDays,
                               handoffNights: Int = Baselines.minNightsTrust) -> History {
        let empty = History(dayKeys: [], values: [], seededByImport: false, ownValidNights: 0, importedNights: 0)
        guard windowDays > 0, let anchor = Baselines.isoEpochDay(anchorDay) else { return empty }
        let inWindow: (String) -> Bool = { day in
            guard let d = Baselines.isoEpochDay(day) else { return false }
            return d <= anchor && anchor - d < windowDays
        }

        var ownByDay: [String: Double?] = [:]
        for night in own where inWindow(night.day) { ownByDay[night.day] = night.value }
        let ownKeys = ownByDay.keys.sorted()
        let ownValues = ownKeys.map { ownByDay[$0]! }
        let ownValid = Baselines.foldHistory(ownValues, dayKeys: ownKeys, cfg: cfg,
                                             baselineEpoch: baselineEpoch).nValid

        var importedByDay: [String: Double?] = [:]
        for night in imported where inWindow(night.day) { importedByDay[night.day] = night.value }

        if ownValid >= handoffNights || importedByDay.isEmpty {
            return History(dayKeys: ownKeys, values: ownValues, seededByImport: false,
                           ownValidNights: ownValid, importedNights: 0)
        }

        var merged = importedByDay
        for (day, value) in ownByDay {
            if let existing = merged[day], existing != nil { continue }
            merged[day] = value
        }
        let keys = merged.keys.sorted()
        return History(dayKeys: keys, values: keys.map { merged[$0]! }, seededByImport: true,
                       ownValidNights: ownValid, importedNights: importedByDay.count)
    }

    public struct Resolved: Equatable, Sendable {
        public let hrvHistory: History
        public let restingHRHistory: History
        public let respHistory: History
        public let hrv: BaselineState
        public let restingHR: BaselineState
        public let resp: BaselineState

        public init(hrvHistory: History, restingHRHistory: History, respHistory: History,
                    hrv: BaselineState, restingHR: BaselineState, resp: BaselineState) {
            self.hrvHistory = hrvHistory
            self.restingHRHistory = restingHRHistory
            self.respHistory = respHistory
            self.hrv = hrv
            self.restingHR = restingHR
            self.resp = resp
        }
    }

    public static func resolve(imported: [DailyMetric], own: [DailyMetric], scoredDay: String,
                               hrvEpoch: Double, recoveryEpoch: Double) -> Resolved {
        let hrvCfg = Self.hrvCfg, rhrCfg = Self.restingHRCfg, respCfg = Self.respCfg

        let anchorDay = anchorDay(forScoredDay: scoredDay) ?? ""
        let hrvHistory = history(imported: imported.map { (day: $0.day, value: $0.avgHrv) },
                                 own: own.map { (day: $0.day, value: $0.avgHrv) },
                                 anchorDay: anchorDay, cfg: hrvCfg, baselineEpoch: hrvEpoch)
        let rhrHistory = history(imported: imported.map { (day: $0.day, value: $0.restingHr.map(Double.init)) },
                                 own: own.map { (day: $0.day, value: $0.restingHr.map(Double.init)) },
                                 anchorDay: anchorDay, cfg: rhrCfg, baselineEpoch: recoveryEpoch)
        let respHistory = history(imported: imported.map { (day: $0.day, value: $0.respRateBpm) },
                                  own: own.map { (day: $0.day, value: $0.respRateBpm) },
                                  anchorDay: anchorDay, cfg: respCfg, baselineEpoch: recoveryEpoch)
        return Resolved(
            hrvHistory: hrvHistory, restingHRHistory: rhrHistory, respHistory: respHistory,
            hrv: Baselines.foldHistory(hrvHistory.values, dayKeys: hrvHistory.dayKeys, cfg: hrvCfg,
                                       baselineEpoch: hrvEpoch),
            restingHR: Baselines.foldHistory(rhrHistory.values, dayKeys: rhrHistory.dayKeys, cfg: rhrCfg,
                                             baselineEpoch: recoveryEpoch),
            resp: Baselines.foldHistory(respHistory.values, dayKeys: respHistory.dayKeys, cfg: respCfg,
                                        baselineEpoch: recoveryEpoch))
    }

    public static func logLine(anchorDay: String, hrv: History, restingHR: History, resp: History,
                               skin: History, windowDays: Int = ChargeBaselines.windowDays) -> String {
        let part: (History) -> String = { h in
            h.seededByImport ? "seed/\(h.ownValidNights)+\(h.importedNights)" : "own/\(h.ownValidNights)"
        }
        return "charge baseline anchor=\(anchorDay) window=\(windowDays)d hrv=\(part(hrv)) " +
            "rhr=\(part(restingHR)) resp=\(part(resp)) skin=\(part(skin))"
    }
}
