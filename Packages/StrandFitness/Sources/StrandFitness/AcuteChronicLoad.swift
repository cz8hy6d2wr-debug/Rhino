import Foundation

public enum CardioLoad {
    public static func trimp(_ session: FitnessCardioSession, physiology: FitnessPhysiology,
                             maxGapS: Double = 15) -> Double {
        let (k, b) = coefficients(physiology.sex)
        func perMinute(_ bpm: Double) -> Double {
            let r = min(1, max(0, physiology.reserveFraction(bpm)))
            return r * k * exp(b * r)
        }
        if session.heartRate.isEmpty {
            guard let avg = session.averageHeartRate else { return 0 }
            return session.durationS / 60 * perMinute(avg)
        }
        let s = session.heartRate.sorted { $0.ts < $1.ts }
        var total = 0.0
        for (i, x) in s.enumerated() {
            let next = i + 1 < s.count ? s[i + 1].ts : x.ts + 1
            total += min(max(0, next - x.ts), maxGapS) / 60 * perMinute(x.bpm)
        }
        return total
    }

    static func coefficients(_ sex: FitnessPhysiology.Sex) -> (Double, Double) {
        switch sex {
        case .male: (0.64, 1.92)
        case .female: (0.86, 1.67)
        case .unspecified: (0.75, 1.795)
        }
    }
}

public enum AcuteChronicLoad {
    public enum Status: String, Sendable, CaseIterable {
        case calibrating, detraining, maintaining, productive, fatigued
    }

    public struct Reading: Equatable, Sendable {
        public let acute: Double
        public let chronic: Double
        public let optimal: ClosedRange<Double>

        public let gaugeMax: Double
        public let status: Status

        public var ratio: Double? { chronic > 0 ? acute / chronic : nil }
    }

    public static let acuteDays = 7
    public static let chronicDays = 42
    public static let optimalRatio: ClosedRange<Double> = 0.8...1.3
    public static let minimumSessions = 10

    public static func reading(dailyLoad: [Date: Double], sessionDates: [Date], asOf day: Date,
                               calendar: Calendar = .current) -> Reading {
        let today = calendar.startOfDay(for: day)
        func mean(_ days: Int) -> Double {
            var sum = 0.0
            for i in 0..<days {
                if let d = calendar.date(byAdding: .day, value: -i, to: today) { sum += dailyLoad[d] ?? 0 }
            }
            return sum / Double(days)
        }
        let acute = mean(acuteDays), chronic = mean(chronicDays)
        let optimal = (optimalRatio.lowerBound * chronic)...(optimalRatio.upperBound * chronic)
        let status = isCalibrated(sessionDates, asOf: today, calendar: calendar)
            ? status(acute: acute, chronic: chronic) : .calibrating
        return Reading(acute: acute, chronic: chronic, optimal: optimal,
                       gaugeMax: max(1.4 * optimal.upperBound, acute * 1.05, 1), status: status)
    }

    public static func status(acute: Double, chronic: Double) -> Status {
        guard chronic > 0 else { return acute > 0 ? .fatigued : .detraining }
        let r = acute / chronic
        if r < 0.8 { return .detraining }
        if r < 1.0 { return .maintaining }
        if r <= 1.3 { return .productive }
        return .fatigued
    }

    static func isCalibrated(_ dates: [Date], asOf today: Date, calendar: Calendar) -> Bool {
        guard let start42 = calendar.date(byAdding: .day, value: -(chronicDays - 1), to: today),
              let start28 = calendar.date(byAdding: .day, value: -27, to: today),
              let end = calendar.date(byAdding: .day, value: 1, to: today) else { return false }
        let inWindow = dates.filter { $0 >= start42 && $0 < end }
        return inWindow.count >= minimumSessions && inWindow.contains { $0 >= start28 }
    }

    public static func dailyTotals(_ loads: [(date: Date, load: Double)], calendar: Calendar = .current) -> [Date: Double] {
        var out: [Date: Double] = [:]
        for l in loads { out[calendar.startOfDay(for: l.date), default: 0] += l.load }
        return out
    }
}
