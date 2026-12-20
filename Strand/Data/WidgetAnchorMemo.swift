import Foundation
import WhoopStore

struct WidgetAnchorMemo {
    private var cached: (seq: Int, logicalKey: String, localKey: String, row: DailyMetric?)?

    mutating func resolve(
        days: [DailyMetric],
        seq: Int,
        logicalKey: String,
        localKey: String,
        compute: ([DailyMetric], String, String) -> DailyMetric?
    ) -> DailyMetric? {
        if let cached, cached.seq == seq, cached.logicalKey == logicalKey, cached.localKey == localKey {
            return cached.row
        }
        let row = compute(days, logicalKey, localKey)
        cached = (seq, logicalKey, localKey, row)
        return row
    }
}
