import SwiftUI
import Combine

@MainActor
final class StressNudgeCenter: ObservableObject {

    @Published var pending: Nudge? = nil

    struct Nudge: Equatable {

        let fastRMSSD: Double?

        let baselineRMSSD: Double?

        let firedAt: Date
    }

    func present(fastRMSSD: Double?, baselineRMSSD: Double?) {
        pending = Nudge(fastRMSSD: fastRMSSD, baselineRMSSD: baselineRMSSD, firedAt: Date())
    }

}
