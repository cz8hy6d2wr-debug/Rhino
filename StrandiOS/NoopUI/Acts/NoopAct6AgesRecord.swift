#if os(iOS)
import Foundation
import StrandAnalytics
import WhoopStore

struct NoopAgesRecord {
    struct Driver: Equatable, Identifiable {
        let key: String
        let name: String

        let years: Double
        var id: String { key }
    }

    var bodyAge: Double?
    var chronoAge: Int = 0
    var band: Double = VitalityEngine.bandYears
    var drivers: [Driver] = []

    var history: [(end: Date, age: Double)] = []

    var fitnessAge: Double?
    var vo2max: Double?

    var factorsAvailable = 0

    var nightsAvailable = 0

    var totalNights = 0

    var provisionalAge: Double?
    var calibrating: Bool { totalNights < VitalityEngine.calibrationNights }
    var buildReason: String {
        if !loaded { return String(localized: "Checking recorded signals") }
        if chronoAge <= 0 { return String(localized: "Confirm your profile") }
        if calibrating { return String(localized: "Calibrating \u{00B7} \(totalNights) of \(VitalityEngine.calibrationNights) nights") }
        if factorsAvailable >= VitalityEngine.minFactors, nightsAvailable < VitalityEngine.minNights {
            return String(localized: "\(nightsAvailable) of \(VitalityEngine.minNights) nights this week")
        }
        return String(localized: "\(min(factorsAvailable, VitalityEngine.minFactors)) of \(VitalityEngine.minFactors) model factors")
    }

    var weeklyInputs: [String: [Double?]] = [:]

    var weeklyYears: [String: [Double?]] = [:]

    var currentInputs: VitalityEngine.Inputs?
    var weeklyInputDates: [Date] = []

    var pace: AgingPace.Result?
    var paceWeeks = 0

    var paceHistory: [(end: Date, pace: AgingPace.Result?)] = []
    var loaded = false

    struct InputCover: Identifiable {
        enum State { case reading, partial, notRead }
        let key: String
        let name: String
        let cover: String
        let state: State
        var id: String { key }
    }
    var inputs: [InputCover] = []

    var bloodYears: Double = 0

    var bloodTestDate: Date?

    static let allInputs = 13

    var confidence: Double?

    static func weekEnd(_ now: Date) -> Date {
        var cal = Calendar.current
        cal.firstWeekday = 2
        let start = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? cal.startOfDay(for: now)
        return start.addingTimeInterval(-1)
    }
    static func nextUpdate(_ now: Date) -> Date { weekEnd(now).addingTimeInterval(1 + 7 * 86_400) }

    var inputsRead: Int { (inputs + otherInputs).filter { $0.state != .notRead }.count }

    var otherInputs: [InputCover] {
        let i = currentInputs
        func row(_ key: String, _ name: String, read: Bool, _ yes: String, _ no: String) -> InputCover {
            .init(key: key, name: name, cover: read ? yes : no, state: read ? .reading : .notRead)
        }
        var out = [
            row("exercise", String(localized: "Exercise minutes"), read: i?.exerciseMinutesPerWeek != nil,
                String(localized: "from your workouts, last 4 weeks"), String(localized: "no workout recorded in 4 weeks")),
            row("strength", String(localized: "Strength training"), read: i?.strengthMinutesPerWeek != nil,
                String(localized: "from your workouts, last 4 weeks"), String(localized: "no workout recorded in 4 weeks")),
            row("nutrition", String(localized: "Nutrition"), read: i?.foodScore != nil,
                String(localized: "your food score, last 4 weeks"), String(localized: "needs 7 days of logged meals in 4 weeks")),
            row("alcohol", String(localized: "Alcohol"), read: i?.alcoholGramsPerWeek != nil,
                String(localized: "from logged drinks, or your usual"), String(localized: "no drink logged, no usual given")),
            row("smoking", String(localized: "Smoking"), read: i?.smoking != nil,
                String(localized: "from your answer"), String(localized: "not answered yet")),
            row("body", String(localized: "Waist or body fat"), read: i?.waistToHeight != nil || i?.bodyFatPercent != nil,
                String(localized: "from your measurements"), String(localized: "switched off, or no recent weigh-ins")),
        ]
        let blood: InputCover
        if abs(bloodYears) >= 0.05, let tested = bloodTestDate {
            let months = Calendar.current.dateComponents([.month], from: tested, to: Date()).month ?? 0
            blood = .init(key: "blood", name: String(localized: "Blood test"),
                          cover: months < 1 ? String(localized: "this month") : String(localized: "\(months) months old"),
                          state: months < 3 ? .reading : .partial)
        } else if bloodTestDate != nil {
            blood = .init(key: "blood", name: String(localized: "Blood test"), cover: String(localized: "over a year old, not counted"), state: .notRead)
        } else {
            blood = .init(key: "blood", name: String(localized: "Blood test"), cover: String(localized: "needs all nine markers from one test"), state: .notRead)
        }
        out.append(blood)
        return out
    }

