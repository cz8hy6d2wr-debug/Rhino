import Foundation

public enum AnalyzeRecentDayCache {

    public static func missReason(cachedKey: String, freshKey: String) -> String {
        if cachedKey == freshKey { return "none" }
        let a = cachedKey.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
        let b = freshKey.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
        if a.count < 3 || b.count < 3 { return "shape" }
        if a[0] != b[0] { return "owner" }
        if a[1] != b[1] { return "hr" }
        let ra = a[2].range(of: "rrAlias5=").map { String(a[2][$0.upperBound...]) } ?? ""
        let rb = b[2].range(of: "rrAlias5=").map { String(b[2][$0.upperBound...]) } ?? ""
        return ra != rb ? "rrAlias5" : "streams"
    }

    public static func cacheKey(owner: String, hrCount: Int, hrMaxTs: Int, skinAnchorRaw: Double?,
                                streams: String,

                                hrvWindowDetail: Bool) -> String {
        let anchor = skinAnchorRaw.map { String($0.bitPattern) } ?? "nil"
        return "\(owner)|\(hrCount):\(hrMaxTs):\(anchor):\(hrvWindowDetail ? "d" : "s")|\(streams)"
    }
}
