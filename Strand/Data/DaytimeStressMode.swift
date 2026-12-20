import Foundation
import StrandAnalytics

@MainActor
final class StressLensCache {
    static let shared = StressLensCache()

    private var key: String?
    private var mode: DaytimeStress.ScoringMode?
    private var inFlight: (key: String, task: Task<DaytimeStress.ScoringMode, Never>)?

    private let days = DayResultStore<StoredAggregate>(name: "stress-baseline", version: 1)
    struct StoredAggregate: Codable { var hr: Double?; var rmssd: Double? }
    typealias DayAggregate = (hr: Double?, rmssd: Double?)

    private var settledSpans: [String: (seq: Int, mode: DaytimeStress.ScoringMode)] = [:]

    func settled(_ span: String) -> (seq: Int, mode: DaytimeStress.ScoringMode)? { settledSpans[span] }

    func settle(_ span: String, seq: Int, mode: DaytimeStress.ScoringMode) {
        if settledSpans.count >= 64 { settledSpans.removeAll() }
        settledSpans[span] = (seq, mode)
    }

    func dayAggregate(_ key: String, token: String, read: () async -> DayAggregate?) async -> DayAggregate? {
        if let kept = days.entry(key), kept.token == token { return kept.value.map { ($0.hr, $0.rmssd) } }
        let value = await read()
        days.keep(key, token: token, value: value.map { StoredAggregate(hr: $0.hr, rmssd: $0.rmssd) })
        return value
    }

    func resolve(_ candidate: String,
                 fold: @escaping () async -> DaytimeStress.ScoringMode) async -> DaytimeStress.ScoringMode {
        if let mode, key == candidate { return mode }
        if let inFlight, inFlight.key == candidate { return await inFlight.task.value }
        let task = Task { @MainActor in await fold() }
        inFlight = (key: candidate, task: task)
        let resolved = await task.value
        if inFlight?.key == candidate { inFlight = nil }
        key = candidate
        mode = resolved
        return resolved
    }

    func clear() {
        key = nil
        mode = nil
        inFlight = nil
        settledSpans = [:]
        days.removeAll()
    }
}

enum DaytimeStressMode {
    private static let baselineHistoryDays = 30

    @MainActor
    static func selected(repo: Repository, startOfToday: Date,
                         calendar: Calendar = .current,
                         personalBaseline: Bool) async -> DaytimeStress.ScoringMode {
        guard personalBaseline else { return .dayRelative }

        let withRR = DaytimeStress.daytimeRMSSDScoringEnabled
        let spanStart = Int(calendar.startOfDay(for: startOfToday).timeIntervalSince1970)
        let spanFirst = calendar.date(byAdding: .day, value: -baselineHistoryDays, to: startOfToday)
            .map { Int(calendar.startOfDay(for: $0).timeIntervalSince1970) } ?? spanStart - baselineHistoryDays * 86_400
        let span = "\(repo.deviceId)|\(spanStart)|\(TimeZone.current.identifier)|\(withRR)"
        let seq = await repo.rawChangeSeq()
        if let kept = StressLensCache.shared.settled(span),
           !repo.rawChanged(from: spanFirst - 3600, to: spanStart, since: kept.seq) { return kept.mode }

        var windows: [(from: Int, to: Int, tz: Int, token: String)] = []
        windows.reserveCapacity(baselineHistoryDays)

        for back in stride(from: baselineHistoryDays, through: 1, by: -1) {

            guard let rawStart = calendar.date(byAdding: .day, value: -back, to: startOfToday) else { continue }
            let dayStart = calendar.startOfDay(for: rawStart)
            guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)
                .map({ calendar.startOfDay(for: $0) }) else { continue }
            let from = Int(dayStart.timeIntervalSince1970)
            let to = Int(dayEnd.timeIntervalSince1970) - 1
            let dayTz = TimeZone.current.secondsFromGMT(for: dayStart)

            let fingerprint = withRR ? await repo.dayStreamFingerprintUnion(from: from, to: to)
                : await repo.hrFingerprintUnion(from: from, to: to)
            windows.append((from, to, dayTz, "\(repo.deviceId)|\(to)|\(dayTz)|\(withRR)|\(fingerprint)"))
        }
        let cacheKey = "\(TimeZone.current.identifier)|" + windows.map { "\($0.from)|\($0.token)" }.joined(separator: ";")
        let mode = await StressLensCache.shared.resolve(cacheKey) {
            var aggregates: [(hr: Double?, rmssd: Double?)] = []
            aggregates.reserveCapacity(baselineHistoryDays)

            for window in windows {
                let aggregate = await StressLensCache.shared.dayAggregate("\(window.from)", token: window.token) {
                    let dayHR = await repo.hrSamples(from: window.from, to: window.to, limit: 200_000)
                    guard !dayHR.isEmpty else { return nil }

                    let dayRR = withRR ? await repo.rrIntervals(from: window.from, to: window.to, limit: 200_000) : []
                    return DaytimeStress.dayDaytimeAggregate(hr: dayHR, rr: dayRR, tzOffsetSeconds: window.tz)
                }
                if let aggregate { aggregates.append(aggregate) }
            }
            return DaytimeStress.scoringModeFromAggregates(aggregates)
        }
        if let seq { StressLensCache.shared.settle(span, seq: seq, mode: mode) }
        return mode
    }
}
