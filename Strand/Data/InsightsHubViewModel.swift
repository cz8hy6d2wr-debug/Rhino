import SwiftUI
import Foundation
import StrandDesign
import StrandAnalytics
import WhoopStore

@MainActor
final class InsightsHubViewModel: ObservableObject {

    static let doseSource = "noop-journal-dose"

    static func doseKey(for behavior: DosedBehavior) -> String { "dose_\(behavior.rawValue)" }

    static func matches(_ behavior: DosedBehavior, question: String) -> Bool {
        let q = question.lowercased()
        switch behavior {
        case .alcohol:  return q.contains("alcohol") || q.contains("drink")
        case .caffeine: return q.contains("caffeine") || q.contains("coffee")
        }
    }

}

#if DEBUG

#endif
