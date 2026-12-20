import Foundation
import GRDB

public struct CachedSleepSession: Equatable, Codable {
    public let startTs: Int
    public let endTs: Int
    public let efficiency: Double?
    public let restingHr: Int?
    public let avgHrv: Double?
    public let stagesJSON: String?

    public let userEdited: Bool

    public let startTsAdjusted: Int?

    public var effectiveStartTs: Int { startTsAdjusted ?? startTs }

    public let stagingSparse: Bool?

    public let deviceId: String?
    public init(startTs: Int, endTs: Int, efficiency: Double?, restingHr: Int?,
                avgHrv: Double?, stagesJSON: String?, userEdited: Bool = false,
                startTsAdjusted: Int? = nil, stagingSparse: Bool? = nil,
                deviceId: String? = nil) {
        self.startTs = startTs; self.endTs = endTs
        self.efficiency = efficiency; self.restingHr = restingHr
        self.avgHrv = avgHrv; self.stagesJSON = stagesJSON
        self.userEdited = userEdited
        self.startTsAdjusted = startTsAdjusted
        self.deviceId = deviceId
        self.stagingSparse = stagingSparse
    }

    public func withStartTs(_ newStartTs: Int) -> CachedSleepSession {
        CachedSleepSession(startTs: newStartTs, endTs: endTs, efficiency: efficiency, restingHr: restingHr,
                           avgHrv: avgHrv, stagesJSON: stagesJSON, userEdited: userEdited,
                           startTsAdjusted: startTsAdjusted, stagingSparse: stagingSparse,

                           deviceId: deviceId)
    }
}

public struct DailyMetric: Equatable, Codable {
    public let day: String
    public let totalSleepMin: Double?
    public let efficiency: Double?
    public let deepMin: Double?
    public let remMin: Double?
    public let lightMin: Double?
    public let disturbances: Int?
    public let restingHr: Int?
    public let avgHrv: Double?
    public let recovery: Double?
    public let strain: Double?
    public let exerciseCount: Int?

    public let spo2Pct: Double?
    public let skinTempDevC: Double?
    public let respRateBpm: Double?

    public let steps: Int?
    public let activeKcalEst: Double?

    public let spo2Red: Int?
    public let spo2Ir: Int?

    public let avgSdnn: Double?

    public let skinTempC: Double?

    public let sleepHrOnly: Bool?
    public init(day: String, totalSleepMin: Double?, efficiency: Double?, deepMin: Double?,
                remMin: Double?, lightMin: Double?, disturbances: Int?, restingHr: Int?,
                avgHrv: Double?, recovery: Double?, strain: Double?, exerciseCount: Int?,
                spo2Pct: Double? = nil, skinTempDevC: Double? = nil, respRateBpm: Double? = nil,
                steps: Int? = nil, activeKcalEst: Double? = nil,
                spo2Red: Int? = nil, spo2Ir: Int? = nil, avgSdnn: Double? = nil,
                skinTempC: Double? = nil,
                sleepHrOnly: Bool? = nil) {
        self.day = day; self.totalSleepMin = totalSleepMin; self.efficiency = efficiency
        self.deepMin = deepMin; self.remMin = remMin; self.lightMin = lightMin
        self.disturbances = disturbances; self.restingHr = restingHr; self.avgHrv = avgHrv
        self.recovery = recovery; self.strain = strain; self.exerciseCount = exerciseCount
        self.spo2Pct = spo2Pct; self.skinTempDevC = skinTempDevC; self.respRateBpm = respRateBpm
        self.steps = steps; self.activeKcalEst = activeKcalEst
        self.spo2Red = spo2Red; self.spo2Ir = spo2Ir; self.avgSdnn = avgSdnn
        self.skinTempC = skinTempC
        self.sleepHrOnly = sleepHrOnly
    }

    public nonisolated static func lastVitalsDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        days.last(where: { ($0.avgHrv != nil || $0.restingHr != nil || $0.respRateBpm != nil) && $0.day < todayKey })
    }

    public nonisolated static func lastSpo2Day(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        days.last(where: { $0.spo2Pct != nil && $0.day < todayKey })
    }

    public nonisolated static func lastSkinTempDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        days.last(where: { $0.skinTempDevC != nil && $0.day < todayKey })
    }

    public nonisolated static func lastSkinTempReadingDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        days.last(where: { ($0.skinTempC != nil || $0.skinTempDevC != nil) && $0.day < todayKey })
    }

    public nonisolated static func lastHrvDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        days.last(where: { $0.avgHrv != nil && $0.day < todayKey })
    }

    public nonisolated static func lastRestingHrDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        days.last(where: { $0.restingHr != nil && $0.day < todayKey })
    }
}

