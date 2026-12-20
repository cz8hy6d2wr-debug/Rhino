import Foundation

public enum JetLagCoach {

    public enum Pace: String, Codable, CaseIterable, Sendable {
        case light, balanced, aggressive
    }

    public struct Trip: Codable, Equatable, Sendable {
        public var homeZone: String
        public var destZone: String
        public var destName: String
        public var departure: Date
        public var arrival: Date

        public var destBedMinute: Int
        public var destWakeMinute: Int
        public var pace: Pace

        public var preDays: Int

        public var extraDays: Int = 0

        public init(homeZone: String, destZone: String, destName: String, departure: Date, arrival: Date,
                    destBedMinute: Int, destWakeMinute: Int, pace: Pace, preDays: Int, extraDays: Int = 0) {
            self.homeZone = homeZone; self.destZone = destZone; self.destName = destName
            self.departure = departure; self.arrival = arrival
            self.destBedMinute = destBedMinute; self.destWakeMinute = destWakeMinute
            self.pace = pace; self.preDays = preDays; self.extraDays = extraDays
        }
    }

    public struct Night: Codable, Equatable, Sendable {
        public var start: Date
        public var end: Date

        public var efficiency: Double?
        public init(start: Date, end: Date, efficiency: Double? = nil) {
            self.start = start; self.end = end; self.efficiency = efficiency
        }
        public var minutes: Double { end.timeIntervalSince(start) / 60 }
    }

    public struct NightReport: Codable, Equatable, Sendable {
        public var night: Night?
        public var confounded: Bool
        public var recoveryLow: Bool
        public var tasksDone: Int
        public init(night: Night?, confounded: Bool = false, recoveryLow: Bool = false, tasksDone: Int = 0) {
            self.night = night; self.confounded = confounded; self.recoveryLow = recoveryLow; self.tasksDone = tasksDone
        }
    }

    public struct Baseline: Codable, Equatable, Sendable {

        public var tminUTC: Double

        public var tminToWake: Double
        public var sleepToTmin: Double
        public var usualMinutes: Double
        public var usualEfficiency: Double?

        public var spread: Double
        public var nights: Int

        public var chronotype: Chronotype
    }

    public enum Chronotype: String, Codable, Sendable { case early, balanced, late, irregular }

    public static let minNights = 7
    public static let baselineNights = 14

    public static let tminBeforeWake = 2.5

    public static func baseline(nights: [Night], home: TimeZone) -> Baseline? {
        let recent = Array(nights.sorted { $0.end < $1.end }.suffix(baselineNights))
            .filter { $0.minutes >= 180 && $0.minutes <= 960 }
        guard recent.count >= minNights else { return nil }
        let mids = recent.map { utcHour($0.start.addingTimeInterval($0.end.timeIntervalSince($0.start) / 2)) }
        let wakes = recent.map { utcHour($0.end) }
        let mid = circularMean(mids), wake = circularMean(wakes)
        let spread = circularSD(mids, around: mid)
        let minutes = recent.map(\.minutes).reduce(0, +) / Double(recent.count)
        let effs = recent.compactMap(\.efficiency)
        let tmin = wrap24(wake - tminBeforeWake)
        let localMid = wrap24(mid + Double(home.secondsFromGMT(for: recent.last!.end)) / 3600)
        let chronotype: Chronotype = spread > 1.5 ? .irregular : localMid < 3 ? .early : localMid > 4.5 ? .late : .balanced
        return Baseline(tminUTC: tmin, tminToWake: tminBeforeWake, sleepToTmin: minutes / 60 - tminBeforeWake,
                        usualMinutes: minutes, usualEfficiency: effs.isEmpty ? nil : effs.reduce(0, +) / Double(effs.count),
                        spread: spread, nights: recent.count, chronotype: chronotype)
    }

    public enum Direction: String, Codable, Sendable { case advance, delay, none }

    public enum CueKind: String, Codable, CaseIterable, Sendable {
        case seekLight, avoidLight, sleep, caffeine, meal, workout
    }

    public struct Cue: Codable, Equatable, Sendable, Identifiable {
        public var kind: CueKind
        public var start: Date
        public var end: Date

        public var inFlight: Bool
        public var id: String { "\(kind.rawValue)-\(Int(start.timeIntervalSince1970))" }
    }

