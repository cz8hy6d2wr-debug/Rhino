import Foundation

public enum StepsMotionCache {

    public static func cacheKey(owner: String, gravityCount: Int, gravityMaxTs: Int) -> String {
        "\(owner)|\(gravityCount)|\(gravityMaxTs)"
    }

    public static func logLine(reused: Int, folded: Int, size: Int) -> String {
        "analyzeRecent stepsMotion reused=\(reused)/\(reused + folded) size=\(size)"
    }

    public static let foldVersion = 1

    public static func serialize(_ entries: [String: (key: String, motion: Double)]) -> String {
        var out = header
        for day in entries.keys.sorted() {
            guard let e = entries[day] else { continue }
            out += "\n\(day)\t\(e.key)\t\(e.motion.bitPattern)"
        }
        return out
    }

    public static func deserialize(_ raw: String) -> [String: (key: String, motion: Double)] {
        var lines = raw.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.first == Substring(header) else { return [:] }
        lines.removeFirst()
        guard lines.count <= maxEntries else { return [:] }
        var out: [String: (key: String, motion: Double)] = [:]
        for line in lines {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count == 3, !f[0].isEmpty, !f[1].isEmpty, let bits = UInt64(f[2]) else { continue }
            out[String(f[0])] = (key: String(f[1]), motion: Double(bitPattern: bits))
        }
        return out
    }

    private static var header: String { "stepsMotion v\(foldVersion)" }

    private static let maxEntries = 512
}