extension WhoopStore {

    @discardableResult
    public func upsertSleepSessions(_ sessions: [CachedSleepSession], deviceId: String) async throws -> Int {
        try syncWrite { db in
            var n = 0

            var changedInputTimestamps = Set<Int>()
            let isComputedNamespace = deviceId.hasSuffix("-noop")
            for s in sessions {

                let tracksAnalysisInput = !isComputedNamespace || s.userEdited
                let before = tracksAnalysisInput
                    ? try Self.storedSleepSession(db, deviceId: deviceId, startTs: s.startTs)
                    : nil
                if !s.userEdited, let existing = try Self.storedSleepSession(db, deviceId: deviceId, startTs: s.startTs),
                   !existing.userEdited {
                    let candidate = CachedSleepSession(startTs: s.startTs, endTs: s.endTs, efficiency: nil,
                                                       restingHr: nil, avgHrv: nil, stagesJSON: s.stagesJSON)
                    if SleepMerge.richness(candidate) < SleepMerge.richness(existing) {
                        continue
                    }
                }
                try db.execute(sql: """
                    INSERT INTO sleepSession
                        (deviceId, startTs, endTs, efficiency, restingHr, avgHrv, stagesJSON,
                         userEdited, startTsAdjusted, stagingSparse)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(deviceId, startTs) DO UPDATE SET
                        -- A user-corrected night keeps its hand-set bed/wake times and stage breakdown;
                        -- a recompute/import refresh (this path) updates only the derived vitals. The
                        -- `userEdited` flag is preserved, never cleared here, so a later strap re-sync
                        -- can't revert a correction (the dedicated edit path is `applySleepEdit`).
                        endTs = CASE WHEN sleepSession.userEdited THEN sleepSession.endTs ELSE excluded.endTs END,
                        efficiency = excluded.efficiency,
                        restingHr = excluded.restingHr,
                        avgHrv = excluded.avgHrv,
                        stagesJSON = CASE WHEN sleepSession.userEdited THEN sleepSession.stagesJSON ELSE excluded.stagesJSON END,
                        startTsAdjusted = CASE WHEN sleepSession.userEdited THEN sleepSession.startTsAdjusted ELSE excluded.startTsAdjusted END,
                        userEdited = sleepSession.userEdited,
                        -- Derived from the day's motion coverage, so a recompute always refreshes it.
                        stagingSparse = excluded.stagingSparse
                    """, arguments: [deviceId, s.startTs, s.endTs, s.efficiency,
                                     s.restingHr, s.avgHrv, s.stagesJSON, s.userEdited, s.startTsAdjusted,
                                     s.stagingSparse])
                n += db.changesCount
                if tracksAnalysisInput,
                   let after = try Self.storedSleepSession(db, deviceId: deviceId, startTs: s.startTs),
                   before != after {
                    changedInputTimestamps.formUnion([
                        before?.effectiveStartTs ?? after.effectiveStartTs,
                        before?.endTs ?? after.endTs,
                        after.effectiveStartTs,
                        after.endTs,
                    ])
                }
            }
            try Self.markAnalysisInputsChanged(db, deviceId: deviceId,
                                               timestamps: changedInputTimestamps)
            return n
        }
    }

    private static func storedSleepSession(_ db: Database, deviceId: String, startTs: Int) throws -> CachedSleepSession? {
        guard let row = try Row.fetchOne(db, sql: """
            SELECT endTs, stagesJSON, userEdited FROM sleepSession WHERE deviceId = ? AND startTs = ?
            """, arguments: [deviceId, startTs]) else { return nil }
        return CachedSleepSession(startTs: startTs, endTs: row["endTs"], efficiency: nil, restingHr: nil,
                                  avgHrv: nil, stagesJSON: row["stagesJSON"], userEdited: row["userEdited"],
                                  deviceId: deviceId)
    }

