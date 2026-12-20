import Foundation
import GRDB

public struct LiftExerciseRow: Equatable, Codable, Sendable {
    public var id: String
    public var deviceId: String

    public var name: String

    public var primaryMuscle: LiftMuscle?

    public var secondaryMuscles: [LiftMuscle]

    public var createdAt: Int

    public var lastUsedTs: Int?
    public var definitionJSON: String?

    public init(
        id: String,
        deviceId: String,
        name: String,
        primaryMuscle: LiftMuscle?,
        secondaryMuscles: [LiftMuscle] = [],
        createdAt: Int,
        lastUsedTs: Int?,
        definitionJSON: String? = nil
    ) {
        self.id = id
        self.deviceId = deviceId
        self.name = name
        self.primaryMuscle = primaryMuscle
        self.secondaryMuscles = LiftMuscle.decodeList(
            LiftMuscle.encodeList(secondaryMuscles, excluding: primaryMuscle))
        self.createdAt = createdAt
        self.lastUsedTs = lastUsedTs
        self.definitionJSON = definitionJSON
    }

    static func decode(_ row: Row) -> LiftExerciseRow {
        LiftExerciseRow(
            id: row["id"],
            deviceId: row["deviceId"],
            name: row["name"],
            primaryMuscle: LiftMuscle(rawValue: row["primaryMuscle"] ?? ""),
            secondaryMuscles: LiftMuscle.decodeList(row["secondaryMuscles"]),
            createdAt: row["createdAt"],
            lastUsedTs: row["lastUsedTs"],
            definitionJSON: row["definitionJSON"]
        )
    }
}

public struct LiftProgramRow: Equatable, Codable, Sendable {
    public var id: String
    public var deviceId: String
    public var name: String
    public var note: String?

    public var createdAt: Int

    public var updatedAt: Int

    public var archived: Bool

    public init(
        id: String,
        deviceId: String,
        name: String,
        note: String?,
        createdAt: Int,
        updatedAt: Int,
        archived: Bool
    ) {
        self.id = id
        self.deviceId = deviceId
        self.name = name
        self.note = note
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.archived = archived
    }

    static func decode(_ row: Row) -> LiftProgramRow {
        LiftProgramRow(
            id: row["id"],
            deviceId: row["deviceId"],
            name: row["name"],
            note: row["note"],
            createdAt: row["createdAt"],
            updatedAt: row["updatedAt"],
            archived: row["archived"]
        )
    }
}

public struct LiftProgramItemRow: Equatable, Codable, Sendable {
    public var id: String
    public var deviceId: String
    public var programId: String

    public var ord: Int

    public var exercise: String
    public var targetSets: Int?

    public var targetRepsLow: Int?
    public var targetRepsHigh: Int?

    public var targetRpe: Double?

    public var targetWeightKg: Double?

    public var restSec: Int?

    public var note: String?
    public var planJSON: String?

    public init(
        id: String,
        deviceId: String,
        programId: String,
        ord: Int,
        exercise: String,
        targetSets: Int?,
        targetRepsLow: Int?,
        targetRepsHigh: Int?,
        targetRpe: Double?,
        targetWeightKg: Double?,
        restSec: Int?,
        note: String?,
        planJSON: String? = nil
    ) {
        self.id = id
        self.deviceId = deviceId
        self.programId = programId
        self.ord = ord
        self.exercise = exercise
        self.targetSets = targetSets
        self.targetRepsLow = targetRepsLow
        self.targetRepsHigh = targetRepsHigh
        self.targetRpe = targetRpe
        self.targetWeightKg = targetWeightKg
        self.restSec = restSec
        self.note = note
        self.planJSON = planJSON
    }