    static func value(of key: String, in inputs: VitalityEngine.Inputs) -> Double? {
        switch key {
        case "rhr": inputs.restingHR
        case "vo2max": inputs.vo2max
        case "consistency": inputs.sleepConsistency.map { $0 * 100 }
        case "steps": inputs.steps.map { $0 / 1000 }
        case "hrv": inputs.rmssd
        case "waist": inputs.waistToHeight
        case "bodyfat": inputs.bodyFatPercent
        case "sleep": inputs.sleepHours
        case "exercise": inputs.exerciseMinutesPerWeek
        case "strength": inputs.strengthMinutesPerWeek
        case "alcohol": inputs.alcoholGramsPerWeek
        case "nutrition": inputs.foodScore
        default: nil
        }
    }

    static func name(for key: String, fallback: String) -> String {
        switch key {
        case "vo2max": "Cardio fitness"
        case "consistency": "Sleep regularity"
        case "rhr": "Resting heart rate"
        case "steps": "Daily movement"
        case "hrv": String(localized: "HRV vs your age")
        case "waist": String(localized: "Waist to height")
        case "bodyfat": String(localized: "Body fat")
        case "exercise": String(localized: "Exercise minutes")
        case "strength": String(localized: "Strength training")
        case "alcohol": String(localized: "Alcohol")
        case "nutrition": String(localized: "Nutrition")
        case "smoking": String(localized: "Smoking")
        default: fallback
        }
    }

    static func metricID(for key: String) -> String? {
        switch key {
        case "rhr": "my-whoop:rhr"
        case "hrv": "my-whoop:hrv"
        case "vo2max": "my-whoop:vo2max_est"
        case "sleep": "my-whoop:sleep_total_min"
        case "consistency": "my-whoop:sleep_consistency"
        case "steps": "my-whoop:steps"
        case "bodyfat": "apple-health:body_fat"
        default: nil
        }
    }

    static let smokingKey = "noop.ages.smoking"

    static let bodyShapeKey = "noop.ages.bodyShape"
    static var bodyShapeOn: Bool { UserDefaults.standard.bool(forKey: bodyShapeKey) }

    static func latestValue(in series: [(day: String, value: Double)],
                            from earliestDay: String, through latestDay: String) -> Double? {
        series.last { $0.day >= earliestDay && $0.day <= latestDay }?.value
    }
}

