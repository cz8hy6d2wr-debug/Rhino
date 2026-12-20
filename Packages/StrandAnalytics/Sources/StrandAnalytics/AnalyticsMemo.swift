import Foundation

final class AnalyticsMemoCache<Key: Hashable, Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var store: [Key: Value] = [:]
    private var order: [Key] = []
    private let capacity: Int

    init(capacity: Int) {

        self.capacity = max(1, capacity)
    }

    func value(_ key: Key, _ build: () -> Value) -> Value {
        lock.lock()
        if let hit = store[key] { lock.unlock(); return hit }
        lock.unlock()

        let computed = build()

        lock.lock()
        if let raced = store[key] {

            lock.unlock()
            return raced
        }
        store[key] = computed
        order.append(key)
        if order.count > capacity {
            let evict = order.removeFirst()
            store.removeValue(forKey: evict)
        }
        lock.unlock()
        return computed
    }
}

struct StreamFingerprint: Hashable {
    let count: Int
    let firstTs: Int
    let lastTs: Int
    let checksum: UInt64

    static func gravityQuant(x: Double, y: Double, z: Double) -> Int {
        var bits = (fnvBasis ^ x.bitPattern) &* fnvPrime
        bits = (bits ^ y.bitPattern) &* fnvPrime
        bits = (bits ^ z.bitPattern) &* fnvPrime
        return Int(bitPattern: UInt(bits))
    }

    static let fnvBasis: UInt64 = 1469598103934665603

    static let fnvPrime: UInt64 = 1099511628211

    static func of<S: Collection>(_ samples: S, ts: (S.Element) -> Int,
                                  quant: (S.Element) -> Int) -> StreamFingerprint {
        var count = 0
        var firstTs = 0, lastTs = 0
        var sum: UInt64 = fnvBasis
        for e in samples {
            let t = ts(e)
            if count == 0 { firstTs = t }
            lastTs = t
            count += 1
            sum = (sum ^ UInt64(bitPattern: Int64(t))) &* fnvPrime
            sum = (sum ^ UInt64(bitPattern: Int64(quant(e)))) &* fnvPrime
        }
        if count == 0 { return StreamFingerprint(count: 0, firstTs: 0, lastTs: 0, checksum: 0) }
        return StreamFingerprint(count: count, firstTs: firstTs, lastTs: lastTs, checksum: sum)
    }

}
