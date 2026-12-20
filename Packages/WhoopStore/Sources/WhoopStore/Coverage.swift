import Foundation
import GRDB

public struct Coverage: Equatable, Sendable {

    public var days: [String: Set<String>] = [:]

    public var nightEnds: [String: [Int]] = [:]

    public var workoutStarts: [String: [Int]] = [:]

    public init() {}
}

extension WhoopStore {
    public func coverage() throws -> Coverage {
        try syncRead { db in
            var coverage = Coverage()
            for row in try Row.fetchAll(db, sql: "SELECT DISTINCT deviceId, day FROM dailyMetric") {
                coverage.days[row["deviceId"], default: []].insert(row["day"])
            }
            if try db.tableExists("appleDaily") {
                for row in try Row.fetchAll(db, sql: "SELECT DISTINCT deviceId, day FROM appleDaily") {
                    coverage.days[row["deviceId"], default: []].insert(row["day"])
                }
            }
            for row in try Row.fetchAll(db, sql: "SELECT deviceId, endTs FROM sleepSession") {
                coverage.nightEnds[row["deviceId"], default: []].append(row["endTs"])
            }
            for row in try Row.fetchAll(db, sql: "SELECT deviceId, startTs FROM workout") {
                coverage.workoutStarts[row["deviceId"], default: []].append(row["startTs"])
            }
            return coverage
        }
    }
}
