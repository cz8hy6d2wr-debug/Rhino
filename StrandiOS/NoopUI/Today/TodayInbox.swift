import Combine
import Foundation
import StrandAnalytics
import StrandDesign
import WhoopStore
import SwiftUI

enum Act2InboxDecision: String {
    case accept, change, decline
}

enum Act2InboxAction {
    case none
    case proposal(planProposalID: UUID?)
    case restore
    case release

    case download(URL)

    case update(Int)

    case report
}

struct Act2InboxItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let when: String
    var action: Act2InboxAction = .none
    var decision: Act2InboxDecision? = nil
    var acceptedCopy: String = "Accepted."
    var sourceItemID: UUID? = nil
    var showsUnreadDot = false
    var titleIsBold = false

    var usesActionSpacing: Bool {
        switch action {
        case .none: false
        case .proposal, .restore, .release, .download, .update, .report: true
        }
    }
}

struct Act2InboxGroup: Identifiable {
    let id: String
    let title: String
    let note: String
    let items: [Act2InboxItem]
}
