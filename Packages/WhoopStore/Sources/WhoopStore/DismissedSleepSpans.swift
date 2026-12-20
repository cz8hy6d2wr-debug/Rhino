import Foundation

public enum DismissedSleepSpans {

    public static func token(startTs: Int, endTs: Int) -> String { "\(startTs):\(endTs)" }

    public static func windows(from tokens: [String]) -> [(start: Int, end: Int)] {
        tokens.compactMap { s in
            let parts = s.split(separator: ":")
            guard parts.count == 2, let a = Int(parts[0]), let b = Int(parts[1]), b > a else { return nil }
            return (a, b)
        }
    }

    public static func adding(startTs: Int, endTs: Int, to tokens: [String]) -> [String] {
        let t = token(startTs: startTs, endTs: endTs)
        guard !tokens.contains(t) else { return tokens }
        var out = tokens
        out.append(t)
        return capped(out)
    }

    public static func removing(startTs: Int, endTs: Int, from tokens: [String]) -> [String] {
        let t = token(startTs: startTs, endTs: endTs)
        return tokens.filter { $0 != t }
    }

    public static func isSuppressed(sessionStart: Int, sessionEnd: Int,
                                    windows: [(start: Int, end: Int)]) -> Bool {
        let length = sessionEnd - sessionStart
        guard length > 0 else { return false }
        let covered = windows.reduce(0) { sum, w in
            sum + max(0, min(sessionEnd, w.end) - max(sessionStart, w.start))
        }
        return covered > 0 && covered * 2 >= length
    }

    public static func writesTombstoneOnDelete(userEdited: Bool) -> Bool { !userEdited }

    public static let hardCap = 500

    static func capped(_ tokens: [String]) -> [String] {
        guard tokens.count > hardCap else { return tokens }

        func endTs(_ s: String) -> Int {
            let parts = s.split(separator: ":")
            return parts.count == 2 ? (Int(parts[1]) ?? 0) : 0
        }
        return Array(tokens.sorted { endTs($0) > endTs($1) }.prefix(hardCap))
    }
}
