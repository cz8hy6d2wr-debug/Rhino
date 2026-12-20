import Foundation

public enum BatteryEstimator {

    public static let ratedLifeHoursWhoop4: Double = 108
    public static let ratedLifeHoursWhoop5: Double = 288

    public static let minSpanHours: Double = 2.0
    public static let minDropPct: Double = 2.0

    public static let chargeStepPct: Double = 1.0

    public static let nearFullPct: Double = 90.0

    public enum Source: String, Equatable, Sendable { case measured, rated }

    public struct Estimate: Equatable, Sendable {

        public let remainingHours: Double
        public let source: Source

        public let currentSoc: Double

        public init(remainingHours: Double, source: Source, currentSoc: Double) {
            self.remainingHours = remainingHours
            self.source = source
            self.currentSoc = currentSoc
        }

        public var daysRemaining: Double { remainingHours / 24 }

        public var hoursRemaining: Double { remainingHours }
    }

    public static func estimate(samples: [(ts: Int, soc: Double)], ratedHours: Double) -> Estimate? {
        let sorted = samples.sorted { $0.ts < $1.ts }
        guard let last = sorted.last else { return nil }
        let current = last.soc

        let run = dischargeFitWindow(sorted)

        let measuredRate: Double? = {
            guard run.count >= 2, let first = run.first, let lastRun = run.last else { return nil }
            let spanHours = Double(lastRun.ts - first.ts) / 3600.0
            let drop = first.soc - lastRun.soc
            guard spanHours >= minSpanHours, drop >= minDropPct else { return nil }
            let rate = drop / spanHours
            return rate > 0 ? rate : nil
        }()

        let rate = measuredRate ?? (100.0 / max(ratedHours, 1))
        let remaining = max(0, current) / rate

        let clamped = min(remaining, ratedHours * 1.5 * (max(0, current) / 100.0))
        return Estimate(remainingHours: clamped,
                        source: measuredRate != nil ? .measured : .rated,
                        currentSoc: current)
    }

    static func dischargeFitWindow(_ sorted: [(ts: Int, soc: Double)]) -> [(ts: Int, soc: Double)] {
        guard sorted.count >= 2 else { return sorted }

        var startIdx = 0
        for i in stride(from: sorted.count - 1, through: 1, by: -1)
        where sorted[i].soc > sorted[i - 1].soc + chargeStepPct && sorted[i].soc >= nearFullPct {
            startIdx = i
            break
        }

        if startIdx == 0 {
            var chargeStepIdxs: [Int] = []
            for i in 1..<sorted.count where sorted[i].soc > sorted[i - 1].soc + chargeStepPct {
                chargeStepIdxs.append(i)
            }
            let searchFloor = chargeStepIdxs.count >= 2 ? chargeStepIdxs[chargeStepIdxs.count - 2] : 0
            var maxIdx = searchFloor
            for i in searchFloor..<sorted.count where sorted[i].soc >= sorted[maxIdx].soc { maxIdx = i }
            startIdx = maxIdx
        }

        var endIdx = sorted.count - 1
        if endIdx - startIdx >= 1 {
            for i in stride(from: sorted.count - 1, through: startIdx + 1, by: -1)
            where sorted[i].soc > sorted[i - 1].soc + chargeStepPct && sorted[i].soc < nearFullPct {
                endIdx = i - 1
                break
            }
        }
        guard endIdx > startIdx else { return Array(sorted[startIdx...]) }
        return Array(sorted[startIdx...endIdx])
    }

