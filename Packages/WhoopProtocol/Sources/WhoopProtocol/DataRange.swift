import Foundation

public enum DataRange {

    public static func newestUnix(from frame: [UInt8], wallNowUnix: Int, futureSkewSeconds: Int) -> Int? {
        guard frame.count >= 4 else { return nil }
        let futureCutoff = wallNowUnix + futureSkewSeconds
        var newestNotFuture: Int? = nil
        var newestAny: Int? = nil
        var i = 0
        while i + 4 <= frame.count {
            let w = Int(frame[i]) | Int(frame[i + 1]) << 8 | Int(frame[i + 2]) << 16 | Int(frame[i + 3]) << 24
            if w >= 1_700_000_000 && w <= 1_900_000_000 {
                newestAny = max(newestAny ?? 0, w)
                if w <= futureCutoff { newestNotFuture = max(newestNotFuture ?? 0, w) }
            }
            i += 1
        }
        return newestNotFuture ?? newestAny
    }

    public static func oldestUnix(from frame: [UInt8]) -> Int? {
        guard frame.count > 7 else { return nil }
        var oldest: Int? = nil
        var i = 7
        while i + 4 <= frame.count {
            let w = Int(frame[i]) | Int(frame[i + 1]) << 8 | Int(frame[i + 2]) << 16 | Int(frame[i + 3]) << 24
            if w >= 1_700_000_000 && w <= 1_900_000_000 { oldest = min(oldest ?? .max, w) }
            i += 4
        }
        return oldest
    }

    public static func pagesBehind(from frame: [UInt8], cmdOff: Int) -> Int? {
        guard cmdOff >= 0 else { return nil }
        let payloadOffset = cmdOff + 1
        let wOff = payloadOffset + 11, uOff = payloadOffset + 15, tOff = payloadOffset + 23
        guard tOff + 4 <= frame.count else { return nil }
        func u32(_ o: Int) -> Int {
            Int(frame[o]) | Int(frame[o + 1]) << 8 | Int(frame[o + 2]) << 16 | Int(frame[o + 3]) << 24
        }
        let w = u32(wOff), u = u32(uOff), t = u32(tOff)
        guard t > 0, t <= 0x00FF_FFFF, w < t, u < t else { return nil }
        let behind = w < u ? w + (t - u) : w - u
        guard behind >= 0, behind <= t else { return nil }
        return behind
    }

    public static func acceptsReply(_ frame: [UInt8], cmdOff: Int, opcode: UInt8,
                                    verdictOK: @autoclosure () -> Bool) -> Bool {
        guard cmdOff >= 0, cmdOff < frame.count, frame[cmdOff] == opcode else { return false }
        return verdictOK()
    }

    public static func isPendingResponse(_ frame: [UInt8], cmdOff: Int) -> Bool {
        guard cmdOff >= 0, cmdOff + 2 < frame.count else { return false }
        return frame[cmdOff + 2] == 2
    }
}
