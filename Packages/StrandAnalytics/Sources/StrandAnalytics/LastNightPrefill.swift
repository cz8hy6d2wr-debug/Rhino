import Foundation

public enum LastNightPrefill {
    public struct Food: Equatable, Sendable {

        public let start: Int
        public let kcal: Double
        public let alcoholG: Double

        public init(start: Int, kcal: Double, alcoholG: Double) {
            self.start = start
            self.kcal = kcal
            self.alcoholG = alcoholG
        }
    }

    public static let gramsPerDrink = 14.0

    public static let alcoholWindow = 12 * 3600

    public static let lateMealWindow = 3 * 3600

    public static func drinks(_ foods: [Food], sleep: Int) -> Int? {
        let grams = foods.filter { $0.start >= sleep - alcoholWindow && $0.start <= sleep }.reduce(0) { $0 + $1.alcoholG }
        guard grams > 0 else { return nil }
        return max(1, Int((grams / gramsPerDrink).rounded()))
    }

    public static func lateMeal(_ foods: [Food], sleep: Int) -> Bool {
        foods.contains { $0.start >= sleep - lateMealWindow && $0.start <= sleep && $0.kcal > 0 }
    }
}
