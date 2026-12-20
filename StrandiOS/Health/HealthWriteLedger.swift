import Foundation

struct HealthWriteLedger {
    let defaults: UserDefaults
    let kind: String

    init(kind: String, defaults: UserDefaults = .standard) {
        self.kind = kind
        self.defaults = defaults
    }

    private var storeKey: String { "hkWriteLedger.v1.\(kind)" }
    private var stored: [String: String] { defaults.dictionary(forKey: storeKey) as? [String: String] ?? [:] }

    func changed(_ key: String, _ fingerprint: String) -> Bool { stored[key] != fingerprint }

    func wrote(_ key: String) -> Bool { stored[key] != nil }

    func record(_ written: [String: String], keeping: Set<String>) {
        var next = stored.filter { keeping.contains($0.key) }
        for (k, v) in written { next[k] = v }
        defaults.set(next, forKey: storeKey)
    }

    static let fullPassKey = "hkWriteLedger.v1.lastFullPass"

    static func fullPassDue(now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        let last = defaults.double(forKey: fullPassKey)
        return last <= 0 || now.timeIntervalSince1970 - last >= 86_400 || now.timeIntervalSince1970 < last
    }

    static func fullPassDone(now: Date = Date(), defaults: UserDefaults = .standard) {
        defaults.set(now.timeIntervalSince1970, forKey: fullPassKey)
    }
}
