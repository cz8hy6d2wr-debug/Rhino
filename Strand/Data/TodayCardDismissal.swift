import SwiftUI

enum TodayCardDismissal {

    static func flagKey(_ cardID: String) -> String { "noop.todayCard.\(cardID).dismissed" }
}
