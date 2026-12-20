import Foundation

public enum RacePredictions {
    public struct Effort: Sendable, Equatable {
        public let meters: Double
        public let seconds: Double

        public let ts: Int
        public init(meters: Double, seconds: Double, ts: Int) {
            self.meters = meters
            self.seconds = seconds
            self.ts = ts
        }
    }

    public struct Race: Sendable, Equatable, Hashable {
        public let name: String
        public let meters: Double
    }

    public struct Prediction: Sendable, Equatable {
        public let race: Race

        public let seconds: Double?

        public let from: Effort?

        public var neededMeters: Double { race.meters * RacePredictions.minimumFraction }
    }

    public static let races = [Race(name: "5K", meters: 5_000), Race(name: "10K", meters: 10_000),
                               Race(name: "Half", meters: 21_097.5), Race(name: "Marathon", meters: 42_195)]
    public static let exponent = 1.06
    public static let windowDays = 90
    public static let minimumFraction = 1.0 / 8

    public static let trendDays = 30

    public static func predict(_ efforts: [Effort], asOf now: Int) -> [Prediction] {
        let from = now - windowDays * 86_400
        let recent = efforts.filter { $0.ts > from && $0.ts <= now && $0.meters > 0 && $0.seconds > 0 }
        return races.map { race in
            let best = recent.filter { $0.meters >= race.meters * minimumFraction }
                .map { (effort: $0, seconds: $0.seconds * pow(race.meters / $0.meters, exponent)) }
                .min { $0.seconds < $1.seconds }
            return Prediction(race: race, seconds: best?.seconds, from: best?.effort)
        }
    }

    public static func trend(_ efforts: [Effort], asOf now: Int) -> [Race: Double] {
        let today = predict(efforts, asOf: now)
        let before = predict(efforts, asOf: now - trendDays * 86_400)
        var out: [Race: Double] = [:]
        for (a, b) in zip(today, before) {
            if let s = a.seconds, let t = b.seconds { out[a.race] = s - t }
        }
        return out
    }
}
