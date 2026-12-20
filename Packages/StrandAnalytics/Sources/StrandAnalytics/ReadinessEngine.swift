import Foundation
import WhoopStore

public enum ReadinessEngine {

    public enum Level: String, Sendable, Equatable {
        case primed
        case balanced
        case strained
        case rundown
        case insufficient
    }

    public enum Flag: String, Sendable, Equatable {
        case good, neutral, watch, bad
    }

    public enum Evidence: Sendable, Equatable {
        case metric(value: Double, baseline: Double, unit: String, decimals: Int)
        case trainingLoad(acute: Double, chronic: Double)
        case monotony(Double)
    }

    public struct Signal: Sendable, Equatable {
        public let key: String
        public let label: String
        public let evidence: String?
        public let evidenceData: Evidence?
        public let detail: String
        public let flag: Flag
        public init(key: String, label: String, evidence: String? = nil,
                    evidenceData: Evidence? = nil, detail: String, flag: Flag) {
            self.key = key; self.label = label; self.evidence = evidence
            self.evidenceData = evidenceData; self.detail = detail; self.flag = flag
        }
    }

    public struct Readiness: Sendable, Equatable {
        public let level: Level
        public let headline: String
        public let summary: String
        public let signals: [Signal]

        public let acwr: Double?

        public let monotony: Double?

        public let confidence: ScoreConfidence
        public init(level: Level, headline: String, summary: String,
                    signals: [Signal], acwr: Double?, monotony: Double?,
                    confidence: ScoreConfidence = .calibrating) {
            self.level = level; self.headline = headline; self.summary = summary
            self.signals = signals; self.acwr = acwr; self.monotony = monotony
            self.confidence = confidence
        }
    }

    private static let baselineWindow = 30
    private static let minBaseline    = 7

    public static let acuteWindow    = 7
    public static let chronicWindow  = 28
    public static let minChronic     = 14

    private static let monotonyMinLoadRatio = 0.8

    private static let monotonyMinWeekLoad = 100.0 * 6.0 / 21.0

    public static func evaluate(days: [DailyMetric], today: String? = nil) -> Readiness {

        let key = ReadinessKey(today: today, rows: Self.rowsFingerprint(days))
        return evaluateCache.value(key) { evaluateUncached(days: days, today: today) }
    }

    private struct ReadinessKey: Hashable { let today: String?; let rows: StreamFingerprint }
    private static let evaluateCache = AnalyticsMemoCache<ReadinessKey, Readiness>(capacity: 16)

    private static func rowsFingerprint(_ days: [DailyMetric]) -> StreamFingerprint {
        var sum: UInt64 = 1469598103934665603
        var minDayHash = 0, maxDayHash = 0
        for (i, d) in days.enumerated() {

            var h: UInt64 = UInt64(bitPattern: Int64(d.day.hashValue))
            h = (h &* 1099511628211) ^ (d.avgHrv ?? -1).bitPattern
            h = (h &* 1099511628211) ^ (d.restingHr.map { UInt64(bitPattern: Int64($0)) } ?? .max)
            h = (h &* 1099511628211) ^ (d.respRateBpm ?? -1).bitPattern
            h = (h &* 1099511628211) ^ (d.strain ?? -1).bitPattern

            h = (h &* 1099511628211)
            h ^= h >> 29; h = h &* 0xBF58476D1CE4E5B9; h ^= h >> 32

            sum = sum &+ h
            let dh = d.day.hashValue
            if i == 0 { minDayHash = dh; maxDayHash = dh } else { minDayHash = min(minDayHash, dh); maxDayHash = max(maxDayHash, dh) }
        }
        return StreamFingerprint(count: days.count, firstTs: minDayHash, lastTs: maxDayHash, checksum: sum)
    }