    public struct Day: Codable, Equatable, Sendable, Identifiable {
        public var index: Int

        public var start: Date

        public var zone: String
        public var cues: [Cue]

        public var tmin: Date

        public var change: String?
        public var id: Int { index }
    }

    public struct Plan: Equatable, Sendable {
        public var direction: Direction

        public var shift: Double

        public var moved: Double

        public var rate: Double
        public var days: [Day]

        public var deadline: Date

        public var confidence: Double

        public var addDays: Int?
        public var addDaysConfidence: Double?

        public var adherence: [Double]

        public var adaptedNight: Date?

        public var daysToAdapt: Int?
    }

    public static func rate(_ pace: Pace, _ direction: Direction) -> Double {
        switch (direction, pace) {
        case (.advance, .light): 0.75
        case (.advance, .balanced): 1.0
        case (.advance, .aggressive): 1.4
        case (.delay, .light): 1.0
        case (.delay, .balanced): 1.5
        case (.delay, .aggressive): 2.0
        case (.none, _): 1
        }
    }

    public static let longestAdvance = 8.5

    public static func shift(trip: Trip, baseline: Baseline) -> (direction: Direction, hours: Double) {
        let dest = TimeZone(identifier: trip.destZone) ?? .gmt
        let destOffset = Double(dest.secondsFromGMT(for: trip.arrival)) / 3600
        let target = wrap24(Double(trip.destWakeMinute) / 60 - baseline.tminToWake - destOffset)
        var d = wrap24(target - baseline.tminUTC)
        if d > 12 { d -= 24 }
        if abs(d) < 0.5 { return (.none, 0) }
        if d < 0 { return -d <= longestAdvance ? (.advance, -d) : (.delay, 24 + d) }
        return (.delay, d)
    }

    public static let realistic = 0.9

    public static func nights(hours: Double, rate: Double) -> Int {
        rate > 0 && hours >= 0.5 ? Int(ceil(hours / (rate * realistic) - 0.001)) + 1 : 1
    }

    public static func options(trip: Trip, baseline: Baseline) -> [(pace: Pace, days: Int)] {
        let s = shift(trip: trip, baseline: baseline)
        return Pace.allCases.map { p in
            (p, s.direction == .none ? 0 : max(trip.preDays + 2, nights(hours: s.hours, rate: rate(p, s.direction) * personal(baseline))))
        }
    }

    static func personal(_ b: Baseline) -> Double {
        (b.nights < baselineNights ? 0.9 : 1) * (b.spread > 1.5 ? 0.85 : 1)
    }

