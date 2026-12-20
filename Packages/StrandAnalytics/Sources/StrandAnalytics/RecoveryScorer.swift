import Foundation
import WhoopProtocol

public enum RecoveryScorer {

    public static let wHRV: Double = 0.55
    public static let wRHR: Double = 0.20
    public static let wResp: Double = 0.05
    public static let wSleep: Double = 0.15

    public static let wSkinTemp: Double = 0.05

    public static let skinTempScaleC: Double = 1.0

    public static let wRecoveryIndex: Double = 0.05

    public static let recoveryIndexScaleBpmPerHr: Double = 2.0

    public static let wActivityBalance: Double = 0.05

    public static let logisticK: Double = 1.6

    public static let logisticZ0: Double = -0.20

    public static let populationMean: Double = 58.0

    public static let bandRedMax: Double = 34.0
    public static let bandYellowMax: Double = 67.0

    public static let sleepPerfCenter: Double = 0.85

    public static let sleepPerfScale: Double = 0.12

    public static let satEnterZ: Double = 0.5

    public static let satFullZ: Double = 1.5

    public static let satMaxDampFraction: Double = 0.5

    struct ParasympatheticSaturation: Equatable, Sendable {

        let easedHrvZ: Double

        let active: Bool

        let dampFraction: Double
    }

    static func parasympatheticSaturation(hrvZ: Double, rhrZ: Double?) -> ParasympatheticSaturation {

        guard let rhrZ = rhrZ else {
            return ParasympatheticSaturation(easedHrvZ: hrvZ, active: false, dampFraction: 0)
        }

        let hrvLow = -hrvZ
        let rhrLow = rhrZ
        guard hrvLow >= satEnterZ, rhrLow >= satEnterZ else {
            return ParasympatheticSaturation(easedHrvZ: hrvZ, active: false, dampFraction: 0)
        }

        let couplingStrength = min(hrvLow, rhrLow)
        let s = max(0.0, min(1.0, (couplingStrength - satEnterZ) / (satFullZ - satEnterZ)))
        let dampFraction = satMaxDampFraction * s

        let easedHrvZ = hrvZ * (1.0 - dampFraction)
        return ParasympatheticSaturation(easedHrvZ: easedHrvZ,
                                         active: dampFraction > 0,
                                         dampFraction: dampFraction)
    }

    public static func band(_ score: Double) -> String {
        if score < bandRedMax { return "red" }
        if score < bandYellowMax { return "yellow" }
        return "green"
    }

    public static func calibrationNights(nightlyHrv: [Double?],
                                         dayKeys: [String],
                                         hasRecovery: Bool,
                                         seed: Int = Baselines.minNightsSeed,
                                         cfg: MetricCfg = Baselines.hrvCfg,
                                         baselineEpoch: Double? = nil) -> Int? {
        guard !hasRecovery else { return nil }
        let n = Baselines.foldHistory(nightlyHrv, dayKeys: dayKeys, cfg: cfg,
                                      baselineEpoch: baselineEpoch).nValid

        return (0..<seed).contains(n) ? n : nil
    }

    public struct DriverBaseline: Equatable, Sendable {
        public let mean: Double
        public let spread: Double
        public init(mean: Double, spread: Double) {
            self.mean = mean; self.spread = spread
        }
        public init(_ state: BaselineState) {
            self.mean = state.baseline; self.spread = state.spread
        }
    }

    static func zScore(_ value: Double, mean: Double, spread: Double) -> Double {
        let sigma = max(1.253 * spread, 1e-9)
        return (value - mean) / sigma
    }

    public static func recovery(hrv: Double,
                                rhr: Double,
                                resp: Double?,
                                hrvBaseline: DriverBaseline?,
                                rhrBaseline: DriverBaseline?,
                                respBaseline: DriverBaseline?,
                                sleepPerf: Double?,
                                skinTempDev: Double? = nil,
                                hrvBaselineUsable: Bool = true,
                                recoveryIndexSlope: Double? = nil,
                                effortBaseline: DriverBaseline? = nil,
                                priorDayEffort: Double? = nil) -> Double? {

        if !hrvBaselineUsable { return nil }

        guard let hrvB = hrvBaseline else { return nil }

        var terms: [(z: Double, w: Double)] = []

        terms.append((zScore(hrv, mean: hrvB.mean, spread: hrvB.spread), wHRV))

        if let b = rhrBaseline {
            terms.append((zScore(b.mean, mean: rhr, spread: b.spread), wRHR))
        }

        if let r = resp, let b = respBaseline {
            terms.append((zScore(b.mean, mean: r, spread: b.spread), wResp))
        }

        if let sp = sleepPerf {
            terms.append(((sp - sleepPerfCenter) / sleepPerfScale, wSleep))
        }

        if let dev = skinTempDev {
            terms.append((-abs(dev) / skinTempScaleC, wSkinTemp))
        }

        if let slope = recoveryIndexSlope {
            terms.append((-slope / recoveryIndexScaleBpmPerHr, wRecoveryIndex))
        }

        if let e = priorDayEffort, let b = effortBaseline {
            terms.append((zScore(b.mean, mean: e, spread: b.spread), wActivityBalance))
        }

        guard !terms.isEmpty else { return nil }
        let totalWeight = terms.reduce(0) { $0 + $1.w }
        guard totalWeight > 0 else { return nil }

        let z = terms.reduce(0) { $0 + $1.z * $1.w } / totalWeight
        return logisticScore(compositeZ: z)
    }

    static func logisticScore(compositeZ z: Double) -> Double {
        let score = 100.0 / (1.0 + exp(-logisticK * (z - logisticZ0)))
        return max(0.0, min(100.0, score))
    }

    public static func recovery(hrv: Double,
                                rhr: Double,
                                resp: Double?,
                                hrvBaseline: BaselineState,
                                rhrBaseline: BaselineState?,
                                respBaseline: BaselineState?,
                                sleepPerf: Double?,
                                skinTempDev: Double? = nil,
                                recoveryIndexSlope: Double? = nil,
                                effortBaseline: BaselineState? = nil,
                                priorDayEffort: Double? = nil) -> Double? {
        recovery(hrv: hrv,
                 rhr: rhr,
                 resp: resp,
                 hrvBaseline: DriverBaseline(hrvBaseline),

                 rhrBaseline: rhrBaseline.flatMap { $0.usable ? $0 : nil }.map(DriverBaseline.init),
                 respBaseline: respBaseline.map(DriverBaseline.init),
                 sleepPerf: sleepPerf,
                 skinTempDev: skinTempDev,
                 hrvBaselineUsable: hrvBaseline.usable,
                 recoveryIndexSlope: recoveryIndexSlope,
                 effortBaseline: effortBaseline.map(DriverBaseline.init),
                 priorDayEffort: priorDayEffort)
    }
}
