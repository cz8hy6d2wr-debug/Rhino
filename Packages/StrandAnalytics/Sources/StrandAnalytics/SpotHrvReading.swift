import Foundation

public enum SpotHrvReading {

    public enum Source: Sendable {

        case opticalPPG

        case chestStrap

        case unknown
    }

    public enum Outcome: Equatable, Sendable {

        case reading(rmssdMs: Double, hrBpm: Double?, beats: Int, full: HRVAnalyzer.HRVResult)

        case insufficient(clean: Int, needed: Int, input: Int)
    }

    public static func compute(_ rrMs: [Int],
                               maxRejectedFraction: Double = HRVAnalyzer.defaultSpotMaxRejectedFraction) -> Outcome {
        let result = HRVAnalyzer.analyze(rawRR: rrMs.map(Double.init),
                                         maxRejectedFraction: maxRejectedFraction)
        guard let rmssd = result.rmssd else {
            return .insufficient(clean: result.nClean, needed: HRVAnalyzer.minBeats, input: result.nInput)
        }
        return .reading(rmssdMs: rmssd,
                        hrBpm: meanHrFromNN(result.meanNN),
                        beats: result.nClean,
                        full: result)
    }

    public static func meanHrFromNN(_ meanNN: Double?) -> Double? {
        guard let meanNN, meanNN > 0 else { return nil }
        return 60_000.0 / meanNN
    }

    public static func caveatFor(_ source: Source) -> String {
        let base =
            "This is a spot reading over a short, still capture, not your overnight HRV baseline. " +
            "Take it seated, still, and at a consistent time of day for comparable numbers, and " +
            "only a reading with enough clean beats is shown."
        switch source {
        case .opticalPPG:
            return base + " On a WHOOP 5.0/MG the intervals come from the optical pulse signal, which is " +
                "noisier than a chest strap, so treat the number as a rough estimate."
        case .chestStrap, .unknown:
            return base
        }
    }
}