    public static func plan(trip: Trip, baseline: Baseline, reports: [NightReport], now: Date = Date()) -> Plan {
        let home = TimeZone(identifier: trip.homeZone) ?? .current
        let dest = TimeZone(identifier: trip.destZone) ?? .gmt
        let s = shift(trip: trip, baseline: baseline)
        let sign: Double = s.direction == .advance ? -1 : 1
        let rate = s.direction == .none ? 0 : rate(trip.pace, s.direction) * personal(baseline)

        var homeCal = Calendar(identifier: .gregorian); homeCal.timeZone = home
        var destCal = Calendar(identifier: .gregorian); destCal.timeZone = dest
        let departureHomeDay = homeCal.startOfDay(for: trip.departure)
        let departureDestDay = destCal.startOfDay(for: trip.departure)

        let total = max(1, min(21, max(trip.preDays + 2, nights(hours: s.hours, rate: rate)) + trip.extraDays))

        var progress = 0.0

        var movedByLastNight = 0.0
        var previous: (tmin: Date, target: Double)?
        var easing = 1.0
        var change: String?
        var days: [Day] = []
        var adherence: [Double] = []
        for i in 0..<total {

            let atHome = i <= trip.preDays
            let zone = atHome ? home : dest
            let start = atHome
                ? (homeCal.date(byAdding: .day, value: i - trip.preDays, to: departureHomeDay) ?? departureHomeDay)
                : (destCal.date(byAdding: .day, value: i - trip.preDays, to: departureDestDay) ?? departureDestDay)
            let step = min(rate * easing, max(0, s.hours - progress))
            let goal = progress + step
            let target = wrap24(baseline.tminUTC + sign * goal)

            let tmin = previous.map { $0.tmin.addingTimeInterval((24 + signedDiff(target, $0.target)) * 3600) }
                ?? occurrence(ofUTCHour: target, after: start.addingTimeInterval(14 * 3600))
            previous = (tmin, target)
            let cues = cuesFor(tmin: tmin, baseline: baseline, direction: s.direction, trip: trip)
            days.append(Day(index: i, start: start, zone: zone.identifier, cues: cues, tmin: tmin, change: i == 0 ? nil : change))

            guard i < reports.count else { progress = goal; change = nil; continue }
            let r = reports[i]
            if let n = r.night, !r.confounded {

                let off = max(-2, min(2, signedDiff(wrap24(utcHour(n.end) - baseline.tminToWake), target)))
                progress = max(0, min(s.hours + 1, goal + sign * off / 2))
                change = abs(off) >= 1
                    ? (off > 0 ? "You slept later than planned, so today's light moves later to match."
                               : "You woke earlier than planned, so today's light moves earlier to match.")
                    : nil
            } else {

                progress = goal - step / 2
                change = r.night == nil ? "No sleep data last night, so the plan carries on from its last estimate."
                    : "Last night had another explanation, so the plan doesn't read it as jet lag."
            }
            let poor = r.night.map { n in
                n.minutes < baseline.usualMinutes - 90
                    || (baseline.usualEfficiency.map { u in (n.efficiency ?? u) < u - 0.08 } ?? false)
            } ?? false
            easing = (poor || r.recoveryLow) ? 0.75 : 1
            if r.recoveryLow { change = "Recovery is low, so today's step is gentler." }
            else if poor, change == nil { change = "Last night was short or broken, so today's step is gentler." }
            adherence.append(score(night: r.night, planned: cues.first { $0.kind == .sleep }, tasksDone: r.tasksDone))
            movedByLastNight = progress
        }

        let deadline = days.last.map { $0.tmin.addingTimeInterval(baseline.tminToWake * 3600) } ?? trip.arrival
        let left = max(0, s.hours - movedByLastNight)
        let nightsLeft = max(0, total - reports.count)
        let chance = confidence(remaining: left, nights: nightsLeft, rate: rate, direction: s.direction)
        var add: Int?, addChance: Double?
        if chance < 0.5 {
            for k in 1...5 {
                let c = confidence(remaining: left, nights: nightsLeft + k, rate: rate, direction: s.direction)
                if c >= 0.5 { add = k; addChance = c; break }
            }
        }
        let adapted = adaptedNight(trip: trip, baseline: baseline, reports: reports)
        let arrivalDay = destCal.startOfDay(for: trip.arrival)
        return Plan(direction: s.direction, shift: s.hours, moved: min(s.hours, movedByLastNight), rate: rate, days: days,
                    deadline: deadline, confidence: chance, addDays: add, addDaysConfidence: addChance,
                    adherence: adherence, adaptedNight: adapted,
                    daysToAdapt: adapted.map { max(0, destCal.dateComponents([.day], from: arrivalDay, to: destCal.startOfDay(for: $0)).day ?? 0) })
    }

    static func cuesFor(tmin: Date, baseline: Baseline, direction: Direction, trip: Trip) -> [Cue] {
        let h = 3600.0
        let wake = tmin.addingTimeInterval(baseline.tminToWake * h)
        let bed = tmin.addingTimeInterval(-baseline.sleepToTmin * h)

        let dayWake = wake.addingTimeInterval(-24 * h)
        var out: [(CueKind, Date, Date)] = [(.sleep, bed, wake)]
        switch direction {
        case .advance, .none:

            out.append((.seekLight, dayWake, dayWake.addingTimeInterval(2.5 * h)))
            out.append((.avoidLight, bed.addingTimeInterval(-3 * h), bed))
        case .delay:

            out.append((.seekLight, bed.addingTimeInterval(-3 * h), bed.addingTimeInterval(-0.5 * h)))
            out.append((.avoidLight, dayWake, dayWake.addingTimeInterval(2.5 * h)))
        }
        out.append((.caffeine, dayWake, bed.addingTimeInterval(-6 * h)))
        out.append((.meal, dayWake.addingTimeInterval(0.5 * h), bed.addingTimeInterval(-3 * h)))
        let half = bed.timeIntervalSince(dayWake) / 2
        out.append((.workout, dayWake.addingTimeInterval(1 * h), dayWake.addingTimeInterval(max(2 * h, half))))
        return out.compactMap { kind, start, end in
            guard end > start else { return nil }
            let flying = start < trip.arrival && end > trip.departure
            return Cue(kind: kind, start: start, end: end, inFlight: flying)
        }.sorted { $0.start < $1.start }
    }

