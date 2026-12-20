import Foundation

public struct LocalCalendarDate: Hashable, Comparable, Sendable {

    public let year: Int

    public let month: Int

    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(daysSinceEpoch: Int) {

        var z = daysSinceEpoch + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        z -= era * 146_097
        let dayOfEra = z
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthPrime = (5 * dayOfYear + 2) / 153
        let d = dayOfYear - (153 * monthPrime + 2) / 5 + 1
        let m = monthPrime + (monthPrime < 10 ? 3 : -9)
        let y = yearOfEra + era * 400 + (m <= 2 ? 1 : 0)
        self.init(year: y, month: m, day: d)
    }

    public var daysSinceEpoch: Int {

        let y = year - (month <= 2 ? 1 : 0)
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    public var key: String {
        let y = year < 0 ? "-" + Self.pad(-year, 4) : Self.pad(year, 4)
        return "\(y)-\(Self.pad(month, 2))-\(Self.pad(day, 2))"
    }

    public func adding(days count: Int) -> LocalCalendarDate {
        LocalCalendarDate(daysSinceEpoch: daysSinceEpoch + count)
    }

    public static func < (lhs: LocalCalendarDate, rhs: LocalCalendarDate) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        var s = String(value)
        while s.count < width { s = "0" + s }
        return s
    }
}

public struct LocalDayWindow: Hashable, Sendable {

    public let date: LocalCalendarDate

    public let start: Date

    public let nextStart: Date

    public let utcOffsetSeconds: Int

    public init(date: LocalCalendarDate, start: Date, nextStart: Date, utcOffsetSeconds: Int) {
        self.date = date
        self.start = start
        self.nextStart = nextStart
        self.utcOffsetSeconds = utcOffsetSeconds
    }

    public var duration: TimeInterval {
        nextStart.timeIntervalSince(start)
    }
}

public struct LocalDayStart: Hashable, Sendable {

    public let date: LocalCalendarDate

    public let start: Date

    public init(date: LocalCalendarDate, start: Date) {
        self.date = date
        self.start = start
    }
}

public struct LocalDayWindows: Sendable {

    public static var defaultTimeZone: TimeZone { TimeZone.autoupdatingCurrent }

    public static var defaultReferenceInstant: Date { Date() }

    public let timeZone: TimeZone

    public let referenceInstant: Date

    public init(timeZone: TimeZone = LocalDayWindows.defaultTimeZone,
                referenceInstant: Date = LocalDayWindows.defaultReferenceInstant) {
        self.timeZone = timeZone
        self.referenceInstant = referenceInstant
    }

    private static let probeWindow: Int64 = 2 * 86_400

    public func start(of date: LocalCalendarDate) -> Date? {
        let localMidnight = Int64(date.daysSinceEpoch) * 86_400
        let offsetBefore = offsetSeconds(atEpochSeconds: localMidnight - Self.probeWindow)
        let offsetAfter = offsetSeconds(atEpochSeconds: localMidnight + Self.probeWindow)

        var candidates = [localMidnight - Int64(offsetBefore), localMidnight - Int64(offsetAfter)].sorted()
        if candidates.count == 2 && candidates[0] == candidates[1] { candidates.removeLast() }

        for candidate in candidates
        where candidate + Int64(offsetSeconds(atEpochSeconds: candidate)) == localMidnight {
            return Date(timeIntervalSince1970: TimeInterval(candidate))
        }

        guard offsetBefore != offsetAfter else { return nil }
        let jump = transitionEpochSeconds(around: localMidnight, offsetBefore: offsetBefore)
        guard localDate(ofEpochSeconds: jump) == date else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(jump))
    }

    public func window(of date: LocalCalendarDate) -> LocalDayWindow? {
        guard let dayStart = start(of: date) else { return nil }
        var next = date.adding(days: 1)
        var nextStart: Date?

        for _ in 0..<8 {
            if let candidate = start(of: next) {
                nextStart = candidate
                break
            }
            next = next.adding(days: 1)
        }
        guard let end = nextStart else { return nil }
        return LocalDayWindow(date: date,
                              start: dayStart,
                              nextStart: end,
                              utcOffsetSeconds: offsetSeconds(at: dayStart))
    }

    public func startOfDay(containing instant: Date) -> Date {
        let date = localDate(of: instant)

        guard let start = start(of: date) else { return instant }
        return start
    }

    public func dayKey(for instant: Date) -> String {
        localDate(of: instant).key
    }

    public func localDate(of instant: Date) -> LocalCalendarDate {
        localDate(ofEpochSeconds: Int64(instant.timeIntervalSince1970.rounded(.down)))
    }

    public func backwardRun(endingAt date: LocalCalendarDate, count: Int) -> [LocalDayStart] {
        guard count > 0 else { return [] }
        let endDay = date.daysSinceEpoch
        var run: [LocalDayStart] = []
        run.reserveCapacity(count)
        for back in stride(from: count - 1, through: 0, by: -1) {
            let day = LocalCalendarDate(daysSinceEpoch: endDay - back)
            if let start = start(of: day) {
                run.append(LocalDayStart(date: day, start: start))
            }
        }
        return run
    }

    public func sleepReadWindowEnd(of date: LocalCalendarDate) -> Date? {
        guard let window = window(of: date) else { return nil }
        return min(window.nextStart, referenceInstant)
    }

    public func offsetSeconds(at instant: Date) -> Int {
        timeZone.secondsFromGMT(for: instant)
    }

    public static var observedTimeZoneDataVersion: String? {
        #if canImport(Darwin)
        return NSTimeZone.timeZoneDataVersion
        #else
        return nil
        #endif
    }

    public static func timeZoneDataVersionNote(recorded: String, observed: String?) -> String {
        let observedText = observed.map { "observes \($0)" }
            ?? "cannot observe its own time-zone database version"
        return "time-zone database version: the oracle records \(recorded); this platform \(observedText)."
    }

    private func offsetSeconds(atEpochSeconds seconds: Int64) -> Int {
        timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(seconds)))
    }

    private func localDate(ofEpochSeconds seconds: Int64) -> LocalCalendarDate {
        let localSeconds = seconds + Int64(offsetSeconds(atEpochSeconds: seconds))
        var days = localSeconds / 86_400
        if localSeconds < 0 && localSeconds % 86_400 != 0 { days -= 1 }
        return LocalCalendarDate(daysSinceEpoch: Int(days))
    }

    private func transitionEpochSeconds(around localMidnight: Int64, offsetBefore: Int) -> Int64 {
        var low = localMidnight - Self.probeWindow
        var high = localMidnight + Self.probeWindow
        while high - low > 1 {
            let mid = low + (high - low) / 2
            if offsetSeconds(atEpochSeconds: mid) == offsetBefore {
                low = mid
            } else {
                high = mid
            }
        }
        return high
    }
}
