import Foundation
import OuraProtocol

public enum OuraSleepSessionMapping {

    static func token(_ stage: OuraSleepStage) -> String {
        switch stage {
        case .deep:  return "deep"
        case .light: return "light"
        case .rem:   return "rem"
        case .awake: return "wake"
        }
    }

    public static func session(fromCodes codes: [(ts: Int, stage: OuraSleepStage)],
                               secondsPerCode: Int = 30) -> CachedSleepSession? {
        guard let first = codes.first, let last = codes.last else { return nil }

        struct Seg { var start: Int; var end: Int; let stage: OuraSleepStage }
        var segs: [Seg] = []
        for c in codes {
            let segEnd = c.ts + secondsPerCode
            if var lastSeg = segs.last, lastSeg.stage == c.stage, lastSeg.end == c.ts {
                lastSeg.end = segEnd
                segs[segs.count - 1] = lastSeg
            } else {
                segs.append(Seg(start: c.ts, end: segEnd, stage: c.stage))
            }
        }

        let json = "[" + segs.map {
            "{\"start\":\($0.start),\"end\":\($0.end),\"stage\":\"\(token($0.stage))\"}"
        }.joined(separator: ",") + "]"

        var asleepSec = 0, awakeSec = 0
        for c in codes {
            if c.stage == .awake { awakeSec += secondsPerCode } else { asleepSec += secondsPerCode }
        }
        let inBedSec = asleepSec + awakeSec
        let efficiency = inBedSec > 0 ? Double(asleepSec) / Double(inBedSec) : nil

        return CachedSleepSession(startTs: first.ts, endTs: last.ts + secondsPerCode,
                                  efficiency: efficiency, restingHr: nil, avgHrv: nil,
                                  stagesJSON: json)
    }
}
