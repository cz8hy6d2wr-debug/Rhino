import Foundation

public struct ChargeDriver: Equatable, Sendable, Codable {

    public let label: String

    public let deltaPoints: Int

    public let valueText: String

    public let baselineText: String

    public let verdict: String

    public init(label: String, deltaPoints: Int, valueText: String,
                baselineText: String, verdict: String) {
        self.label = label
        self.deltaPoints = deltaPoints
        self.valueText = valueText
        self.baselineText = baselineText
        self.verdict = verdict
    }
}

public struct SkinTempRelative: Equatable, Sendable, Codable {

    public enum Tier: String, Equatable, Sendable, Codable {
        case cooler
        case typical
        case warmer
    }

    public let deviationC: Double

    public let tier: Tier

    public init(deviationC: Double, tier: Tier) {
        self.deviationC = deviationC
        self.tier = tier
    }
}

extension RecoveryScorer {

    public static let skinTempTypicalBandC: Double = 0.3

    public static func skinTempRelative(deviationC: Double?) -> SkinTempRelative? {
        guard let dev = deviationC else { return nil }
        let tier: SkinTempRelative.Tier
        if dev > skinTempTypicalBandC {
            tier = .warmer
        } else if dev < -skinTempTypicalBandC {
            tier = .cooler
        } else {
            tier = .typical
        }
        return SkinTempRelative(deviationC: dev, tier: tier)
    }

    public static func chargeDrivers(hrv: Double,
                                     rhr: Double,
                                     resp: Double?,
                                     hrvBaseline: BaselineState,
                                     rhrBaseline: BaselineState?,
                                     respBaseline: BaselineState?,
                                     sleepPerf: Double?,
                                     skinTempDev: Double? = nil) -> [ChargeDriver] {

        let rhrB = rhrBaseline.flatMap { $0.usable ? $0 : nil }
        guard let full = recovery(hrv: hrv, rhr: rhr, resp: resp,
                                  hrvBaseline: hrvBaseline, rhrBaseline: rhrB,
                                  respBaseline: respBaseline, sleepPerf: sleepPerf,
                                  skinTempDev: skinTempDev) else {
            return []
        }

        func points(_ neutralised: Double?) -> Int {

            Int((full - (neutralised ?? full)).rounded(.toNearestOrAwayFromZero))
        }

        var drivers: [ChargeDriver] = []

        let hrvZFull = zScore(hrv, mean: hrvBaseline.baseline, spread: hrvBaseline.spread)
        let rhrZFull: Double? = rhrB.map { zScore($0.baseline, mean: rhr, spread: $0.spread) }
        let hrvSaturationDetected = parasympatheticSaturation(hrvZ: hrvZFull, rhrZ: rhrZFull).active

        let hrvPoints = points(recovery(hrv: hrvBaseline.baseline, rhr: rhr, resp: resp,
                                        hrvBaseline: hrvBaseline, rhrBaseline: rhrB,
                                        respBaseline: respBaseline, sleepPerf: sleepPerf,
                                        skinTempDev: skinTempDev))
        drivers.append(ChargeDriver(
            label: "Heart rate variability",
            deltaPoints: hrvPoints,
            valueText: "\(Int(hrv.rounded())) ms",
            baselineText: "\(Int(hrvBaseline.baseline.rounded())) ms baseline",
            verdict: hrvVerdict(value: hrv, baseline: hrvBaseline.baseline,
                                deltaPoints: hrvPoints,
                                saturationDetected: hrvSaturationDetected)))

        if let b = rhrB {
            let rhrPoints = points(recovery(hrv: hrv, rhr: b.baseline, resp: resp,
                                            hrvBaseline: hrvBaseline, rhrBaseline: rhrB,
                                            respBaseline: respBaseline, sleepPerf: sleepPerf,
                                            skinTempDev: skinTempDev))
            drivers.append(ChargeDriver(
                label: "Resting heart rate",
                deltaPoints: rhrPoints,
                valueText: "\(Int(rhr.rounded())) bpm",
                baselineText: "\(Int(b.baseline.rounded())) bpm baseline",
                verdict: rhrVerdict(value: rhr, baseline: b.baseline, deltaPoints: rhrPoints)))
        }

        if let sp = sleepPerf {
            drivers.append(ChargeDriver(
                label: "Sleep quality",
                deltaPoints: points(recovery(hrv: hrv, rhr: rhr, resp: resp,
                                             hrvBaseline: hrvBaseline, rhrBaseline: rhrB,
                                             respBaseline: respBaseline, sleepPerf: sleepPerfCenter,
                                             skinTempDev: skinTempDev)),
                valueText: "\(Int((sp * 100).rounded()))%",
                baselineText: "",
                verdict: sleepVerdict(sleepPerf: sp)))
        }

        if let r = resp, let b = respBaseline {
            let respPoints = points(recovery(hrv: hrv, rhr: rhr, resp: b.baseline,
                                             hrvBaseline: hrvBaseline, rhrBaseline: rhrB,
                                             respBaseline: respBaseline, sleepPerf: sleepPerf,
                                             skinTempDev: skinTempDev))
            drivers.append(ChargeDriver(
                label: "Respiratory rate",
                deltaPoints: respPoints,
                valueText: String(format: "%.1f br/min", locale: Locale(identifier: "en_US_POSIX"),
                                  displayRounded(r, fractionDigits: 1)),
                baselineText: String(format: "%.1f br/min baseline", locale: Locale(identifier: "en_US_POSIX"),
                                     displayRounded(b.baseline, fractionDigits: 1)),
                verdict: respVerdict(value: r, baseline: b.baseline, deltaPoints: respPoints)))
        }

        if let dev = skinTempDev {
            let skinTempPoints = points(recovery(hrv: hrv, rhr: rhr, resp: resp,
                                                 hrvBaseline: hrvBaseline, rhrBaseline: rhrB,
                                                 respBaseline: respBaseline, sleepPerf: sleepPerf,
                                                 skinTempDev: 0))
            drivers.append(ChargeDriver(
                label: "Skin temperature",
                deltaPoints: skinTempPoints,
                valueText: skinTempDevText(dev),
                baselineText: "",
                verdict: skinTempVerdict(dev, deltaPoints: skinTempPoints)))
        }

        return drivers.enumerated()
            .sorted { a, b in
                let am = abs(a.element.deltaPoints), bm = abs(b.element.deltaPoints)
                return am != bm ? am > bm : a.offset < b.offset
            }
            .map { $0.element }
    }

