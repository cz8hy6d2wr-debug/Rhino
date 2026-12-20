import Foundation
import GRDB

extension WhoopStore {

    static func makeMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "device") { t in
                t.column("id", .text).primaryKey()
                t.column("mac", .text)
                t.column("name", .text)
                t.column("firstSeen", .integer)
                t.column("lastSeen", .integer)
            }
            try db.create(table: "hrSample") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("bpm", .integer).notNull()
                t.primaryKey(["deviceId", "ts"])
            }
            try db.create(table: "rrInterval") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("rrMs", .integer).notNull()
                t.primaryKey(["deviceId", "ts", "rrMs"])
            }
            try db.create(table: "event") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("kind", .text).notNull()
                t.column("payloadJSON", .text).notNull()
                t.primaryKey(["deviceId", "ts", "kind"])
            }
            try db.create(table: "battery") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("soc", .double)
                t.column("mv", .integer)
                t.primaryKey(["deviceId", "ts"])
            }
            try db.create(table: "rawBatch") { t in
                t.column("batchId", .text).primaryKey()
                t.column("deviceId", .text).notNull()
                t.column("capturedAt", .integer).notNull()
                t.column("deviceClockRef", .integer).notNull()
                t.column("wallClockRef", .integer).notNull()
                t.column("startTs", .integer).notNull()
                t.column("endTs", .integer).notNull()
                t.column("frameCount", .integer).notNull()
                t.column("byteSize", .integer).notNull()
                t.column("framesBlob", .blob).notNull()
                t.column("syncedAt", .integer)
            }
        }
        migrator.registerMigration("v2") { db in
            try db.create(table: "cursors") { t in
                t.column("name", .text).primaryKey()
                t.column("value", .integer)
            }
        }
        migrator.registerMigration("v3") { db in

            try db.create(table: "spo2Sample") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("red", .integer).notNull()
                t.column("ir", .integer).notNull()
                t.primaryKey(["deviceId", "ts"])
            }
            try db.create(table: "skinTempSample") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("raw", .integer).notNull()
                t.primaryKey(["deviceId", "ts"])
            }
            try db.create(table: "respSample") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("raw", .integer).notNull()
                t.primaryKey(["deviceId", "ts"])
            }
            try db.create(table: "gravitySample") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("x", .double).notNull()
                t.column("y", .double).notNull()
                t.column("z", .double).notNull()
                t.primaryKey(["deviceId", "ts"])
            }
        }
        migrator.registerMigration("v4") { db in

            try db.create(table: "sleepSession") { t in
                t.column("deviceId", .text).notNull()
                t.column("startTs", .integer).notNull()
                t.column("endTs", .integer).notNull()
                t.column("efficiency", .double)
                t.column("restingHr", .integer)
                t.column("avgHrv", .double)
                t.column("stagesJSON", .text)
                t.primaryKey(["deviceId", "startTs"])
            }

            try db.create(table: "dailyMetric") { t in
                t.column("deviceId", .text).notNull()
                t.column("day", .text).notNull()
                t.column("totalSleepMin", .double)
                t.column("efficiency", .double)
                t.column("deepMin", .double)
                t.column("remMin", .double)
                t.column("lightMin", .double)
                t.column("disturbances", .integer)
                t.column("restingHr", .integer)
                t.column("avgHrv", .double)
                t.column("recovery", .double)
                t.column("strain", .double)
                t.column("exerciseCount", .integer)
                t.primaryKey(["deviceId", "day"])
            }
        }
        migrator.registerMigration("v5") { db in

            for table in ["hrSample", "rrInterval", "event", "battery",
                          "spo2Sample", "skinTempSample", "respSample", "gravitySample"] {
                try db.alter(table: table) { t in
                    t.add(column: "synced", .integer).notNull().defaults(to: 0)
                }
            }
        }
        migrator.registerMigration("v6") { db in

            try db.alter(table: "battery") { t in
                t.add(column: "charging", .boolean)
            }
        }
        migrator.registerMigration("v7") { db in

            try db.alter(table: "dailyMetric") { t in
                t.add(column: "spo2Pct", .double)
                t.add(column: "skinTempDevC", .double)
                t.add(column: "respRateBpm", .double)
            }
        }
        migrator.registerMigration("v8") { db in

            try db.create(table: "journal") { t in
                t.column("deviceId", .text).notNull()
                t.column("day", .text).notNull()
                t.column("question", .text).notNull()
                t.column("answeredYes", .integer).notNull()
                t.column("notes", .text)
                t.primaryKey(["deviceId", "day", "question"])
            }

            try db.create(table: "workout") { t in
                t.column("deviceId", .text).notNull()
                t.column("startTs", .integer).notNull()
                t.column("endTs", .integer).notNull()
                t.column("sport", .text).notNull()
                t.column("source", .text).notNull()
                t.column("durationS", .double)
                t.column("energyKcal", .double)
                t.column("avgHr", .integer)
                t.column("maxHr", .integer)
                t.column("strain", .double)
                t.column("distanceM", .double)
                t.column("zonesJSON", .text)
                t.column("notes", .text)
                t.primaryKey(["deviceId", "startTs", "sport"])
            }

            try db.create(table: "appleDaily") { t in
                t.column("deviceId", .text).notNull()
                t.column("day", .text).notNull()
                t.column("steps", .integer)
                t.column("activeKcal", .double)
                t.column("basalKcal", .double)
                t.column("vo2max", .double)
                t.column("avgHr", .integer)
                t.column("maxHr", .integer)
                t.column("walkingHr", .integer)
                t.column("weightKg", .double)
                t.primaryKey(["deviceId", "day"])
            }
        }
        migrator.registerMigration("v9") { db in

            try db.create(table: "metricSeries") { t in
                t.column("deviceId", .text).notNull()
                t.column("day", .text).notNull()
                t.column("key", .text).notNull()
                t.column("value", .double).notNull()
                t.primaryKey(["deviceId", "day", "key"])
            }

            try db.create(index: "idx_metricSeries_device_key_day",
                          on: "metricSeries", columns: ["deviceId", "key", "day"])
        }

        migrator.registerMigration("v10") { db in
            try db.create(table: "stepSample") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("counter", .integer).notNull()
                t.primaryKey(["deviceId", "ts"])
            }
        }

        migrator.registerMigration("v11") { db in
            try db.alter(table: "dailyMetric") { t in
                t.add(column: "steps", .integer)
                t.add(column: "activeKcalEst", .double)
            }
        }

        migrator.registerMigration("v12") { db in
            try db.create(table: "ppgHrSample") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("bpm", .double).notNull()
                t.column("conf", .double).notNull()
                t.primaryKey(["deviceId", "ts"])
            }
        }

        migrator.registerMigration("v13") { db in
            try db.alter(table: "sleepSession") { t in
                t.add(column: "userEdited", .boolean).notNull().defaults(to: false)
            }
        }

        migrator.registerMigration("v14") { db in
            try db.alter(table: "sleepSession") { t in
                t.add(column: "startTsAdjusted", .integer)
            }
        }

        migrator.registerMigration("v15-device-registry") { db in
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS pairedDevice (
                    id TEXT PRIMARY KEY NOT NULL,
                    brand TEXT NOT NULL, model TEXT NOT NULL, nickname TEXT,
                    sourceKind TEXT NOT NULL, capabilities TEXT NOT NULL,  -- comma-joined Metric rawValues
                    status TEXT NOT NULL, addedAt INTEGER NOT NULL, lastSeenAt INTEGER NOT NULL
                );
                CREATE TABLE IF NOT EXISTS dayOwnership (
                    day TEXT PRIMARY KEY NOT NULL,   -- "YYYY-MM-DD" local day
                    deviceId TEXT NOT NULL,          -- which device owns this day's displayed/scored metrics
                    locked INTEGER NOT NULL DEFAULT 0 -- 1 = explicit (import-overlap decision / user); 0 = resolver default
                );
            """)

            let now = Int(Date().timeIntervalSince1970)
            try db.execute(sql: """
                INSERT OR IGNORE INTO pairedDevice (id, brand, model, nickname, sourceKind, capabilities, status, addedAt, lastSeenAt)
                VALUES ('my-whoop', 'WHOOP', 'WHOOP', NULL, 'liveBLE', 'hr,hrv,spo2,skinTemp,sleep,strainLoad', 'active', \(now), \(now));
            """)
        }

        migrator.registerMigration("v16-paired-device-peripheral") { db in
            try db.execute(sql: "ALTER TABLE pairedDevice ADD COLUMN peripheralId TEXT")
        }

        migrator.registerMigration("v17-lab-book") { db in
            try db.create(table: "labMarker") { t in
                t.column("id", .text).primaryKey()
                t.column("deviceId", .text).notNull()
                t.column("markerKey", .text).notNull()
                t.column("category", .text).notNull()
                t.column("day", .text).notNull()
                t.column("takenAt", .integer).notNull()
                t.column("value", .double)
                t.column("valueText", .text)
                t.column("unit", .text).notNull()
                t.column("source", .text).notNull()
                t.column("note", .text)
                t.column("referenceText", .text)
            }

            try db.create(index: "idx_labMarker_natural",
                          on: "labMarker",
                          columns: ["deviceId", "markerKey", "takenAt", "source"],
                          unique: true)

            try db.create(index: "idx_labMarker_device_marker_takenAt",
                          on: "labMarker", columns: ["deviceId", "markerKey", "takenAt"])

            try db.create(index: "idx_labMarker_device_category",
                          on: "labMarker", columns: ["deviceId", "category"])
        }

        migrator.registerMigration("v18-sleep-motion-state") { db in
            try db.alter(table: "sleepSession") { t in
                t.add(column: "motionJSON", .text)
                t.add(column: "sleepStateJSON", .text)
            }
        }

        migrator.registerMigration("v19-step-activity-class") { db in
            try db.alter(table: "stepSample") { t in
                t.add(column: "activityClass", .integer)
            }
        }

        migrator.registerMigration("v20-journal-numeric") { db in
            try db.alter(table: "journal") { t in
                t.add(column: "numericValue", .double)
            }
        }

        migrator.registerMigration("v21-sleep-state-sample") { db in
            try db.create(table: "sleepStateSample") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("state", .integer).notNull()
                t.primaryKey(["deviceId", "ts"])
            }
        }

        migrator.registerMigration("v22-live-session") { db in
            try db.create(table: "liveSession") { t in
                t.column("deviceId", .text).notNull()
                t.column("startTs", .integer).notNull()
                t.column("endTs", .integer)
                t.column("chargeAtStart", .double)
                t.column("floorBpm", .double).notNull()
                t.column("ceilingBpm", .double).notNull()
                t.column("inBandSec", .double).notNull().defaults(to: 0)
                t.column("belowSec", .double).notNull().defaults(to: 0)
                t.column("aboveSec", .double).notNull().defaults(to: 0)
                t.column("pushCount", .integer).notNull().defaults(to: 0)
                t.column("easeCount", .integer).notNull().defaults(to: 0)
                t.column("hrSource", .text).notNull()
                t.primaryKey(["deviceId", "startTs"])
            }
        }
        migrator.registerMigration("v23-daily-spo2-raw") { db in

            try db.alter(table: "dailyMetric") { t in
                t.add(column: "spo2Red", .integer)
                t.add(column: "spo2Ir", .integer)
            }
        }
        migrator.registerMigration("v24-rr-seq") { db in

            try db.create(table: "rrInterval_new") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("rrMs", .integer).notNull()
                t.column("seq", .integer).notNull().defaults(to: 0)
                t.column("synced", .integer).notNull().defaults(to: 0)
                t.primaryKey(["deviceId", "ts", "rrMs", "seq"])
            }
            try db.execute(sql: """
                INSERT INTO rrInterval_new (deviceId, ts, rrMs, seq, synced)
                SELECT deviceId, ts, rrMs, 0, synced FROM rrInterval
                """)
            try db.execute(sql: "DROP TABLE rrInterval")
            try db.execute(sql: "ALTER TABLE rrInterval_new RENAME TO rrInterval")
        }

        migrator.registerMigration("v25-oura-raw") { db in
            try db.create(table: "ouraRaw") { t in
                t.column("deviceId", .text).notNull()
                t.column("endpoint", .text).notNull()
                t.column("documentId", .text).notNull()
                t.column("day", .text)
                t.column("payloadJSON", .text).notNull()
                t.column("fetchedAt", .integer).notNull()
                t.primaryKey(["deviceId", "endpoint", "documentId"])
            }

            try db.create(index: "idx_ouraRaw_device_endpoint_day",
                          on: "ouraRaw", columns: ["deviceId", "endpoint", "day"])
        }

        migrator.registerMigration("v26-efficiency-heal") { db in
            try db.execute(sql: """
                UPDATE sleepSession SET efficiency = efficiency / 100.0
                WHERE efficiency > 1.5
                """)
            try db.execute(sql: """
                UPDATE dailyMetric SET efficiency = efficiency / 100.0
                WHERE efficiency > 1.5
                """)
        }

        migrator.registerMigration("v27-ppg-waveform") { db in
            try db.create(table: "ppgWaveformSample") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("samples", .blob).notNull()
                t.primaryKey(["deviceId", "ts"])
            }
        }

        migrator.registerMigration("v28-raw-imu") { db in
            try db.create(table: "rawImuSample") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("samples", .blob).notNull()
                t.primaryKey(["deviceId", "ts"])
            }
        }

        migrator.registerMigration("v29-score-input-provenance") { db in
            try db.create(table: "scoreInputProvenance") { t in
                t.column("deviceId", .text).notNull()
                t.column("day", .text).notNull()
                t.column("key", .text).notNull()
                t.column("sourceId", .text).notNull()
                t.primaryKey(["deviceId", "day", "key"])
            }
            try db.create(index: "idx_scoreInputProvenance_source",
                          on: "scoreInputProvenance", columns: ["sourceId"])
        }

        migrator.registerMigration("v30-rr-ord") { db in
            try db.alter(table: "rrInterval") { t in
                t.add(column: "ord", .integer)
            }
        }

        migrator.registerMigration("v31-deep-capture-channels") { db in
            try db.alter(table: "gravitySample") { t in
                t.add(column: "dynAccel", .double)
            }
            try db.alter(table: "sleepStateSample") { t in
                t.add(column: "rawByte", .integer)
            }
            try db.alter(table: "skinTempSample") { t in
                t.add(column: "aux1Raw", .integer)
                t.add(column: "aux2Raw", .integer)
            }
            try db.create(table: "v18AuxSample") { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("fields", .blob).notNull()
                t.primaryKey(["deviceId", "ts"])
            }
        }

        migrator.registerMigration("v32-rr-src-channel") { db in
            try db.alter(table: "rrInterval") { t in
                t.add(column: "srcChannel", .integer)
            }
        }

        migrator.registerMigration("v33-workout-steps") { db in
            try db.alter(table: "workout") { t in
                t.add(column: "steps", .integer)
            }
        }

        migrator.registerMigration("v34-sleep-staging-sparse") { db in

            try db.alter(table: "sleepSession") { t in
                t.add(column: "stagingSparse", .integer)
            }
        }

        migrator.registerMigration("v35-rr-future-quarantine") { db in
            try db.alter(table: "rrInterval") { t in
                t.add(column: "tsSuspect", .integer)
            }

            try db.execute(sql: "UPDATE rrInterval SET tsSuspect = 1 WHERE ts > CAST(strftime('%s','now') AS INTEGER)")
        }

        migrator.registerMigration("v36-whoop-caps-no-spo2") { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT id, capabilities FROM pairedDevice
                    WHERE brand = 'WHOOP' OR id = 'my-whoop' OR id LIKE 'whoop-%'
                    """
            )
            for row in rows {
                let id: String = row["id"]
                let encoded: String = row["capabilities"]
                let stripped = WhoopLiveCapabilities.stripSpo2Token(fromEncoded: encoded)
                if stripped != encoded && !stripped.isEmpty {
                    try db.execute(
                        sql: "UPDATE pairedDevice SET capabilities = ? WHERE id = ?",
                        arguments: [stripped, id]
                    )
                }
            }
        }

        migrator.registerMigration("v37-daily-avg-sdnn") { db in
            try db.alter(table: "dailyMetric") { t in
                t.add(column: "avgSdnn", .double)
            }
        }

        migrator.registerMigration("v38-day-scan-fingerprint") { db in
            try db.create(table: "dayScanFingerprint") { t in

                t.column("deviceId", .text).notNull()
                t.column("day", .text).notNull()

                t.column("ownerId", .text).notNull()

                t.column("hrCount", .integer).notNull()
                t.column("hrMaxTs", .integer).notNull()

                t.column("nightlySkinC", .double)
                t.primaryKey(["deviceId", "day"])
            }
        }

        migrator.registerMigration("v39-day-scan-traits") { db in
            try db.alter(table: "dayScanFingerprint") { t in
                t.add(column: "traitSleepConsistency", .integer)
                t.add(column: "traitNeedHoursTenths", .integer)
                t.add(column: "traitMidsleepMin", .integer)
            }
        }

        migrator.registerMigration("v40-analysis-input-revision") { db in
            try db.create(table: "analysisInputRevision") { t in
                t.column("deviceId", .text).notNull()
                t.column("utcDay", .integer).notNull()
                t.column("revision", .integer).notNull()
                t.primaryKey(["deviceId", "utcDay"])
            }
            try db.create(table: "analysisDeviceRevision") { t in
                t.column("deviceId", .text).primaryKey()
                t.column("revision", .integer).notNull()
            }
            try db.alter(table: "dayScanFingerprint") { t in
                t.add(column: "inputRevision", .integer)
                t.add(column: "deviceRevision", .integer)
                t.add(column: "scoringVersion", .integer)
                t.add(column: "semanticSignature", .text)
            }
        }

        migrator.registerMigration("v41-apple-step-hour") { db in

            try db.create(table: "appleStepHour", options: [.ifNotExists]) { t in
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("steps", .integer).notNull()
                t.primaryKey(["deviceId", "ts"])
            }
        }

        migrator.registerMigration("v39-ppg-burst-index") { db in
            try db.addColumnIfMissing("burstIndex", .integer, to: "ppgWaveformSample")
        }

        migrator.registerMigration("v40-daily-skin-temp-absolute") { db in
            try db.addColumnIfMissing("skinTempC", .double, to: "dailyMetric")
        }

        migrator.registerMigration("v41-drop-raw-imu-sample") { db in
            try db.execute(sql: "DROP TABLE IF EXISTS rawImuSample")
        }

        migrator.registerMigration("v42-daily-sleep-hr-only") { db in
            try db.addColumnIfMissing("sleepHrOnly", .boolean, to: "dailyMetric")
        }

        migrator.registerMigration("v43-coach-messages") { db in
            try db.create(table: "coachMessage", options: [.ifNotExists]) { t in
                t.column("id", .text).primaryKey()
                t.column("role", .text).notNull()
                t.column("text", .text).notNull()
                t.column("provider", .text).notNull()
                t.column("createdAt", .integer).notNull()
                t.column("orderIndex", .integer).notNull()
            }

        }

        migrator.registerMigration("v44-ppg-waveform-base-code") { db in
            try db.addColumnIfMissing("baseCode", .integer, to: "ppgWaveformSample")
        }

        migrator.registerMigration("v45-rr-source-index") { db in
            try db.create(index: "rrInterval_source_suspect", on: "rrInterval", columns: ["srcChannel", "tsSuspect"],
                          options: [.ifNotExists])
        }

        migrator.registerMigration("v46-lift-log") { db in

            try db.create(table: "liftExercise", options: [.ifNotExists]) { t in
                t.column("id", .text).primaryKey()
                t.column("deviceId", .text).notNull()
                t.column("name", .text).notNull()

                t.column("primaryMuscle", .text)

                t.column("secondaryMuscles", .text)
                t.column("createdAt", .integer).notNull()
                t.column("lastUsedTs", .integer)
            }

            try db.create(index: "idx_liftExercise_natural", on: "liftExercise",
                          columns: ["deviceId", "name"], options: [.unique, .ifNotExists])

            try db.create(table: "liftProgram", options: [.ifNotExists]) { t in
                t.column("id", .text).primaryKey()
                t.column("deviceId", .text).notNull()
                t.column("name", .text).notNull()
                t.column("note", .text)
                t.column("createdAt", .integer).notNull()
                t.column("updatedAt", .integer).notNull()
                t.column("archived", .integer).notNull().defaults(to: 0)
            }

            try db.create(index: "idx_liftProgram_device_updatedAt",
                          on: "liftProgram", columns: ["deviceId", "updatedAt"], options: [.ifNotExists])

            try db.create(table: "liftProgramItem", options: [.ifNotExists]) { t in
                t.column("id", .text).primaryKey()
                t.column("deviceId", .text).notNull()
                t.column("programId", .text).notNull()
                t.column("ord", .integer).notNull()
                t.column("exercise", .text).notNull()

                t.column("targetSets", .integer)
                t.column("targetRepsLow", .integer)
                t.column("targetRepsHigh", .integer)
                t.column("targetRpe", .double)

                t.column("targetWeightKg", .double)
                t.column("restSec", .integer)
                t.column("note", .text)
            }
            try db.create(index: "idx_liftProgramItem_device", on: "liftProgramItem",
                          columns: ["deviceId"], options: [.ifNotExists])
            try db.create(index: "idx_liftProgramItem_program_ord", on: "liftProgramItem",
                          columns: ["programId", "ord"], options: [.ifNotExists])

            try db.create(table: "liftSession", options: [.ifNotExists]) { t in
                t.column("id", .text).primaryKey()
                t.column("deviceId", .text).notNull()
                t.column("startTs", .integer).notNull()
                t.column("endTs", .integer)
                t.column("sport", .text).notNull()
                t.column("programId", .text)
                t.column("programName", .text)

                t.column("sessionRpe", .double)
                t.column("note", .text)
            }

            try db.create(index: "idx_liftSession_natural", on: "liftSession",
                          columns: ["deviceId", "startTs", "sport"], options: [.unique, .ifNotExists])

            try db.create(table: "liftSet", options: [.ifNotExists]) { t in
                t.column("id", .text).primaryKey()
                t.column("deviceId", .text).notNull()
                t.column("sessionId", .text).notNull()
                t.column("ord", .integer).notNull()
                t.column("exercise", .text).notNull()

                t.column("primaryMuscle", .text)
                t.column("secondaryMuscles", .text)
                t.column("setIndex", .integer).notNull()
                t.column("weightKg", .double)
                t.column("reps", .integer)
                t.column("rpe", .double)
                t.column("isWarmup", .integer).notNull().defaults(to: 0)
                t.column("startTs", .integer)
                t.column("endTs", .integer)
                t.column("restSec", .integer)
                t.column("note", .text)
            }

            try db.create(index: "idx_liftSet_device_exercise", on: "liftSet",
                          columns: ["deviceId", "exercise"], options: [.ifNotExists])

            try db.create(index: "idx_liftSet_session_ord", on: "liftSet",
                          columns: ["sessionId", "ord"], options: [.ifNotExists])
        }

        migrator.registerMigration("v47-rr-whoop5-fill") { db in
            try db.execute(sql: WhoopStore.whoop5RrFillMigrationSQL)
        }
        migrator.registerMigration("v48-fitness-routine-plans") { db in
            try db.addColumnIfMissing("definitionJSON", .text, to: "liftExercise")
            try db.addColumnIfMissing("planJSON", .text, to: "liftProgramItem")
        }

        migrator.registerMigration("v49-lift-set-kind") { db in
            try db.addColumnIfMissing("setKind", .text, to: "liftSet")
        }

        migrator.registerMigration("v50-body-log") { db in
            try db.create(table: "bodyMeasurement", options: [.ifNotExists]) { t in
                t.column("id", .text).primaryKey()
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("kind", .text).notNull()
                t.column("value", .double).notNull()
                t.column("note", .text)
            }
            try db.create(index: "idx_bodyMeasurement_device_kind_ts", on: "bodyMeasurement",
                          columns: ["deviceId", "kind", "ts"], options: [.ifNotExists])
            try db.create(table: "progressPhoto", options: [.ifNotExists]) { t in
                t.column("id", .text).primaryKey()
                t.column("deviceId", .text).notNull()
                t.column("ts", .integer).notNull()
                t.column("pose", .text)
                t.column("fileName", .text).notNull()
                t.column("note", .text)
            }
            try db.create(index: "idx_progressPhoto_device_ts", on: "progressPhoto",
                          columns: ["deviceId", "ts"], options: [.ifNotExists])
        }

        migrator.registerMigration("v51-workout-feel") { db in
            try db.create(table: "workoutFeel", options: [.ifNotExists]) { t in
                t.column("deviceId", .text).notNull()
                t.column("startTs", .integer).notNull()
                t.column("rating", .double).notNull()
                t.column("ts", .integer).notNull()
                t.primaryKey(["deviceId", "startTs"])
            }
        }

        migrator.registerMigration("v52-log-entry") { db in
            try db.create(table: "logEntry", options: [.ifNotExists]) { t in
                t.column("id", .text).primaryKey()
                t.column("deviceId", .text).notNull()
                t.column("item", .text).notNull()
                t.column("day", .text).notNull()
                t.column("start", .integer)
                t.column("end", .integer)
                t.column("amount", .double)
                t.column("unit", .text)
                t.column("answer", .integer)
                t.column("source", .text).notNull()
                t.column("note", .text)
                t.column("createdAt", .integer).notNull()
                t.column("editedAt", .integer)
            }
            try db.create(index: "idx_logEntry_device_day", on: "logEntry",
                          columns: ["deviceId", "day"], options: [.ifNotExists])
            try db.create(index: "idx_logEntry_device_item_day", on: "logEntry",
                          columns: ["deviceId", "item", "day"], options: [.ifNotExists])
        }

        migrator.registerMigration("v53-food") { db in
            try db.create(table: "foodLog", options: [.ifNotExists]) { t in
                t.column("id", .text).primaryKey()
                t.column("deviceId", .text).notNull()
                t.column("name", .text).notNull()
                t.column("brand", .text)
                t.column("serving", .text)
                t.column("servings", .double).notNull()
                t.column("grams", .double)
                t.column("source", .text).notNull()
                t.column("barcode", .text)
                t.column("foodId", .text)
                t.column("nutrients", .text).notNull()
                t.column("createdAt", .integer).notNull()
            }
            try db.create(index: "idx_foodLog_device_food", on: "foodLog",
                          columns: ["deviceId", "foodId"], options: [.ifNotExists])
            try db.create(table: "foodItem", options: [.ifNotExists]) { t in
                t.column("id", .text).primaryKey()
                t.column("deviceId", .text).notNull()
                t.column("name", .text).notNull()
                t.column("brand", .text)
                t.column("barcode", .text)
                t.column("source", .text).notNull()
                t.column("servings", .text).notNull()
                t.column("nutrients", .text).notNull()
                t.column("favorite", .integer).notNull().defaults(to: 0)
                t.column("lastUsed", .integer)
                t.column("useCount", .integer).notNull().defaults(to: 0)
                t.column("createdAt", .integer).notNull()
            }
            try db.create(index: "idx_foodItem_device_barcode", on: "foodItem",
                          columns: ["deviceId", "barcode"], options: [.ifNotExists])
        }

        migrator.registerMigration("v54-food-estimate") { db in
            for table in ["foodLog", "foodItem"] where try !db.columns(in: table).contains(where: { $0.name == "estimate" }) {
                try db.alter(table: table) { t in t.add(column: "estimate", .text) }
            }
        }

        migrator.registerMigration("v55-recipe-ingredients") { db in
            if try !db.columns(in: "foodItem").contains(where: { $0.name == "ingredients" }) {
                try db.alter(table: "foodItem") { t in t.add(column: "ingredients", .text) }
            }
        }

        migrator.registerMigration("v56-import-efficiency-heal") { db in
            try db.execute(sql: """
                UPDATE sleepSession SET efficiency = efficiency / 100.0
                WHERE efficiency > 1.5
                """)
            try db.execute(sql: """
                UPDATE dailyMetric SET efficiency = efficiency / 100.0
                WHERE efficiency > 1.5
                """)
        }

        migrator.registerMigration("v57-import-log") { db in
            try db.create(table: "importBatch", options: [.ifNotExists]) { t in
                t.column("id", .text).primaryKey()
                t.column("kind", .text).notNull()
                t.column("source", .text).notNull()
                t.column("fileName", .text)
                t.column("createdAt", .integer).notNull()
                t.column("earliest", .integer)
                t.column("latest", .integer)
                t.column("deviceIds", .text).notNull()
                t.column("counts", .text).notNull()
                t.column("skipped", .text).notNull().defaults(to: "[]")
                t.column("alreadyHere", .integer).notNull().defaults(to: 0)
                t.column("undoneAt", .integer)
            }
            try db.create(table: "importBatchRange", options: [.ifNotExists]) { t in
                t.column("batchId", .text).notNull()
                t.column("tbl", .text).notNull()
                t.column("fromRowid", .integer).notNull()
                t.column("toRowid", .integer).notNull()
                t.primaryKey(["batchId", "tbl"])
            }
        }

        migrator.registerMigration("v58-ecg-reading") { db in
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS ecgReading (
                    id TEXT NOT NULL PRIMARY KEY,
                    deviceId TEXT NOT NULL,
                    wrist TEXT NOT NULL,
                    startTs INTEGER NOT NULL,
                    endTs INTEGER NOT NULL,
                    strapTerminalTs INTEGER,
                    resultCode INTEGER NOT NULL,
                    category TEXT NOT NULL,
                    averageHr INTEGER,
                    variabilityRaw INTEGER,
                    quality INTEGER,
                    unreadableMask INTEGER NOT NULL,
                    interruptions INTEGER NOT NULL,
                    sampleCount INTEGER NOT NULL,
                    missingSegments INTEGER NOT NULL,
                    status TEXT NOT NULL
                )
                """)
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS ecgReading_startTs ON ecgReading(startTs)")
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS ecgReadingPacket (
                    readingId TEXT NOT NULL REFERENCES ecgReading(id) ON DELETE CASCADE,
                    position INTEGER NOT NULL,
                    sequence INTEGER NOT NULL,
                    strapSeconds INTEGER,
                    strapSubseconds INTEGER,
                    isPlaceholder INTEGER NOT NULL,
                    samples BLOB NOT NULL,
                    PRIMARY KEY (readingId, position)
                )
                """)
        }

        migrator.registerMigration("v59-maintenance-marks") { db in
            try db.addColumnIfMissing("waterNote", .text, to: "bodyMeasurement")
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS foodDayMark (
                    deviceId TEXT NOT NULL,
                    day TEXT NOT NULL,
                    complete INTEGER NOT NULL,
                    PRIMARY KEY (deviceId, day)
                )
                """)
        }
        return migrator
    }
}

extension Database {
    func addColumnIfMissing(_ name: String, _ type: Database.ColumnType, to table: String) throws {
        guard try !columns(in: table).contains(where: { $0.name == name }) else { return }
        try alter(table: table) { $0.add(column: name, type) }
    }
}
