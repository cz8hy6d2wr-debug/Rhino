import Dispatch
import Foundation
import GRDB
import WhoopProtocol

public struct HRBucket: Sendable, Equatable {
    public let ts: Int
    public let bpm: Double

    public let minBpm: Double
    public let maxBpm: Double

    public let conf: Double

    public init(ts: Int, bpm: Double, minBpm: Double, maxBpm: Double, conf: Double = 1.0) {
        self.ts = ts
        self.bpm = bpm
        self.minBpm = minBpm
        self.maxBpm = maxBpm
        self.conf = conf
    }
}

public struct HRWindowStats: Sendable, Equatable {
    public let n: Int
    public let avg: Double?
    public let max: Int?
    public init(n: Int, avg: Double?, max: Int?) { self.n = n; self.avg = avg; self.max = max }
}

extension WhoopStore {

    fileprivate static let eventDecoder = JSONDecoder()

    public func hrSamples(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [HRSample] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts, bpm FROM (
                    SELECT ts, bpm FROM hrSample
                    WHERE deviceId = ? AND ts >= ? AND ts <= ?
                    UNION ALL
                    SELECT p.ts, CAST(ROUND(p.bpm) AS INTEGER) AS bpm FROM ppgHrSample p
                    WHERE p.deviceId = ? AND p.ts >= ? AND p.ts <= ?
                      AND NOT EXISTS (
                        SELECT 1 FROM hrSample h
                        WHERE h.deviceId = p.deviceId AND h.ts = p.ts)
                )
                ORDER BY ts ASC LIMIT ?
                """, arguments: [deviceId, from, to,
                                 deviceId, from, to,
                                 limit])

                .map { HRSample(ts: $0[0], bpm: $0[1]) }
        }
    }

    public func standardHRContacts(deviceId: String, from: Int, to: Int,
                                   limit: Int) async throws -> [StandardHRContactSample] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts, payloadJSON FROM event
                WHERE deviceId = ? AND kind = ? AND ts >= ? AND ts <= ?
                ORDER BY ts ASC LIMIT ?
                """, arguments: [deviceId, StandardHRMapping.contactEventKind, from, to, limit])
                .map { row in
                    let json: String = row["payloadJSON"]
                    return try StandardHRMapping.contactSample(ts: row["ts"], payloadJSON: json)
                }
        }
    }

    public func hrFingerprint(deviceId: String, from: Int, to: Int) async throws -> (count: Int, maxTs: Int) {
        try syncRead { db in

            guard let row = try Row.fetchOne(db, sql: """
                SELECT COUNT(*) AS c, COALESCE(MAX(ts), 0) AS m FROM hrSample
                WHERE deviceId = ? AND ts >= ? AND ts <= ?
                """, arguments: [deviceId, from, to]) else { return (0, 0) }
            let c: Int = row["c"]
            let m: Int = row["m"]
            return (c, m)
        }
    }

    public func hasHrInWindow(deviceId: String, from: Int, to: Int) async throws -> Bool {

        let probeStarted = DispatchTime.now().uptimeNanoseconds
        defer { StoreProbeRecorder.record(.ownerHr, nanos: DispatchTime.now().uptimeNanoseconds &- probeStarted) }
        return try syncRead { db in
            try Bool.fetchOne(db, sql: """
                SELECT EXISTS(SELECT 1 FROM hrSample WHERE deviceId = ? AND ts >= ? AND ts <= ?)
                    OR EXISTS(SELECT 1 FROM ppgHrSample WHERE deviceId = ? AND ts >= ? AND ts <= ?)
                """, arguments: [deviceId, from, to, deviceId, from, to]) ?? false
        }
    }

    public func gravityFingerprint(deviceId: String, from: Int, to: Int) async throws -> (count: Int, maxTs: Int) {

        let probeStarted = DispatchTime.now().uptimeNanoseconds
        defer { StoreProbeRecorder.record(.gravityFp, nanos: DispatchTime.now().uptimeNanoseconds &- probeStarted) }
        return try syncRead { db in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT COUNT(*) AS c, COALESCE(MAX(ts), 0) AS m FROM gravitySample
                WHERE deviceId = ? AND ts >= ? AND ts <= ?
                """, arguments: [deviceId, from, to]) else { return (0, 0) }
            let c: Int = row["c"]
            let m: Int = row["m"]
            return (c, m)
        }
    }

    public func gravityMaxRowid() async throws -> Int {
        try syncRead { db in
            try Int.fetchOne(db, sql: "SELECT COALESCE(MAX(rowid), 0) FROM gravitySample") ?? 0
        }
    }

    public func gravityEarliestTs(afterRowid rowid: Int) async throws -> Int? {
        try syncRead { db in
            try Int.fetchOne(db, sql: "SELECT MIN(ts) FROM gravitySample WHERE rowid > ?", arguments: [rowid])
        }
    }

    public func hrFingerprint() async throws -> (count: Int, maxTs: Int) {
        try syncRead { db in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT COUNT(*) AS c, COALESCE(MAX(ts), 0) AS m FROM hrSample
                """) else { return (0, 0) }
            let c: Int = row["c"]
            let m: Int = row["m"]
            return (c, m)
        }
    }

    public func analysisFingerprint() async throws -> String {
        try syncRead { db in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT
                  (SELECT COALESCE(MAX(rowid), 0) FROM hrSample) AS h,
                  (SELECT COALESCE(MAX(rowid), 0) FROM ppgHrSample) AS p,
                  (SELECT COALESCE(MAX(rowid), 0) FROM rrInterval) AS r,
                  (SELECT COUNT(*) FROM rrInterval WHERE srcChannel = 5
                     AND (tsSuspect IS NULL OR tsSuspect <> 1)) AS w5,
                  (SELECT COUNT(*) FROM rrInterval WHERE srcChannel = 7
                     AND (tsSuspect IS NULL OR tsSuspect <> 1)) AS w7,
                  (SELECT COUNT(*) FROM rrInterval WHERE srcChannel IN (5, 6, 7)) AS w5tagged,
                  (SELECT COUNT(*) FROM rrInterval WHERE srcChannel = 8) AS w4history,
                  (SELECT COALESCE(GROUP_CONCAT(identity, ';'), '') FROM
                    (SELECT QUOTE(id) || ':' || QUOTE(brand) || ':' || QUOTE(model) || ':' || QUOTE(status) AS identity
                     FROM pairedDevice ORDER BY id)) AS registry,
                  (SELECT COALESCE(MAX(rowid), 0) FROM respSample) AS x,
                  (SELECT COALESCE(MAX(rowid), 0) FROM gravitySample) AS g,
                  (SELECT COALESCE(MAX(rowid), 0) FROM sleepStateSample) AS s,
                  (SELECT COALESCE(MAX(rowid), 0) FROM event) AS e,
                  (SELECT COALESCE(MAX(rowid), 0) FROM spo2Sample) AS o,
                  (SELECT COALESCE(MAX(rowid), 0) FROM skinTempSample) AS t,
                  (SELECT COALESCE(MAX(rowid), 0) FROM stepSample) AS z
                """) else { return "" }
            let keys = ["h", "p", "r", "x", "g", "s", "e", "o", "t", "z"]
            let tails = keys.map { key -> String in
                let frontier: Int = row[key]
                return key + String(frontier)
            }
            let historyCount: Int = row["w5"]
            let registry: String = row["registry"]
            return "v6|" + tails.joined(separator: "|")
                + "|w5\(historyCount)|w7\(row["w7"] as Int)|tagged\(row["w5tagged"] as Int)"
                + "|w4history\(row["w4history"] as Int)|registry\(registry)"
        }
    }

    public func dayStreamFingerprint(deviceId: String, from: Int, to: Int) async throws -> String {
        try syncRead { db in

            guard let row = try Row.fetchOne(db, sql: """
                SELECT
                  (SELECT COUNT(*) FROM ppgHrSample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS pc,
                  (SELECT COALESCE(MAX(ts), 0) FROM ppgHrSample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS pm,
                  rr.rc AS rc, rr.rm AS rm, rr.w5 AS w5, rr.w7 AS w7,
                  rr.w4h AS w4h,
                  COALESCE((SELECT QUOTE(brand) || ':' || QUOTE(model) FROM pairedDevice
                            WHERE id = :d), 'absent') AS registry,
                  (SELECT COUNT(*) FROM respSample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS xc,
                  (SELECT COALESCE(MAX(ts), 0) FROM respSample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS xm,
                  (SELECT COUNT(*) FROM spo2Sample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS oc,
                  (SELECT COALESCE(MAX(ts), 0) FROM spo2Sample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS om,
                  (SELECT COUNT(*) FROM gravitySample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS gc,
                  (SELECT COALESCE(MAX(ts), 0) FROM gravitySample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS gm,
                  (SELECT COUNT(*) FROM stepSample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS zc,
                  (SELECT COALESCE(MAX(ts), 0) FROM stepSample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS zm,
                  (SELECT COUNT(*) FROM skinTempSample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS tc,
                  (SELECT COALESCE(MAX(ts), 0) FROM skinTempSample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS tm,
                  (SELECT COUNT(*) FROM sleepStateSample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS bc,
                  (SELECT COALESCE(MAX(ts), 0) FROM sleepStateSample WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS bm,
                  (SELECT COUNT(*) FROM event WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS ec,
                  (SELECT COALESCE(MAX(ts), 0) FROM event WHERE deviceId = :d AND ts >= :f AND ts <= :t) AS em
                FROM (SELECT
                        COUNT(CASE WHEN srcChannel IS NULL OR srcChannel <> :rrx THEN 1 END) AS rc,
                        COALESCE(MAX(CASE WHEN srcChannel IS NULL OR srcChannel <> :rrx THEN ts END), 0) AS rm,
                        COUNT(CASE WHEN srcChannel = 5 THEN 1 END) AS w5,
                        COUNT(CASE WHEN srcChannel = 7 THEN 1 END) AS w7,
                        COUNT(CASE WHEN srcChannel = :whoop4Historical THEN 1 END) AS w4h
                      FROM rrInterval WHERE deviceId = :d AND ts >= :f AND ts <= :t
                        AND (tsSuspect IS NULL OR tsSuspect <> 1)) AS rr
                """, arguments: ["d": deviceId, "f": from, "t": to,
                                 "rrx": RRSourceChannel.spo2Ibi.rawValue,
                                 "whoop4Historical": RRSourceChannel.whoop4Historical.rawValue]) else { return "" }
            let keys = ["p", "r", "x", "o", "g", "z", "t", "b", "e"]
            let parts = keys.map { key -> String in
                let count: Int = row[key + "c"], maxTs: Int = row[key + "m"]
                return "\(key)\(count):\(maxTs)"
            }
            let historyCount: Int = row["w5"]
            let registry: String = row["registry"]
            let strictRR = try Self.isWhoop5RRSource(db: db, deviceId: deviceId)
            return "s5|" + parts.joined(separator: "|") + "|w5\(historyCount)|w7\(row["w7"] as Int)"
                + "|w4h\(row["w4h"] as Int)|registry\(registry)|rr5=\(strictRR)"
        }
    }

    public func hrWindowStats(primaryId: String, secondaryId: String,
                              from: Int, to: Int) async throws -> HRWindowStats {
        try syncRead { db in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT COUNT(*) AS n, AVG(bpm) AS avg, MAX(bpm) AS max FROM (
                    SELECT ts, MIN(pri), bpm FROM (
                        SELECT ts, bpm, 0 AS pri FROM hrSample
                        WHERE deviceId = ? AND ts >= ? AND ts <= ?
                        UNION ALL
                        SELECT p.ts, CAST(ROUND(p.bpm) AS INTEGER), 0 FROM ppgHrSample p
                        WHERE p.deviceId = ? AND p.ts >= ? AND p.ts <= ?
                          AND NOT EXISTS (SELECT 1 FROM hrSample h
                                          WHERE h.deviceId = p.deviceId AND h.ts = p.ts)
                        UNION ALL
                        SELECT ts, bpm, 1 FROM hrSample
                        WHERE deviceId = ? AND ts >= ? AND ts <= ?
                        UNION ALL
                        SELECT p.ts, CAST(ROUND(p.bpm) AS INTEGER), 1 FROM ppgHrSample p
                        WHERE p.deviceId = ? AND p.ts >= ? AND p.ts <= ?
                          AND NOT EXISTS (SELECT 1 FROM hrSample h
                                          WHERE h.deviceId = p.deviceId AND h.ts = p.ts)
                    ) GROUP BY ts
                )
                """, arguments: [primaryId, from, to, primaryId, from, to,
                                 secondaryId, from, to, secondaryId, from, to])
            else { return HRWindowStats(n: 0, avg: nil, max: nil) }
            return HRWindowStats(n: row["n"], avg: row["avg"], max: row["max"])
        }
    }

    public func hrBuckets(deviceId: String, from: Int, to: Int, bucketSeconds: Int) async throws -> [HRBucket] {
        let bucket = max(1, bucketSeconds)
        return try syncRead { db in

            try Row.fetchAll(db, sql: """
                SELECT (ts / ?) * ? AS bucket, AVG(bpm) AS avgBpm, MIN(conf) AS minConf,
                       MIN(bpm) AS minBpm, MAX(bpm) AS maxBpm FROM (
                    SELECT ts, bpm, 1.0 AS conf FROM hrSample
                    WHERE deviceId = ? AND ts >= ? AND ts <= ? AND bpm > 0
                    UNION ALL
                    SELECT p.ts, p.bpm, p.conf FROM ppgHrSample p
                    WHERE p.deviceId = ? AND p.ts >= ? AND p.ts <= ? AND p.bpm > 0
                      AND NOT EXISTS (
                        SELECT 1 FROM hrSample h
                        WHERE h.deviceId = p.deviceId AND h.ts = p.ts)
                )
                GROUP BY ts / ?
                ORDER BY bucket ASC
                """, arguments: [bucket, bucket,
                                 deviceId, from, to,
                                 deviceId, from, to,
                                 bucket])
                .map { HRBucket(ts: $0["bucket"], bpm: $0["avgBpm"],
                                minBpm: $0["minBpm"], maxBpm: $0["maxBpm"],
                                conf: $0["minConf"] ?? 1.0) }
        }
    }

    static let scorableOuraChannels = "(1, 3, 4)"

    public func rrIntervals(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [RRInterval] {
        try await rrIntervals(deviceId: deviceId, from: from, to: to, limit: limit,
                              unlabelledAliasOfWhoop5: false)
    }

    public func rrIntervals(deviceId: String, from: Int, to: Int, limit: Int,
                            unlabelledAliasOfWhoop5: Bool) async throws -> [RRInterval] {
        try syncRead { db in
            let strictWhoop5 = try Self.isWhoop5RRSource(db: db, deviceId: deviceId,
                unlabelledAliasOfWhoop5: unlabelledAliasOfWhoop5)

            let strictWhoop4History: Bool
            if strictWhoop5 { strictWhoop4History = false }
            else {
                if try Self.isWhoop4RRSource(db: db, deviceId: deviceId) { strictWhoop4History = true }
                else {

                    strictWhoop4History = try Bool.fetchOne(db,
                        sql: "SELECT EXISTS(SELECT 1 FROM rrInterval WHERE +deviceId = ? AND srcChannel = ?)",
                        arguments: [deviceId, RRSourceChannel.whoop4Historical.rawValue]) ?? false
                }
            }
            let whoop5SourcePredicate = """
                srcChannel = (SELECT MIN(srcChannel) FROM rrInterval
                    WHERE deviceId = :d AND ts >= :f AND ts <= :t AND srcChannel IN \(Self.scorableWhoop5Channels)
                    AND (tsSuspect IS NULL OR tsSuspect <> 1))
                """

            let sql: String
            if strictWhoop4History {
                sql = """
                    WITH whoop4HourChoice AS MATERIALIZED (
                        SELECT ts / 3600 AS hour,
                               MIN(CASE WHEN srcChannel = :whoop4Historical THEN 1
                                        WHEN srcChannel = :whoop4Realtime THEN 2
                                        WHEN srcChannel = :whoop4Standard THEN 3
                                        WHEN srcChannel IS NULL THEN 4 END) AS sourceChoice
                        FROM rrInterval
                        WHERE deviceId = :d
                          AND ts >= (:f / 3600) * 3600
                          AND ts < ((:t / 3600) + 1) * 3600
                          AND (tsSuspect IS NULL OR tsSuspect <> 1)
                          AND (srcChannel IS NULL OR srcChannel IN
                               (:whoop4Historical, :whoop4Realtime, :whoop4Standard))
                        GROUP BY ts / 3600
                    )
                    SELECT r.ts, r.rrMs, r.srcChannel, r.ord, r.seq FROM rrInterval r
                    JOIN whoop4HourChoice h ON h.hour = r.ts / 3600
                    WHERE r.deviceId = :d AND r.ts >= :f AND r.ts <= :t
                      AND (r.srcChannel IS NULL OR r.srcChannel <> :rrx)
                      AND ((r.srcChannel = :whoop4Historical AND h.sourceChoice = 1)
                           OR (r.srcChannel = :whoop4Realtime AND h.sourceChoice = 2)
                           OR (r.srcChannel = :whoop4Standard AND h.sourceChoice = 3)
                           OR (r.srcChannel IS NULL AND h.sourceChoice = 4))
                      AND (r.tsSuspect IS NULL OR r.tsSuspect <> 1)
                    ORDER BY r.ts ASC, r.ord ASC, r.rrMs ASC, r.seq ASC LIMIT :lim
                    """
            } else if strictWhoop5 {
                sql = """
                    SELECT ts, rrMs, srcChannel, ord, seq FROM rrInterval
                    WHERE deviceId = :d AND ts >= :f AND ts <= :t
                    AND (srcChannel IS NULL OR srcChannel <> :rrx)
                    AND \(whoop5SourcePredicate)
                    AND (tsSuspect IS NULL OR tsSuspect <> 1)   -- exclude future-stamped (#1073) and 500 ms fill (#2371) beats
                    ORDER BY ts ASC, ord ASC, rrMs ASC, seq ASC LIMIT :lim
                    """
            } else {

                sql = """
                    WITH ouraHourChoice AS MATERIALIZED (
                        SELECT ts / 3600 AS hour, SUM(srcChannel = 1) > SUM(srcChannel <> 1) AS keepGreen
                        FROM rrInterval
                        WHERE deviceId = :d AND ts >= :f AND ts <= :t AND srcChannel IN \(Self.scorableOuraChannels)
                          AND (tsSuspect IS NULL OR tsSuspect <> 1)
                        GROUP BY ts / 3600
                    )
                    SELECT ts, rrMs, srcChannel, ord, seq FROM rrInterval
                    LEFT JOIN ouraHourChoice h ON h.hour = rrInterval.ts / 3600
                    WHERE deviceId = :d AND ts >= :f AND ts <= :t
                    AND (srcChannel IS NULL OR srcChannel <> :rrx)
                    AND (srcChannel IS NULL OR srcChannel NOT IN \(Self.scorableOuraChannels)
                         OR (srcChannel = 1) = h.keepGreen)
                    AND (tsSuspect IS NULL OR tsSuspect <> 1)   -- exclude future-stamped (#1073) and 500 ms fill (#2371) beats
                    ORDER BY ts ASC, ord ASC, rrMs ASC, seq ASC LIMIT :lim
                    """
            }
            let rows = try Row.fetchAll(db, sql: sql,
                                        arguments: ["d": deviceId, "f": from, "t": to,
                                                    "rrx": RRSourceChannel.spo2Ibi.rawValue,
                                                    "whoop4Historical": RRSourceChannel.whoop4Historical.rawValue,
                                                    "whoop4Realtime": RRSourceChannel.whoop4Realtime.rawValue,
                                                    "whoop4Standard": RRSourceChannel.whoop4Standard.rawValue,
                                                    "lim": limit])
                .map { row in
                    RRInterval(ts: row[0], rrMs: row[1],
                               srcChannel: (row[2] as Int?).flatMap(RRSourceChannel.init(rawValue:)),
                               ord: row[3] as Int?, seq: row[4])
                }

            return OuraRedrainCollapse.withoutRedrainedRuns(rows)
        }
    }

    public func rawRrIntervals(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [RRInterval] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts, rrMs, srcChannel, ord, seq FROM rrInterval
                WHERE deviceId = :d AND ts >= :f AND ts <= :t
                AND (srcChannel IS NULL OR srcChannel <> :rrx)
                AND (tsSuspect IS NULL OR tsSuspect <> 1)
                ORDER BY ts ASC, ord ASC, rrMs ASC, seq ASC LIMIT :lim
                """, arguments: ["d": deviceId, "f": from, "t": to,
                                 "rrx": RRSourceChannel.spo2Ibi.rawValue, "lim": limit])
                .map { row in
                    RRInterval(ts: row[0], rrMs: row[1],
                               srcChannel: (row[2] as Int?).flatMap(RRSourceChannel.init(rawValue:)),
                               ord: row[3] as Int?, seq: row[4])
                }
        }
    }

    public func events(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [WhoopEvent] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts, kind, payloadJSON FROM event
                WHERE deviceId = ? AND ts >= ? AND ts <= ?
                ORDER BY ts ASC, kind ASC LIMIT ?
                """, arguments: [deviceId, from, to, limit])
                .map { row in
                    let json: String = row["payloadJSON"]
                    let payload = (try? WhoopStore.eventDecoder.decode(
                        [String: ParsedValue].self,
                        from: Data(json.utf8))) ?? [:]
                    return WhoopEvent(ts: row["ts"], kind: row["kind"], payload: payload)
                }
        }
    }

    public func latestBattery(deviceId: String) async throws -> (ts: Int, soc: Double?, charging: Bool?)? {
        try syncRead { db in
            try Row.fetchOne(db, sql: """
                SELECT ts, soc, charging FROM battery
                WHERE deviceId = ?
                ORDER BY ts DESC LIMIT 1
                """, arguments: [deviceId])
                .map { (ts: $0["ts"], soc: $0["soc"], charging: $0["charging"]) }
        }
    }

    public func batterySamples(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [BatterySample] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts, soc, mv FROM battery
                WHERE deviceId = ? AND ts >= ? AND ts <= ?
                ORDER BY ts ASC LIMIT ?
                """, arguments: [deviceId, from, to, limit])
                .map { BatterySample(ts: $0["ts"], soc: $0["soc"], mv: $0["mv"]) }
        }
    }

    public func spo2Samples(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [SpO2Sample] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts, red, ir FROM spo2Sample
                WHERE deviceId = ? AND ts >= ? AND ts <= ?
                ORDER BY ts ASC LIMIT ?
                """, arguments: [deviceId, from, to, limit])
                .map { SpO2Sample(ts: $0[0], red: $0[1], ir: $0[2]) }
        }
    }

    public func skinTempSamples(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [SkinTempSample] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts, raw, aux1Raw, aux2Raw FROM skinTempSample
                WHERE deviceId = ? AND ts >= ? AND ts <= ?
                ORDER BY ts ASC LIMIT ?
                """, arguments: [deviceId, from, to, limit])

                .map { SkinTempSample(ts: $0[0], raw: $0[1], aux1Raw: $0[2], aux2Raw: $0[3]) }
        }
    }

    public func stepSamples(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [StepSample] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts, counter, activityClass FROM stepSample
                WHERE deviceId = ? AND ts >= ? AND ts <= ?
                ORDER BY ts ASC LIMIT ?
                """, arguments: [deviceId, from, to, limit])

                .map { StepSample(ts: $0[0], counter: $0[1], activityClass: $0[2]) }
        }
    }

    public func stepSamplesPage(deviceId: String, afterExclusive: Int, endExclusive: Int,
                                limit: Int) async throws -> [StepSample] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts, counter, activityClass FROM stepSample
                WHERE deviceId = ? AND ts > ? AND ts < ?
                ORDER BY ts ASC LIMIT ?
                """, arguments: [deviceId, afterExclusive, endExclusive, limit]).map {
                    StepSample(ts: $0[0], counter: $0[1], activityClass: $0[2])
                }
        }
    }

    public func stepSampleBefore(deviceId: String, before: Int) async throws -> StepSample? {
        try syncRead { db in
            try Row.fetchOne(db, sql: """
                SELECT ts, counter, activityClass FROM stepSample
                WHERE deviceId = ? AND ts < ? ORDER BY ts DESC LIMIT 1
                """, arguments: [deviceId, before]).map {
                    StepSample(ts: $0[0], counter: $0[1], activityClass: $0[2])
                }
        }
    }

    public func hasStepActivityClasses(deviceId: String, from: Int, to: Int) async throws -> Bool {
        try syncRead { db in
            try Int.fetchOne(db, sql: """
                SELECT EXISTS(SELECT 1 FROM stepSample
                WHERE deviceId = ? AND ts >= ? AND ts < ? AND activityClass IS NOT NULL)
                """, arguments: [deviceId, from, to]) == 1
        }
    }

    public func stepTimestampCoverage(deviceId: String, from: Int, to: Int) async throws
        -> (first: Int?, last: Int?) {
        try syncRead { db in
            let row = try Row.fetchOne(db, sql: """
                SELECT MIN(ts) AS firstTs, MAX(ts) AS lastTs FROM stepSample
                WHERE deviceId = ? AND ts >= ? AND ts < ?
                """, arguments: [deviceId, from, to])
            return (row?["firstTs"], row?["lastTs"])
        }
    }

    public func stepDataRevisionSignature(deviceId: String, from: Int, to: Int) async -> String {
        "\(revisionInstanceToken):\(deviceId):\(stepDataRevision.signature(deviceId: deviceId, from: from, to: to))"
    }

    public func stepDiagnosticMotionCounts(deviceId: String, from: Int, to: Int) async throws
        -> (gravity: Int, aux: Int) {
        try syncRead { db in
            let gravity = try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM gravitySample WHERE deviceId = ? AND ts >= ? AND ts < ?
                """, arguments: [deviceId, from, to]) ?? 0
            let aux = try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM v18AuxSample WHERE deviceId = ? AND ts >= ? AND ts < ?
                """, arguments: [deviceId, from, to]) ?? 0
            return (gravity, aux)
        }
    }

    public func respSamples(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [RespSample] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts, raw FROM respSample
                WHERE deviceId = ? AND ts >= ? AND ts <= ?
                ORDER BY ts ASC LIMIT ?
                """, arguments: [deviceId, from, to, limit])
                .map { RespSample(ts: $0[0], raw: $0[1]) }
        }
    }

    public struct StreamPresence: Sendable, Equatable {
        public let hr: Bool, rr: Bool, gravity: Bool, steps: Bool
        public init(hr: Bool, rr: Bool, gravity: Bool, steps: Bool) {
            self.hr = hr; self.rr = rr; self.gravity = gravity; self.steps = steps
        }
    }

    public func streamPresence(deviceId: String, from: Int, to: Int) async throws -> StreamPresence {
        try syncRead { db in
            let row = try Row.fetchOne(db, sql: """
                SELECT
                  EXISTS(SELECT 1 FROM hrSample WHERE deviceId = ? AND ts >= ? AND ts <= ?) AS hr,
                  EXISTS(SELECT 1 FROM rrInterval WHERE deviceId = ? AND ts >= ? AND ts <= ?) AS rr,
                  EXISTS(SELECT 1 FROM gravitySample WHERE deviceId = ? AND ts >= ? AND ts <= ?) AS gravity,
                  EXISTS(SELECT 1 FROM stepSample WHERE deviceId = ? AND ts >= ? AND ts <= ?) AS steps
                """, arguments: [deviceId, from, to, deviceId, from, to,
                                 deviceId, from, to, deviceId, from, to])
            return StreamPresence(
                hr: (row?["hr"] ?? 0) != 0, rr: (row?["rr"] ?? 0) != 0,
                gravity: (row?["gravity"] ?? 0) != 0, steps: (row?["steps"] ?? 0) != 0)
        }
    }

    public func rawSampleCountsByDevice(from: Int, to: Int) async throws -> [(String, Int)] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT deviceId, SUM(n) AS total FROM (
                    SELECT deviceId, COUNT(*) AS n FROM hrSample WHERE ts >= ? AND ts <= ? GROUP BY deviceId
                    UNION ALL
                    SELECT deviceId, COUNT(*) AS n FROM ppgHrSample WHERE ts >= ? AND ts <= ? GROUP BY deviceId
                    UNION ALL
                    SELECT deviceId, COUNT(*) AS n FROM gravitySample WHERE ts >= ? AND ts <= ? GROUP BY deviceId
                )
                GROUP BY deviceId
                """, arguments: [from, to, from, to, from, to])
            .map { row -> (String, Int) in

                let d: String = row["deviceId"]
                let t: Int = row["total"]
                return (d, t)
            }
            .filter { !$0.0.isEmpty && $0.1 > 0 }
        }
    }

    public func gravitySamples(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [GravitySample] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts, x, y, z, dynAccel FROM gravitySample
                WHERE deviceId = ? AND ts >= ? AND ts <= ?
                ORDER BY ts ASC LIMIT ?
                """, arguments: [deviceId, from, to, limit])

                .map { GravitySample(ts: $0[0], x: $0[1], y: $0[2], z: $0[3], dynAccel: $0[4]) }
        }
    }

    public func dynAccelMinuteMeans(deviceIds: [String], from: Int, to: Int) async throws -> [(minute: Int, mean: Double)] {
        guard !deviceIds.isEmpty else { return [] }
        let marks = Array(repeating: "?", count: deviceIds.count).joined(separator: ",")
        return try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts / 60 AS m, AVG(dynAccel) AS v FROM gravitySample
                WHERE deviceId IN (\(marks)) AND ts >= ? AND ts < ? AND dynAccel IS NOT NULL
                GROUP BY m ORDER BY m
                """, arguments: StatementArguments(deviceIds.map { $0 as DatabaseValueConvertible } + [from, to]))
                .map { (minute: $0["m"] as Int, mean: $0["v"] as Double) }
        }
    }

    public func latestHRSampleTs(deviceId: String) async throws -> Int? {
        try syncRead { db in
            try Int.fetchOne(db, sql: """
                SELECT MAX(m) FROM (
                    SELECT (SELECT MAX(ts) FROM hrSample WHERE deviceId = ?) AS m
                    UNION ALL
                    SELECT (SELECT MAX(ts) FROM ppgHrSample WHERE deviceId = ?)
                )
                """, arguments: [deviceId, deviceId])
        }
    }

    public func storageRowCounts() async throws -> [String: Int] {
        try syncRead { db in
            var out: [String: Int] = [:]
            for (key, table) in Self.rawTableKeys {
                if let n = try? Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") { out[key] = n }
            }
            return out
        }
    }

    public func storageByteEstimates(sampleRows: Int = 500,
                                     rowCounts: [String: Int]? = nil) async throws -> [String: Int] {
        try syncRead { db in
            var out: [String: Int] = [:]
            for (key, table) in Self.rawTableKeys {
                let known = rowCounts?[key]
                guard let rows = known ?? (try? Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)")),
                      rows > 0
                else { continue }
                let cols = try? Row.fetchAll(db, sql: "PRAGMA table_info(\(table))")
                guard let cols, !cols.isEmpty else { continue }

                let terms = cols.compactMap { c -> String? in
                    guard let name = c["name"] as String? else { return nil }
                    let q = "\"\(name)\""
                    return "(CASE WHEN \(q) IS NULL THEN 0 "
                        + "WHEN typeof(\(q)) IN ('text','blob') THEN length(CAST(\(q) AS BLOB)) "
                        + "ELSE 8 END)"
                }
                guard !terms.isEmpty else { continue }
                let sql = "SELECT AVG(n) FROM (SELECT (\(terms.joined(separator: " + "))) AS n "

                    + "FROM \(table) LIMIT \(max(1, sampleRows)))"
                if let mean = try? Double.fetchOne(db, sql: sql), mean.isFinite, mean >= 0 {
                    out[key] = Int((mean * Double(rows)).rounded())
                }
            }
            return out
        }
    }

    static let rawTableKeys: [(String, String)] = [
        ("hr", "hrSample"), ("rr", "rrInterval"), ("events", "event"), ("battery", "battery"),
        ("spo2", "spo2Sample"), ("skinTemp", "skinTempSample"), ("resp", "respSample"),
        ("gravity", "gravitySample"), ("steps", "stepSample"), ("ppgHr", "ppgHrSample"),
        ("sleepState", "sleepStateSample"), ("ppgWaveform", "ppgWaveformSample"),
        ("v18Aux", "v18AuxSample"),
    ]

    public func rawOutboxStats() async throws -> (batches: Int, bytes: Int) {
        try syncRead { try Self.rawOutbox($0) }
    }

    private static func rawOutbox(_ db: Database) throws -> (batches: Int, bytes: Int) {
        let batches = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM rawBatch") ?? 0
        let bytes = try Int.fetchOne(db, sql: "SELECT COALESCE(SUM(byteSize), 0) FROM rawBatch") ?? 0
        return (batches, bytes)
    }

    public func storageStats() async throws -> (decodedRows: Int, rawBatches: Int, rawBytes: Int) {
        try syncRead { db in

            var decoded = 0
            for (_, t) in Self.rawTableKeys {
                decoded += try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(t)") ?? 0
            }
            let outbox = try Self.rawOutbox(db)
            return (decoded, outbox.batches, outbox.bytes)
        }
    }
}
