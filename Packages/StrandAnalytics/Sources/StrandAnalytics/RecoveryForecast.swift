import Foundation

public struct RecoveryForecast: Equatable, Sendable {

    public let charge: Double

    public let band: Double

    public let baseline: Double

    public let plannedSleepHours: Double

    public let needHours: Double

    public let nights: Int

    public let confidence: ScoreConfidence

    public init(charge: Double, band: Double, baseline: Double,
                plannedSleepHours: Double, needHours: Double,
                nights: Int, confidence: ScoreConfidence) {
        self.charge = charge
        self.band = band
        self.baseline = baseline
        self.plannedSleepHours = plannedSleepHours
        self.needHours = needHours
        self.nights = nights
        self.confidence = confidence
    }

    public var low: Double { Swift.max(0, charge - band) }

    public var high: Double { Swift.min(100, charge + band) }
}

public enum RecoveryForecaster {

    public static let baselineWindow: Int = 14

    public static let minBaselineNights: Int = 5

    public static let effortWindow: Int = 14

    public static let strainWeight: Double = 9.0

    public static let effortSpread: Double = 12.0

    public static let strainAdjCap: Double = 12.0

    public static let sleepWeight: Double = 14.0

    public static let sleepOverCap: Double = 0.25

    public static let reversionWeight: Double = 1.0

    public static let reversionAdjCap: Double = 8.0

    public static let minBandPoints: Double = 8.0

    public static let thinBandPoints: Double = 6.0

    public static let trustedNights: Int = 10

    public static let solidNeedNights: Int = 7

    public static let defaultNeedHours: Double = AnalyticsEngine.Rest.defaultNeedHours

    public static func forecast(recentCharge: [Double],
                                recentEffort: [Double] = [],
                                todayEffort: Double?,
                                plannedSleepHours: Double,
                                needHours: Double? = nil,
                                needNights: Int = 0) -> RecoveryForecast? {
        let chargeWindow = Array(recentCharge.suffix(baselineWindow))
        let nights = chargeWindow.count
        guard nights >= minBaselineNights else { return nil }

        let center = mean(chargeWindow)
        let sd = sampleSD(chargeWindow)
        let slope = leastSquaresSlope(chargeWindow)

        var strainAdj = 0.0
        if let today = todayEffort, !recentEffort.isEmpty {
            let meanEffort = mean(Array(recentEffort.suffix(effortWindow)))
            let excess = (today - meanEffort) / effortSpread
            strainAdj = clamp(-strainWeight * excess, -strainAdjCap, strainAdjCap)
        }

        let need = Swift.max(needHours ?? defaultNeedHours, 0.1)
        let sleep = Swift.max(plannedSleepHours, 0.0)
        let sleepRatio = clamp(sleep / need - 1.0, -1.0, sleepOverCap)
        let sleepAdj = sleepWeight * sleepRatio

        let reversionAdj = clamp(-reversionWeight * slope, -reversionAdjCap, reversionAdjCap)

        let raw = center + strainAdj + sleepAdj + reversionAdj
        let charge = (clamp(raw, 0.0, 100.0)).rounded()

        var band = Swift.max(sd, minBandPoints)
        if nights < trustedNights { band += thinBandPoints }
        band = band.rounded()

        let confidence: ScoreConfidence =
            (nights >= trustedNights && needNights >= solidNeedNights) ? .solid : .building

        return RecoveryForecast(charge: charge, band: band, baseline: center,
                                plannedSleepHours: sleep, needHours: need,
                                nights: nights, confidence: confidence)
    }

    static func mean(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    static func sampleSD(_ values: [Double]) -> Double {
        let n = values.count
        guard n >= 2 else { return 0 }
        let m = mean(values)
        var ss = 0.0
        for v in values { let d = v - m; ss += d * d }
        return (ss / Double(n - 1)).squareRoot()
    }

    static func leastSquaresSlope(_ values: [Double]) -> Double {
        let n = values.count
        guard n >= 2 else { return 0 }
        let meanX = Double(n - 1) / 2.0
        let meanY = mean(values)
        var num = 0.0, den = 0.0
        for (i, v) in values.enumerated() {
            let dx = Double(i) - meanX
            num += dx * (v - meanY)
            den += dx * dx
        }
        return den == 0 ? 0 : num / den
    }

    static func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double {

        if x < lo { return lo }
        if x > hi { return hi }
        return x
    }
}