    static func decode(_ row: Row) -> LiftProgramItemRow {
        LiftProgramItemRow(
            id: row["id"],
            deviceId: row["deviceId"],
            programId: row["programId"],
            ord: row["ord"],
            exercise: row["exercise"],
            targetSets: row["targetSets"],
            targetRepsLow: row["targetRepsLow"],
            targetRepsHigh: row["targetRepsHigh"],
            targetRpe: row["targetRpe"],
            targetWeightKg: row["targetWeightKg"],
            restSec: row["restSec"],
            note: row["note"],
            planJSON: row["planJSON"]
        )
    }
}

public struct LiftSessionRow: Equatable, Codable, Sendable {
    public var id: String
    public var deviceId: String

    public var startTs: Int

    public var endTs: Int?

    public var sport: String

    public var programId: String?

    public var programName: String?

    public var sessionRpe: Double?
    public var note: String?

    public init(
        id: String,
        deviceId: String,
        startTs: Int,
        endTs: Int?,
        sport: String,
        programId: String?,
        programName: String?,
        sessionRpe: Double?,
        note: String?
    ) {
        self.id = id
        self.deviceId = deviceId
        self.startTs = startTs
        self.endTs = endTs
        self.sport = sport
        self.programId = programId
        self.programName = programName
        self.sessionRpe = sessionRpe
        self.note = note
    }

    static func decode(_ row: Row) -> LiftSessionRow {
        LiftSessionRow(
            id: row["id"],
            deviceId: row["deviceId"],
            startTs: row["startTs"],
            endTs: row["endTs"],
            sport: row["sport"],
            programId: row["programId"],
            programName: row["programName"],
            sessionRpe: row["sessionRpe"],
            note: row["note"]
        )
    }
}

public enum LiftSetKind: String, Codable, CaseIterable, Sendable {

    case drop

    case failure
}

public struct LiftHistorySet: Equatable, Sendable {
    public var set: LiftSetRow

    public var sessionStartTs: Int

    public init(set: LiftSetRow, sessionStartTs: Int) {
        self.set = set
        self.sessionStartTs = sessionStartTs
    }
}

public struct LiftSetRow: Equatable, Codable, Sendable {
    public var id: String
    public var deviceId: String
    public var sessionId: String

    public var ord: Int

    public var exercise: String

    public var primaryMuscle: LiftMuscle?
    public var secondaryMuscles: [LiftMuscle]

    public var setIndex: Int

    public var weightKg: Double?
    public var reps: Int?

    public var rpe: Double?

    public var isWarmup: Bool
    public var startTs: Int?
    public var endTs: Int?

    public var restSec: Int?
    public var note: String?

    public var setKind: LiftSetKind?

    public init(
        id: String,
        deviceId: String,
        sessionId: String,
        ord: Int,
        exercise: String,
        primaryMuscle: LiftMuscle?,
        secondaryMuscles: [LiftMuscle] = [],
        setIndex: Int,
        weightKg: Double?,
        reps: Int?,
        rpe: Double?,
        isWarmup: Bool,
        startTs: Int?,
        endTs: Int?,
        restSec: Int?,
        note: String?,
        setKind: LiftSetKind? = nil
    ) {
        self.id = id
        self.deviceId = deviceId
        self.sessionId = sessionId
        self.ord = ord
        self.exercise = exercise
        self.primaryMuscle = primaryMuscle
        self.secondaryMuscles = LiftMuscle.decodeList(
            LiftMuscle.encodeList(secondaryMuscles, excluding: primaryMuscle))
        self.setIndex = setIndex
        self.weightKg = weightKg
        self.reps = reps
        self.rpe = rpe
        self.isWarmup = isWarmup
        self.startTs = startTs
        self.endTs = endTs
        self.restSec = restSec
        self.note = note
        self.setKind = setKind
    }

    public var volumeKg: Double? {
        guard !isWarmup, let weightKg, let reps else { return nil }
        return weightKg * Double(reps)
    }

