import Foundation

public enum UniversalTrace {

    public static func rrTransportLine(strictWhoop5: Bool,
                                       firstRecordedUnix: Int?,
                                       firstScorableUnix: Int?) -> String? {
        guard strictWhoop5 else { return nil }
        guard let firstRecordedUnix else { return "rrTransport recorded=none scorable=none" }
        let recorded = "recorded=\(ConnectionTrace.isoDate(firstRecordedUnix))"
        guard let firstScorableUnix else {

            return "rrTransport \(recorded) scorable=none unscorableHistory=yes"
        }
        let gapDays = max(0, Int((Double(firstScorableUnix - firstRecordedUnix) / 86_400).rounded()))
        return "rrTransport \(recorded) scorable=\(ConnectionTrace.isoDate(firstScorableUnix)) "
            + "unscorableHistory=\(gapDays > 0 ? "yes" : "no") gapDays=\(gapDays)"
    }

    public static func clockDriftLine(newestUnix: Int,
                                      wallNowUnix: Int,
                                      oldestUnix: Int? = nil,
                                      firmwareLayout: Int? = nil,
                                      futureToleranceSeconds: Int = 120,
                                      behindToleranceSeconds: Int = ConnectionTrace.behindToleranceDefault) -> String {
        let aheadSeconds = newestUnix - wallNowUnix
        var line = "strapClock newest=\(ConnectionTrace.isoDate(newestUnix)) "
            + "wall=\(ConnectionTrace.isoDate(wallNowUnix)) "
            + "newestVsWall=\(ConnectionTrace.signed(aheadSeconds))s"
        if let oldestUnix, oldestUnix < newestUnix {

            let spanDays = max(0, Int((Double(newestUnix - oldestUnix) / 86_400).rounded()))
            line += " oldest=\(ConnectionTrace.isoDate(oldestUnix)) spanDays=\(spanDays)"
        }
        line += firmwareLayout.map { " firmware=v\($0)" } ?? " firmware=unknown"

        line += ConnectionTrace.clockVerdict(aheadSeconds: aheadSeconds, newestUnix: newestUnix,
                                             futureToleranceSeconds: futureToleranceSeconds,
                                             behindToleranceSeconds: behindToleranceSeconds)
        return line
    }
}
