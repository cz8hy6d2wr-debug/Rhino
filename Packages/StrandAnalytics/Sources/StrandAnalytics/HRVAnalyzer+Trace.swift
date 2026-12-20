import Foundation

extension HRVAnalyzer {

    public static func analyzeTrace(rawRR: [Double],
                                    maxRejectedFraction: Double? = nil,
                                    path: String = "spot")
        -> (result: HRVResult, trace: [String]) {

        func r2(_ x: Double) -> Double { (x * 100.0).rounded() / 100.0 }

        let result = analyze(rawRR: rawRR, maxRejectedFraction: maxRejectedFraction)

        var lines: [String] = []
        let nInput = rawRR.count

        let ranged = rangeFilter(rawRR)
        let clean = rejectEctopic(ranged)
        let outOfRange = nInput - ranged.count
        let ectopic = ranged.count - clean.count
        let rejectedFraction = nInput > 0 ? 1.0 - Double(clean.count) / Double(nInput) : 0.0

        lines.append("hrv path=\(path) nInput=\(nInput) nClean=\(clean.count) "
            + "rejectedFraction=\(r2(rejectedFraction))")
        lines.append("hrv reject range=\(outOfRange) (bounds \(Int(rrMinMs))..\(Int(rrMaxMs))ms) "
            + "ectopic=\(ectopic) (Malik >\(Int(ectopicThreshold * 100))% of local median)")

        let minBeatsCleared = clean.count >= minBeats
        lines.append("hrv minBeats need=\(minBeats) clean=\(clean.count) "
            + "\(minBeatsCleared ? "CLEARED" : "FAILED")")

        if let ceiling = maxRejectedFraction, minBeatsCleared {
            let gatePass = !(rejectedFraction > ceiling)
            lines.append("hrv spotGate maxRejectedFraction=\(r2(ceiling)) "
                + "rejectedFraction=\(r2(rejectedFraction)) \(gatePass ? "PASS" : "FAIL")")
        }

        if let rmssd = result.rmssd, let sdnn = result.sdnn, let mean = result.meanNN {
            lines.append("hrv rmssd=\(r2(rmssd))ms sdnn=\(r2(sdnn))ms meanNN=\(r2(mean))ms")
        } else {
            lines.append("hrv result=nil (a gate above refused the reading)")
        }

        return (result, lines)
    }
}
