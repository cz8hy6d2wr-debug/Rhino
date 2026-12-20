import Foundation

public struct MetricCfg: Equatable, Sendable {
    public let minVal: Double
    public let maxVal: Double
    public let floorSpread: Double
    public let halfLifeB: Double
    public let halfLifeS: Double

    public let earlyHalfLifeS: Double?

    public init(minVal: Double, maxVal: Double, floorSpread: Double,
                halfLifeB: Double, halfLifeS: Double, earlyHalfLifeS: Double? = nil) {
        self.minVal = minVal
        self.maxVal = maxVal
        self.floorSpread = floorSpread
        self.halfLifeB = halfLifeB
        self.halfLifeS = halfLifeS
        self.earlyHalfLifeS = earlyHalfLifeS
    }
}

public enum BaselineStatus: String, Equatable, Sendable {
    case calibrating
    case provisional
    case trusted
    case stale
}

public struct BaselineState: Equatable, Sendable {

    public let baseline: Double

    public let spread: Double

    public let nValid: Int

    public let nightsSinceUpdate: Int

    public let status: BaselineStatus

    public init(baseline: Double, spread: Double, nValid: Int,
                nightsSinceUpdate: Int, status: BaselineStatus) {
        self.baseline = baseline
        self.spread = spread
        self.nValid = nValid
        self.nightsSinceUpdate = nightsSinceUpdate
        self.status = status
    }

    public var trusted: Bool { status == .trusted }

    public var usable: Bool { status == .provisional || status == .trusted }
}

public struct Deviation: Equatable, Sendable {

    public let z: Double

    public let delta: Double

    public let ratio: Double

    public let inNormalRange: Bool

    public init(z: Double, delta: Double, ratio: Double, inNormalRange: Bool) {
        self.z = z; self.delta = delta; self.ratio = ratio
        self.inNormalRange = inNormalRange
    }
}

public enum Baselines {

    public static let winsorK: Double = 3.0

    public static let hardOutlierK: Double = 5.0

    public static let minNightsSeed: Int = 4

    public static let minNightsTrust: Int = 14

    public static let staleDays: Int = 14

    public static let vitalCarryDays: Int = 7

    public static func freshestCarried<T>(_ points: [(day: String, value: T)],
                                          todayKey: String,
                                          carryDays: Int = vitalCarryDays) -> (day: String, value: T)? {
        guard let newest = points.last else { return nil }
        return newest.day >= cutoffKey(todayKey: todayKey, carryDays: carryDays) ? newest : nil
    }

    public static func cutoffKey(todayKey: String, carryDays: Int = vitalCarryDays) -> String {
        guard let today = dayKeyFormatter.date(from: todayKey),
              let cutoff = utcCalendar.date(byAdding: .day, value: -carryDays, to: today)
        else { return todayKey }
        return dayKeyFormatter.string(from: cutoff)
    }

    private static let utcCalendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    public static let earlyAdaptNights: Int = 8

    public static let earlyHalfLifeB: Double = 3.0

    public static let earlySpreadInflate: Double = 2.5

    public static let hrvBaselineEpochKey: String = "noop.hrvBaselineEpoch"

    public static let recoveryBaselineEpochKey: String = "noop.recoveryBaselineEpoch"

    public static let skinTempDeviationCfg = MetricCfg(minVal: -5.0, maxVal: 5.0, floorSpread: 0.3,
                                                       halfLifeB: 14.0, halfLifeS: 21.0)