    private static func evaluateUncached(days: [DailyMetric], today: String?) -> Readiness {
        let sorted = days.sorted { $0.day < $1.day }

        let latestRow: DailyMetric?
        if let today { latestRow = sorted.first { $0.day == today } } else { latestRow = sorted.last }
        guard let latest = latestRow else {
            return Readiness(level: .insufficient,
                             headline: "Readiness",
                             summary: "Wear the strap for a few nights and your readiness read will appear here.",
                             signals: [], acwr: nil, monotony: nil)
        }
        let history = sorted.filter { $0.day < latest.day }

        var signals: [Signal] = []

        let hrvSignal = zSignal(
            value: latest.avgHrv,
            baseline: history.suffix(baselineWindow).compactMap { $0.avgHrv },
            key: "hrv", label: "HRV",
            unit: "ms",
            decimals: 0,
            higherIsBetter: true,
            logDomain: true,
            cfg: Baselines.readinessHRVLnCfg,
            goodText: "above your baseline - well recovered",
            neutralText: "in your normal range",
            watchText: "a touch below baseline",
            badText: "suppressed - a sign of autonomic fatigue")
        if let s = hrvSignal { signals.append(s) }

        let rhrSignal = zSignal(
            value: latest.restingHr.map(Double.init),
            baseline: history.suffix(baselineWindow).compactMap { $0.restingHr.map(Double.init) },
            key: "rhr", label: "Resting HR",
            unit: "bpm",
            decimals: 0,
            higherIsBetter: false,
            cfg: Baselines.restingHRCfg,
            goodText: "at or below baseline",
            neutralText: "in your normal range",
            watchText: "running a little high",
            badText: "elevated - overtraining or illness can do this")
        if let s = rhrSignal { signals.append(s) }

        if let rr = latest.respRateBpm, SleepStager.respPlausibleRangeBpm.contains(rr) {
            let base = history.suffix(baselineWindow).compactMap { $0.respRateBpm }
            if base.count >= minBaseline, let m = mean(base),
               SleepStager.respPlausibleRangeBpm.contains(m), let sd = sampleSD(base), sd > 0 {
                let z = (rr - m) / sd
                if z >= 2.0 {
                    signals.append(Signal(key: "respRate", label: "Respiratory rate",
                        evidence: evidence(value: rr, baseline: m, unit: "rpm", decimals: 1),
                        evidenceData: .metric(value: rr, baseline: m, unit: "rpm", decimals: 1),
                        detail: "up vs baseline - sometimes an early sign of getting sick", flag: .bad))
                } else if z >= 1.5 {
                    signals.append(Signal(key: "respRate", label: "Respiratory rate",
                        evidence: evidence(value: rr, baseline: m, unit: "rpm", decimals: 1),
                        evidenceData: .metric(value: rr, baseline: m, unit: "rpm", decimals: 1),
                        detail: "slightly raised vs baseline", flag: .watch))
                }
            }
        }

        let strainSeries = sorted.compactMap { $0.strain }
        var acwr: Double? = nil
        var monotony: Double? = nil
        if strainSeries.count >= minChronic {
            let acute = mean(Array(strainSeries.suffix(acuteWindow)))!
            let chronic = mean(Array(strainSeries.suffix(chronicWindow)))!
            if chronic > 0 {
                let ratio = acute / chronic
                acwr = ratio
                signals.append(acwrSignal(ratio, acute: acute, chronic: chronic))
            }

            let week = Array(strainSeries.suffix(acuteWindow))
            if week.count >= 4, let sd = sampleSD(week), sd > 0, let m = mean(week) {
                let mono = m / sd
                monotony = mono
                let weekCarriedLoad = m >= chronic * monotonyMinLoadRatio && m >= monotonyMinWeekLoad
                if mono >= 2.0, weekCarriedLoad {
                    signals.append(Signal(key: "monotony", label: "Training variety",
                        evidence: "monotony \(String(format: "%.1f", mono))",
                        evidenceData: .monotony(mono),
                        detail: "low - similar strain every day raises strain/illness risk", flag: .watch))
                }
            }
        }

        let (level, headline, summary) = synthesize(signals: signals,
                                                    hasHistory: !history.isEmpty || acwr != nil)

        let hrvBaselineNights = history.suffix(baselineWindow).compactMap { $0.avgHrv }.count
        let confidence = ScoreConfidence.readiness(hasRead: level != .insufficient,
                                                   baselineNights: hrvBaselineNights,
                                                   fullWindow: baselineWindow)
        return Readiness(level: level, headline: headline, summary: summary,
                         signals: signals, acwr: acwr, monotony: monotony,
                         confidence: confidence)
    }

    private static func zSignal(value: Double?, baseline: [Double],
                                key: String, label: String, unit: String, decimals: Int,
                                higherIsBetter: Bool, logDomain: Bool = false,
                                cfg: MetricCfg,
                                goodText: String, neutralText: String,
                                watchText: String, badText: String) -> Signal? {
        guard let v = value, baseline.count >= minBaseline else { return nil }

        let tv = logDomain ? log(max(v, 1.0)) : v
        let tb = logDomain ? baseline.map { log(max($0, 1.0)) } : baseline

        let state = Baselines.foldHistory(tb.map { Optional($0) }, cfg: cfg, rejectHardOutliers: false)
        guard state.usable else { return nil }
        let sigma = max(1.253 * state.spread, 1e-9)
        guard sigma > 0 else { return nil }
        let m = state.baseline

        let z = (higherIsBetter ? (tv - m) : (m - tv)) / sigma
        let flag: Flag
        let text: String
        switch z {
        case 0.5...:        flag = .good;    text = goodText
        case -0.5..<0.5:    flag = .neutral; text = neutralText
        case -1.0 ..< -0.5: flag = .watch;   text = watchText
        default:            flag = .bad;     text = badText
        }
        return Signal(key: key, label: label,
                      evidence: evidence(value: v, baseline: logDomain ? exp(m) : m,
                                         unit: unit, decimals: decimals),
                      evidenceData: .metric(value: v, baseline: logDomain ? exp(m) : m,
                                            unit: unit, decimals: decimals),
                      detail: text, flag: flag)
    }