#if DEBUG
extension NoopAgesRecord {
    static func sample(now: Date) -> NoopAgesRecord {
        var r = NoopAgesRecord()
        r.loaded = true
        r.chronoAge = 34
        r.totalNights = 120
        r.weeklyInputDates = (0..<26).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -7 * $0, to: now) }
        func weeks(_ start: Double, _ end: Double) -> [Double?] {
            (0..<26).map { i in start + (end - start) * Double(i) / 25 + sin(Double(i) * 1.7) * abs(end - start) * 0.15 }
        }
        r.weeklyInputs = ["consistency": weeks(58, 62), "steps": weeks(5.4, 6.0), "sleep": weeks(6.6, 6.9),
                          "hrv": weeks(52, 58), "rhr": weeks(58, 55), "vo2max": weeks(45, 46.5),
                          "exercise": weeks(110, 160), "strength": weeks(15, 40), "alcohol": weeks(200, 150), "nutrition": weeks(55, 68)]

        let fatSample = CommandLine.arguments.contains("--noop-ages-sample-fat")
        let shapeKey = fatSample ? "bodyfat" : "waist"
        if bodyShapeOn { r.weeklyInputs[shapeKey] = fatSample ? weeks(30, 28.5) : weeks(0.55, 0.53) }

        let perLn = 0.75 / (log(2.0) / 8)
        func years(_ key: String, _ v: Double) -> Double {
            switch key {
            case "rhr": (v - VitalityEngine.restingHRNorm(forAge: 34, sex: "")) / 10 * 0.100 * perLn
            case "consistency": (0.75 - min(max(v / 100, 0), 1)) * 0.450 * perLn
            case "steps": min(max(7 - min(max(v, 0), 11), -4), 4) * 0.064 * perLn
            case "sleep": min(max(abs(v - 7.5) - 0.5, 0), 3) * 0.110 * perLn
            case "vo2max": min(max((39 - v) / 3.5, -4), 4) * 0.130 * perLn
            case "hrv": min(max((48 - v) / 48, -1), 1) * 0.160 * perLn
            case "waist": min(max((v - 0.5) / 0.1, 0), 3) * log(1.24) * perLn
            case "bodyfat": min(max((v - 25) / 10, 0), 2) * log(1.11) * perLn
            case "exercise": VitalityEngine.exerciseLnHazard(minutesPerWeek: v) * perLn
            case "strength": VitalityEngine.strengthLnHazard(minutesPerWeek: v) * perLn
            case "alcohol": VitalityEngine.alcoholLnHazard(gramsPerWeek: v) * perLn
            case "nutrition": VitalityEngine.nutritionLnHazard(score: v) * perLn
            default: 0
            }
        }
        for (key, values) in r.weeklyInputs { r.weeklyYears[key] = values.map { $0.map { years(key, $0) } } }
        let names = ["consistency": "Sleep regularity", "steps": "Daily movement", "sleep": "Sleep duration",
                     "hrv": "HRV vs your age", "rhr": "Resting heart rate", "vo2max": "Cardio fitness",
                     "exercise": "Exercise minutes", "strength": "Strength training", "alcohol": "Alcohol",
                     "nutrition": "Nutrition"]
            .merging(bodyShapeOn ? [shapeKey: fatSample ? "Body fat" : "Waist to height"] : [:]) { a, _ in a }
        r.drivers = names.map { key, name in Driver(key: key, name: name, years: (r.weeklyYears[key]?.last ?? 0) ?? 0) }
            .sorted { abs($0.years) > abs($1.years) }
        let total = { (i: Int) in r.weeklyYears.values.reduce(0) { $0 + (($1[i]) ?? 0) } }

        let wB = VitalityEngine.bloodWeight(age: 34), wW = 1 - wB
        r.history = (16..<26).map { (r.weeklyInputDates[$0], ((34 + total($0)) * wW + 31 * wB) / (wW + wB)) }
        r.bodyAge = r.history.last?.age
        let year = 365.2425 * 86_400
        let pacePoints: [(date: Date, age: Double)] = (0..<40).reversed().compactMap { back in
            guard let end = Calendar.current.date(byAdding: .day, value: -7 * back, to: now) else { return nil }

            return (end, 32 - Double(back) * 7 * 86_400 / year * 0.8 + sin(Double(back) * 2.1) * 0.25)
        }
        r.paceWeeks = pacePoints.count
        r.pace = AgingPace.estimate(pacePoints)
        r.paceHistory = (0..<12).reversed().compactMap { back in
            guard let end = Calendar.current.date(byAdding: .day, value: -7 * back, to: now) else { return nil }
            return (end, AgingPace.estimate(pacePoints.filter { $0.date <= end }))
        }
        r.factorsAvailable = 6
        r.nightsAvailable = 7
        r.inputs = [
            .init(key: "rhr", name: "Resting heart rate", cover: "7 of 7 nights", state: .reading),
            .init(key: "vo2max", name: "Cardio fitness", cover: "estimated 3 days ago", state: .reading),
            .init(key: "sleep", name: "Sleep duration", cover: "7 of 7 nights", state: .reading),
            .init(key: "consistency", name: "Sleep regularity", cover: "7 of 7 nights", state: .reading),
            .init(key: "hrv", name: "HRV", cover: "6 of 7 nights", state: .partial),
            .init(key: "steps", name: "Daily movement", cover: "7 of 7 days", state: .reading),
        ]
        r.fitnessAge = 29
        r.vo2max = 46.5
        r.currentInputs = VitalityEngine.Inputs(chronoAge: 34, restingHR: 55,
                                                restingHRNorm: VitalityEngine.restingHRNorm(forAge: 34, sex: ""), vo2max: 46.5, expectedVO2max: 39,
                                                sleepHours: 6.9, sleepConsistency: 0.62, rmssd: 58, rmssdNorm: 48,
                                                steps: 6000, nightsObserved: 7,
                                                waistToHeight: bodyShapeOn && !fatSample ? 0.53 : nil,
                                                bodyFatPercent: bodyShapeOn && fatSample ? 28.5 : nil,
                                                bodyFatReference: 25,

                                                exerciseMinutesPerWeek: (r.weeklyInputs["exercise"]?.last ?? nil),
                                                strengthMinutesPerWeek: (r.weeklyInputs["strength"]?.last ?? nil),
                                                alcoholGramsPerWeek: (r.weeklyInputs["alcohol"]?.last ?? nil),

                                                bloodAge: 31, bloodFreshness: VitalityEngine.bloodFreshness(days: 60),
                                                foodScore: (r.weeklyInputs["nutrition"]?.last ?? nil),
                                                smoking: VitalityEngine.Smoking(rawValue: UserDefaults.standard.string(forKey: smokingKey) ?? ""))
        if let s = r.currentInputs?.smoking {
            let c = VitalityEngine.contributions(VitalityEngine.Inputs(chronoAge: 34, smoking: s)).first { $0.key == "smoking" }
            r.drivers.append(Driver(key: "smoking", name: "Smoking", years: c.map(VitalityEngine.ageEffectYears(for:)) ?? 0))
        }
        r.bodyAge = r.currentInputs.flatMap(VitalityEngine.compute)?.bodyAge ?? r.bodyAge
        r.bloodYears = r.currentInputs.flatMap(VitalityEngine.compute)?.bloodYears ?? 0
        r.confidence = 0.82
        if let age = r.bodyAge, !r.history.isEmpty { r.history[r.history.count - 1].age = age }
        return r
    }
}
#endif

