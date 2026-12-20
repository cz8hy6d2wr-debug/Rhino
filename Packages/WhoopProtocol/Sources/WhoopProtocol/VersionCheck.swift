import Foundation

public enum VersionCheck {

    public static func isNewer(_ latest: String, than current: String) -> Bool {
        let a = segments(latest)
        let b = segments(current)
        for i in 0..<Swift.max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    public static func displayVersion(_ s: String) -> String {
        var v = Substring(s.trimmingCharacters(in: .whitespaces))
        if v.first == "v" || v.first == "V" { v = v.dropFirst() }
        let core = v.prefix { $0.isNumber || $0 == "." }
        let trimmed = core.hasSuffix(".") ? core.dropLast() : core
        return trimmed.isEmpty ? String(v) : String(trimmed)
    }

    static func segments(_ s: String) -> [Int] {
        var v = Substring(s.trimmingCharacters(in: .whitespaces))
        if v.first == "v" || v.first == "V" { v = v.dropFirst() }
        let core = v.prefix { $0.isNumber || $0 == "." }
        return core.split(separator: ".").compactMap { Int($0) }
    }
}
