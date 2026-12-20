import Foundation
import StrandAnalytics

struct TestBundleMeta: Codable {
    let schema: Int
    let appVersion: String
    let platform: String
    let osVersion: String
    let strapModel: String?
    let source: [String]
    let testProfile: String
    let profileStartedAt: String?
    let questionnaire: [String: String]
    let build: Build
    let storage: Storage
    let redaction: String
    let truncated: Bool

    var captureCheck: [CaptureCheck] = []

    struct Build: Codable { let channel: String; let signed: Bool }

    struct Storage: Codable {
        let dbBytes: Int; let rows: [String: Int]; let rawCaptureBytes: Int

        let rowBytes: [String: Int]
        enum CodingKeys: String, CodingKey {
            case rows
            case dbBytes = "db_bytes", rawCaptureBytes = "raw_capture_bytes", rowBytes = "row_bytes"
        }
    }

    enum CodingKeys: String, CodingKey {
        case schema, platform, source, questionnaire, build, storage, redaction, truncated
        case appVersion = "app_version", osVersion = "os_version", strapModel = "strap_model"
        case testProfile = "test_profile", profileStartedAt = "profile_started_at"
        case captureCheck = "capture_check"
    }

    func encoded() -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? e.encode(self)) ?? Data()
    }
}
