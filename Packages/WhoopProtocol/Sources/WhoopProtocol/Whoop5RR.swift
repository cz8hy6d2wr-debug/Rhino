import Foundation

public enum Whoop5RR {
    public static func milliseconds(ticks: UInt16) -> Int {
        Int(ticks)
    }

    public static func usesCanonicalSource(model: String?, brand: String?, hasTaggedIntervals: Bool) -> Bool {
        if let brand, !brand.isEmpty, brand.caseInsensitiveCompare("WHOOP") != .orderedSame { return false }
        switch DeviceFamily.confirmedRegistryFamily(model: model, brand: brand) {
        case .whoop4: return false
        case .whoop5: return true
        case nil: return hasTaggedIntervals
        }
    }

    public static func legacyUnscorableNight(strictWhoop5: Bool, day: String, firstRecordedDay: String?,
                                             firstScorableDay: String?,
                                             avgHrv: Double?, totalSleepMin: Double?) -> Bool {
        guard strictWhoop5, avgHrv == nil, (totalSleepMin ?? 0) > 0 else { return false }
        guard let firstRecordedDay, !firstRecordedDay.isEmpty, day >= firstRecordedDay else { return false }
        if let firstScorableDay, !firstScorableDay.isEmpty, day >= firstScorableDay { return false }
        return true
    }

}