@MainActor @Observable final class NoopAgesYears {
    static let shared = NoopAgesYears()
    private(set) var byKey: [String: Double] = [:]

    private(set) var record: NoopAgesRecord?
    func update(_ r: NoopAgesRecord) {
        record = r
        byKey = Dictionary(r.drivers.map { ($0.key, $0.years) }, uniquingKeysWith: { a, _ in a })
    }
}

@MainActor @Observable final class NoopAgesLink {
    static let shared = NoopAgesLink()
    private(set) var requests = 0
    var pending = false
    func open() { pending = true; requests += 1 }
}

struct AgesWeekRecap: Codable, Equatable {
    let bodyAge: Double
    let change: Double
    let mover: String?
    let end: Date
    static let key = "noop.ages.weekRecap"

    static func save(from r: NoopAgesRecord) {
        guard let age = r.bodyAge, r.history.count >= 2 else { UserDefaults.standard.removeObject(forKey: key); return }
        let now = r.history[r.history.count - 1], before = r.history[r.history.count - 2]
        guard now.end.timeIntervalSince(before.end) < 8 * 86_400 else { UserDefaults.standard.removeObject(forKey: key); return }
        let change = now.age - before.age

        let mover = r.drivers.compactMap { d -> (String, Double)? in
            guard let w = r.weeklyYears[d.key], w.count >= 2, let a = w[w.count - 1], let b = w[w.count - 2] else { return nil }
            return (d.name, a - b)
        }
        .filter { change < 0 ? $0.1 < 0 : $0.1 > 0 }
        .max { abs($0.1) < abs($1.1) }?.0
        let recap = AgesWeekRecap(bodyAge: age, change: change, mover: mover, end: now.end)
        UserDefaults.standard.set(try? JSONEncoder().encode(recap), forKey: key)
    }

    static func load() -> AgesWeekRecap? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(AgesWeekRecap.self, from: $0) }
    }
}

