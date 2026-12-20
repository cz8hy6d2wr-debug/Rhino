import Foundation

public enum HelloIdentityProbe {

    private static func isAlnum(_ b: UInt8) -> Bool {
        (48...57).contains(b) || (65...90).contains(b) || (97...122).contains(b)
    }

    public static func candidateLines(payload: [UInt8],
                                      knownNameOffset: Int = 16,
                                      minRun: Int = 4,
                                      serialLength: ClosedRange<Int> = 6...20) -> [String] {
        var out: [String] = []
        var i = 0
        while i < payload.count {
            guard (32...126).contains(payload[i]) else { i += 1; continue }
            let start = i
            while i < payload.count, (32...126).contains(payload[i]) { i += 1 }
            let run = Array(payload[start..<i])
            guard run.count >= minRun else { continue }

            let alnum = run.allSatisfy(isAlnum)
            var line = "off=\(start) len=\(run.count) \(alnum ? "alnum" : "mixed")"

            if start == knownNameOffset { line += " (device name, already decoded)" }
            if alnum, serialLength.contains(run.count) {
                line += " \"\(String(decoding: run, as: UTF8.self))\""
            } else if start != knownNameOffset {
                line += " (withheld)"
            }
            out.append(line)
        }
        return out
    }

    public static func report(payload: [UInt8],
                              block: String = "HELLO(145)",
                              knownNameOffset: Int = 16,
                              minRun: Int = 4,
                              serialLength: ClosedRange<Int> = 6...20) -> String {
        let lines = candidateLines(payload: payload, knownNameOffset: knownNameOffset,
                                   minRun: minRun, serialLength: serialLength)
        let body = lines.isEmpty ? "none" : lines.joined(separator: "; ")
        return "\(block) block len=\(payload.count) runs: \(body)"
    }
}
