import Foundation
import WhoopProtocol
import WhoopStore

public enum SleepProvenance: Equatable, Sendable {
    case measured
    case imported(String)

    public var wire: String {
        switch self {
        case .measured: return "measured"
        case .imported(let src): return "imported:\(src)"
        }
    }
}

extension AnalyticsEngine {

    public static func sleepProvenanceLine(provenance: SleepProvenance,
                                           hoursAsleepMin: Double,
                                           sourceRowId: String) -> String {
        "sleepProvenance provenance=\(provenance.wire) "
            + "hoursAsleep=\(Int(hoursAsleepMin.rounded())) sourceRowId=\(sourceRowId)"
    }

    public static func registryUnavailableLine(importedDeviceId: String) -> String {
        "analyzeRecent registry=unavailable owner->\(importedDeviceId) skinTempScale->whoop5"
    }

    public static func sleepMotionLine(day: String, grav: Int, hr: Int, sparse: Bool,
                                       useSleepStagerV2: Bool, family: DeviceFamily) -> String {
        "sleep-motion day=\(day) grav=\(grav) hr=\(hr) sparse=\(sparse) "
            + "stager=\(useSleepStagerV2 ? "V2" : "V1") family=\(family.rawValue)"
    }

    public static let onsetTraceWindowSec: Int = 600

    public static func medianBpm(_ bpms: [Int]) -> Int? {
        if bpms.isEmpty { return nil }
        let s = bpms.sorted()
        return s[s.count / 2]
    }

    public static func sleepOnsetLine(onsetTs: Int, hrAtOnsetBpm: Int, baselineHrBpm: Int) -> String {
        let ratio = baselineHrBpm > 0 ? Double(hrAtOnsetBpm) / Double(baselineHrBpm) : 0.0
        let r2 = (ratio * 100.0).rounded() / 100.0
        return "sleep-onset onsetTs=\(onsetTs) hrAtOnset=\(hrAtOnsetBpm) "
            + "baselineHr=\(baselineHrBpm) hrRatio=\(r2)"
    }
}

extension AnalyticsEngine.Rest {

    public static func shownLine(daily d: DailyMetric) -> String? {
        guard let score = shownComposite(daily: d) else { return nil }
        func r2(_ x: Double) -> Double { (x * 100.0).rounded() / 100.0 }
        let p = personal
        let base = p?.needHours ?? defaultNeedHours
        return "rest shown day=\(d.day) composite=\(r2(score)) baseNeedH=\(r2(base)) "
            + "nightNeedH=\(r2(p?.nightNeedHoursByDay[d.day] ?? base))"
    }

    public static func subScoreLine(tstSeconds: Double, inBedSeconds: Double, efficiency: Double,
                                    restorativeSeconds: Double, needHours: Double,
                                    consistency: Double?, deepSeconds: Double?,
                                    groupFragments: Int, groupInBedSeconds: Double) -> String {
        func clamp01(_ x: Double) -> Double { max(0.0, min(1.0, x)) }
        func r2(_ x: Double) -> Double { (x * 100.0).rounded() / 100.0 }

        let needSeconds = max(needHours, 0.1) * 3600.0
        let durationScore = clamp01(tstSeconds / needSeconds)
        let efficiencyScore = clamp01(efficiency)
        let deepFactor: Double = {
            guard let deep = deepSeconds, tstSeconds > 0, deepShareTarget > 0 else { return 1.0 }
            let adequacy = clamp01((deep / tstSeconds) / deepShareTarget)
            return deepFloorFactor + (1.0 - deepFloorFactor) * adequacy
        }()
        let restorativeScore = tstSeconds > 0
            ? clamp01((restorativeSeconds / tstSeconds) / restorativeTarget) * deepFactor
            : 0.0
        let consistencyScore = clamp01(consistency ?? neutralConsistency)
        let composite = AnalyticsEngine.Rest.composite(
            tstSeconds: tstSeconds, inBedSeconds: inBedSeconds, efficiency: efficiency,
            restorativeSeconds: restorativeSeconds, needHours: needHours,
            consistency: consistency, deepSeconds: deepSeconds)

        return "rest composite=\(r2(composite)) "
            + "dur=\(r2(durationScore))*wDur=\(wDuration) "
            + "eff=\(r2(efficiencyScore))*wEff=\(wEfficiency) "
            + "restor=\(r2(restorativeScore))*wRestor=\(wRestorative) deepFactor=\(r2(deepFactor)) "
            + "consist=\(r2(consistencyScore))*wConsist=\(wConsistency) "
            + "group=\(groupFragments) groupInBedMin=\(Int(groupInBedSeconds / 60))"
    }
}
