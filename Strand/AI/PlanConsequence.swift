import Foundation
import StrandAnalytics

enum PlanConsequence {

    struct Outlook: Equatable {
        let sport: String

        let chargeCost: Double?

        let bounceBackDays: Int?

        let costConfidence: ScoreConfidence?

        let forecastCharge: Double?

        let forecastBand: Double?

        let sampleCount: Int?

        func sentence() -> String {
            var parts: [String] = []
            if let cost = chargeCost, let n = sampleCount {
                let points = Int(abs(cost).rounded())
                if abs(cost) < ActivityCostEngine.barelyMovesPoints {
                    parts.append("\(sport) barely moves your next-day Charge (from \(n) of your sessions)")
                } else {
                    let dir = cost >= 0 ? "costs you" : "lifts"
                    var s = "\(sport) usually \(dir) about \(points) Charge point\(points == 1 ? "" : "s") "
                        + "the next morning"
                    if let days = bounceBackDays {
                        s += " and takes about \(days) day\(days == 1 ? "" : "s") to bounce back"
                    }
                    s += " (from \(n) of your sessions)"
                    parts.append(s)
                }
            } else {
                parts.append("I don't have enough of your own \(sport) sessions yet to say what it costs you")
            }
            if let charge = forecastCharge, let band = forecastBand {
                parts.append(String(format: "tomorrow projects around %.0f ± %.0f", charge, band))
            }
            return parts.joined(separator: "; ") + "."
        }
    }

    struct Comparison: Equatable {
        let from: Outlook
        let to: Outlook

        func sentence() -> String {
            "\(to.sentence()) For comparison: \(from.sentence()) Your call — I'll plan around whichever "
                + "you pick."
        }
    }

    struct Inputs: Equatable {

        var recoveryByDay: [String: Double]

        var activityDaysBySport: [String: Set<String>]

        var recentCharge: [Double]

        var recentEffort: [Double]

        var typicalSleepHours: Double

        var sleepNights: Int

        init(recoveryByDay: [String: Double] = [:],
             activityDaysBySport: [String: Set<String>] = [:],
             recentCharge: [Double] = [],
             recentEffort: [Double] = [],
             typicalSleepHours: Double = RecoveryForecaster.defaultNeedHours,
             sleepNights: Int = 0) {
            self.recoveryByDay = recoveryByDay
            self.activityDaysBySport = activityDaysBySport
            self.recentCharge = recentCharge
            self.recentEffort = recentEffort
            self.typicalSleepHours = typicalSleepHours
            self.sleepNights = sleepNights
        }
    }

    static func outlook(sport: String,
                        plannedEffort: Double?,
                        plannedSleepHours: Double? = nil,
                        inputs: Inputs) -> Outlook {
        let costs = ActivityCostEngine.evaluate(activityDaysBySport: inputs.activityDaysBySport,
                                                recoveryByDay: inputs.recoveryByDay)

        let match = costs.first { $0.sport.lowercased() == sport.lowercased() }
        let forecast = RecoveryForecaster.forecast(
            recentCharge: inputs.recentCharge,
            recentEffort: inputs.recentEffort,
            todayEffort: plannedEffort,
            plannedSleepHours: plannedSleepHours ?? inputs.typicalSleepHours,
            needHours: inputs.typicalSleepHours,
            needNights: inputs.sleepNights)
        return Outlook(sport: sport,
                       chargeCost: match?.delta,
                       bounceBackDays: match?.daysToBaseline,
                       costConfidence: match?.confidence,
                       forecastCharge: forecast?.charge,
                       forecastBand: forecast?.band,
                       sampleCount: match?.n)
    }

    static func compare(from: String, fromEffort: Double?,
                        to: String, toEffort: Double?,
                        plannedSleepHours: Double? = nil,
                        inputs: Inputs) -> Comparison {
        Comparison(
            from: outlook(sport: from, plannedEffort: fromEffort,
                          plannedSleepHours: plannedSleepHours, inputs: inputs),
            to: outlook(sport: to, plannedEffort: toEffort,
                        plannedSleepHours: plannedSleepHours, inputs: inputs))
    }

    static func simulate(todayEffort: Double?, plannedSleepHours: Double, inputs: Inputs) -> String? {
        guard let f = RecoveryForecaster.forecast(
            recentCharge: inputs.recentCharge,
            recentEffort: inputs.recentEffort,
            todayEffort: todayEffort,
            plannedSleepHours: plannedSleepHours,
            needHours: inputs.typicalSleepHours,
            needNights: inputs.sleepNights) else { return nil }
        var s = String(format: "With effort %@ today and %.1f h sleep tonight, tomorrow's Charge "
                       + "projects around %.0f (± %.0f, baseline %.0f).",
                       todayEffort.map { String(format: "%.0f", $0) } ?? "unspecified",
                       plannedSleepHours, f.charge, f.band, f.baseline)
        if f.confidence != .solid {
            s += " Confidence: \(f.confidence.rawValue) — treat it as a direction, not a promise."
        }
        return s
    }
}
