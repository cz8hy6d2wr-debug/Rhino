import Foundation

public enum WatchRecovery {

    public struct Result: Equatable, Sendable {

        public let recovery: Double?

        public let confidence: ScoreConfidence

        public init(recovery: Double?, confidence: ScoreConfidence) {
            self.recovery = recovery
            self.confidence = confidence
        }
    }

    public static let minBaselineNights = 7

    public static func compute(todaySDNN: Double?, todayRHR: Int?,
                               sdnnHistory: [Double], rhrHistory: [Double],
                               todayResp: Double? = nil, respHistory: [Double] = [],
                               sleepPerf: Double? = nil, skinTempDev: Double? = nil) -> Result {

        let hrvBase = Baselines.foldHistory(sdnnHistory.map { Optional($0) }, cfg: Baselines.hrvCfg)
        let rhrBase = Baselines.foldHistory(rhrHistory.map { Optional($0) }, cfg: Baselines.restingHRCfg)
        let respBase = Baselines.foldHistory(respHistory.map { Optional($0) }, cfg: Baselines.respCfg)

        let conf = ScoreConfidence.charge(recovery: todaySDNN, hrvBaseline: hrvBase)

        guard let sdnn = todaySDNN,
              hrvBase.usable,
              hrvBase.nValid >= minBaselineNights else {
            return Result(recovery: nil, confidence: .calibrating)
        }

        let recovery = RecoveryScorer.recovery(
            hrv: sdnn,
            rhr: todayRHR.map(Double.init) ?? rhrBase.baseline,
            resp: todayResp,
            hrvBaseline: hrvBase,
            rhrBaseline: (todayRHR != nil && rhrBase.usable) ? rhrBase : nil,
            respBaseline: (todayResp != nil && respBase.usable) ? respBase : nil,
            sleepPerf: sleepPerf,
            skinTempDev: skinTempDev
        )

        guard let recovery else {
            return Result(recovery: nil, confidence: .calibrating)
        }
        return Result(recovery: recovery, confidence: conf)
    }
}
