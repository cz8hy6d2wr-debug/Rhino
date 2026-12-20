import Foundation

public enum ConnectionTrace {

    public static func sessionHeldSuffix(millis: Int) -> String {
        guard millis >= 0 else { return "" }
        let tenths = millis / 100 + (millis % 100 >= 50 ? 1 : 0)
        return " after \(tenths / 10).\(tenths % 10)s"
    }

    public static func clockDriftLine(oldestUnix: Int?,
                                      newestUnix: Int,
                                      wallNowUnix: Int,
                                      futureToleranceSeconds: Int = 120,
                                      behindToleranceSeconds: Int = behindToleranceDefault) -> String {
        let iso = isoDate(newestUnix)
        let aheadSeconds = newestUnix - wallNowUnix
        var line = "clockDrift newest=\(iso) wall=\(isoDate(wallNowUnix)) "
            + "newestVsWall=\(signed(aheadSeconds))s"
        if let oldestUnix {
            let spanDays = max(0, (newestUnix - oldestUnix)) / 86_400
            line += " oldest=\(isoDate(oldestUnix)) spanDays=\(spanDays)"
        }
        line += clockVerdict(aheadSeconds: aheadSeconds, newestUnix: newestUnix,
                             futureToleranceSeconds: futureToleranceSeconds,
                             behindToleranceSeconds: behindToleranceSeconds)
        return line
    }

    public static let rtcEpochCeilingUnix = 63_072_000

    public static let behindToleranceDefault = 48 * 3_600

    static func clockVerdict(aheadSeconds: Int, newestUnix: Int,
                             futureToleranceSeconds: Int, behindToleranceSeconds: Int) -> String {
        if aheadSeconds > futureToleranceSeconds { return " FUTURE-DATED (strap clock ahead of wall)" }
        if newestUnix < rtcEpochCeilingUnix {
            return " RTC-EPOCH (strap clock reads 1970/71, never set; charge to 100% and reconnect so it latches)"
        }
        if aheadSeconds < -behindToleranceSeconds {
            let days = -aheadSeconds / 86_400
            return " CLOCK-WARNING (newest banked record \(days)d behind wall; strap clock reset or history stale)"
        }
        return " clockOk"
    }

    public static func firmwareLine(version: Int, decodable: Bool) -> String {
        "firmware layout=v\(version) \(decodable ? "decodable" : "UNMAPPED (no motion/HR decoded)")"
    }

    public static func noCursorLine() -> String {
        "offload trim=0xFFFFFFFF noCursor (strap has no banked history to offload)"
    }

    static func isoDate(_ unix: Int) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withSpaceBetweenDateAndTime]
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(unix)))
    }

    static func signed(_ n: Int) -> String { n >= 0 ? "+\(n)" : "\(n)" }
}

public enum ConnectionReadout {

    public static func uptimeLabel(taggedTail: [String], nowUnix: Int) -> String {
        for line in taggedTail.reversed() {
            if line.contains("connect down") { return "not connected" }
            if let start = intField(line, key: "uptimeStart=") {
                let secs = max(0, nowUnix - start)
                return durationLabel(secs)
            }
        }
        return "not connected"
    }

    public static func reconnectCount(taggedTail: [String]) -> Int {
        var maxN = 0
        for line in taggedTail where line.contains("reconnect ") {
            if let n = intField(line, key: "n=") { maxN = max(maxN, n) }
        }
        return maxN
    }

    public static func lastOffloadResult(taggedTail: [String]) -> String? {
        for line in taggedTail.reversed() {
            if let r = line.range(of: "offload result=") {
                let frag = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !frag.isEmpty { return frag }
            }
        }
        return nil
    }

    public static func sessionRows(taggedTail: [String]) -> Int? {
        for line in taggedTail.reversed() {

            if line.contains("offload result=") { return intField(line, key: "rows=") ?? 0 }
            if let n = intField(line, key: "sessionRows=") { return n }
        }
        return nil
    }

    public static func drainedRowsFromSummary(_ line: String) -> Int? {
        guard let r = line.range(of: "session persisted ") else { return nil }
        let rest = line[r.upperBound...]
        let digits = rest.prefix { $0.isNumber }
        guard !digits.isEmpty, rest.dropFirst(digits.count).hasPrefix(" rows") else { return nil }
        return Int(digits)
    }

    public static func clockCorrelatedDevice(logLines: [String]) -> Int? {
        for line in logLines.reversed() where line.contains("Clock correlated:") {
            return intField(line, key: "device=")
        }
        return nil
    }