@MainActor
final class NoopAgesStore: ObservableObject {
    @Published private(set) var record = NoopAgesRecord()

    func load(from repo: Repository, profile: ProfileStore, now: Date = Date()) async {

        let now = NoopAgesRecord.weekEnd(now)
        #if DEBUG

        if CommandLine.arguments.contains("--noop-ages-sample") || UserDefaults.standard.bool(forKey: "noop.debug.agesSample") {
            record = .sample(now: now)
            AgesWeekRecap.save(from: record)
            AgesTargets.shared.refresh(from: record)
            NoopAgesYears.shared.update(record)
            return
        }
        #endif
        guard repo.loaded else { return }
        var next = NoopAgesRecord()

        var waists: [(ts: Int, cm: Double)] = []
        var fats: [(ts: Int, percent: Double)] = []
        if let store = await repo.storeHandle() {
            let logged = (try? await store.bodyMeasurements(deviceId: repo.deviceId)) ?? []
            let rows = await NoopFitnessBodyScreen.mergingHealth(logged, store: store)
            waists = rows.filter { $0.kind == .waist && $0.value > 0 }.map { ($0.ts, $0.value) }.sorted { $0.ts < $1.ts }
            fats = rows.filter { $0.kind == .bodyFat && $0.value > 0 }.map { ($0.ts, $0.value) }.sorted { $0.ts < $1.ts }
        }
        let calendar = Calendar.current
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"

        let vo2Series = await repo.exploreSeries(key: "vo2max_est", source: "my-whoop", days: 490)

        if let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) {
            let window = repo.days.filter { $0.day >= Repository.localDayKey(start) && $0.day <= Repository.localDayKey(now) }
            func cover(_ key: String, _ name: String, _ unit: String, _ has: (DailyMetric) -> Bool) -> NoopAgesRecord.InputCover {
                let n = window.filter(has).count
                return n == 0
                    ? .init(key: key, name: name, cover: String(localized: "nothing recorded in 7 \(unit)"), state: .notRead)
                    : .init(key: key, name: name, cover: String(localized: "\(n) of 7 \(unit)"), state: n < 7 ? .partial : .reading)
            }

            let vo2Age = vo2Series.last.flatMap { parser.date(from: $0.day) }
                .map { calendar.dateComponents([.day], from: $0, to: calendar.startOfDay(for: now)).day ?? 0 }
            let vo2: NoopAgesRecord.InputCover = switch vo2Age {
            case nil: .init(key: "vo2max", name: "Cardio fitness", cover: "no estimate yet", state: .notRead)
            case let d? where d > 120:
                .init(key: "vo2max", name: String(localized: "Cardio fitness"), cover: String(localized: "last estimated \(d) days ago, too old to use"), state: .notRead)
            case 0?: .init(key: "vo2max", name: "Cardio fitness", cover: "estimated today", state: .reading)
            case 1?: .init(key: "vo2max", name: "Cardio fitness", cover: "estimated yesterday", state: .reading)
            case let d?: .init(key: "vo2max", name: String(localized: "Cardio fitness"), cover: String(localized: "estimated \(d) days ago"), state: .reading)
            }
            next.inputs = [
                cover("rhr", String(localized: "Resting heart rate"), String(localized: "nights")) { $0.restingHr != nil },
                vo2,
                cover("sleep", String(localized: "Sleep duration"), String(localized: "nights")) { ($0.totalSleepMin ?? 0) > 0 },
                cover("consistency", String(localized: "Sleep regularity"), String(localized: "nights")) { ($0.totalSleepMin ?? 0) > 0 },
                cover("hrv", "HRV", String(localized: "nights")) { $0.avgHrv != nil },
                cover("steps", String(localized: "Daily movement"), String(localized: "days")) { $0.steps != nil },
            ]
        }

        let dateOfBirth = profile.dateOfBirth
        let age = ProfileStore.years(from: dateOfBirth, to: now)
        guard UserDefaults.standard.bool(forKey: "noop.energy.profileConfirmed"), age > 0 else {
            next.loaded = true
            record = next
            return
        }
        let sex = profile.sex
        next.chronoAge = age
        let fitnessAgeSeries = await repo.exploreSeries(key: "fitness_age", source: "my-whoop", days: 120)

