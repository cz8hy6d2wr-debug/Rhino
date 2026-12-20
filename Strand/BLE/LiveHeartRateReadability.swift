import Foundation
import WhoopProtocol

struct LiveHeartRateReadability {

    static let clearAfter = 3

    private(set) var unreadableRun = 0

    static func isReadable(bpm: Int, contact: StandardHRContact) -> Bool {
        (30...220).contains(bpm) && contact != .supportedNotDetected
    }

    mutating func clearsShownHeartRate(bpm: Int, contact: StandardHRContact) -> Bool {
        guard !Self.isReadable(bpm: bpm, contact: contact) else {
            unreadableRun = 0
            return false
        }
        unreadableRun += 1
        return unreadableRun == Self.clearAfter
    }
}
