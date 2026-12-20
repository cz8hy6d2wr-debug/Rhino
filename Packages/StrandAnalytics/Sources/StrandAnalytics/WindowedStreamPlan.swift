import Foundation

public enum WindowedStreamPlan {

    public static func logLine(
        hrRead: Int,
        hrServed: Int,
        hrTruncated: Int,
        rrRead: Int,
        rrServed: Int,
        rrTruncated: Int,
        hrOwnerFlips: Int = 0,
        rrOwnerFlips: Int = 0,
        hrReuseOff: Int = 0,
        rrReuseOff: Int = 0
    ) -> String {

        "analyzeRecent windows hr[read=\(hrRead) served=\(hrServed) truncated=\(hrTruncated) "
            + "ownerFlips=\(hrOwnerFlips) reuseOff=\(hrReuseOff)] "
            + "rr[read=\(rrRead) served=\(rrServed) truncated=\(rrTruncated) "
            + "ownerFlips=\(rrOwnerFlips) reuseOff=\(rrReuseOff)]"
    }

    public enum Plan: Equatable {

        case fullRead

        case serve

        case extend(readFrom: Int, readTo: Int)
    }

    public static func plan(cachedOwner: String?,
                            cachedFrom: Int,
                            cachedTo: Int,
                            cachedTruncated: Bool,
                            owner: String,
                            from: Int,
                            to: Int) -> Plan {

        guard let cachedOwner, cachedOwner == owner, !cachedTruncated else { return .fullRead }

        if cachedFrom > cachedTo { return .fullRead }

        if from > to { return .fullRead }

        if from >= cachedFrom && to <= cachedTo { return .serve }

        if from < cachedFrom && to >= cachedFrom && to <= cachedTo {
            return .extend(readFrom: from, readTo: cachedFrom - 1)
        }
        return .fullRead
    }
}