    public static func estimateTrace(samples: [(ts: Int, soc: Double)], ratedHours: Double)
        -> (estimate: Estimate?, trace: [String]) {
        let sorted = samples.sorted { $0.ts < $1.ts }
        guard let last = sorted.last, let first0 = sorted.first else {
            return (nil, ["battery series=0 readings, no reading to anchor to"])
        }
        var lines: [String] = []
        lines.append("battery series=\(sorted.count) readings span \(first0.ts)..\(last.ts)s")
        for s in sorted { lines.append("battery read t=\(s.ts)s soc=\(socText(s.soc))") }

        var startIdx = 0
        if sorted.count >= 2 {
            for i in stride(from: sorted.count - 1, through: 1, by: -1)
            where sorted[i].soc > sorted[i - 1].soc + chargeStepPct && sorted[i].soc >= nearFullPct {
                startIdx = i
                let rise = sorted[i].soc - sorted[i - 1].soc
                lines.append("battery chargeStep at t=\(sorted[i].ts)s +\(socText(rise))pp "
                    + "(>chargeStepPct \(socText(chargeStepPct)))")
                break
            }
        }

        if sorted.count >= 2, startIdx < sorted.count - 1 {
            for i in stride(from: sorted.count - 1, through: startIdx + 1, by: -1)
            where sorted[i].soc > sorted[i - 1].soc + chargeStepPct && sorted[i].soc < nearFullPct {
                let rise = sorted[i].soc - sorted[i - 1].soc
                lines.append("battery partialTopUp at t=\(sorted[i].ts)s +\(socText(rise))pp "
                    + "(<nearFullPct \(socText(nearFullPct))) -> fit pre-top-up segment")
                break
            }
        }
        let run = dischargeFitWindow(sorted)

        var spanPass = false
        var dropPass = false
        if run.count >= 2, let runFirst = run.first, let runLast = run.last {
            let spanHours = Double(runLast.ts - runFirst.ts) / 3600.0
            let drop = runFirst.soc - runLast.soc
            lines.append("battery dischargeRun start=\(runFirst.ts)s "
                + "span=\(hoursText(spanHours))h drop=\(socText(drop))pp")
            spanPass = spanHours >= minSpanHours
            dropPass = drop >= minDropPct
            if spanPass && dropPass && drop / spanHours > 0 {
                lines.append("battery slope=\(slopeText(drop / spanHours))pct/h fitted from run endpoints")
            }
        } else {
            lines.append("battery dischargeRun too short to fit (run=\(run.count) readings)")
        }

        let measured = spanPass && dropPass && run.count >= 2
            && (run.first!.soc - run.last!.soc) / (Double(run.last!.ts - run.first!.ts) / 3600.0) > 0
        lines.append("battery gate minSpanHours \(hoursText(minSpanHours)) "
            + "\(spanPass ? "PASS" : "FAIL"), minDropPct \(socText(minDropPct)) "
            + "\(dropPass ? "PASS" : "FAIL") -> source=\(measured ? "measured" : "rated")")

        return (estimate(samples: samples, ratedHours: ratedHours), lines)
    }

    private static func socText(_ v: Double) -> String { String(format: "%.1f", v) }
    private static func hoursText(_ v: Double) -> String { String(format: "%.1f", v) }
    private static func slopeText(_ v: Double) -> String { String(format: "%.1f", v) }

    public static func label(hours: Double) -> String {
        if hours < 48 { return "~\(Int(hours.rounded()))h" }
        return "~\(String(format: "%.1f", hours / 24)) days"
    }

    public static let runtimeAlertHours: Double = 24

    public static let runtimeRearmHours: Double = 36

    public static func runtimeAlert(remainingHours: Double,
                                    charging: Bool?,
                                    alerted: Bool) -> (fire: Bool, newAlerted: Bool) {
        var armedOff = alerted
        if remainingHours >= runtimeRearmHours { armedOff = false }
        let fire = !armedOff && remainingHours <= runtimeAlertHours && charging != true
        if fire { armedOff = true }
        return (fire, armedOff)
    }

    public static let cutoffSocPct: Double = 10.0

    public static func usableRemainingHours(remainingHours: Double, currentSoc: Double) -> Double {
        guard currentSoc > 0, remainingHours > 0 else { return 0 }
        return max(0, remainingHours * (currentSoc - cutoffSocPct) / currentSoc)
    }