    public static let metricCfg: [String: MetricCfg] = [
        "hrv": MetricCfg(minVal: 5.0, maxVal: 250.0, floorSpread: 5.0,
                         halfLifeB: 14.0, halfLifeS: 21.0),
        "resting_hr": MetricCfg(minVal: 30.0, maxVal: 120.0, floorSpread: 2.0,
                                halfLifeB: 14.0, halfLifeS: 21.0),
        "resp": MetricCfg(minVal: 4.0, maxVal: 40.0, floorSpread: 0.5,
                          halfLifeB: 14.0, halfLifeS: 21.0),
        "skin_temp": MetricCfg(minVal: 20.0, maxVal: 42.0, floorSpread: 0.3,
                               halfLifeB: 14.0, halfLifeS: 21.0),
        "strain": MetricCfg(minVal: 0.0, maxVal: 100.0, floorSpread: 5.0,
                            halfLifeB: 14.0, halfLifeS: 21.0),

        "readiness_hrv_ln": MetricCfg(minVal: 2.079, maxVal: 5.521, floorSpread: 0.08,
                                      halfLifeB: 14.0, halfLifeS: 21.0),

        "daytime_hr": MetricCfg(minVal: 35.0, maxVal: 160.0, floorSpread: 3.0,
                                halfLifeB: 14.0, halfLifeS: 21.0),
        "daytime_rmssd": MetricCfg(minVal: 5.0, maxVal: 250.0, floorSpread: 7.0,
                                   halfLifeB: 14.0, halfLifeS: 21.0),
    ]

    public static var hrvCfg: MetricCfg { metricCfg["hrv"]! }
    public static var restingHRCfg: MetricCfg { metricCfg["resting_hr"]! }
    public static var respCfg: MetricCfg { metricCfg["resp"]! }

    public static var readinessHRVLnCfg: MetricCfg { metricCfg["readiness_hrv_ln"]! }

    public static var strainCfg: MetricCfg { metricCfg["strain"]! }

    public static var daytimeHRCfg: MetricCfg { metricCfg["daytime_hr"]! }

    public static var daytimeRMSSDCfg: MetricCfg { metricCfg["daytime_rmssd"]! }

    static func lambda(halfLife: Double) -> Double {
        1.0 - pow(0.5, 1.0 / halfLife)
    }

    static func computeStatus(nValid: Int, nightsSinceUpdate: Int) -> BaselineStatus {
        if nightsSinceUpdate > staleDays && nValid >= minNightsSeed { return .stale }
        if nValid < minNightsSeed { return .calibrating }
        if nValid < minNightsTrust { return .provisional }
        return .trusted
    }

    public static func recentHrvCoverage(dayKeys: [String], nightlyHrv: [Double?], today: String,
                                         window: Int = staleDays) -> (observed: Int, missing: Int) {
        guard let t = isoEpochDay(today) else { return (0, 0) }
        var observed = 0, missing = 0
        for i in 0..<Swift.min(dayKeys.count, nightlyHrv.count) {
            guard let d = isoEpochDay(dayKeys[i]), t - d >= 0, t - d < window else { continue }
            observed += 1
            if nightlyHrv[i] == nil { missing += 1 }
        }
        return (observed, missing)
    }

    public static func nightsSinceNewestValidNight(dayKeys: [String], nightlyHrv: [Double?], today: String) -> Int? {
        var newest: String? = nil
        for i in 0..<Swift.min(dayKeys.count, nightlyHrv.count) where nightlyHrv[i] != nil {
            let k = dayKeys[i]
            if newest == nil || k > newest! { newest = k }
        }
        guard let n = newest, let a = isoEpochDay(n), let b = isoEpochDay(today) else { return nil }
        let d = b - a
        return d >= 0 ? d : nil
    }