    public static func clockLatchedLabel(deviceClockUnix: Int?, strapNewestUnix: Int? = nil) -> String {
        if let d = deviceClockUnix {
            return d < ConnectionTrace.rtcEpochCeilingUnix ? "no (RTC reads 1970/71)" : "yes"
        }

        if let n = strapNewestUnix {
            return n < ConnectionTrace.rtcEpochCeilingUnix ? "no (records dated 1970/71)" : "yes"
        }
        return "no (waiting for the strap clock)"
    }

    public static let rtcAlreadyChargedPct: Double = 95

    public static func rtcWarning(deviceClockUnix: Int?, strapNewestUnix: Int?,
                                  batteryPct: Double? = nil) -> String? {
        let ceiling = ConnectionTrace.rtcEpochCeilingUnix
        let clockBad = deviceClockUnix.map { $0 > 0 && $0 < ceiling } ?? false
        let newestBad = strapNewestUnix.map { $0 > 0 && $0 < ceiling } ?? false
        guard clockBad || newestBad else { return nil }
        let lead = "Strap clock reads 1970/71 (never set since its last reset), so it is not banking history. "
        if let batteryPct, batteryPct >= rtcAlreadyChargedPct {
            return lead
                + "The strap is already charged, so charging again will not change this. Export a strap "
                + "log from Test Centre so the clock exchange can be read."
        }
        return lead + "Charge the strap to 100% and reconnect so the clock latches."
    }

    public static func linkEpitaph(upMillis: Int, inboundFrames: Int, inboundBytes: Int,
                                   cmdChannelFrames: Int, realtimeArmed: Bool, ended: String,
                                   rssiDbm: Int?, rssiAgeMillis: Int?,
                                   rssiReads: Int = 0, rssiWorstDbm: Int? = nil,
                                   rssiSumDbm: Int = 0) -> String {
        let armed = realtimeArmed ? "yes" : "no"

        let shape: String
        if rssiReads >= 2, let rssiWorstDbm {

            shape = "; n=\(rssiReads) worst=\(rssiWorstDbm)dBm mean=\(rssiSumDbm / rssiReads)dBm"
        } else {
            shape = ""
        }
        let signal: String
        if let rssiDbm {
            if let rssiAgeMillis {
                signal = "\(rssiDbm)dBm (read \(max(0, rssiAgeMillis))ms before the drop\(shape))"
            } else {
                signal = "\(rssiDbm)dBm (age unknown\(shape))"
            }
        } else {
            signal = "never read on this link"
        }
        var line = "Link epitaph: up \(max(0, upMillis))ms, inbound \(max(0, inboundFrames)) frames / "
            + "\(max(0, inboundBytes)) bytes (cmd-channel \(max(0, cmdChannelFrames))), "
            + "realtime armed=\(armed), signal=\(signal), ended=\(ended)"
        if inboundFrames <= 0 {
            line += " - the strap sent NOTHING on this link"
        }
        return line
    }

    public static func linkBankedSummary(liveHr: Int, liveRr: Int, offloadChunks: Int,
                                         offloadHr: Int, offloadRr: Int, offloadGravity: Int,
                                         offloadResp: Int, offloadSkinTemp: Int, offloadSpo2: Int,
                                         offloadSteps: Int?) -> String {
        let live = "live hr=\(max(0, liveHr)) rr=\(max(0, liveRr))"
        var raw: [(String, Int)] = [
            ("hr", offloadHr), ("rr", offloadRr), ("gravity", offloadGravity), ("resp", offloadResp),
            ("skinTemp", offloadSkinTemp), ("spo2", offloadSpo2),
        ]
        if let offloadSteps { raw.append(("steps", offloadSteps)) }
        let offload = raw.map { ($0.0, max(0, $0.1)) }
        let total = offload.reduce(0) { $0 + $1.1 }

        if (max(0, offloadChunks)) == 0 {
            return "banked this link: \(live) | offload none"
        }
        if total == 0 {
            return "banked this link: \(live) | offload ran \(max(0, offloadChunks)) chunk(s), no new rows"
        }
        let body = offload.map { "\($0.0)=\($0.1)" }.joined(separator: " ")
        let empty = offload.filter { $0.1 == 0 }.map { $0.0 }
        if empty.isEmpty { return "banked this link: \(live) | offload \(body)" }
        return "banked this link: \(live) | offload \(body)"
            + " - nothing banked from the offload for: \(empty.joined(separator: ", "))"
    }

    public static func lastFrameLabel(lastFrameUnix: Int?, nowUnix: Int) -> String {
        guard let t = lastFrameUnix else { return "no frames yet" }
        return durationLabel(max(0, nowUnix - t)) + " ago"
    }

    static func intField(_ line: String, key: String) -> Int? {
        guard let r = line.range(of: key) else { return nil }
        let token = line[r.upperBound...].prefix { $0 != " " }
        return Int(token)
    }

    static func durationLabel(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds / 3600)h \((seconds % 3600) / 60)m"
    }
}
