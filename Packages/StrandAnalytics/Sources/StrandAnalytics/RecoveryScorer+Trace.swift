import Foundation

extension RecoveryScorer {

    static func traceRound2(_ x: Double) -> Double {
        (x * 100.0).rounded(.toNearestOrAwayFromZero) / 100.0
    }

    public static func recoveryTrace(hrv: Double,
                                     rhr: Double,
                                     resp: Double?,
                                     hrvBaseline: BaselineState,
                                     rhrBaseline: BaselineState?,
                                     respBaseline: BaselineState?,
                                     sleepPerf: Double?,
                                     skinTempDev: Double? = nil)
        -> (score: Double?, trace: [String]) {

        func r2(_ x: Double) -> Double { traceRound2(x) }

        var lines: [String] = []
        var nilTerms: [String] = []

        let rhrB = rhrBaseline.flatMap { $0.usable ? $0 : nil }

        let score = recovery(hrv: hrv, rhr: rhr, resp: resp,
                             hrvBaseline: hrvBaseline, rhrBaseline: rhrB,
                             respBaseline: respBaseline, sleepPerf: sleepPerf,
                             skinTempDev: skinTempDev)

        guard hrvBaseline.usable else {
            lines.append("charge nilScore reason=hrvBaselineNotUsable "
                + "hrvStatus=\(hrvBaseline.status.rawValue) hrvNValid=\(hrvBaseline.nValid) "
                + "(need nValid>=\(Baselines.minNightsSeed))")
            return (score, lines)
        }

        lines.append("charge baseline hrv mean=\(r2(hrvBaseline.baseline)) spread=\(r2(hrvBaseline.spread)) "
            + "nValid=\(hrvBaseline.nValid) status=\(hrvBaseline.status.rawValue)")
        if let b = rhrB {
            lines.append("charge baseline rhr mean=\(r2(b.baseline)) spread=\(r2(b.spread)) "
                + "nValid=\(b.nValid) status=\(b.status.rawValue)")
        }
        if let b = respBaseline {
            lines.append("charge baseline resp mean=\(r2(b.baseline)) spread=\(r2(b.spread)) "
                + "nValid=\(b.nValid) status=\(b.status.rawValue)")
        }

        var terms: [(name: String, z: Double, w: Double)] = []

        let rhrZForGuard: Double? = rhrB.map { zScore($0.baseline, mean: rhr, spread: $0.spread) }

        let hrvZRaw = zScore(hrv, mean: hrvBaseline.baseline, spread: hrvBaseline.spread)
        let sat = parasympatheticSaturation(hrvZ: hrvZRaw, rhrZ: rhrZForGuard)
        terms.append(("hrv", hrvZRaw, wHRV))
        lines.append("charge term hrv z=\(r2(hrvZRaw)) w=\(r2(wHRV)) (higher HRV is better)")

        if let z = rhrZForGuard {
            terms.append(("rhr", z, wRHR))
            lines.append("charge term rhr z=\(r2(z)) w=\(r2(wRHR)) (lower RHR is better)")
        } else {
            nilTerms.append("rhr")
        }

        if let r = resp, let b = respBaseline {
            let z = zScore(b.baseline, mean: r, spread: b.spread)
            terms.append(("resp", z, wResp))
            lines.append("charge term resp z=\(r2(z)) w=\(r2(wResp)) (lower resp is better)")
        } else {
            nilTerms.append("resp")
        }

        if let sp = sleepPerf {
            let z = (sp - sleepPerfCenter) / sleepPerfScale
            terms.append(("sleepPerf", z, wSleep))
            lines.append("charge term sleepPerf z=\(r2(z)) w=\(r2(wSleep)) "
                + "(rest=\(r2(sp)) center=\(r2(sleepPerfCenter)))")
        } else {
            nilTerms.append("sleepPerf")
        }

        if let dev = skinTempDev {
            let z = -abs(dev) / skinTempScaleC
            terms.append(("skinTempDev", z, wSkinTemp))
            lines.append("charge term skinTempDev z=\(r2(z)) w=\(r2(wSkinTemp)) "
                + "(dev=\(r2(dev))C penalty=-|dev|/\(r2(skinTempScaleC)))")
        } else {
            nilTerms.append("skinTempDev")
        }

        lines.append("charge nilTerm dropped=[\(nilTerms.joined(separator: ","))] "
            + "(each dropped term renormalizes the remaining weights)")

        let totalWeight = terms.reduce(0) { $0 + $1.w }
        let compositeZ = totalWeight > 0
            ? terms.reduce(0) { $0 + $1.z * $1.w } / totalWeight
            : 0.0
        lines.append("charge renorm totalWeight=\(r2(totalWeight)) compositeZ=\(r2(compositeZ)) "
            + "(z = sum(z*w)/sum(w))")

        if let s = score {
            lines.append("charge score=\(r2(s)) band=\(band(s)) "
                + "(logistic k=\(r2(logisticK)) z0=\(r2(logisticZ0)))")
        } else {
            lines.append("charge nilScore reason=noValidTerms (no driver produced a usable term)")
        }

        if sat.active, let s = score, totalWeight > 0 {
            let easedZ = terms.reduce(0) { $0 + ($1.name == "hrv" ? sat.easedHrvZ : $1.z) * $1.w } / totalWeight
            let wouldBe = logisticScore(compositeZ: easedZ)
            lines.append("charge saturation active hrvZraw=\(r2(hrvZRaw)) rhrZ=\(r2(rhrZForGuard ?? 0)) "
                + "damp=\(r2(sat.dampFraction)) wouldEaseHrvZTo=\(r2(sat.easedHrvZ)) "
                + "wouldRaiseCharge=\(r2(wouldBe - s)) wouldBand=\(band(wouldBe)) "
                + "(low HRV + low resting HR: candidate parasympathetic saturation. "
                + "Easing DETECTED ONLY, not applied: the score above is unchanged)")
        }

        return (score, lines)
    }
}
