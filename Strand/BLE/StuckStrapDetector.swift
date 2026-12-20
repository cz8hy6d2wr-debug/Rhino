import Foundation

struct StuckStrapDetector {
    let stuckAfterSeconds: TimeInterval

    let behindGapSeconds: Int
    private var lastFrontierTs: Int?
    private var lastAdvanceWall: TimeInterval?

    init(stuckAfterSeconds: TimeInterval, behindGapSeconds: Int = 300) {
        self.stuckAfterSeconds = stuckAfterSeconds
        self.behindGapSeconds = behindGapSeconds
    }

    mutating func observe(strapNewestTs: Int?, ourFrontierTs: Int?, now: TimeInterval) -> Bool {
        guard let strapNewest = strapNewestTs, let frontier = ourFrontierTs else { return false }
        guard let last = lastFrontierTs else {
            lastFrontierTs = frontier; lastAdvanceWall = now; return false
        }
        if frontier > last {
            lastFrontierTs = frontier; lastAdvanceWall = now; return false
        }
        let behind = (strapNewest - frontier) > behindGapSeconds
        if !behind {
            lastAdvanceWall = now; return false
        }
        return (now - (lastAdvanceWall ?? now)) >= stuckAfterSeconds
    }
}
