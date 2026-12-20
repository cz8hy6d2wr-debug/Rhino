import Foundation

public enum OuraHypnogram {

    public static func stageName(_ ch: Character) -> String? {
        switch ch {
        case "1": return "deep"
        case "2": return "light"
        case "3": return "rem"
        case "4": return "wake"
        default:  return nil
        }
    }

    public static func decode(_ phases: String, start: Date, epochSeconds: Int) -> [WearableSleepStageInterval] {
        var out: [WearableSleepStageInterval] = []
        for (i, ch) in phases.enumerated() {
            guard let stage = stageName(ch) else { continue }
            let segStart = start.addingTimeInterval(Double(i * epochSeconds))
            let segEnd = segStart.addingTimeInterval(Double(epochSeconds))
            if var last = out.last, last.stage == stage, last.end == segStart {
                last.end = segEnd
                out[out.count - 1] = last
            } else {
                out.append(WearableSleepStageInterval(stage: stage, start: segStart, end: segEnd))
            }
        }
        return out
    }

    public static func movement(_ s: String) -> [Int] {
        s.map { ch in
            switch ch { case "1": return 1; case "2": return 2; case "3": return 3; case "4": return 4
                        default: return 0 }
        }
    }
}
