#if os(iOS)
import Foundation
import StrandImport

struct HealthWritebackReport: Equatable {
    struct Entry: Identifiable, Equatable {
        let id: String
        let count: Int
        let authorizedTypes: Int
        let totalTypes: Int
        let detail: String

        var summary: String {
            [String(count), detail, "\(authorizedTypes)/\(totalTypes)"].joined(separator: " · ")
        }
    }
    let completedAt: Date
    let entries: [Entry]
}

struct HealthHeartRateExperiment: Codable, Equatable {
    enum Result: String, Codable {
        case intervalVisible
        case pointVisible
        case bothVisible
        case neitherVisible
    }
    let id: String
    let startedAt: Date
    let intervalWindow: HealthWriteback.HeartRateExperimentWindow
    let pointWindow: HealthWriteback.HeartRateExperimentWindow
    let intervalExternalOverlap: Int
    let pointExternalOverlap: Int
}
#endif
