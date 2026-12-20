import Foundation
import WhoopProtocol
import WhoopStore
import StrandAnalytics

struct UnsureActivity: Codable, Equatable, Identifiable {
    let row: WorkoutRow
    let stepsPerMin: Double
    var id: String { "\(row.startTs):\(row.endTs)" }
}

extension Repository {

    static let unsureActivitiesKey = "fitness.unsureActivities"

    static let unsureAnswersKey = "fitness.unsureAnswers"
    static let unsureKeepS = 3 * 86_400

    static var unsureActivities: [UnsureActivity] {
        get {
            guard let data = UserDefaults.standard.data(forKey: unsureActivitiesKey),
                  let all = try? JSONDecoder().decode([UnsureActivity].self, from: data) else { return [] }
            let cutoff = Int(Date().timeIntervalSince1970) - unsureKeepS
            return all.filter { $0.row.endTs >= cutoff }
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: unsureActivitiesKey) }
    }

    private static var unsureAnswers: [String: [Double]] {
        get { UserDefaults.standard.dictionary(forKey: unsureAnswersKey) as? [String: [Double]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: unsureAnswersKey) }
    }

    static var personalStepsLine: Double {
        let a = unsureAnswers
        return PersonalStepsLine.line(workouts: a["workout"] ?? [], busy: a["busy"] ?? [])
    }

    @discardableResult
    func answerUnsure(_ item: UnsureActivity, workout: Bool) async -> Bool {
        if workout {
            guard let store = await storeHandle() else { return false }
            do { _ = try await store.upsertWorkouts([item.row], deviceId: computedDeviceId) } catch { return false }
        } else {
            var dismissed = UserDefaults.standard.stringArray(forKey: WorkoutSource.dismissedDefaultsKey) ?? []
            dismissed.append("\(item.row.startTs):\(item.row.endTs)")
            UserDefaults.standard.set(dismissed, forKey: WorkoutSource.dismissedDefaultsKey)
        }
        var answers = Self.unsureAnswers
        answers[workout ? "workout" : "busy", default: []].append(item.stepsPerMin)

        answers = answers.mapValues { Array($0.suffix(50)) }
        Self.unsureAnswers = answers
        Self.unsureActivities.removeAll { $0.id == item.id }
        return true
    }

    static let autoLogActivitiesKey = "fitness.autoLogActivities"
    static var autoLogActivitiesEnabled: Bool {
        UserDefaults.standard.object(forKey: autoLogActivitiesKey) as? Bool ?? true
    }

    static let autoLogLookbackS = 36 * 3600
    static let autoLogSettleS = 12 * 60

    static let autoLogScannedKey = "fitness.autoLogScannedKey"
    static let autoLogScanVersion = 4

    nonisolated(unsafe) static var sessionsUnderWay: [String: Int] = [:]

    @discardableResult
    func autoLogDetectedActivities(now: Date = Date()) async -> Int {
        guard Self.autoLogActivitiesEnabled, let store = await storeHandle() else { return 0 }

        let dismissedCount = (UserDefaults.standard.stringArray(forKey: WorkoutSource.dismissedDefaultsKey)?.count ?? 0)
            + autoDetectDismissedSpans.count

        let fitbitLatest = (try? await store.hrFingerprint(deviceId: Self.fitbitHealthSource,
                                                           from: Int(now.timeIntervalSince1970) - Self.autoLogLookbackS,
                                                           to: Int(now.timeIntervalSince1970) + 86_400))?.maxTs ?? 0
        let scanKey = "\(Self.autoLogScanVersion):\(await unionLatestHRSampleTs(store: store) ?? 0):\(fitbitLatest):\(dismissedCount)"
        if UserDefaults.standard.string(forKey: Self.autoLogScannedKey) == scanKey { return 0 }

        var scanned = true
        defer { if scanned { UserDefaults.standard.set(scanKey, forKey: Self.autoLogScannedKey) } }
        let nowTs = Int(now.timeIntervalSince1970)
        let from = nowTs - Self.autoLogLookbackS

        let strapSamples = await hrSamples(from: from, to: nowTs, limit: 200_000)
        let fitbitMinutes = Self.uncoveredMinutes(await fitbitHrSamples(from: from, to: nowTs, limit: 200_000),
                                                  by: strapSamples)
        let samples = Self.fillingMinutes(strapSamples, with: fitbitMinutes)
        guard let lastTs = samples.map(\.ts).max(), strapSamples.count + 60 * fitbitMinutes.count >= 600 else { return 0 }

        let gravity = await gravitySamplesUnion(from: from, to: nowTs)
        let motion = AutoWorkoutDetector.motionPoints(gravity).map { (ts: $0.ts, intensity: $0.intensity) }
        var steps: [StepSample] = []
        for id in importedReadIds {
            let s = (try? await store.stepSamples(deviceId: id, from: from, to: nowTs, limit: 200_000)) ?? []
            if !s.isEmpty { steps = s; break }
        }

        let resting = Double(days.last(where: { $0.restingHr != nil })?.restingHr ?? AutoWorkoutDetector.defaultRestingHR)
        let maxHR = strainProfile?.hrMax ?? 190

        let sleepRows = await sleepSessions(from: from - 86_400, to: nowTs)
            + (await computedSleepSessions(from: from - 86_400, to: nowTs))
        let sleep = sleepRows.map { ActivityBoutDetector.Span(startSec: $0.startTs, endSec: $0.endTs) }

        var exclude = (await workoutRows(days: 3)).map { ActivityBoutDetector.Span(startSec: $0.startTs, endSec: $0.endTs) }
        let dismissed = (UserDefaults.standard.stringArray(forKey: WorkoutSource.dismissedDefaultsKey) ?? [])
            + autoDetectDismissedSpans
        for token in dismissed {
            let parts = token.split(separator: ":").compactMap { Int($0) }
            if parts.count == 2 { exclude.append(.init(startSec: parts[0], endSec: parts[1])) }
        }
        for start in Self.sessionsUnderWay.values { exclude.append(.init(startSec: start, endSec: nowTs + 1)) }

        for q in Self.unsureActivities { exclude.append(.init(startSec: q.row.startTs, endSec: q.row.endTs)) }

        let found = ActivityBoutDetector.detect(
            hr: strapSamples.map { (ts: $0.ts, bpm: $0.bpm) },
            minuteHr: fitbitMinutes.map { (ts: $0.ts, bpm: $0.bpm) }, restingBpm: resting, maxBpm: maxHR,
            motion: motion,
            steps: steps.map { (ts: $0.ts, counter: $0.counter, activityClass: $0.activityClass) },
            sleep: sleep, exclude: exclude)
        let bouts = found.filter { lastTs - $0.endSec >= Self.autoLogSettleS }
        guard !bouts.isEmpty else { return 0 }

        let hrPairs = samples.map { (ts: $0.ts, bpm: $0.bpm) }
        let examples = await personalActivityExamples()
        let line = Self.personalStepsLine
        let built = bouts.map { b -> (bout: ActivityBoutDetector.Bout, row: WorkoutRow) in

            let stepped: String? = b.sport == .walk ? "Walking" : b.sport == .run ? "Running" : nil
            let learned = stepped ?? Self.learnedSport(start: b.startSec, end: b.endSec, hr: hrPairs,
                                                       resting: Int(resting), examples: examples)
            let row = WorkoutRow(startTs: b.startSec, endTs: b.endSec,
                       sport: learned ?? Self.detectedSport(b, hr: samples, gravity: gravity, steps: steps,
                                                            resting: resting, maxHR: maxHR),
                       source: computedDeviceId, durationS: Double(b.endSec - b.startSec),
                       energyKcal: nil, avgHr: b.avgBpm, maxHr: b.peakBpm, strain: nil,
                       distanceM: nil, zonesJSON: nil, notes: nil, steps: nil)
            return (b, row)
        }

        let unsure = built.filter { ActivityBoutDetector.isUnsure($0.bout, stepsLine: line) }
        if !unsure.isEmpty {
            var queue = Self.unsureActivities
            for u in unsure where !queue.contains(where: { $0.row.startTs < u.row.endTs && u.row.startTs < $0.row.endTs }) {
                queue.append(UnsureActivity(row: u.row, stepsPerMin: u.bout.stepsPerMin ?? 0))
            }
            Self.unsureActivities = queue
        }
        let rows = built.filter { !ActivityBoutDetector.isUnsure($0.bout, stepsLine: line) }.map(\.row)
        guard !rows.isEmpty else { return 0 }
        do {
            _ = try await store.upsertWorkouts(rows, deviceId: computedDeviceId)
        } catch {
            scanned = false
            return 0
        }
        for row in rows { ActivityNotifier.logged(row) }
        return rows.count
    }

    static let personalExamplesKey = "fitness.personalActivityExamples.v1"

    static let personalExamplesDays = 120
    static let personalExamplesMax = 150

    func personalActivityExamples() async -> [PersonalActivityModel.Example] {
        let rows = (await workoutRows(days: Self.personalExamplesDays))
            .filter { WorkoutSource.classify($0.source) != .detected }
            .filter { !$0.sport.isEmpty && $0.sport.lowercased() != "detected" }
            .filter { $0.endTs - $0.startTs >= 10 * 60 && $0.endTs - $0.startTs <= 6 * 3600 }
            .sorted { $0.startTs > $1.startTs }
            .prefix(Self.personalExamplesMax)
        let defaults = UserDefaults.standard
        let cached = (defaults.dictionary(forKey: Self.personalExamplesKey) as? [String: [Double]]) ?? [:]
        var kept: [String: [Double]] = [:]
        var out: [PersonalActivityModel.Example] = []
        let resting = days.last(where: { $0.restingHr != nil })?.restingHr
        for row in rows {
            let key = "\(row.startTs):\(row.endTs):\(row.sport)"
            var features = cached[key]
            if features == nil {
                let hr = await wornHrSamples(from: row.startTs, to: row.endTs, limit: 40_000)
                features = PersonalActivityModel.features(hr: hr.map { (ts: $0.ts, bpm: $0.bpm) },
                                                          startSec: row.startTs, endSec: row.endTs,
                                                          restingBpm: resting,
                                                          utcOffsetSec: TimeZone.current.secondsFromGMT())
            }
            guard let features else { continue }
            kept[key] = features
            out.append(.init(sport: row.sport, features: features))
        }
        defaults.set(kept, forKey: Self.personalExamplesKey)
        return out
    }

    func personalActivitySuggestions(start: Int, end: Int) async -> [PersonalActivityModel.Suggestion] {
        let hr = await wornHrSamples(from: start, to: end, limit: 40_000)
        let resting = days.last(where: { $0.restingHr != nil })?.restingHr
        guard let f = PersonalActivityModel.features(hr: hr.map { (ts: $0.ts, bpm: $0.bpm) }, startSec: start,
                                                     endSec: end, restingBpm: resting,
                                                     utcOffsetSec: TimeZone.current.secondsFromGMT())
        else { return [] }
        return PersonalActivityModel.suggest(f, from: await personalActivityExamples())
    }

    nonisolated static func learnedSport(start: Int, end: Int, hr: [(ts: Int, bpm: Int)], resting: Int,
                                         examples: [PersonalActivityModel.Example]) -> String? {
        guard let f = PersonalActivityModel.features(hr: hr, startSec: start, endSec: end, restingBpm: resting,
                                                     utcOffsetSec: TimeZone.current.secondsFromGMT()),
              let top = PersonalActivityModel.suggest(f, from: examples).first,
              top.share >= 0.5, top.examples >= 2 else { return nil }
        return top.sport
    }

    nonisolated static func detectedSport(_ b: ActivityBoutDetector.Bout, hr: [HRSample], gravity: [GravitySample],
                                          steps: [StepSample], resting: Double, maxHR: Double) -> String {
        if let f = WorkoutTypeFeatureExtractor.extract(hr: hr, gravity: gravity, steps: steps,
                                                       start: b.startSec, end: b.endSec,
                                                       restingHR: resting, maxHR: maxHR) {
            let p = WorkoutTypeClassifier.classify(f)
            if p.confidence >= 0.55 {
                switch p.predictedClass {
                case .run: return "Running"
                case .walk: return "Walking"
                case .cycle: return "Cycling"
                case .strength: return "Strength"
                case .ski, .other: break
                }
            }
        }
        return b.sport == .strength ? "Strength" : "detected"
    }
}
