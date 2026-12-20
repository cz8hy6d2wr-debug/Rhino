import Foundation
import WhoopStore
import StrandAnalytics

enum GoalFeasibility {

    enum Verdict: String, Equatable {

        case supported

        case ambitious

        case unrealistic

        case unknown
    }

    struct Assessment: Equatable {
        let verdict: Verdict

        let rationale: String

        let suggestion: String?
    }

    struct Evidence: Equatable {

        var vo2max: Double?

        var longestRecentRunKm: Double?

        var sessionsPerWeek: Double?

        var meanSleepHours: Double?

        init(vo2max: Double? = nil, longestRecentRunKm: Double? = nil,
             sessionsPerWeek: Double? = nil, meanSleepHours: Double? = nil) {
            self.vo2max = vo2max
            self.longestRecentRunKm = longestRecentRunKm
            self.sessionsPerWeek = sessionsPerWeek
            self.meanSleepHours = meanSleepHours
        }
    }

    static let runUnrealisticMultiple = 4.0

    static let runAmbitiousMultiple = 2.0

    static let consistencyAmbitiousJump = 3.0

    static func assess(goal: CoachGoal, evidence: Evidence, now: Date = Date()) -> Assessment {
        guard let weeks = goal.weeksRemaining(from: now) else {
            return Assessment(verdict: .unknown,
                              rationale: "No target date set, so there's no runway to judge against.",
                              suggestion: nil)
        }
        guard weeks > 0 else {
            return Assessment(verdict: .unknown,
                              rationale: "That target date has already passed.",
                              suggestion: nil)
        }

        switch goal.kind {
        case .run:         return assessRun(goal: goal, evidence: evidence, weeks: weeks)
        case .consistency: return assessConsistency(goal: goal, evidence: evidence)
        case .sleep:       return assessSleep(goal: goal, evidence: evidence)
        case .weight:

            return Assessment(
                verdict: .unknown,
                rationale: "I track your weight but I have no nutrition data, and that's where most of "
                    + "weight change is decided — so I won't pretend to judge whether this lands. I've "
                    + "sense-checked the pace separately, and I'll plan your training around it.",
                suggestion: nil)
        case .strength, .stress, .recovery, .custom:
            return Assessment(
                verdict: .unknown,
                rationale: "I can hold this goal and shape your training around it, but I can't measure "
                    + "it from your strap — so I won't guess at progress. Tell me how it's going and "
                    + "I'll factor that in.",
                suggestion: nil)
        }
    }

    private static func assessRun(goal: CoachGoal, evidence: Evidence, weeks: Double) -> Assessment {
        guard let target = goal.target, target > 0 else {
            return Assessment(verdict: .unknown,
                              rationale: "No target distance set, so there's nothing to size up.",
                              suggestion: nil)
        }
        let vo2Note = evidence.vo2max.map {
            String(format: " (for context, your estimated VO₂max is %.0f ml/kg/min)", $0)
        } ?? ""

        guard let longest = evidence.longestRecentRunKm, longest > 0 else {
            return Assessment(
                verdict: .unknown,
                rationale: "I can't see any recent runs, so I don't know your starting point. That's not "
                    + "a no — plenty of people start from zero — I just can't size it up until you've "
                    + "logged a few runs." + vo2Note,
                suggestion: nil)
        }

        let multiple = target / longest
        let longestText = String(format: "%.1f km", longest)
        let targetText = String(format: "%.1f km", target)
        let weeksText = String(format: "%.0f", weeks.rounded())

        if multiple > runUnrealisticMultiple {
            let reachable = longest * runAmbitiousMultiple
            return Assessment(
                verdict: .unrealistic,
                rationale: "\(targetText) in \(weeksText) weeks is more than \(String(format: "%.0f", multiple))× "
                    + "your longest recent run (\(longestText)). That's not a build-up, that's a leap — and "
                    + "leaps are where injuries come from." + vo2Note,
                suggestion: String(format: "From \(longestText), something around %.0f km by then is a "
                                   + "solid, safe stretch — or keep \(targetText) and give it more runway.",
                                   reachable))
        }
        if multiple > runAmbitiousMultiple {
            return Assessment(
                verdict: .ambitious,
                rationale: "\(targetText) is about \(String(format: "%.1f", multiple))× your longest recent "
                    + "run (\(longestText)), with \(weeksText) weeks to get there. Reachable, but it needs a "
                    + "consistent build and no interruptions." + vo2Note,
                suggestion: nil)
        }
        return Assessment(
            verdict: .supported,
            rationale: "You've already run \(longestText), so \(targetText) in \(weeksText) weeks is a "
                + "routine progression rather than a stretch." + vo2Note,
            suggestion: nil)
    }

    private static func assessConsistency(goal: CoachGoal, evidence: Evidence) -> Assessment {
        guard let target = goal.target, target > 0 else {
            return Assessment(verdict: .unknown,
                              rationale: "No weekly session target set.", suggestion: nil)
        }
        guard let current = evidence.sessionsPerWeek else {
            return Assessment(verdict: .unknown,
                              rationale: "I can't see enough recent training history to know where you're "
                                  + "starting from.", suggestion: nil)
        }
        let jump = target - current
        let currentText = String(format: "%.1f", current)
        let targetText = String(format: "%.0f", target)
        if jump > consistencyAmbitiousJump {
            return Assessment(
                verdict: .ambitious,
                rationale: "You're averaging \(currentText) sessions a week and aiming for \(targetText). "
                    + "That's a real change in your week, not just your training — the usual thing that "
                    + "breaks is the calendar, not the body.",
                suggestion: nil)
        }
        return Assessment(
            verdict: .supported,
            rationale: "You're averaging \(currentText) sessions a week; \(targetText) is a step up you can "
                + "hold.",
            suggestion: nil)
    }

    private static func assessSleep(goal: CoachGoal, evidence: Evidence) -> Assessment {
        guard let target = goal.target, target > 0 else {
            return Assessment(verdict: .unknown, rationale: "No sleep target set.", suggestion: nil)
        }
        guard let current = evidence.meanSleepHours else {
            return Assessment(verdict: .unknown,
                              rationale: "Not enough nights recorded yet to know your usual.", suggestion: nil)
        }
        let delta = target - current
        let currentText = String(format: "%.1f h", current)
        let targetText = String(format: "%.1f h", target)
        if delta > 1.5 {
            return Assessment(
                verdict: .ambitious,
                rationale: "You're averaging \(currentText) and aiming for \(targetText) — that's a big shift, "
                    + "and it's a schedule problem more than a training one.",
                suggestion: nil)
        }
        return Assessment(
            verdict: .supported,
            rationale: "You're averaging \(currentText); \(targetText) is within reach of a earlier, steadier "
                + "bedtime.",
            suggestion: nil)
    }
}