        let workouts = await repo.workoutRows(days: 220)
        let zoneSet = profile.hrZoneSet

        let logFrom = calendar.date(byAdding: .day, value: -220, to: now) ?? now
        let drinks = await repo.logEntries(from: Repository.localDayKey(logFrom), to: Repository.localDayKey(now))
            .filter { $0.item == "alcohol" }
            .compactMap { e -> (day: String, count: Double)? in (e.day, max(0, e.amount ?? 1)) }

        let foodTargets = NutritionNow.targets(repo: repo, profile: profile, day: Repository.localDayKey(now),
                                               goals: NutritionGoals.load()).targets
        let foodScores: [(day: String, score: Double)] = await repo.foodDays(from: Repository.localDayKey(logFrom),
                                                                             to: Repository.localDayKey(now))
            .compactMap { day, food in
                FoodQuality.score(foods: food.foods.map(\.food), targets: foodTargets).score.map { (day, Double($0)) }
            }
        let labBook = NoopLabBook()
        await labBook.load(store: await repo.storeHandle(), deviceId: repo.deviceId)
        let bloodTests = NoopBloodAge.history(states: Dictionary(labBook.markers.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a }),
                                              dateOfBirth: dateOfBirth)
        let sessions = await repo.allSleepSessions()

        func asOf(_ series: [(day: String, value: Double)], endingOn end: Date) -> Double? {
            guard let start = calendar.date(byAdding: .day, value: -120, to: end) else { return nil }
            return NoopAgesRecord.latestValue(in: series, from: Repository.localDayKey(start),
                                              through: Repository.localDayKey(end))
        }
        next.vo2max = asOf(vo2Series, endingOn: now)
        next.fitnessAge = asOf(fitnessAgeSeries, endingOn: now)

        func bodyFat(endingOn end: Date) -> Double? {
            guard NoopAgesRecord.bodyShapeOn else { return nil }
            let to = Int(end.timeIntervalSince1970), from = to - 30 * 86_400
            let recent = fats.filter { $0.ts <= to && $0.ts >= from }.map(\.percent)
            return recent.count >= 3 ? recent.reduce(0, +) / Double(recent.count) : nil
        }
        func waistToHeight(endingOn end: Date) -> Double? {
            guard NoopAgesRecord.bodyShapeOn, profile.heightCm > 100 else { return nil }
            let to = Int(end.timeIntervalSince1970), from = to - 90 * 86_400
            if let w = waists.last(where: { $0.ts <= to && $0.ts >= from }) { return w.cm / profile.heightCm }
            return waists.isEmpty && profile.waistCm > 0 ? profile.waistCm / profile.heightCm : nil
        }

        func workoutMinutes(endingOn end: Date) -> (exercise: Double?, strength: Double?) {
            let to = Int(end.timeIntervalSince1970), from = to - 28 * 86_400
            let window = workouts.filter { $0.startTs > from && $0.startTs <= to }
            guard !window.isEmpty else { return (nil, nil) }
            var moderate = 0.0, vigorous = 0.0, strength = 0.0
            for w in window {
                let minutes = (w.durationS ?? Double(w.endTs - w.startTs)) / 60
                guard minutes > 0, minutes < 600 else { continue }
                if CardioModality.of(sport: w.sport) == .strength { strength += minutes; continue }
                guard let avg = w.avgHr, let zone = zoneSet.zones.last(where: { Double(avg) >= $0.lower })?.number else { continue }
                if zone >= 4 { vigorous += minutes } else if zone >= 2 { moderate += minutes }
            }
            return ((moderate + 2 * vigorous) / 4, strength / 4)
        }

        func alcoholGrams(endingOn end: Date) -> Double? {
            guard let start = calendar.date(byAdding: .day, value: -27, to: calendar.startOfDay(for: end)) else { return nil }
            let first = Repository.localDayKey(start), last = Repository.localDayKey(end)
            let window = drinks.filter { $0.day >= first && $0.day <= last }

            guard !window.isEmpty else {
                let typical = UserDefaults.standard.object(forKey: AgesSetupAnswers.drinksKey) as? Double
                return typical.map { $0 * 14 }
            }
            return window.reduce(0) { $0 + $1.count } * 14 / 4
        }

        func foodScore(endingOn end: Date) -> Double? {
            guard let start = calendar.date(byAdding: .day, value: -27, to: calendar.startOfDay(for: end)) else { return nil }
            let first = Repository.localDayKey(start), last = Repository.localDayKey(end)
            let window = foodScores.filter { $0.day >= first && $0.day <= last }.map(\.score)
            return window.count >= 7 ? window.reduce(0, +) / Double(window.count) : nil
        }

        func confidence(days: [DailyMetric], endingOn end: Date) -> [String: Double] {
            func share(_ n: Int, of full: Double) -> Double { min(Double(n) / full, 1) }
            var c: [String: Double] = [
                "rhr": share(days.filter { $0.restingHr != nil }.count, of: 5),
                "hrv": share(days.filter { $0.avgHrv != nil }.count, of: 5),
                "sleep": share(days.filter { ($0.totalSleepMin ?? 0) > 0 }.count, of: 5),
                "consistency": share(days.filter { ($0.totalSleepMin ?? 0) > 0 }.count, of: 5),
                "steps": share(days.filter { $0.steps != nil }.count, of: 5),
            ]
            let endKey = Repository.localDayKey(end)
            if let last = vo2Series.last(where: { $0.day <= endKey }), let date = parser.date(from: last.day) {
                let age = end.timeIntervalSince(date) / 86_400
                c["vo2max"] = age <= 30 ? 1 : max(0, 1 - (age - 30) / 90)
            }
            let to = Int(end.timeIntervalSince1970)
            c["bodyfat"] = share(fats.filter { $0.ts <= to && $0.ts >= to - 30 * 86_400 }.count, of: 5)
            let sessions = workouts.filter { $0.startTs > to - 28 * 86_400 && $0.startTs <= to }.count
            c["exercise"] = share(sessions, of: 4)
            c["strength"] = share(sessions, of: 4)
            if let start = calendar.date(byAdding: .day, value: -27, to: calendar.startOfDay(for: end)) {
                let first = Repository.localDayKey(start)
                c["nutrition"] = share(foodScores.filter { $0.day >= first && $0.day <= endKey }.count, of: 14)
                c["alcohol"] = drinks.contains { $0.day >= first && $0.day <= endKey } ? 1 : 0.5
            }
            return c
        }
        func inputs(endingOn end: Date) -> VitalityEngine.Inputs? {
            guard let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: end)) else { return nil }
            let ageAtEnd = ProfileStore.years(from: dateOfBirth, to: end)
            guard ageAtEnd > 0 else { return nil }

            let firstKey = Repository.localDayKey(start), lastKey = Repository.localDayKey(end)
            let days = repo.days.filter { $0.day >= firstKey && $0.day <= lastKey && parser.date(from: $0.day) != nil }
            let from = Int(start.timeIntervalSince1970), to = Int(end.timeIntervalSince1970)
            let windowSessions = sessions.filter { $0.endTs >= from && $0.endTs <= to }
                .map { (start: $0.effectiveStartTs, end: $0.endTs) }
            var built = IntelligenceEngine.vitalityInputs(
                days: days, age: ageAtEnd, sex: sex, vo2max: asOf(vo2Series, endingOn: end),
                sleepSessions: windowSessions)
            built.waistToHeight = waistToHeight(endingOn: end)
            (built.exerciseMinutesPerWeek, built.strengthMinutesPerWeek) = workoutMinutes(endingOn: end)
            built.alcoholGramsPerWeek = alcoholGrams(endingOn: end)
            built.foodScore = foodScore(endingOn: end)
            built.smoking = VitalityEngine.Smoking(rawValue: UserDefaults.standard.string(forKey: NoopAgesRecord.smokingKey) ?? "")
            built.confidence = confidence(days: days, endingOn: end)

            if let test = bloodTests.last(where: { $0.date <= end }) {
                built.bloodAge = test.years
                built.bloodFreshness = VitalityEngine.bloodFreshness(days: end.timeIntervalSince(test.date) / 86_400)
            }
            if built.waistToHeight == nil, let bf = bodyFat(endingOn: end) {
                built.bodyFatPercent = bf
                built.bodyFatReference = VitalityEngine.bodyFatReference(sex: sex)
            }
            return built
        }
        func result(endingOn end: Date) -> VitalityEngine.Result? {
            inputs(endingOn: end).flatMap(VitalityEngine.compute)
        }

        let currentInputs = inputs(endingOn: now)
        next.factorsAvailable = currentInputs.map { VitalityEngine.contributions($0).count } ?? 0
        next.nightsAvailable = currentInputs?.nightsObserved ?? 0
        next.totalNights = Set(repo.days.filter { ($0.totalSleepMin ?? 0) > 0 && $0.day <= Repository.localDayKey(now) }
            .map(\.day)).count
        if next.calibrating {
            next.provisionalAge = currentInputs.flatMap(VitalityEngine.compute)?.bodyAge
        } else if let now7 = currentInputs.flatMap(VitalityEngine.compute) {
            next.bodyAge = now7.bodyAge
            next.bloodYears = now7.bloodYears
            next.bloodTestDate = bloodTests.last?.date

            if let inputs = currentInputs {
                let read = Set(VitalityEngine.contributions(inputs).map(\.key))
                let keys = ["rhr", "vo2max", "sleep", "consistency", "hrv", "steps", "exercise", "strength",
                            "nutrition", "alcohol", "smoking"]
                var total = keys.reduce(0.0) { $0 + (read.contains($1) ? (inputs.confidence[$1] ?? 1) : 0) }
                total += read.contains("waist") || read.contains("bodyfat")
                    ? (inputs.confidence["bodyfat"].flatMap { read.contains("bodyfat") ? $0 : nil } ?? 1) : 0
                total += abs(now7.bloodYears) >= 0.05 ? (inputs.bloodFreshness ?? 0) : 0
                next.confidence = total / 13
            }
            next.currentInputs = currentInputs
            next.band = now7.bandYears
            next.drivers = now7.contributions
                .map { NoopAgesRecord.Driver(key: $0.key, name: NoopAgesRecord.name(for: $0.key, fallback: $0.label),
                                             years: VitalityEngine.ageEffectYears(for: $0)) }
                .sorted { abs($0.years) > abs($1.years) }
        }
        next.history = (0..<10).reversed().compactMap { weeksBack in
            guard let end = calendar.date(byAdding: .day, value: -7 * weeksBack, to: now),
                  let r = result(endingOn: end) else { return nil }
            return (end, r.bodyAge)
        }
        next.weeklyInputDates = (0..<26).reversed().compactMap { calendar.date(byAdding: .day, value: -7 * $0, to: now) }
        let weeks: [VitalityEngine.Inputs?] = next.weeklyInputDates.map(inputs(endingOn:))
        let weekContributions = weeks.map { $0.map(VitalityEngine.contributions) }
        for key in next.drivers.map(\.key) {
            next.weeklyInputs[key] = weeks.map { $0.flatMap { NoopAgesRecord.value(of: key, in: $0) } }
            next.weeklyYears[key] = weekContributions.map { week in
                week?.first { $0.key == key }.map(VitalityEngine.ageEffectYears(for:))
            }
        }

        let year = 365.2425 * 86_400
        let pacePoints: [(date: Date, age: Double)] = (0..<52).reversed().compactMap { weeksBack in
            guard let end = calendar.date(byAdding: .day, value: -7 * weeksBack, to: now),
                  let r = result(endingOn: end) else { return nil }
            let exact = end.timeIntervalSince(dateOfBirth) / year
            return (end, r.bodyAge - Double(ProfileStore.years(from: dateOfBirth, to: end)) + exact)
        }
        next.paceWeeks = pacePoints.count
        next.pace = AgingPace.estimate(pacePoints)
        next.paceHistory = (0..<12).reversed().compactMap { weeksBack in
            guard let end = calendar.date(byAdding: .day, value: -7 * weeksBack, to: now) else { return nil }
            return (end, AgingPace.estimate(pacePoints.filter { $0.date <= end }))
        }
        next.loaded = true
        record = next
        NoopAgeTone.shared.update(bodyAge: next.bodyAge, chronoAge: next.chronoAge)
        AgesWeekRecap.save(from: next)
        AgesTargets.shared.refresh(from: next)
        NoopAgesYears.shared.update(next)
    }
}
#endif
