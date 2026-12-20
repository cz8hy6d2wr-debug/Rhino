import SwiftUI
import StrandDesign

extension View {
    func onRRPackets(_ live: LiveState, perform ingest: @escaping ([Int]) -> Void) -> some View {
        onChangeCompat(of: live.rrSeq) { _ in
            if !live.rr.isEmpty { ingest(live.rr) }
        }
    }
}

struct RRPacketCursor {
    private(set) var lastSeq = 0

    mutating func isNew(_ seq: Int) -> Bool {
        guard seq != lastSeq else { return false }
        lastSeq = seq
        return true
    }
}
