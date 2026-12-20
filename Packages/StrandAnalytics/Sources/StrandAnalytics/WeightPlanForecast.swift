import Foundation

public enum WeightPlanForecast {

    public static let kcalPerKg = 7700.0
    public static let burnChangePerKg = 25.0
    public static let minimumIntake = 1200.0
    public static let band = 0.2

    public static let horizonDays = 730

    public static func dailyShift(fractionPerWeek fraction: Double, weightKg: Double) -> Double {
        guard fraction.isFinite, weightKg.isFinite, weightKg > 0 else { return 0 }
        return abs(fraction) * weightKg * kcalPerKg / 7
    }

    public static func allowsDeficit(weightKg: Double, heightCm: Double, ageYears: Int?) -> Bool {
        if let ageYears, ageYears < 18 { return false }
        guard heightCm > 0, weightKg > 0 else { return true }
        let m = heightCm / 100
        return weightKg / (m * m) >= 18.5
    }

    public struct Point: Equatable, Sendable {
        public let day: Int
        public let kg: Double
    }

    public struct Forecast: Equatable, Sendable {

        public let days: Int?
        public let fastestDays: Int?
        public let slowestDays: Int?

        public let holdKcal: Double

        public let floorLimited: Bool

        public let path: [Point]

        public let slowPath: [Point]
        public let fastPath: [Point]
    }

    public static func isBreak(day: Int, on: Int, off: Int) -> Bool {
        guard day >= 0, on > 0, off > 0 else { return false }
        return day % (on + off) >= on
    }

    public static func forecast(startKg: Double, goalKg: Double, fractionPerWeek: Double,
                                maintenanceKcal: Double, breaks: (on: Int, off: Int)? = nil,
                                planDay: Int = 0) -> Forecast? {
        guard startKg.isFinite, goalKg.isFinite, startKg > 0, goalKg > 0, maintenanceKcal > 0,
              fractionPerWeek.isFinite, fractionPerWeek > 0, abs(goalKg - startKg) >= 0.1 else { return nil }
        let losing = goalKg < startKg
        func run(_ effect: Double) -> (days: Int?, limited: Bool, path: [Point]) {
            var w = startKg
            var limited = false
            var path = [Point(day: 0, kg: w)]
            for day in 1...horizonDays {
                let burn = maintenanceKcal - burnChangePerKg * (startKg - w)
                var shift = dailyShift(fractionPerWeek: fractionPerWeek, weightKg: w)
                let resting = losing && breaks.map { isBreak(day: planDay + day - 1, on: $0.on, off: $0.off) } == true
                if resting { shift = 0 }
                if losing, !resting {
                    let room = max(0, burn - minimumIntake)
                    if shift > room { shift = room; limited = true }
                }
                w += (losing ? -shift : shift) * effect / kcalPerKg
                let arrived = losing ? w <= goalKg : w >= goalKg
                if arrived {
                    path.append(Point(day: day, kg: goalKg))
                    return (day, limited, path)
                }
                if day % 7 == 0 { path.append(Point(day: day, kg: w)) }
                if shift <= 0, !resting { break }
            }
            return (nil, limited, path)
        }
        let planned = run(1), fast = run(1 + band), slow = run(1 - band)
        let hold = maintenanceKcal - burnChangePerKg * (startKg - goalKg)
        return Forecast(days: planned.days, fastestDays: fast.days, slowestDays: slow.days,
                        holdKcal: (hold / 10).rounded() * 10, floorLimited: planned.limited,
                        path: planned.path, slowPath: slow.path, fastPath: fast.path)
    }
}