    @discardableResult
    public func applySleepEdit(deviceId: String, detectedStartTs: Int, newStartTs: Int, newEndTs: Int,
                               stagesJSON: String? = nil) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                UPDATE sleepSession
                SET startTsAdjusted = ?, endTs = ?, stagesJSON = COALESCE(?, stagesJSON), userEdited = 1
                WHERE deviceId = ? AND startTs = ?
                """, arguments: [newStartTs, newEndTs, stagesJSON, deviceId, detectedStartTs])
            return db.changesCount
        }
    }

    @discardableResult
    public func deleteSleepSession(deviceId: String, startTs: Int) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM sleepSession WHERE deviceId = ? AND startTs = ?",
                           arguments: [deviceId, startTs])
            return db.changesCount
        }
    }

    @discardableResult
    public func insertManualSleepSession(deviceId: String, startTs: Int, endTs: Int,
                                         efficiency: Double?, stagesJSON: String?) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO sleepSession
                    (deviceId, startTs, endTs, efficiency, restingHr, avgHrv, stagesJSON,
                     userEdited, startTsAdjusted)
                VALUES (?, ?, ?, ?, NULL, NULL, ?, 1, NULL)
                ON CONFLICT(deviceId, startTs) DO NOTHING
                """, arguments: [deviceId, startTs, endTs, efficiency, stagesJSON])
            return db.changesCount
        }
    }

    @discardableResult
    public func updateSleepStages(deviceId: String, detectedStartTs: Int, stagesJSON: String) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                UPDATE sleepSession
                SET stagesJSON = ?
                WHERE deviceId = ? AND startTs = ? AND userEdited = 1
                """, arguments: [stagesJSON, deviceId, detectedStartTs])
            return db.changesCount
        }
    }

    @discardableResult
    public func persistSessionMotion(deviceId: String, sessionStart: Int, motionEpochs: [Double]) async throws -> Int {
        let json = motionEpochs.isEmpty ? nil : Self.encodeDoubleArray(motionEpochs)
        return try syncWrite { db in
            try db.execute(sql: """
                UPDATE sleepSession SET motionJSON = ?
                WHERE deviceId = ? AND startTs = ?
                """, arguments: [json, deviceId, sessionStart])
            return db.changesCount
        }
    }

    public func sessionMotion(deviceId: String, sessionStart: Int) async throws -> [Double]? {
        try syncRead { db in
            let json = try String.fetchOne(db, sql: """
                SELECT motionJSON FROM sleepSession WHERE deviceId = ? AND startTs = ?
                """, arguments: [deviceId, sessionStart])
            return json.flatMap(Self.decodeDoubleArray)
        }
    }

    @discardableResult
    public func persistSessionSleepState(deviceId: String, sessionStart: Int, states: [Int]) async throws -> Int {
        let json = states.isEmpty ? nil : Self.encodeIntArray(states)
        return try syncWrite { db in
            try db.execute(sql: """
                UPDATE sleepSession SET sleepStateJSON = ?
                WHERE deviceId = ? AND startTs = ?
                """, arguments: [json, deviceId, sessionStart])
            return db.changesCount
        }
    }

    public func sessionSleepState(deviceId: String, sessionStart: Int) async throws -> [Int]? {
        try syncRead { db in
            let json = try String.fetchOne(db, sql: """
                SELECT sleepStateJSON FROM sleepSession WHERE deviceId = ? AND startTs = ?
                """, arguments: [deviceId, sessionStart])
            return json.flatMap(Self.decodeIntArray)
        }
    }

    public func sleepSessionBounds(deviceId: String, from: Int, to: Int) async throws -> [Int: Int] {
        try syncRead { db in
            var out: [Int: Int] = [:]
            let rows = try Row.fetchAll(db, sql: """
                SELECT startTs, endTs FROM sleepSession
                WHERE deviceId = ? AND startTs >= ? AND startTs <= ?
                """, arguments: [deviceId, from, to])
            for row in rows { out[row["startTs"]] = row["endTs"] }
            return out
        }
    }

    public func sessionMotions(deviceId: String, sessionStarts: [Int]) async throws -> [Int: [Double]] {
        guard !sessionStarts.isEmpty else { return [:] }
        return try syncRead { db in
            var out: [Int: [Double]] = [:]
            let uniq = Array(Set(sessionStarts))
            var lo = 0
            while lo < uniq.count {
                let chunk = Array(uniq[lo ..< min(lo + Self.inClauseChunk, uniq.count)])
                lo += Self.inClauseChunk
                let placeholders = chunk.map { _ in "?" }.joined(separator: ",")
                var args: [DatabaseValueConvertible] = [deviceId]
                args.append(contentsOf: chunk)
                let rows = try Row.fetchAll(db, sql: """
                    SELECT startTs, motionJSON FROM sleepSession
                    WHERE deviceId = ? AND startTs IN (\(placeholders)) AND motionJSON IS NOT NULL
                    """, arguments: StatementArguments(args))
                for row in rows {
                    let startTs: Int = row["startTs"]
                    guard let json: String = row["motionJSON"],
                          let arr = Self.decodeDoubleArray(json), !arr.isEmpty else { continue }
                    out[startTs] = arr
                }
            }
            return out
        }
    }

    public func sessionSleepStates(deviceId: String, from: Int, to: Int) async throws -> [Int: [Int]] {
        try syncRead { db in
            var out: [Int: [Int]] = [:]
            let rows = try Row.fetchAll(db, sql: """
                SELECT startTs, sleepStateJSON FROM sleepSession
                WHERE deviceId = ? AND startTs >= ? AND startTs <= ? AND sleepStateJSON IS NOT NULL
                """, arguments: [deviceId, from, to])
            for row in rows {
                let startTs: Int = row["startTs"]
                guard let json: String = row["sleepStateJSON"],
                      let arr = Self.decodeIntArray(json), !arr.isEmpty else { continue }
                out[startTs] = arr
            }
            return out
        }
    }

    static let inClauseChunk = 900

    static func encodeDoubleArray(_ xs: [Double]) -> String? {
        (try? JSONEncoder().encode(xs)).flatMap { String(data: $0, encoding: .utf8) }
    }
    static func decodeDoubleArray(_ json: String) -> [Double]? {
        json.data(using: .utf8).flatMap { try? JSONDecoder().decode([Double].self, from: $0) }
    }
    static func encodeIntArray(_ xs: [Int]) -> String? {
        (try? JSONEncoder().encode(xs)).flatMap { String(data: $0, encoding: .utf8) }
    }
    static func decodeIntArray(_ json: String) -> [Int]? {
        json.data(using: .utf8).flatMap { try? JSONDecoder().decode([Int].self, from: $0) }
    }

    @discardableResult
    public func upsertDailyMetrics(_ days: [DailyMetric], deviceId: String) async throws -> Int {
        try syncWrite { db in
            try Self.upsertDailyMetrics(days, deviceId: deviceId, in: db)
        }
    }

    static func upsertDailyMetrics(_ days: [DailyMetric], deviceId: String, in db: Database) throws -> Int {
        var n = 0
        for d in days {
            try db.execute(sql: """
                INSERT INTO dailyMetric
                    (deviceId, day, totalSleepMin, efficiency, deepMin, remMin, lightMin,
                     disturbances, restingHr, avgHrv, recovery, strain, exerciseCount,
                     spo2Pct, skinTempDevC, respRateBpm, steps, activeKcalEst,
                     spo2Red, spo2Ir, avgSdnn, skinTempC, sleepHrOnly)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(deviceId, day) DO UPDATE SET
                    totalSleepMin = excluded.totalSleepMin,
                    efficiency = excluded.efficiency,
                    deepMin = excluded.deepMin,
                    remMin = excluded.remMin,
                    lightMin = excluded.lightMin,
                    disturbances = excluded.disturbances,
                    restingHr = excluded.restingHr,
                    avgHrv = excluded.avgHrv,
                    recovery = excluded.recovery,
                    strain = excluded.strain,
                    exerciseCount = excluded.exerciseCount,
                    spo2Pct = excluded.spo2Pct,
                    skinTempDevC = excluded.skinTempDevC,
                    respRateBpm = excluded.respRateBpm,
                    steps = excluded.steps,
                    activeKcalEst = excluded.activeKcalEst,
                    spo2Red = excluded.spo2Red,
                    spo2Ir = excluded.spo2Ir,
                    avgSdnn = excluded.avgSdnn,
                    skinTempC = excluded.skinTempC,
                    sleepHrOnly = excluded.sleepHrOnly
                """, arguments: [deviceId, d.day, d.totalSleepMin, d.efficiency, d.deepMin,
                                 d.remMin, d.lightMin, d.disturbances, d.restingHr, d.avgHrv,
                                 d.recovery, d.strain, d.exerciseCount,
                                 d.spo2Pct, d.skinTempDevC, d.respRateBpm,
                                 d.steps, d.activeKcalEst,
                                 d.spo2Red, d.spo2Ir, d.avgSdnn, d.skinTempC, d.sleepHrOnly])
            n += db.changesCount
        }
        return n
    }

    @discardableResult
    public func deleteDailyMetrics(deviceId: String, from: String, to: String) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                DELETE FROM dailyMetric
                WHERE deviceId = ? AND day >= ? AND day <= ?
                """, arguments: [deviceId, from, to])
            return db.changesCount
        }
    }

    @discardableResult
    public func fillSkinTempC(deviceId: String, day: String, skinTempC: Double) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                UPDATE dailyMetric
                SET skinTempC = ?
                WHERE deviceId = ? AND day = ? AND skinTempC IS NULL
                """, arguments: [skinTempC, deviceId, day])
            return db.changesCount
        }
    }

    public func sleepSessions(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [CachedSleepSession] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT startTs, endTs, efficiency, restingHr, avgHrv, stagesJSON, userEdited,
                       startTsAdjusted, stagingSparse FROM sleepSession
                WHERE deviceId = ? AND startTs >= ? AND startTs <= ?
                ORDER BY startTs ASC LIMIT ?
                """, arguments: [deviceId, from, to, limit])
                .map {
                    CachedSleepSession(startTs: $0["startTs"], endTs: $0["endTs"],
                                       efficiency: $0["efficiency"], restingHr: $0["restingHr"],
                                       avgHrv: $0["avgHrv"], stagesJSON: $0["stagesJSON"],
                                       userEdited: $0["userEdited"], startTsAdjusted: $0["startTsAdjusted"],
                                       stagingSparse: $0["stagingSparse"],

                                       deviceId: deviceId)
                }
        }
    }

    public func dailyMetrics(deviceId: String, from: String, to: String) async throws -> [DailyMetric] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT day, totalSleepMin, efficiency, deepMin, remMin, lightMin, disturbances,
                       restingHr, avgHrv, recovery, strain, exerciseCount,
                       spo2Pct, skinTempDevC, respRateBpm, steps, activeKcalEst,
                       spo2Red, spo2Ir, avgSdnn, skinTempC, sleepHrOnly FROM dailyMetric
                WHERE deviceId = ? AND day >= ? AND day <= ?
                ORDER BY day ASC
                """, arguments: [deviceId, from, to])
                .map {
                    DailyMetric(day: $0["day"], totalSleepMin: $0["totalSleepMin"],
                                efficiency: $0["efficiency"], deepMin: $0["deepMin"],
                                remMin: $0["remMin"], lightMin: $0["lightMin"],
                                disturbances: $0["disturbances"], restingHr: $0["restingHr"],
                                avgHrv: $0["avgHrv"], recovery: $0["recovery"],
                                strain: $0["strain"], exerciseCount: $0["exerciseCount"],
                                spo2Pct: $0["spo2Pct"], skinTempDevC: $0["skinTempDevC"],
                                respRateBpm: $0["respRateBpm"],
                                steps: $0["steps"], activeKcalEst: $0["activeKcalEst"],
                                spo2Red: $0["spo2Red"], spo2Ir: $0["spo2Ir"], avgSdnn: $0["avgSdnn"],
                                skinTempC: $0["skinTempC"],
                                sleepHrOnly: $0["sleepHrOnly"])
                }
        }
    }

    public func dailyMetrics(deviceId: String,
                             before day: String,
                             limit: Int) async throws -> [DailyMetric] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT day, totalSleepMin, efficiency, deepMin, remMin, lightMin, disturbances,
                       restingHr, avgHrv, recovery, strain, exerciseCount,
                       spo2Pct, skinTempDevC, respRateBpm, steps, activeKcalEst,
                       spo2Red, spo2Ir, avgSdnn, skinTempC, sleepHrOnly FROM dailyMetric
                WHERE deviceId = ? AND day < ?
                ORDER BY day DESC LIMIT ?
                """, arguments: [deviceId, day, max(0, limit)])
                .map {
                    DailyMetric(day: $0["day"], totalSleepMin: $0["totalSleepMin"],
                                efficiency: $0["efficiency"], deepMin: $0["deepMin"],
                                remMin: $0["remMin"], lightMin: $0["lightMin"],
                                disturbances: $0["disturbances"], restingHr: $0["restingHr"],
                                avgHrv: $0["avgHrv"], recovery: $0["recovery"],
                                strain: $0["strain"], exerciseCount: $0["exerciseCount"],
                                spo2Pct: $0["spo2Pct"], skinTempDevC: $0["skinTempDevC"],
                                respRateBpm: $0["respRateBpm"],
                                steps: $0["steps"], activeKcalEst: $0["activeKcalEst"],
                                spo2Red: $0["spo2Red"], spo2Ir: $0["spo2Ir"], avgSdnn: $0["avgSdnn"],
                                skinTempC: $0["skinTempC"],
                                sleepHrOnly: $0["sleepHrOnly"])
                }
        }
    }
}
