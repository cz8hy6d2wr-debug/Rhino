import Foundation

public enum ReadinessTier: String, Equatable, Sendable {
    case primed
    case normal
    case suppressed
}

public struct HRVReadinessResult: Equatable, Sendable {

    public let tier: ReadinessTier

    public let baseline7Ms: Double

    public let normalLowMs: Double

    public let normalHighMs: Double

    public let overreachingWatch: Bool

    public init(tier: ReadinessTier, baseline7Ms: Double, normalLowMs: Double, normalHighMs: Double,
                overreachingWatch: Bool) {
        self.tier = tier
        self.baseline7Ms = baseline7Ms
        self.normalLowMs = normalLowMs
        self.normalHighMs = normalHighMs
        self.overreachingWatch = overreachingWatch
    }
}

public enum HRVReadiness {

    public static let rollWindow: Int = 7

    public static let longWindow: Int = 60

    public static let longWindowFallback: Int = 30

    public static let swcK: Double = 0.5

    public static let minNights: Int = 14

    public static let cvTrendWindow: Int = 28

    public static let longSDFloor: Double = 1e-9

    public static func evaluate(avgHrv: [Double?]) -> HRVReadinessResult? {
        let cfg = Baselines.hrvCfg

        let valid = avgHrv.compactMap { v -> Double? in
            guard let v = v, cfg.minVal <= v && v <= cfg.maxVal else { return nil }
            return v
        }

        guard valid.count >= minNights else { return nil }

        let ell = valid.map { log(max($0, 1.0)) }

        let baseline7 = RecoveryForecaster.mean(Array(ell.suffix(rollWindow)))

        let longWin = valid.count >= longWindow ? longWindow : longWindowFallback
        let longEll = Array(ell.suffix(longWin))
        let longMean = RecoveryForecaster.mean(longEll)

        let longSDraw = longEll.count >= 2 ? RecoveryForecaster.sampleSD(longEll)
                                           : RecoveryForecaster.sampleSD(Array(ell.suffix(rollWindow)))
        let longSD = max(longSDraw, longSDFloor)

        let swcHalf = swcK * longSD
        let normalLow = longMean - swcHalf
        let normalHigh = longMean + swcHalf

        let tier: ReadinessTier
        if baseline7 > normalHigh {
            tier = .primed
        } else if baseline7 >= normalLow {
            tier = .normal
        } else {
            tier = .suppressed
        }

        var cvSeries: [Double] = []
        let cvStart = max(rollWindow - 1, ell.count - cvTrendWindow)
        var i = cvStart
        while i < ell.count {
            let w = Array(ell[(i - rollWindow + 1)...i])
            let m = RecoveryForecaster.mean(w)
            let cv = m != 0.0 ? 100.0 * RecoveryForecaster.sampleSD(w) / m : 0.0
            cvSeries.append(cv)
            i += 1
        }
        let cvSlope = RecoveryForecaster.leastSquaresSlope(cvSeries)
        let overreachingWatch = cvSlope < 0.0 && baseline7 < longMean

        return HRVReadinessResult(tier: tier,
                                  baseline7Ms: exp(baseline7),
                                  normalLowMs: exp(normalLow),
                                  normalHighMs: exp(normalHigh),
                                  overreachingWatch: overreachingWatch)
    }
}
