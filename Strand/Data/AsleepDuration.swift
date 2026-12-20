import SwiftUI
import StrandDesign
import WhoopStore

struct AsleepDurationData {
    let points: [TrendPoint]
    let typicalTotalMin: Double?

    private static let dayParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

}

