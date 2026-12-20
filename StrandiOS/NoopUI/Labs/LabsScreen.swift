import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import StrandImport
import StrandDesign
import WhoopStore

struct NoopAct8Screens: View {
    var navigation: NoopNavigation
    @ObservedObject var labDraft: NoopLabReviewDraft

    var body: some View {
        switch navigation.route {
        case .labs:
            NoopLabsHome(navigation: navigation, draft: labDraft)
        case .picker:
            NoopLabPicker(navigation: navigation, draft: labDraft)
        case .review:
            NoopLabReview(navigation: navigation, draft: labDraft)
        default:
            NoopLabsHome(navigation: navigation, draft: labDraft)
        }
    }
}
