import Foundation

public enum MaxHeartRate {

    public enum Source: String, Sendable, Equatable {

        case override

        case measured

        case gellish

        case `default`
    }

    public struct Resolved: Sendable, Equatable {

        public let bpm: Double?
        public let source: Source

        public var wholeBpm: Int { bpm.map { Int($0.rounded()) } ?? StrainScorer.defaultMaxHR() }
    }

    public struct Level: Sendable, Equatable {
        public let bpm: Double
        public let confirmedOn: String
        public init(bpm: Double, confirmedOn: String) { self.bpm = bpm; self.confirmedOn = confirmedOn }

        public var stored: String { "\(Int(bpm.rounded()))|\(confirmedOn)" }

        public init?(stored: String?) {
            guard let parts = stored?.split(separator: "|"), parts.count == 2,
                  let bpm = Double(parts[0]), bpm > 0 else { return nil }
            self.init(bpm: bpm, confirmedOn: String(parts[1]))
        }
    }

    public static let measuredLevelKey = "noopai:maxHeartRateMeasured"

    public static let windowDays = 90

    public static let confirmingDays = 2

    public static let plausibleAboveFormulaBpm = 25.0

    public static func gellish(age: Double) -> Double? {
        guard age > 0 else { return nil }
        return (192.0 - 0.007 * age * age).rounded()
    }

    public static func resolve(override manual: Double?, age: Double, measured: Double? = nil) -> Resolved {
        if let manual { return Resolved(bpm: manual.rounded(), source: .override) }
        let formula = gellish(age: age)
        if let measured, measured >= (formula ?? 0) { return Resolved(bpm: measured.rounded(), source: .measured) }
        if let formula { return Resolved(bpm: formula, source: .gellish) }
        return Resolved(bpm: nil, source: .default)
    }

    public static func resolve(overrideBpm: Int, age: Double, measured: Double? = nil) -> Resolved {
        resolve(override: overrideBpm > 0 ? Double(overrideBpm) : nil, age: age, measured: measured)
    }

    public static func measuredLevels(days: [String], peaks: [String: Double], age: Double) -> [String: Level] {
        guard let lastDay = days.max() else { return [:] }
        let formula = gellish(age: age)
        let plausible = peaks.filter { entry in
            entry.value > 0 && (formula.map { entry.value <= $0 + plausibleAboveFormulaBpm } ?? true)
        }
        guard let firstPeakDay = plausible.keys.min(), firstPeakDay < lastDay else { return [:] }
        let wanted = Set(days)

        let slopePerDay = 0.014 * max(age, 0) / 365.25
        var index: [String: Int] = [:]
        var carried: (level: Double, on: String)?
        func decayed(_ c: (level: Double, on: String), at i: Int) -> Double {
            c.level - slopePerDay * Double(i - (index[c.on] ?? i))
        }
        var out: [String: Level] = [:]
        var day = firstPeakDay
        var i = 0
        while day <= lastDay {
            index[day] = i
            let from = (CorrelationEngine.shiftDay(day, by: -windowDays) ?? day)
            let inWindow = plausible.filter { $0.key >= from && $0.key < day }
            let values = inWindow.values.sorted(by: >)
            if values.count >= confirmingDays {
                let level = values[confirmingDays - 1]

                let on = inWindow.filter { $0.value >= level }.keys.max() ?? day
                if level >= (carried.map { decayed($0, at: i) } ?? 0) { carried = (level, on) }
            }
            if let c = carried, wanted.contains(day) {
                out[day] = Level(bpm: decayed(c, at: i), confirmedOn: c.on)
            }
            day = (CorrelationEngine.shiftDay(day, by: 1) ?? day)
            i += 1
        }
        return out
    }
}