    public static func score(night: Night?, planned: Cue?, tasksDone: Int) -> Double {
        var sleep = 0.0
        if let night, let planned {
            let mid = night.start.addingTimeInterval(night.end.timeIntervalSince(night.start) / 2)
            let plannedMid = planned.start.addingTimeInterval(planned.end.timeIntervalSince(planned.start) / 2)
            sleep = max(0, 1 - abs(mid.timeIntervalSince(plannedMid)) / 7200)
        }
        return (75 * sleep + 25 * min(1, Double(tasksDone) / 2)).rounded()
    }

    public static func confidence(remaining: Double, nights: Int, rate: Double, direction: Direction) -> Double {
        guard remaining > 0.25 else { return 1 }
        guard rate > 0, nights > 0 else { return 0.02 }
        let needed = remaining / (rate * realistic)
        let sd = 0.25 * needed + 0.5
        let z = (Double(nights) - needed) / sd
        return min(0.98, max(0.02, 0.5 * (1 + erf(z / sqrt(2)))))
    }

    static func adaptedNight(trip: Trip, baseline: Baseline, reports: [NightReport]) -> Date? {
        let dest = TimeZone(identifier: trip.destZone) ?? .gmt
        let wantMid = Double(trip.destBedMinute + ((trip.destWakeMinute - trip.destBedMinute + 1440) % 1440) / 2) / 60
        let wantMinutes = Double((trip.destWakeMinute - trip.destBedMinute + 1440) % 1440)
        func ok(_ n: Night) -> Bool {
            guard n.start >= trip.arrival else { return false }
            let mid = n.start.addingTimeInterval(n.end.timeIntervalSince(n.start) / 2)
            let local = wrap24(utcHour(mid) + Double(dest.secondsFromGMT(for: mid)) / 3600)
            var off = abs(local - wrap24(wantMid)); off = min(off, 24 - off)
            let long = n.minutes >= min(baseline.usualMinutes, wantMinutes) - 60
            let sound = baseline.usualEfficiency.map { (n.efficiency ?? $0) >= $0 - 0.03 } ?? true
            return off <= 1 && long && sound
        }
        let nights = reports.compactMap(\.night)
        for i in nights.indices.dropLast() where ok(nights[i]) && ok(nights[i + 1]) { return nights[i].start }
        return nil
    }

    static func utcHour(_ d: Date) -> Double {
        let s = d.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400)
        return wrap24((s < 0 ? s + 86_400 : s) / 3600)
    }

    static func wrap24(_ h: Double) -> Double {
        var x = h.truncatingRemainder(dividingBy: 24); if x < 0 { x += 24 }; return x
    }

    static func signedDiff(_ a: Double, _ b: Double) -> Double {
        var d = wrap24(a - b); if d > 12 { d -= 24 }; return d
    }

    static func occurrence(ofUTCHour hour: Double, after: Date) -> Date {
        let base = after.timeIntervalSince1970
        let day = (base / 86_400).rounded(.down) * 86_400
        var t = day + hour * 3600
        while t < base { t += 86_400 }
        return Date(timeIntervalSince1970: t)
    }

    static func circularMean(_ hours: [Double]) -> Double {
        let a = hours.map { $0 / 24 * 2 * .pi }
        return wrap24(atan2(a.map(sin).reduce(0, +), a.map(cos).reduce(0, +)) / (2 * .pi) * 24)
    }

    static func circularSD(_ hours: [Double], around mean: Double) -> Double {
        guard hours.count > 1 else { return 0 }
        let v = hours.map { pow(signedDiff($0, mean), 2) }.reduce(0, +) / Double(hours.count - 1)
        return sqrt(v)
    }
}
