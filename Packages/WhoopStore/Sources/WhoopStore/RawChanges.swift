import Foundation
import GRDB

struct RawChangeLedger {
    private(set) var seq = 0

    private var everythingAt = 0
    private var spans: [(seq: Int, lo: Int, hi: Int)] = []

    private var forgottenThrough = 0

    static let kept = 256

    static let joinSeconds = 300

    mutating func note(touched: (lo: Int, hi: Int)?, everything: Bool) {
        guard touched != nil || everything else { return }
        seq += 1
        if everything {
            everythingAt = seq
            spans.removeAll()
            return
        }
        guard let touched else { return }
        if let last = spans.last, touched.lo <= last.hi + Self.joinSeconds, touched.hi >= last.lo - Self.joinSeconds {

            spans[spans.count - 1] = (seq, min(last.lo, touched.lo), max(last.hi, touched.hi))
        } else {
            spans.append((seq, touched.lo, touched.hi))
            if spans.count > Self.kept { forgottenThrough = spans.removeFirst().seq }
        }
    }

    func changed(from: Int, to: Int, since: Int) -> Bool {
        since < everythingAt || since < forgottenThrough
            || spans.contains { $0.seq > since && $0.lo <= to && $0.hi >= from }
    }
}

final class RawChangeLog: @unchecked Sendable {

    static let tables = ["hrSample", "ppgHrSample", "rrInterval", "respSample", "spo2Sample",
                         "gravitySample", "stepSample", "skinTempSample", "sleepStateSample", "event"]

    static let deviceTable = "pairedDevice"

    private static let registryLock = NSLock()
    private static var registry: [String: RawChangeLog] = [:]

    static func shared(for key: String) -> RawChangeLog {
        registryLock.lock(); defer { registryLock.unlock() }
        if let log = registry[key] { return log }
        let log = RawChangeLog()
        registry[key] = log
        return log
    }

    private let lock = NSLock()

    private let checkLock = NSLock()
    private var ledger = RawChangeLedger()
    private var marks: [Int64]?
    private var everythingPending = false
    private var updatedPending: [String: Set<Int64>] = [:]

    func noteEverything() {
        lock.lock(); everythingPending = true; lock.unlock()
    }

    func reopened() {
        lock.lock(); marks = nil; everythingPending = true; lock.unlock()
    }

    func noteUpdated(_ rows: [String: [Int64]]) {
        lock.lock()
        for (table, ids) in rows { updatedPending[table, default: []].formUnion(ids) }
        lock.unlock()
    }

    func changed(from: Int, to: Int, since: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }

        return marks == nil || ledger.changed(from: from, to: to, since: since)
    }

    func check(_ db: Database) throws -> Int {
        checkLock.lock(); defer { checkLock.unlock() }
        lock.lock()
        let known = marks
        var everything = everythingPending || known == nil
        let updated = updatedPending
        everythingPending = false
        updatedPending = [:]
        lock.unlock()

        var next: [Int64] = []
        var lo = Int.max, hi = Int.min
        for (index, table) in Self.tables.enumerated() {
            let top = try Int64.fetchOne(db, sql: "SELECT COALESCE(MAX(rowid), 0) FROM \(table)") ?? 0
            next.append(top)
            guard let mark = known?[index] else { continue }
            if top < mark {

                everything = true
            } else if top > mark,
                      let row = try Row.fetchOne(db, sql: "SELECT MIN(ts), MAX(ts) FROM \(table) WHERE rowid > ?", arguments: [mark]),
                      let a: Int = row[0], let b: Int = row[1] {
                lo = min(lo, a); hi = max(hi, b)
            }
            for chunk in Array(updated[table] ?? []).chunked(500) {
                let ids = chunk.map(String.init).joined(separator: ",")
                if let span = try Row.fetchOne(db, sql: "SELECT MIN(ts), MAX(ts) FROM \(table) WHERE rowid IN (\(ids))"),
                   let a: Int = span[0], let b: Int = span[1] { lo = min(lo, a); hi = max(hi, b) }
            }
        }

        lock.lock(); defer { lock.unlock() }
        marks = next
        ledger.note(touched: lo <= hi ? (lo, hi) : nil, everything: everything)
        return ledger.seq
    }
}

private extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}

final class RawRewriteObserver: TransactionObserver {
    private let log: RawChangeLog
    private var updated: [String: [Int64]] = [:]
    private var count = 0

    private static let most = 4096

    init(log: RawChangeLog) { self.log = log }

    func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool {
        switch eventKind {
        case .insert(let table): return table == RawChangeLog.deviceTable
        case .delete(let table): return table == RawChangeLog.deviceTable || RawChangeLog.tables.contains(table)
        case .update(let table, _): return table == RawChangeLog.deviceTable || RawChangeLog.tables.contains(table)
        }
    }

    func databaseDidChange(with event: DatabaseEvent) {
        if event.kind == .update, event.tableName != RawChangeLog.deviceTable, count < Self.most {
            updated[event.tableName, default: []].append(event.rowID)
            count += 1
        } else {

            log.noteEverything()
            stopObservingDatabaseChangesUntilNextTransaction()
        }
    }

    func databaseDidCommit(_ db: Database) {
        if count > 0 { log.noteUpdated(updated) }
        updated = [:]
        count = 0
    }

    func databaseDidRollback(_ db: Database) {
        updated = [:]
        count = 0
    }
}

extension WhoopStore {

    public func rawChangeSeq() async throws -> Int {
        let log = rawLog
        return try await asyncRead { db in try log.check(db) }
    }

    public nonisolated func rawChanged(from: Int, to: Int, since: Int) -> Bool {
        rawLog.changed(from: from, to: to, since: since)
    }
}