    public static func usableRemainingHours(_ estimate: Estimate) -> Double {
        usableRemainingHours(remainingHours: estimate.remainingHours, currentSoc: estimate.currentSoc)
    }

    public static let criticalSocPct = 12

    public static let criticalRearmAbovePct = 25

    public static func criticalAlert(pct: Int,
                                     charging: Bool?,
                                     alerted: Bool) -> (fire: Bool, newAlerted: Bool) {
        var armedOff = alerted
        if pct >= criticalRearmAbovePct { armedOff = false }
        let fire = !armedOff && pct <= criticalSocPct && charging != true
        if fire { armedOff = true }
        return (fire, armedOff)
    }

    public static let bedtimeLeadHours: Double = 3.0

    public static let bedtimeMarginHours: Double = 1.0

    public static let bedtimeMinNights = 7

    public struct NightRunway: Equatable, Sendable {
        public let hoursUntilBedtime: Double
        public let sleepHours: Double

        public let requiredHours: Double

        public let usableHours: Double

        public init(hoursUntilBedtime: Double, sleepHours: Double,
                    requiredHours: Double, usableHours: Double) {
            self.hoursUntilBedtime = hoursUntilBedtime
            self.sleepHours = sleepHours
            self.requiredHours = requiredHours
            self.usableHours = usableHours
        }

        public var shortfallHours: Double { max(0, requiredHours - usableHours) }
    }

    public static func typicalSleepHours(nightlyHours: [Double],
                                         minNights: Int = bedtimeMinNights) -> Double? {
        let valid = nightlyHours.filter { $0 > 0 }
        guard valid.count >= minNights else { return nil }
        let sorted = valid.sorted()
        let n = sorted.count
        return n % 2 == 1 ? sorted[n / 2] : (sorted[n / 2 - 1] + sorted[n / 2]) / 2
    }

    public static func bedtimeAlert(nowSecOfDay: Int,
                                    habitualMidsleepSec: Int?,
                                    typicalSleepHours: Double?,
                                    usableRemainingHours: Double?,
                                    charging: Bool?,
                                    alerted: Bool)
        -> (fire: Bool, newAlerted: Bool, runway: NightRunway?) {

        guard let midsleep = habitualMidsleepSec,
              let sleepHours = typicalSleepHours,
              sleepHours > 0,
              (0..<secondsPerDay).contains(midsleep),
              (0..<secondsPerDay).contains(nowSecOfDay) else {
            return (false, alerted, nil)
        }
        let bedtimeSec = self.bedtimeSec(midsleepSec: midsleep, sleepHours: sleepHours)
        let hoursUntilBedtime = Double(floorMod(bedtimeSec - nowSecOfDay, secondsPerDay)) / 3600.0

        guard hoursUntilBedtime <= bedtimeLeadHours else { return (false, false, nil) }

        guard let usable = usableRemainingHours else { return (false, alerted, nil) }

        let required = hoursUntilBedtime + sleepHours + bedtimeMarginHours
        let runway = NightRunway(hoursUntilBedtime: hoursUntilBedtime, sleepHours: sleepHours,
                                 requiredHours: required, usableHours: usable)
        let fire = !alerted && usable < required && charging != true

        return (fire, fire ? true : alerted, runway)
    }

    public static func halfNightSec(sleepHours: Double) -> Int {
        Int((sleepHours * 1800).rounded())
    }

    public static func bedtimeSec(midsleepSec: Int, sleepHours: Double) -> Int {
        floorMod(midsleepSec - halfNightSec(sleepHours: sleepHours), secondsPerDay)
    }

    private static let secondsPerDay = 86_400

    private static func floorMod(_ a: Int, _ n: Int) -> Int {
        let r = a % n
        return r < 0 ? r + n : r
    }
}
