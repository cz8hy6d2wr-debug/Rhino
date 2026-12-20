import Foundation

public enum GoalMilestones {

    public struct Milestone: Equatable, Sendable {

        public let value: Double

        public let expectedDate: Date
        public init(value: Double, expectedDate: Date) {
            self.value = value
            self.expectedDate = expectedDate
        }
    }

    public static let preferredCount = 6

    static let ladder: [Double] = [1, 2, 2.5, 5, 10]

    public static func step(forSpan span: Double, preferredCount: Int = preferredCount) -> Double? {
        let magnitudeInput = abs(span)
        guard magnitudeInput > 0, magnitudeInput.isFinite, preferredCount > 0 else { return nil }
        let raw = magnitudeInput / Double(preferredCount)
        let magnitude = pow(10, floor(log10(raw)))
        let normalized = raw / magnitude
        let rung = ladder.first { $0 >= normalized - 1e-9 } ?? 10
        return rung * magnitude
    }

    public static func suggest(baseline: Double, target: Double,
                               createdAt: Date, targetDate: Date,
                               preferredCount: Int = preferredCount) -> [Milestone] {
        guard baseline.isFinite, target.isFinite, baseline != target,
              targetDate > createdAt,
              let step = step(forSpan: target - baseline, preferredCount: preferredCount)
        else { return [] }

        let low = min(baseline, target)
        let high = max(baseline, target)

        var anchors: [Double] = []
        var k = (low / step).rounded(.down) + 1
        while k * step < high - 1e-9 {
            let value = k * step
            if value > low + 1e-9 { anchors.append(value) }
            k += 1
        }

        anchors.sort { baseline < target ? $0 < $1 : $0 > $1 }
        anchors.append(target)

        let totalSpan = target - baseline
        let totalTime = targetDate.timeIntervalSince(createdAt)
        return anchors.map { value in
            let fraction = (value - baseline) / totalSpan
            return Milestone(value: value,
                             expectedDate: createdAt.addingTimeInterval(fraction * totalTime))
        }
    }

    public enum Verdict: Equatable, Sendable {

        case onCourse

        case ahead

        case behind

        case movingAway

        case unforeseeable

        case notEnoughData
    }

    public struct Course: Equatable, Sendable {

        public let plannedNow: Double

        public let deviation: Double

        public let observedRatePerDay: Double?

        public let projectedDate: Date?

        public let daysLate: Int?
        public let verdict: Verdict
    }

    public static let minimumRateDays = 14

    public static let minimumRatePoints = 8

    public static let rateWindowDays = 28

    public static let horizonMultiple: Double = 2.0

    public static let onCourseTolerance: Double = 0.02

    public struct Sample: Equatable, Sendable {
        public let date: Date
        public let value: Double
        public init(date: Date, value: Double) {
            self.date = date
            self.value = value
        }
    }

    public static func course(baseline: Double, target: Double,
                              createdAt: Date, targetDate: Date,
                              current: Double,
                              series: [Sample],
                              now: Date) -> Course? {
        guard baseline.isFinite, target.isFinite, baseline != target,
              targetDate > createdAt, current.isFinite else { return nil }

        let totalTime = targetDate.timeIntervalSince(createdAt)
        let elapsed = max(0, now.timeIntervalSince(createdAt))
        let plannedRatePerSecond = (target - baseline) / totalTime
        let plannedNow = baseline + plannedRatePerSecond * min(elapsed, totalTime)
        let deviation = current - plannedNow
        let span = abs(target - baseline)

        let towardGoal = (target > baseline) ? 1.0 : -1.0
        let progressDeviation = deviation * towardGoal

        guard let rate = observedRatePerDay(series: series, now: now) else {
            return Course(plannedNow: plannedNow, deviation: deviation, observedRatePerDay: nil,
                          projectedDate: nil, daysLate: nil, verdict: .notEnoughData)
        }

        let movingTowardGoal = rate * towardGoal > 0
        let remaining = target - current
        guard movingTowardGoal, abs(remaining) > 1e-9 else {

            let verdict: Verdict = movingTowardGoal ? .ahead : .movingAway
            return Course(plannedNow: plannedNow, deviation: deviation, observedRatePerDay: rate,
                          projectedDate: nil, daysLate: nil, verdict: verdict)
        }

        let daysToTarget = remaining / rate
        let projected = now.addingTimeInterval(daysToTarget * 86_400)
        let horizon = targetDate.addingTimeInterval(totalTime * horizonMultiple)
        guard projected <= horizon else {
            return Course(plannedNow: plannedNow, deviation: deviation, observedRatePerDay: rate,
                          projectedDate: nil, daysLate: nil, verdict: .unforeseeable)
        }

        let daysLate = Int((projected.timeIntervalSince(targetDate) / 86_400).rounded())
        let verdict: Verdict
        if abs(progressDeviation) <= span * onCourseTolerance {
            verdict = .onCourse
        } else {
            verdict = progressDeviation > 0 ? .ahead : .behind
        }
        return Course(plannedNow: plannedNow, deviation: deviation, observedRatePerDay: rate,
                      projectedDate: projected, daysLate: daysLate, verdict: verdict)
    }

    public static func observedRatePerDay(series: [Sample], now: Date,
                                          windowDays: Int = rateWindowDays) -> Double? {
        let cutoff = now.addingTimeInterval(-Double(windowDays) * 86_400)
        let window = series.filter { $0.date >= cutoff && $0.date <= now && $0.value.isFinite }
            .sorted { $0.date < $1.date }
        guard window.count >= minimumRatePoints,
              let first = window.first, let last = window.last else { return nil }
        let spanDays = last.date.timeIntervalSince(first.date) / 86_400
        guard spanDays >= Double(minimumRateDays) else { return nil }

        let xs = window.map { $0.date.timeIntervalSince(first.date) / 86_400 }
        let ys = window.map(\.value)
        let n = Double(window.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n
        var numerator = 0.0
        var denominator = 0.0
        for (x, y) in zip(xs, ys) {
            numerator += (x - meanX) * (y - meanY)
            denominator += (x - meanX) * (x - meanX)
        }
        guard denominator > 1e-9 else { return nil }
        return numerator / denominator
    }
}
