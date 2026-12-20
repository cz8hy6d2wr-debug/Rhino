import Foundation
import StrandAnalytics

enum SveaAnswerCheck {
    enum Verdict: String { case fits, conflicts, unchecked }

    struct Line: Equatable {
        let answer: String
        let verdict: Verdict
        let why: String
    }

    struct Measured: Equatable {

        var sleepScore: Double?
        var recovery: Double?

        var interruptionsMin: Double?

        var lastFoodBeforeBedMin: Double?
        var illness: IllnessSignalEngine.Level?

        var loggedElsewhere: Set<String> = []
    }

    static func feel(_ feel: String, _ m: Measured) -> Line {
        let label = "Felt \(feel)"
        guard m.sleepScore != nil || m.recovery != nil else {
            return Line(answer: label, verdict: .unchecked, why: "no sleep score or recovery yet")
        }
        let figures = [m.sleepScore.map { "sleep score \(Int($0.rounded()))" },
                       m.recovery.map { "recovery \(Int($0.rounded()))%" }].compactMap { $0 }.joined(separator: ", ")
        let poor = (m.sleepScore ?? 100) < 50 || (m.recovery ?? 100) < 34
        let good = (m.sleepScore ?? 0) >= 85 && (m.recovery ?? 0) >= 67
        let verdict: Verdict
        switch feel {
        case "rested": verdict = poor ? .conflicts : (m.sleepScore ?? 0) >= 70 || (m.recovery ?? 0) >= 67 ? .fits : .unchecked
        case "rough": verdict = good ? .conflicts : (m.sleepScore ?? 100) < 70 || (m.recovery ?? 100) < 34 ? .fits : .unchecked
        default: verdict = poor || good ? .unchecked : .fits
        }
        return Line(answer: label, verdict: verdict, why: figures)
    }

    static func answer(item: String, name: String, yes: Bool, _ m: Measured) -> Line {
        let label = "\(name): \(yes ? "yes" : "no")"
        switch item {
        case "lateMeal":
            guard let gap = m.lastFoodBeforeBedMin else {
                return Line(answer: label, verdict: .unchecked, why: "no timed food logged that evening")
            }
            let late = gap < 180
            let why = "last food logged \(clock(gap)) before bed"
            return Line(answer: label, verdict: late == yes ? .fits : (yes ? .unchecked : .conflicts), why: why)
        case "sleepInterruption":
            guard let awake = m.interruptionsMin else {
                return Line(answer: label, verdict: .unchecked, why: "no sleep timeline for the night")
            }
            let why = "\(Int(awake.rounded())) min awake between falling asleep and waking"
            if yes { return Line(answer: label, verdict: awake >= 10 ? .fits : awake < 2 ? .conflicts : .unchecked, why: why) }
            return Line(answer: label, verdict: awake >= 20 ? .conflicts : awake < 10 ? .fits : .unchecked, why: why)
        case "sick":
            guard let level = m.illness else {
                return Line(answer: label, verdict: .unchecked, why: "no illness signal yet")
            }
            let signal = level == .raised || level == .mild || level == .suppressed
            let why = signal ? "resting pulse, skin temperature or breathing are off their usual" : "vitals are at their usual"
            if yes { return Line(answer: label, verdict: signal ? .fits : .unchecked, why: why) }
            return Line(answer: label, verdict: level == .raised ? .conflicts : .fits, why: why)
        default:
            if !yes, m.loggedElsewhere.contains(item) {
                return Line(answer: label, verdict: .conflicts, why: "the log has \(name.lowercased()) that evening from another source")
            }
            return Line(answer: label, verdict: .unchecked, why: "nothing measured to check it")
        }
    }

    static func block(_ lines: [Line]) -> String {
        guard !lines.isEmpty else { return "" }
        var out = ["LAST NIGHT, AS THE WEARER ANSWERED THIS MORNING (each checked against the data; a tap can be a mistake):"]
        for l in lines { out.append("- \(l.answer) [\(l.verdict.rawValue)]: \(l.why)") }
        out.append("Treat [fits] as fact. [unchecked] is only what they said: use it, never as measured. For a "
                   + "[conflicts] line, take neither side: name what they answered and what the data shows, and ask "
                   + "which is right in one short question.")
        return out.joined(separator: "\n")
    }

    private static func clock(_ minutes: Double) -> String {
        let m = Int(max(0, minutes).rounded())
        return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
    }
}
