import Foundation
import GRDB

public struct JournalEntry: Equatable, Codable {
    public let day: String
    public let question: String
    public let answeredYes: Bool
    public let notes: String?

    public let numericValue: Double?
    public init(day: String, question: String, answeredYes: Bool, notes: String?,
                numericValue: Double? = nil) {
        self.day = day; self.question = question
        self.answeredYes = answeredYes; self.notes = notes
        self.numericValue = numericValue
    }
}

public struct WorkoutRow: Equatable, Codable {
    public let startTs: Int
    public let endTs: Int
    public let sport: String
    public let source: String
    public let durationS: Double?
    public let energyKcal: Double?
    public let avgHr: Int?
    public let maxHr: Int?
    public let strain: Double?
    public let distanceM: Double?
    public let zonesJSON: String?
    public let notes: String?
    public let steps: Int?

    public init(startTs: Int, endTs: Int, sport: String, source: String, durationS: Double?,
                energyKcal: Double?, avgHr: Int?, maxHr: Int?, strain: Double?, distanceM: Double?,
                zonesJSON: String?, notes: String?, steps: Int?) {
        self.startTs = startTs; self.endTs = endTs; self.sport = sport; self.source = source
        self.durationS = durationS; self.energyKcal = energyKcal; self.avgHr = avgHr
        self.maxHr = maxHr; self.strain = strain; self.distanceM = distanceM
        self.zonesJSON = zonesJSON; self.notes = notes; self.steps = steps
    }
}

public struct AppleDaily: Equatable, Codable {
    public let day: String
    public let steps: Int?
    public let activeKcal: Double?
    public let basalKcal: Double?
    public let vo2max: Double?
    public let avgHr: Int?
    public let maxHr: Int?
    public let walkingHr: Int?
    public let weightKg: Double?
    public init(day: String, steps: Int?, activeKcal: Double?, basalKcal: Double?, vo2max: Double?,
                avgHr: Int?, maxHr: Int?, walkingHr: Int?, weightKg: Double?) {
        self.day = day; self.steps = steps; self.activeKcal = activeKcal; self.basalKcal = basalKcal
        self.vo2max = vo2max; self.avgHr = avgHr; self.maxHr = maxHr
        self.walkingHr = walkingHr; self.weightKg = weightKg
    }
}

extension WhoopStore {

    @discardableResult
    public func upsertJournal(_ rows: [JournalEntry], deviceId: String) async throws -> Int {
        try syncWrite { db in
            var n = 0
            for r in rows {
                try db.execute(sql: """
                    INSERT INTO journal
                        (deviceId, day, question, answeredYes, notes, numericValue)
                    VALUES (?, ?, ?, ?, ?, ?)
                    ON CONFLICT(deviceId, day, question) DO UPDATE SET
                        answeredYes = excluded.answeredYes,
                        notes = excluded.notes,
                        numericValue = excluded.numericValue
                    """, arguments: [deviceId, r.day, r.question, r.answeredYes ? 1 : 0, r.notes,
                                     r.numericValue])
                n += db.changesCount
            }
            return n
        }
    }