    static func hrvVerdict(value: Double, baseline: Double, deltaPoints: Int,
                           saturationDetected: Bool = false) -> String {
        let verdict = baselineVerdict(value: value, baseline: baseline,
                                      deltaPoints: deltaPoints, fractionDigits: 0)

        if saturationDetected && verdict == "below baseline, limiting recovery" {
            return "below baseline, limiting recovery, though low resting HR suggests this may be parasympathetic saturation rather than fatigue"
        }
        return verdict
    }

    static func rhrVerdict(value: Double, baseline: Double, deltaPoints: Int) -> String {
        baselineVerdict(value: value, baseline: baseline,
                        deltaPoints: deltaPoints, fractionDigits: 0)
    }

    static func respVerdict(value: Double, baseline: Double, deltaPoints: Int) -> String {
        baselineVerdict(value: value, baseline: baseline,
                        deltaPoints: deltaPoints, fractionDigits: 1)
    }

    static func displayRounded(_ value: Double, fractionDigits: Int) -> Double {
        let scale = pow(10.0, Double(fractionDigits))
        return (value * scale).rounded(.toNearestOrAwayFromZero) / scale
    }

    static func baselineVerdict(value: Double, baseline: Double, deltaPoints: Int,
                                fractionDigits: Int) -> String {
        let displayedValue = displayRounded(value, fractionDigits: fractionDigits)
        let displayedBaseline = displayRounded(baseline, fractionDigits: fractionDigits)

        if displayedValue == displayedBaseline {
            if deltaPoints == 0 || value == baseline { return "at baseline" }
            if value > baseline {
                return deltaPoints > 0
                    ? "slightly above baseline, supporting recovery"
                    : "slightly above baseline, limiting recovery"
            }
            return deltaPoints > 0
                ? "slightly below baseline, supporting recovery"
                : "slightly below baseline, limiting recovery"
        }

        let above = displayedValue > displayedBaseline
        if deltaPoints == 0 {
            return above
                ? "above baseline, too small to change Charge"
                : "below baseline, too small to change Charge"
        }
        if above {
            return deltaPoints > 0
                ? "above baseline, supporting recovery"
                : "above baseline, limiting recovery"
        }
        return deltaPoints > 0
            ? "below baseline, supporting recovery"
            : "below baseline, limiting recovery"
    }

    static func sleepVerdict(sleepPerf: Double) -> String {
        if sleepPerf > sleepPerfCenter { return "a strong night, supporting recovery" }
        if sleepPerf < sleepPerfCenter { return "below a good night, limiting recovery" }
        return "a typical night"
    }

    static func skinTempVerdict(_ dev: Double, deltaPoints: Int) -> String {

        if deltaPoints == 0 { return "near baseline" }
        return dev > 0
            ? "warmer than baseline, limiting recovery"
            : "cooler than baseline, limiting recovery"
    }

    static func skinTempDevText(_ dev: Double) -> String {

        if dev == 0 {
            return dev.sign == .minus ? "-0.0 C vs baseline" : "+0.0 C vs baseline"
        }
        return String(format: "%+.1f C vs baseline", locale: Locale(identifier: "en_US_POSIX"), dev)
    }
}