    static func decode(_ row: Row) -> LiftSetRow {
        LiftSetRow(
            id: row["id"],
            deviceId: row["deviceId"],
            sessionId: row["sessionId"],
            ord: row["ord"],
            exercise: row["exercise"],
            primaryMuscle: LiftMuscle(rawValue: row["primaryMuscle"] ?? ""),
            secondaryMuscles: LiftMuscle.decodeList(row["secondaryMuscles"]),
            setIndex: row["setIndex"],
            weightKg: row["weightKg"],
            reps: row["reps"],
            rpe: row["rpe"],
            isWarmup: row["isWarmup"],
            startTs: row["startTs"],
            endTs: row["endTs"],
            restSec: row["restSec"],
            note: row["note"],
            setKind: LiftSetKind(rawValue: row["setKind"] ?? "")
        )
    }
}

extension WhoopStore {

    public static let maxRememberedExercises = 500

    public static let maxProgramNoteLength = 120

    public static let maxExerciseNoteLength = 200

    public struct LiftExerciseVocabularyFull: Error, Equatable {
        public let limit: Int
        public init(limit: Int) { self.limit = limit }
    }

    @discardableResult
    public func upsertLiftExercises(_ rows: [LiftExerciseRow]) async throws -> Int {
        guard !rows.isEmpty else { return 0 }
        return try syncWrite { db in
            var n = 0
            for r in rows {

                let known = try Int.fetchOne(db, sql: """
                    SELECT COUNT(*) FROM liftExercise WHERE deviceId = ? AND name = ?
                    """, arguments: [r.deviceId, r.name]) ?? 0
                if known == 0 {
                    let total = try Int.fetchOne(db, sql: """
                        SELECT COUNT(*) FROM liftExercise WHERE deviceId = ?
                        """, arguments: [r.deviceId]) ?? 0
                    if total >= WhoopStore.maxRememberedExercises {
                        throw LiftExerciseVocabularyFull(limit: WhoopStore.maxRememberedExercises)
                    }
                }
                try db.execute(sql: """
                    INSERT INTO liftExercise
                        (id, deviceId, name, primaryMuscle, secondaryMuscles, createdAt, lastUsedTs, definitionJSON)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(deviceId, name) DO UPDATE SET
                        definitionJSON = COALESCE(excluded.definitionJSON, definitionJSON),
                        primaryMuscle = COALESCE(excluded.primaryMuscle, primaryMuscle),
                        secondaryMuscles = COALESCE(excluded.secondaryMuscles, secondaryMuscles),
                        lastUsedTs = MAX(COALESCE(excluded.lastUsedTs, 0), COALESCE(lastUsedTs, 0))
                    """, arguments: [
                        r.id, r.deviceId, r.name,
                        r.primaryMuscle?.rawValue,
                        LiftMuscle.encodeList(r.secondaryMuscles, excluding: r.primaryMuscle),
                        r.createdAt, r.lastUsedTs, r.definitionJSON,
                    ])
                n += db.changesCount
            }
            return n
        }
    }

