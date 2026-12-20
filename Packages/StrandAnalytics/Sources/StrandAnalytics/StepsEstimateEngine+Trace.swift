import Foundation
import WhoopProtocol

extension StepsEstimateEngine {

    public static func calibrationTrace(points: [CalibrationPoint],
                                        manualOverride: Double? = nil) -> [String] {
        func r2(_ x: Double) -> Double { (x * 100.0).rounded() / 100.0 }

        var lines: [String] = []

        let usable = points.filter(isUsableCalibrationPoint)
        for p in usable {
            let ratio = p.motion > 0 ? p.steps / p.motion : 0
            lines.append("stepsCal point motion=\(r2(p.motion)) phoneRef=\(Int(p.steps)) "
                + "ratio=\(r2(ratio)) (steps/motion votes weighted by motion)")
        }

        if let cal = calibrate(points, manualOverride: manualOverride), usable.count >= minCalibrationDays || cal.manual {
            let source = cal.manual ? "user-set k" : "k = motion-weighted median of steps/motion"
            lines.append("stepsCal fit k=\(r2(cal.coefficient)) sampleDays=\(cal.sampleDays) "
                + "confidence=\(r2(cal.confidence)) manual=\(cal.manual) "
                + "(\(source))")
        } else {

            let status = self.status(points, manualOverride: manualOverride)
            switch status {
            case let .needsMoreDays(have, need):
                lines.append("stepsCal withheld reason=needsMoreDays have=\(have) need=\(need) "
                    + "(no usable auto-fit and no manual k)")
            case let .manual(k, sampleDays):
                lines.append("stepsCal fit k=\(r2(k)) sampleDays=\(sampleDays) "
                    + "confidence=1.0 manual=true (user-set k)")
            case let .calibrated(k, sampleDays, confidence):
                lines.append("stepsCal fit k=\(r2(k)) sampleDays=\(sampleDays) "
                    + "confidence=\(r2(confidence)) manual=false (k = motion-weighted median of steps/motion)")
            }
        }
        return lines
    }

    public static func rawCounterTrace(daySteps: [StepSample],
                                       dayKey: String,
                                       tzOffsetSeconds: Int,
                                       ticksPerStep: Double) -> [String] {

        let maxStepDelta = 512

        let sorted = daySteps
            .filter { AnalyticsEngine.dayString($0.ts, offsetSec: tzOffsetSeconds) == dayKey }
            .sorted { $0.ts < $1.ts }

        var lines: [String] = []

        if daySteps.isEmpty {
            lines.append("stepsRaw day=\(dayKey) counterSamples=0 noRawCounter "
                + "(no step counter on this device; steps are motion-estimated, e.g. WHOOP 4.0)")
            return lines
        }

        if sorted.isEmpty {
            lines.append("stepsRaw day=\(dayKey) counterSamples=0 inputSamples=\(daySteps.count) noRowsForDay "
                + "(no counter rows matched the requested local day)")
            return lines
        }
        guard sorted.count >= 2 else {
            lines.append("stepsRaw day=\(dayKey) counterSamples=\(sorted.count) (need >=2 for a delta)")
            return lines
        }

        var rawTotal = 0
        var keptDeltas = 0
        var droppedDeltas = 0
        var minDelta = Int.max
        var maxDelta = Int.min
        for i in 1..<sorted.count {
            let delta = (sorted[i].counter - sorted[i - 1].counter) & 0xFFFF
            if delta >= 1 && delta < maxStepDelta {
                rawTotal += delta
                keptDeltas += 1
                minDelta = Swift.min(minDelta, delta)
                maxDelta = Swift.max(maxDelta, delta)
            } else if delta >= maxStepDelta {
                droppedDeltas += 1
            }
        }

        let firstCounter = sorted.first!.counter
        let lastCounter = sorted.last!.counter
        lines.append("stepsRaw day=\(dayKey) counterSamples=\(sorted.count) "
            + "firstCounter=\(firstCounter) lastCounter=\(lastCounter) (cumulative u16 @57)")
        lines.append("stepsRaw deltas kept=\(keptDeltas) dropped=\(droppedDeltas) "
            + "(dropped = delta>=\(maxStepDelta), a sync-gap/reboot boundary)")
        if keptDeltas > 0 {
            lines.append("stepsRaw keptRange min=\(minDelta) max=\(maxDelta) "
                + "(each = (cur-prev)&0xFFFF, wrap-aware)")
        }

        let scaled = rawTotal > 0
            ? Int((Double(rawTotal) / Swift.max(ticksPerStep, 0.5)).rounded())
            : 0

        let scaledText = scaled > 0 ? String(scaled) : "none"
        lines.append("stepsRaw total rawTicks=\(rawTotal) ticksPerStep=\((ticksPerStep * 100).rounded() / 100) "
            + "scaledSteps=\(scaledText) (steps_est for the day)")
        return lines
    }
}
