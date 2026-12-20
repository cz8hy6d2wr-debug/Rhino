import Foundation

enum HRVSnapshot {

    static let metricKey = "hrv_snapshot"

    static let sourceId = "manual-hrv"

    static let captureSeconds = 60

    static func remainingSeconds(elapsedMs: Int) -> Int {
        max(0, captureSeconds - elapsedMs / 1000)
    }

    static func captureWindowOpen(elapsedMs: Int) -> Bool {
        elapsedMs < captureSeconds * 1000
    }
}
