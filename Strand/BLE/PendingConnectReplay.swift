import Foundation

enum PendingConnect {

    enum Replay: Equatable {

        case connect

        case scan

        case discover

        case idle
    }

    static func replay(isPending: Bool, isHeld: Bool, didRetrieve: Bool, isScanning: Bool) -> Replay {
        guard isPending else { return isScanning ? .scan : .idle }

        if isHeld || didRetrieve { return .connect }

        return isScanning ? .scan : .discover
    }
}
