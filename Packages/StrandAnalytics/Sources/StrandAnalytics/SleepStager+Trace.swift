import Foundation

extension SleepStager {

    public enum GateVerdict: String, Sendable { case kept = "KEPT", dropped = "DROPPED" }

    public enum GateTrace {

        public static func hrOnlyGateLine(day: String, attempted: Bool, reason: String,
                                          gravRows: Int, windowGravRows: Int, storedNights: Int) -> String {
            "[sleep] hr-only gate day=\(day) attempted=\(attempted) reason=\(reason) "
                + "grav=\(gravRows) windowGrav=\(windowGravRows) stored=\(storedNights)"
        }

        public static func hrOnlyLine(day: String, anchorBpm: Double?, bandBpm: Double?,
                                      hrP50: Double?, hrP90: Double?, epochs: Int,
                                      runs: Int, mergedRuns: Int, sleepRuns: Int,
                                      longestSleepMin: Int, staged: Int, kept: Int,
                                      minSleepMin: Int) -> String {
            "[sleep] hr-only spine day=\(day) anchorBpm=\(round1(anchorBpm)) bandBpm=\(round1(bandBpm)) "
                + "hrP50=\(round1(hrP50)) hrP90=\(round1(hrP90)) "
                + "epochs=\(epochs) runs=\(runs) merged=\(mergedRuns) sleepRuns=\(sleepRuns) "
                + "longestMin=\(longestSleepMin) staged=\(staged) kept=\(kept) minSleepMin=\(minSleepMin)"
        }

        private static func round1(_ v: Double?) -> String {
            guard let v else { return "nil" }
            let tenths = Int((v * 10.0).rounded())
            return "\(tenths / 10).\(abs(tenths % 10))"
        }

        public static func runLine(index: Int, startTs: Int, endTs: Int,
                                   verdict: GateVerdict, gate: String, detail: String) -> String {
            let spanS = max(0, endTs - startTs)
            return "gate run=\(index) spanS=\(spanS) \(verdict.rawValue) gate=\(gate) \(detail)"
        }

        public static func flipLine(epoch: Int, from: String, to: String, threshold: String) -> String {
            "epoch=\(epoch) flip \(from)->\(to) threshold=\(threshold)"
        }
    }

    static func round2(_ v: Double) -> Double { (v * 100.0).rounded() / 100.0 }
}
