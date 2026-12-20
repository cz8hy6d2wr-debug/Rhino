import Foundation

public enum SleepMerge {

    public static func merge(imported: [CachedSleepSession],
                             computed: [CachedSleepSession],
                             endDay: (CachedSleepSession) -> String) -> [CachedSleepSession] {
        var importedByDay: [String: [CachedSleepSession]] = [:]
        for s in imported { importedByDay[endDay(s), default: []].append(s) }
        var computedByDay: [String: [CachedSleepSession]] = [:]
        for s in computed { computedByDay[endDay(s), default: []].append(s) }

        var out: [CachedSleepSession] = []
        out.reserveCapacity(imported.count + computed.count)
        for (day, imp) in importedByDay {
            if let comp = computedByDay[day],
               dayRichness(comp) > dayRichness(imp) {
                out.append(contentsOf: comp)
            } else {
                out.append(contentsOf: imp)
            }
        }
        for (day, comp) in computedByDay where importedByDay[day] == nil {
            out.append(contentsOf: comp)
        }
        return out.sorted { $0.startTs < $1.startTs }
    }

    static func hasStages(_ s: CachedSleepSession) -> Bool {
        guard let json = s.stagesJSON?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return !json.isEmpty && json != "[]"
    }

    static func richness(_ s: CachedSleepSession) -> Int {
        guard hasStages(s) else { return 0 }
        return HypnogramCoverage.isHoled(s) ? 1 : 2
    }

    static func dayRichness(_ sessions: [CachedSleepSession]) -> Int {
        sessions.reduce(0) { max($0, richness($1)) }
    }
}
