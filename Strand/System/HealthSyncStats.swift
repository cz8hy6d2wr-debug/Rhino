import Foundation

@MainActor
enum HealthSyncStats {

    private(set) static var wakes = 0

    private(set) static var syncs = 0

    private(set) static var coalesced = 0

    private(set) static var emptyWakes = 0

    private(set) static var syncMillis = 0

    static func recordWake() { wakes += 1 }
    static func recordEmptyWake() { emptyWakes += 1 }
    static func recordCoalesced() { coalesced += 1 }
    static func recordSync(millis: Int) { syncs += 1; syncMillis += max(0, millis) }

    static func reset() { wakes = 0; syncs = 0; coalesced = 0; emptyWakes = 0; syncMillis = 0 }

    static func summaryLines() -> [String] {
        guard wakes > 0 else { return [] }
        let avg = syncs > 0 ? syncMillis / syncs : 0
        return ["Health sync: wakes=\(wakes) synced=\(syncs) coalesced=\(coalesced) "
                + "empty=\(emptyWakes) avgSyncMs=\(avg)"]
    }
}