    public enum LoadBand: String, Sendable, CaseIterable {

        case rampingDown

        case steady

        case buildingFast

        case spiking

        public static func of(ratio: Double) -> LoadBand {
            switch ratio {
            case ..<0.8:    return .rampingDown
            case 0.8..<1.3: return .steady
            case 1.3..<1.5: return .buildingFast
            default:        return .spiking
            }
        }
    }

    private static func acwrSignal(_ ratio: Double, acute: Double, chronic: Double) -> Signal {
        let pct = String(format: "%.2f", ratio)
        let evidence = "7d \(String(format: "%.1f", acute)) / 28d \(String(format: "%.1f", chronic))"
        switch ratio {
        case ..<0.8:

            return Signal(key: "acwr", label: "Training load",
                evidence: evidence,
                evidenceData: .trainingLoad(acute: acute, chronic: chronic),
                detail: "ramping down (acute:chronic \(pct)) - room to build", flag: .neutral)
        case 0.8..<1.3:
            return Signal(key: "acwr", label: "Training load",
                evidence: evidence,
                evidenceData: .trainingLoad(acute: acute, chronic: chronic),
                detail: "in the sweet spot (acute:chronic \(pct))", flag: .good)
        case 1.3..<1.5:
            return Signal(key: "acwr", label: "Training load",
                evidence: evidence,
                evidenceData: .trainingLoad(acute: acute, chronic: chronic),
                detail: "building fast (acute:chronic \(pct)) - watch fatigue", flag: .watch)
        default:
            return Signal(key: "acwr", label: "Training load",
                evidence: evidence,
                evidenceData: .trainingLoad(acute: acute, chronic: chronic),
                detail: "spiking (acute:chronic \(pct)) - higher injury risk", flag: .bad)
        }
    }

    private static func evidence(value: Double, baseline: Double, unit: String, decimals: Int) -> String {
        "\(format(value, decimals: decimals)) vs \(format(baseline, decimals: decimals)) \(unit)"
    }

    private static func format(_ value: Double, decimals: Int) -> String {
        decimals == 0
            ? String(Int(value.rounded()))
            : String(format: "%.\(decimals)f", value)
    }

    private static func synthesize(signals: [Signal], hasHistory: Bool) -> (Level, String, String) {
        guard hasHistory, !signals.isEmpty else {
            return (.insufficient, "Readiness",
                    "A few more nights of data and your readiness read will sharpen.")
        }
        let bad = signals.filter { $0.flag == .bad }
        let watch = signals.filter { $0.flag == .watch }
        let good = signals.filter { $0.flag == .good }
        let recoveryDown = signals.contains { ["hrv", "rhr", "respRate"].contains($0.key) && ($0.flag == .bad) }
        let loadHigh = signals.contains { $0.key == "acwr" && $0.flag == .bad }

        if bad.count >= 2 || (recoveryDown && loadHigh) {
            return (.rundown, "Run down",
                    "Several signals are down at once. Treat today as recovery - easy movement, real sleep tonight.")
        }
        if recoveryDown || loadHigh || bad.count >= 1 {
            return (.strained, "Strained",
                    "One of your signals is flagging. You can train, but keep it controlled and bank the recovery.")
        }
        if good.count >= 2 && watch.isEmpty {
            return (.primed, "Primed",
                    "Your signals are aligned and your load is supported. A harder session is well backed today.")
        }
        return (.balanced, "Balanced",
                "Nothing's flagging. Train to feel - your body's holding steady.")
    }

    static func mean(_ xs: [Double]) -> Double? {
        xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count)
    }

    static func sampleSD(_ xs: [Double]) -> Double? {
        guard xs.count >= 2, let m = mean(xs) else { return nil }
        let ss = xs.reduce(0) { $0 + ($1 - m) * ($1 - m) }
        return (ss / Double(xs.count - 1)).squareRoot()
    }
}
