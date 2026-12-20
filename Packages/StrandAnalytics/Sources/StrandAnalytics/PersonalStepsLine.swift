import Foundation

public enum PersonalStepsLine {

    public static let defaultLine = 60.0

    public static let floor = ActivityBoutDetector.lightMinStepsPerMin
    public static let ceiling = 95.0

    public static let minAnswersEach = 3

    public static func line(workouts: [Double], busy: [Double]) -> Double {
        guard workouts.count >= minAnswersEach, busy.count >= minAnswersEach else { return defaultLine }
        let w = median(workouts), b = median(busy)
        guard w > b + minSeparation else { return ceiling }
        return min(ceiling, max(floor, (w + b) / 2))
    }

    public static let minSeparation = 10.0

    static func median(_ xs: [Double]) -> Double {
        let s = xs.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}
