import Foundation
import WhoopProtocol

public enum SleepReadout {

    public static func hrDensityPerMinute(hr: [HRSample]) -> Double {
        guard hr.count >= 2 else { return 0 }
        let sorted = hr.sorted { $0.ts < $1.ts }
        let spanS = Double(sorted.last!.ts - sorted.first!.ts)
        if spanS <= 0 { return 0 }
        return Double(sorted.count) / (spanS / 60.0)
    }

    public static func gravityCoverageFraction(gravity: [GravitySample], hr: [HRSample]) -> Double {
        guard gravity.count >= 2, hr.count >= 2 else { return 0 }
        let g = gravity.sorted { $0.ts < $1.ts }
        let h = hr.sorted { $0.ts < $1.ts }
        let hrSpan = Double(h.last!.ts - h.first!.ts)
        if hrSpan <= 0 { return 0 }
        let gravSpan = Double(g.last!.ts - g.first!.ts)
        return max(0.0, min(1.0, gravSpan / hrSpan))
    }

    public static func lastGateFired(taggedTail: [String]) -> String? {
        for line in taggedTail.reversed() where line.contains("gate=") {
            guard let range = line.range(of: "gate=") else { continue }
            let after = line[range.upperBound...]
            let token = after.prefix { $0 != " " }
            if !token.isEmpty { return String(token) }
        }
        return nil
    }
}

public enum TestReadout {

    public static func lastChargeBreakdown(taggedTail: [String]) -> String? {
        var bestDay = ""
        var outcome: String?
        for line in taggedTail {
            guard let dr = line.range(of: "day=") else { continue }
            let day = String(line[dr.upperBound...].prefix(10))
            guard day.count == 10, day >= bestDay else { continue }
            let parsed: String?
            if let r = line.range(of: "score=") {
                let upto = line[r.lowerBound...].prefix { $0 != "(" }.trimmingCharacters(in: .whitespaces)
                parsed = upto.isEmpty ? nil : String(upto)
            } else if let r = line.range(of: "nilScore reason=") {
                let token = line[r.upperBound...].prefix { $0 != " " }
                parsed = token.isEmpty ? nil : "no score (\(token))"
            } else {
                parsed = nil
            }
            guard let parsed else { continue }
            if day > bestDay { bestDay = day }
            outcome = parsed
        }
        return outcome
    }

    public static func lastHrvComputation(taggedTail: [String]) -> String? {
        for line in taggedTail.reversed() {
            if let r = line.range(of: "rmssd=") {
                let frag = String(line[r.lowerBound...]).trimmingCharacters(in: .whitespaces)
                if !frag.isEmpty { return frag }
            }
            if line.contains("result=nil") { return "no reading (filtered out)" }
        }
        return nil
    }
}

public enum StepsReadout {

    public static func stepsToday(taggedTail: [String]) -> Int? {
        for line in taggedTail.reversed() {
            if let n = intField(line, key: "scaledSteps=") { return n }
            if line.contains("stepsEst "), let n = intField(line, key: "steps=") { return n }
        }
        return nil
    }

    public static func calibrationState(taggedTail: [String]) -> String? {
        for line in taggedTail.reversed() {
            if let r = line.range(of: "stepsCal fit ") {
                let frag = String(line[r.upperBound...]).prefix { $0 != "(" }.trimmingCharacters(in: .whitespaces)
                if !frag.isEmpty { return frag }
            }
            if let r = line.range(of: "stepsCal withheld reason=") {
                let frag = String(line[r.upperBound...]).prefix { $0 != "(" }.trimmingCharacters(in: .whitespaces)
                if !frag.isEmpty { return "not calibrated (\(frag))" }
            }
        }
        return nil
    }

    static func intField(_ line: String, key: String) -> Int? {
        guard let r = line.range(of: key) else { return nil }
        let token = line[r.upperBound...].prefix { $0 != " " }
        return Int(token)
    }
}