    static func isoEpochDay(_ iso: String) -> Int? {
        let p = iso.split(separator: "-")
        guard p.count == 3, let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]), m >= 1, m <= 12 else { return nil }
        let yy = m <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    public static func update(_ state: BaselineState?, value: Double?, cfg: MetricCfg,
                              rejectHardOutliers: Bool = true) -> BaselineState {
        let lb = lambda(halfLife: cfg.halfLifeB)
        let ls = lambda(halfLife: cfg.halfLifeS)

        guard let state = state else {
            if let v = value, cfg.minVal <= v && v <= cfg.maxVal {
                return BaselineState(baseline: v, spread: cfg.floorSpread, nValid: 1,
                                     nightsSinceUpdate: 0, status: .calibrating)
            }
            let seed = (cfg.minVal + cfg.maxVal) / 2.0
            return BaselineState(baseline: seed, spread: cfg.floorSpread, nValid: 0,
                                 nightsSinceUpdate: 1, status: .calibrating)
        }

        guard let value = value else {
            let m = state.nightsSinceUpdate + 1
            return BaselineState(baseline: state.baseline, spread: state.spread,
                                 nValid: state.nValid, nightsSinceUpdate: m,
                                 status: computeStatus(nValid: state.nValid, nightsSinceUpdate: m))
        }

        if !(cfg.minVal <= value && value <= cfg.maxVal) {
            let m = state.nightsSinceUpdate + 1
            return BaselineState(baseline: state.baseline, spread: state.spread,
                                 nValid: state.nValid, nightsSinceUpdate: m,
                                 status: computeStatus(nValid: state.nValid, nightsSinceUpdate: m))
        }

        let isYoung = state.nValid < earlyAdaptNights

        if rejectHardOutliers && state.nValid >= minNightsSeed && !isYoung {
            let dev = abs(value - state.baseline)
            if dev > hardOutlierK * state.spread {
                return BaselineState(baseline: state.baseline, spread: state.spread,
                                     nValid: state.nValid, nightsSinceUpdate: 0,
                                     status: computeStatus(nValid: state.nValid, nightsSinceUpdate: 0))
            }
        }

        if state.nValid == 0 {
            return BaselineState(baseline: value, spread: cfg.floorSpread, nValid: 1,
                                 nightsSinceUpdate: 0, status: .calibrating)
        }

        let effSpread = isYoung ? state.spread * earlySpreadInflate : state.spread
        let effLb = isYoung ? lambda(halfLife: earlyHalfLifeB) : lb
        let lo = state.baseline - winsorK * effSpread
        let hi = state.baseline + winsorK * effSpread
        let clamped = max(lo, min(hi, value))
        let newBaseline = effLb * clamped + (1.0 - effLb) * state.baseline

        let effLs = isYoung ? (cfg.earlyHalfLifeS.map { lambda(halfLife: $0) } ?? ls) : ls
        let absDev = abs(value - newBaseline)
        let newSpread = max(cfg.floorSpread, effLs * absDev + (1.0 - effLs) * state.spread)
        let newN = state.nValid + 1

        return BaselineState(baseline: newBaseline, spread: newSpread, nValid: newN,
                             nightsSinceUpdate: 0,
                             status: computeStatus(nValid: newN, nightsSinceUpdate: 0))
    }

    public static func foldHistory(_ values: [Double?], cfg: MetricCfg,
                                   rejectHardOutliers: Bool = true) -> BaselineState {
        var state: BaselineState? = nil
        for v in values { state = update(state, value: v, cfg: cfg, rejectHardOutliers: rejectHardOutliers) }
        if let s = state { return s }
        let seed = (cfg.minVal + cfg.maxVal) / 2.0
        return BaselineState(baseline: seed, spread: cfg.floorSpread, nValid: 0,
                             nightsSinceUpdate: 0, status: .calibrating)
    }

    public static func hrvBaselineEpoch(_ defaults: UserDefaults = .standard) -> Double {
        defaults.double(forKey: hrvBaselineEpochKey)
    }

    public static func recoveryBaselineEpoch(_ defaults: UserDefaults = .standard) -> Double {
        defaults.double(forKey: recoveryBaselineEpochKey)
    }

    public static func recalibrateRecoveryBaselines(now: Double = Date().timeIntervalSince1970,
                                                    defaults: UserDefaults = .standard) {
        defaults.set(now, forKey: hrvBaselineEpochKey)
        defaults.set(now, forKey: recoveryBaselineEpochKey)
    }

    public static func epochDropDiagnostic(dayKeys: [String],
                                           baselineEpoch: Double? = nil) -> (dropped: Int, epochDay: String?) {
        let epoch = baselineEpoch ?? hrvBaselineEpoch()
        guard epoch > 0 else { return (0, nil) }
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyy-MM-dd"
        let dropped = dayKeys.reduce(into: 0) { acc, key in
            if let d = fmt.date(from: key), d.timeIntervalSince1970 < epoch { acc += 1 }
        }
        return (dropped, fmt.string(from: Date(timeIntervalSince1970: epoch)))
    }

    public static func foldHistory(_ values: [Double?], dayKeys: [String], cfg: MetricCfg,
                                   baselineEpoch: Double? = nil) -> BaselineState {
        let epoch = baselineEpoch ?? hrvBaselineEpoch()
        guard epoch > 0 else { return foldHistory(values, cfg: cfg) }

        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyy-MM-dd"

        var state: BaselineState? = nil
        for (i, v) in values.enumerated() {

            if i < dayKeys.count, let d = fmt.date(from: dayKeys[i]),
               d.timeIntervalSince1970 < epoch {
                continue
            }
            state = update(state, value: v, cfg: cfg)
        }
        if let s = state { return s }
        let seed = (cfg.minVal + cfg.maxVal) / 2.0
        return BaselineState(baseline: seed, spread: cfg.floorSpread, nValid: 0,
                             nightsSinceUpdate: 0, status: .calibrating)
    }

    public static func deviceEraEpoch(_ sourceDays: [(day: String, sourceId: String)]) -> Double {
        if sourceDays.isEmpty { return 0.0 }

        let sorted = sourceDays.sorted { $0.day != $1.day ? $0.day < $1.day : $0.sourceId < $1.sourceId }
        let currentBrand = brandBucket(sorted.last!.sourceId)

        if !sorted.contains(where: { brandBucket($0.sourceId) != currentBrand }) { return 0.0 }

        var eraStartDay = sorted.last!.day
        for entry in sorted.reversed() {
            if brandBucket(entry.sourceId) != currentBrand { break }
            eraStartDay = entry.day
        }
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.date(from: eraStartDay)?.timeIntervalSince1970 ?? 0.0
    }

    static func brandBucket(_ sourceId: String) -> String {

        if sourceId.hasPrefix("oura") { return "oura" }
        if sourceId.hasPrefix("fitbit") { return "fitbit" }
        if sourceId.hasPrefix("garmin") { return "garmin" }

        return "whoop"
    }

    public static func sigma(_ state: BaselineState) -> Double {
        max(1.253 * state.spread, 1e-9)
    }

    public static func roundedDelta2dp(_ value: Double, state: BaselineState) -> Double {
        (deviation(value, state: state).delta * 100.0).rounded() / 100.0
    }

    public static func deviation(_ value: Double, state: BaselineState) -> Deviation {
        let sig = sigma(state)
        let z = (value - state.baseline) / sig
        let delta = value - state.baseline
        let ratio = state.baseline != 0 ? (value / state.baseline - 1.0) : 0.0
        return Deviation(z: z, delta: delta, ratio: ratio, inNormalRange: abs(z) <= 1.0)
    }

    public static func rollingMeanSD(_ values: [Double?], cfg: MetricCfg, window: Int = 30) -> BaselineState {
        let valid = values.compactMap { v -> Double? in
            guard let v = v, cfg.minVal <= v && v <= cfg.maxVal else { return nil }
            return v
        }
        guard !valid.isEmpty else {
            let seed = (cfg.minVal + cfg.maxVal) / 2.0
            return BaselineState(baseline: seed, spread: cfg.floorSpread, nValid: 0,
                                 nightsSinceUpdate: 0, status: .calibrating)
        }
        let trailing = valid.suffix(window)
        let n = trailing.count
        let mean = trailing.reduce(0, +) / Double(n)

        let sd: Double
        if n >= 2 {
            var ss = 0.0
            for v in trailing { let d = v - mean; ss += d * d }
            sd = (ss / Double(n - 1)).squareRoot()
        } else {

            sd = cfg.floorSpread * 1.253
        }

        let sigmaFloored = max(cfg.floorSpread, sd)
        let spreadInternal = sigmaFloored / 1.253

        return BaselineState(baseline: mean, spread: spreadInternal, nValid: n,
                             nightsSinceUpdate: 0,
                             status: computeStatus(nValid: n, nightsSinceUpdate: 0))
    }
}