    @discardableResult
    public func deleteJournal(deviceId: String, day: String, question: String) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                DELETE FROM journal WHERE deviceId = ? AND day = ? AND question = ?
                """, arguments: [deviceId, day, question])
            return db.changesCount
        }
    }

    @discardableResult
    public func replaceJournalRange(_ rows: [JournalEntry], deviceId: String,
                                    from: String, to: String) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                DELETE FROM journal WHERE deviceId = ? AND day >= ? AND day <= ?
                """, arguments: [deviceId, from, to])
            var n = 0
            for r in rows {
                try db.execute(sql: """
                    INSERT INTO journal
                        (deviceId, day, question, answeredYes, notes, numericValue)
                    VALUES (?, ?, ?, ?, ?, ?)
                    ON CONFLICT(deviceId, day, question) DO UPDATE SET
                        answeredYes = excluded.answeredYes,
                        notes = excluded.notes,
                        numericValue = excluded.numericValue
                    """, arguments: [deviceId, r.day, r.question, r.answeredYes ? 1 : 0, r.notes,
                                     r.numericValue])
                n += db.changesCount
            }
            return n
        }
    }

    @discardableResult
    public func upsertWorkouts(_ rows: [WorkoutRow], deviceId: String) async throws -> Int {
        try syncWrite { db in
            var n = 0
            for r in rows {
                try db.execute(sql: """
                    INSERT INTO workout
                        (deviceId, startTs, endTs, sport, source, durationS, energyKcal,
                         avgHr, maxHr, strain, distanceM, zonesJSON, notes, steps)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(deviceId, startTs, sport) DO UPDATE SET
                        endTs = excluded.endTs,
                        source = excluded.source,
                        durationS = excluded.durationS,
                        energyKcal = excluded.energyKcal,
                        avgHr = excluded.avgHr,
                        maxHr = excluded.maxHr,
                        strain = excluded.strain,
                        distanceM = excluded.distanceM,
                        zonesJSON = excluded.zonesJSON,
                        notes = excluded.notes,
                        steps = excluded.steps
                    """, arguments: [deviceId, r.startTs, r.endTs, r.sport, r.source, r.durationS,
                                     r.energyKcal, r.avgHr, r.maxHr, r.strain, r.distanceM,
                                     r.zonesJSON, r.notes, r.steps])
                n += db.changesCount
            }
            return n
        }
    }

    @discardableResult
    public func deleteWorkouts(deviceId: String, sport: String, from: Int, to: Int) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                DELETE FROM workout
                WHERE deviceId = ? AND sport = ? AND startTs >= ? AND startTs <= ?
                """, arguments: [deviceId, sport, from, to])
            return db.changesCount
        }
    }

    @discardableResult
    public func upsertAppleDaily(_ rows: [AppleDaily], deviceId: String) async throws -> Int {
        try syncWrite { db in
            var n = 0
            for r in rows {
                try db.execute(sql: """
                    INSERT INTO appleDaily
                        (deviceId, day, steps, activeKcal, basalKcal, vo2max,
                         avgHr, maxHr, walkingHr, weightKg)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(deviceId, day) DO UPDATE SET
                        steps = excluded.steps,
                        activeKcal = excluded.activeKcal,
                        basalKcal = excluded.basalKcal,
                        vo2max = excluded.vo2max,
                        avgHr = excluded.avgHr,
                        maxHr = excluded.maxHr,
                        walkingHr = excluded.walkingHr,
                        weightKg = excluded.weightKg
                    """, arguments: [deviceId, r.day, r.steps, r.activeKcal, r.basalKcal, r.vo2max,
                                     r.avgHr, r.maxHr, r.walkingHr, r.weightKg])
                n += db.changesCount
            }
            return n
        }
    }

    public nonisolated func journalEntries(deviceId: String, from: String, to: String) async throws -> [JournalEntry] {
        try await asyncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT day, question, answeredYes, notes, numericValue FROM journal
                WHERE deviceId = ? AND day >= ? AND day <= ?
                ORDER BY day ASC, question ASC
                """, arguments: [deviceId, from, to])
                .map {
                    JournalEntry(day: $0["day"], question: $0["question"],
                                 answeredYes: ($0["answeredYes"] as Int) != 0,
                                 notes: $0["notes"],
                                 numericValue: $0["numericValue"])
                }
        }
    }

    public nonisolated func journalQuestionCounts(deviceIds: [String]) async throws -> [String: Int] {
        guard !deviceIds.isEmpty else { return [:] }
        let placeholders = Array(repeating: "?", count: deviceIds.count).joined(separator: ",")
        return try await asyncRead { db in
            var out: [String: Int] = [:]
            let rows = try Row.fetchAll(db, sql: """
                SELECT question, COUNT(*) AS n FROM journal
                WHERE deviceId IN (\(placeholders))
                GROUP BY question
                """, arguments: StatementArguments(deviceIds))

            for row in rows { out[row["question"], default: 0] += row["n"] as Int }
            return out
        }
    }

    public nonisolated func workouts(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [WorkoutRow] {
        try await asyncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT startTs, endTs, sport, source, durationS, energyKcal, avgHr, maxHr,
                       strain, distanceM, zonesJSON, notes, steps FROM workout
                WHERE deviceId = ? AND startTs >= ? AND startTs <= ?
                ORDER BY startTs ASC LIMIT ?
                """, arguments: [deviceId, from, to, limit])
                .map {
                    WorkoutRow(startTs: $0["startTs"], endTs: $0["endTs"], sport: $0["sport"],
                               source: $0["source"], durationS: $0["durationS"],
                               energyKcal: $0["energyKcal"], avgHr: $0["avgHr"], maxHr: $0["maxHr"],
                               strain: $0["strain"], distanceM: $0["distanceM"],
                               zonesJSON: $0["zonesJSON"], notes: $0["notes"], steps: $0["steps"])
                }
        }
    }

    public nonisolated func sumWorkoutSteps(deviceId: String, from: Int, to: Int) async throws -> Int {
        try await asyncRead { db in
            try Int.fetchOne(db, sql: """
                SELECT COALESCE(SUM(steps), 0) FROM workout
                WHERE deviceId = ? AND steps IS NOT NULL AND startTs >= ? AND startTs < ?
                """, arguments: [deviceId, from, to]) ?? 0
        }
    }

    public nonisolated func appleDaily(deviceId: String, from: String, to: String) async throws -> [AppleDaily] {
        try await asyncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT day, steps, activeKcal, basalKcal, vo2max, avgHr, maxHr, walkingHr, weightKg
                FROM appleDaily
                WHERE deviceId = ? AND day >= ? AND day <= ?
                ORDER BY day ASC
                """, arguments: [deviceId, from, to])
                .map {
                    AppleDaily(day: $0["day"], steps: $0["steps"], activeKcal: $0["activeKcal"],
                               basalKcal: $0["basalKcal"], vo2max: $0["vo2max"], avgHr: $0["avgHr"],
                               maxHr: $0["maxHr"], walkingHr: $0["walkingHr"], weightKg: $0["weightKg"])
                }
        }
    }
}