    public func liftExercises(deviceId: String) async throws -> [LiftExerciseRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM liftExercise
                WHERE deviceId = ?
                ORDER BY COALESCE(lastUsedTs, 0) DESC, name ASC
                """, arguments: [deviceId]).map(LiftExerciseRow.decode)
        }
    }

    public func liftSetExerciseNames(deviceId: String) async throws -> [String] {
        try syncRead { db in
            try String.fetchAll(db, sql: "SELECT DISTINCT exercise FROM liftSet WHERE deviceId = ?", arguments: [deviceId])
        }
    }

    @discardableResult
    public func deleteLiftExercise(id: String) async throws -> Bool {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM liftExercise WHERE id = ?", arguments: [id])
            return db.changesCount > 0
        }
    }

    @discardableResult
    public func upsertLiftPrograms(_ rows: [LiftProgramRow]) async throws -> Int {
        guard !rows.isEmpty else { return 0 }
        return try syncWrite { db in
            var n = 0
            for r in rows {
                try db.execute(sql: """
                    INSERT INTO liftProgram
                        (id, deviceId, name, note, createdAt, updatedAt, archived)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        note = excluded.note,
                        updatedAt = excluded.updatedAt,
                        archived = excluded.archived
                    """, arguments: [
                        r.id, r.deviceId, r.name, r.note, r.createdAt, r.updatedAt, r.archived,
                    ])
                n += db.changesCount
            }
            return n
        }
    }

    public func saveLiftProgram(_ program: LiftProgramRow, items: [LiftProgramItemRow]) async throws {
        guard items.allSatisfy({ $0.programId == program.id && $0.deviceId == program.deviceId }) else {
            throw NSError(domain: "NoopLiftLog", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Program line belongs to another program"])
        }
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO liftProgram (id, deviceId, name, note, createdAt, updatedAt, archived)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    name = excluded.name, note = excluded.note,
                    updatedAt = excluded.updatedAt, archived = excluded.archived
                """, arguments: [program.id, program.deviceId, program.name, program.note,
                                   program.createdAt, program.updatedAt, program.archived])
            try db.execute(sql: "DELETE FROM liftProgramItem WHERE programId = ?", arguments: [program.id])
            for item in items {
                try db.execute(sql: """
                    INSERT INTO liftProgramItem
                        (id, deviceId, programId, ord, exercise, targetSets,
                         targetRepsLow, targetRepsHigh, targetRpe, targetWeightKg, restSec, note, planJSON)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [item.id, item.deviceId, item.programId, item.ord,
                                      item.exercise, item.targetSets, item.targetRepsLow,
                                      item.targetRepsHigh, item.targetRpe, item.targetWeightKg,
                                      item.restSec, item.note, item.planJSON])
            }
        }
    }

    public func liftPrograms(deviceId: String, includeArchived: Bool = false) async throws -> [LiftProgramRow] {
        try syncRead { db in
            let sql = includeArchived
                ? """
                  SELECT * FROM liftProgram
                  WHERE deviceId = ?
                  ORDER BY updatedAt DESC
                  """
                : """
                  SELECT * FROM liftProgram
                  WHERE deviceId = ? AND archived = 0
                  ORDER BY updatedAt DESC
                  """
            return try Row.fetchAll(db, sql: sql, arguments: [deviceId]).map(LiftProgramRow.decode)
        }
    }

    @discardableResult
    public func deleteLiftProgram(id: String) async throws -> Bool {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM liftProgramItem WHERE programId = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM liftProgram WHERE id = ?", arguments: [id])
            return db.changesCount > 0
        }
    }

    @discardableResult
    public func replaceLiftProgramItems(programId: String, items: [LiftProgramItemRow]) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM liftProgramItem WHERE programId = ?", arguments: [programId])
            var n = 0
            for r in items {
                try db.execute(sql: """
                    INSERT INTO liftProgramItem
                        (id, deviceId, programId, ord, exercise, targetSets,
                         targetRepsLow, targetRepsHigh, targetRpe, targetWeightKg, restSec, note, planJSON)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [
                        r.id, r.deviceId, r.programId, r.ord, r.exercise, r.targetSets,
                        r.targetRepsLow, r.targetRepsHigh, r.targetRpe, r.targetWeightKg,
                        r.restSec, r.note, r.planJSON,
                    ])
                n += db.changesCount
            }
            return n
        }
    }

    public func liftProgramItems(programId: String) async throws -> [LiftProgramItemRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM liftProgramItem
                WHERE programId = ?
                ORDER BY ord ASC
                """, arguments: [programId]).map(LiftProgramItemRow.decode)
        }
    }

    @discardableResult
    public func upsertLiftSessions(_ rows: [LiftSessionRow]) async throws -> Int {
        guard !rows.isEmpty else { return 0 }
        return try syncWrite { db in
            var n = 0
            for r in rows {
                try db.execute(sql: """
                    INSERT INTO liftSession
                        (id, deviceId, startTs, endTs, sport, programId, programName,
                         sessionRpe, note)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(deviceId, startTs, sport) DO UPDATE SET
                        endTs = excluded.endTs,
                        programId = excluded.programId,
                        programName = excluded.programName,
                        sessionRpe = excluded.sessionRpe,
                        note = excluded.note
                    """, arguments: [
                        r.id, r.deviceId, r.startTs, r.endTs, r.sport,
                        r.programId, r.programName, r.sessionRpe, r.note,
                    ])
                n += db.changesCount
            }
            return n
        }
    }

    public func liftSessions(deviceId: String, fromTs: Int, toTs: Int) async throws -> [LiftSessionRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM liftSession
                WHERE deviceId = ? AND startTs >= ? AND startTs <= ?
                ORDER BY startTs DESC
                """, arguments: [deviceId, fromTs, toTs]).map(LiftSessionRow.decode)
        }
    }

    @discardableResult
    public func deleteLiftSession(id: String) async throws -> Bool {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM liftSet WHERE sessionId = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM liftSession WHERE id = ?", arguments: [id])
            return db.changesCount > 0
        }
    }

    @discardableResult
    public func deleteLiftSets(ids: [String]) async throws -> Int {
        guard !ids.isEmpty else { return 0 }
        return try syncWrite { db in
            var n = 0
            for id in ids {
                try db.execute(sql: "DELETE FROM liftSet WHERE id = ?", arguments: [id])
                n += db.changesCount
            }
            return n
        }
    }

    @discardableResult
    public func upsertLiftSets(_ rows: [LiftSetRow]) async throws -> Int {
        guard !rows.isEmpty else { return 0 }
        return try syncWrite { db in
            var n = 0
            for r in rows {
                try db.execute(sql: """
                    INSERT INTO liftSet
                        (id, deviceId, sessionId, ord, exercise, primaryMuscle, secondaryMuscles,
                         setIndex, weightKg, reps, rpe, isWarmup, startTs, endTs, restSec, note, setKind)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        ord = excluded.ord,
                        exercise = excluded.exercise,
                        primaryMuscle = excluded.primaryMuscle,
                        secondaryMuscles = excluded.secondaryMuscles,
                        setIndex = excluded.setIndex,
                        weightKg = excluded.weightKg,
                        reps = excluded.reps,
                        rpe = excluded.rpe,
                        isWarmup = excluded.isWarmup,
                        startTs = excluded.startTs,
                        endTs = excluded.endTs,
                        restSec = excluded.restSec,
                        note = excluded.note,
                        setKind = excluded.setKind
                    """, arguments: [
                        r.id, r.deviceId, r.sessionId, r.ord, r.exercise,
                        r.primaryMuscle?.rawValue,
                        LiftMuscle.encodeList(r.secondaryMuscles, excluding: r.primaryMuscle),
                        r.setIndex, r.weightKg, r.reps, r.rpe, r.isWarmup,
                        r.startTs, r.endTs, r.restSec, r.note, r.setKind?.rawValue,
                    ])
                n += db.changesCount
            }
            return n
        }
    }

    @discardableResult
    public func replaceLiftSessionSets(sessionId: String, rows: [LiftSetRow]) async throws -> Int {
        guard rows.allSatisfy({ $0.sessionId == sessionId }) else {
            throw NSError(domain: "NoopLiftLog", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Set belongs to another session"])
        }
        return try syncWrite { db in
            try db.execute(sql: "DELETE FROM liftSet WHERE sessionId = ?", arguments: [sessionId])
            for r in rows {
                try db.execute(sql: """
                    INSERT INTO liftSet
                        (id, deviceId, sessionId, ord, exercise, primaryMuscle, secondaryMuscles,
                         setIndex, weightKg, reps, rpe, isWarmup, startTs, endTs, restSec, note, setKind)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [
                        r.id, r.deviceId, r.sessionId, r.ord, r.exercise,
                        r.primaryMuscle?.rawValue,
                        LiftMuscle.encodeList(r.secondaryMuscles, excluding: r.primaryMuscle),
                        r.setIndex, r.weightKg, r.reps, r.rpe, r.isWarmup,
                        r.startTs, r.endTs, r.restSec, r.note, r.setKind?.rawValue,
                    ])
            }
            return rows.count
        }
    }

    public func liftSets(sessionId: String) async throws -> [LiftSetRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM liftSet
                WHERE sessionId = ?
                ORDER BY ord ASC
                """, arguments: [sessionId]).map(LiftSetRow.decode)
        }
    }

    @discardableResult
    public func deleteLiftSet(id: String) async throws -> Bool {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM liftSet WHERE id = ?", arguments: [id])
            return db.changesCount > 0
        }
    }

    public func lastLiftSets(deviceId: String, exercise: String, before: Int? = nil) async throws -> [LiftSetRow] {
        try syncRead { db in

            let cutoff = before ?? Int.max
            guard let sessionId = try String.fetchOne(db, sql: """
                SELECT s.sessionId FROM liftSet s
                JOIN liftSession sess ON sess.id = s.sessionId
                WHERE s.deviceId = ? AND s.exercise = ? AND sess.startTs < ?
                  AND (s.reps IS NULL OR s.reps <> 0)
                ORDER BY sess.startTs DESC
                LIMIT 1
                """, arguments: [deviceId, exercise, cutoff]) else { return [] }
            return try Row.fetchAll(db, sql: """
                SELECT * FROM liftSet
                WHERE sessionId = ? AND exercise = ? AND (reps IS NULL OR reps <> 0)
                ORDER BY ord ASC
                """, arguments: [sessionId, exercise]).map(LiftSetRow.decode)
        }
    }

    public func liftExerciseHistory(deviceId: String, exercise: String) async throws -> [LiftHistorySet] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT s.*, sess.startTs AS sessionStartTs FROM liftSet s
                JOIN liftSession sess ON sess.id = s.sessionId
                WHERE s.deviceId = ? AND s.exercise = ? AND (s.reps IS NULL OR s.reps <> 0)
                ORDER BY sess.startTs ASC, s.ord ASC
                """, arguments: [deviceId, exercise]).map {
                LiftHistorySet(set: LiftSetRow.decode($0), sessionStartTs: $0["sessionStartTs"])
            }
        }
    }

    public func liftSetCounts(
        deviceId: String,
        fromTs: Int,
        toTs: Int
    ) async throws -> (fractional: [LiftMuscle: Double], direct: [LiftMuscle: Int], indirect: [LiftMuscle: Int]) {
        try syncRead { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT s.primaryMuscle AS primaryMuscle, s.secondaryMuscles AS secondaryMuscles
                FROM liftSet s
                JOIN liftSession sess ON sess.id = s.sessionId
                WHERE s.deviceId = ?
                  AND sess.startTs >= ? AND sess.startTs <= ?
                  AND s.isWarmup = 0
                  AND (s.reps IS NULL OR s.reps <> 0)
                """, arguments: [deviceId, fromTs, toTs])

            var direct: [LiftMuscle: Int] = [:]
            var indirect: [LiftMuscle: Int] = [:]
            for row in rows {
                if let token: String = row["primaryMuscle"], let m = LiftMuscle(rawValue: token) {
                    direct[m, default: 0] += 1
                }

                let primary: LiftMuscle? = (row["primaryMuscle"] as String?).flatMap(LiftMuscle.init(rawValue:))
                for m in LiftMuscle.decodeList(row["secondaryMuscles"]) where m != primary {
                    indirect[m, default: 0] += 1
                }
            }
            var fractional: [LiftMuscle: Double] = [:]
            for (m, n) in direct { fractional[m, default: 0] += Double(n) * LiftMuscle.directSetCredit }
            for (m, n) in indirect { fractional[m, default: 0] += Double(n) * LiftMuscle.indirectSetCredit }
            return (fractional, direct, indirect)
        }
    }

}
