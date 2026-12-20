import Foundation

enum SourceOrder {

    enum Measure: String, CaseIterable, Identifiable {
        case nights, spo2, breathing
        var id: String { rawValue }
    }

    enum DayFigures: String, CaseIterable {
        case wornLongest, order
    }
    nonisolated static let dayFiguresKey = "noop.sources.dayFigures"
    nonisolated static var dayFigures: DayFigures {
        DayFigures(rawValue: UserDefaults.standard.string(forKey: dayFiguresKey) ?? "") ?? .wornLongest
    }

    nonisolated static let strap = "strap"
    nonisolated static let fitbit = "fitbit"

    nonisolated static let completeNightShare = 0.75
    private static let globalKey = "noop.sources.order"
    private static func overrideKey(_ measure: Measure) -> String { "noop.sources.order.\(measure.rawValue)" }

    nonisolated static var defaultOrder: [String] {
        [strap] + devices(Repository.historyFillSources) + [Repository.appleHealthSource]
    }

    nonisolated static func normalized(_ order: [String]?) -> [String] {
        let known = defaultOrder
        var out = devices(order ?? []).filter { known.contains($0) && $0 != Repository.appleHealthSource }
        var seen = Set<String>()
        out = out.filter { seen.insert($0).inserted }
        out += known.filter { !seen.contains($0) && $0 != Repository.appleHealthSource }
        return out + [Repository.appleHealthSource]
    }

    private nonisolated static func devices(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.map { Repository.fitbitSources.contains($0) ? fitbit : $0 }.filter { seen.insert($0).inserted }
    }

    nonisolated static var global: [String] {
        normalized(UserDefaults.standard.stringArray(forKey: globalKey))
    }

    nonisolated static func override(for measure: Measure) -> [String]? {
        UserDefaults.standard.stringArray(forKey: overrideKey(measure)).map(normalized)
    }

    nonisolated static func order(for measure: Measure) -> [String] {
        override(for: measure) ?? global
    }

    static func setGlobal(_ order: [String]) {
        UserDefaults.standard.set(normalized(order), forKey: globalKey)
    }

    static func setOverride(_ order: [String]?, for measure: Measure) {
        if let order {
            UserDefaults.standard.set(normalized(order), forKey: overrideKey(measure))
        } else {
            UserDefaults.standard.removeObject(forKey: overrideKey(measure))
        }
    }

    nonisolated static func measure(forKey key: String) -> Measure? {
        let strapKey = Repository.strapKey(key)
        if Repository.oneDeviceNightKeys.contains(strapKey) { return .nights }
        switch strapKey {
        case "spo2": return .spo2
        case "resp_rate": return .breathing
        default: return nil
        }
    }
}
