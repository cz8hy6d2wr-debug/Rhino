import Foundation
import WhoopStore
import StrandAnalytics

enum WorkoutSource: Equatable {
    case whoop, apple, detected, manual, lifting, activityFile

    static let appleHealthSource = "apple-health"

    static let stravaSource = "strava"
    private static let legacyAppleHealthSource = "apple_health"

    static func classify(_ source: String) -> WorkoutSource {
        let s = source.lowercased()
        if s.hasSuffix("-noop") { return .detected }
        if s == "manual" { return .manual }
        if s == "lifting" { return .lifting }
        if s == "activity-file" { return .activityFile }
        if s == stravaSource { return .activityFile }
        if isAppleHealth(s) { return .apple }
        if s.contains("whoop") { return .whoop }
        return .apple
    }

    static func isAppleHealth(_ source: String) -> Bool {
        let s = source.lowercased()
        return s == appleHealthSource || s == legacyAppleHealthSource
    }

    static func displaySport(_ sport: String) -> String {
        if sport == "detected" { return String(localized: "Activity") }
        return splitCamelCase(sport)
    }

    private static func splitCamelCase(_ sport: String) -> String {
        if sport.isEmpty || sport.contains(" ") { return sport }
        var out = ""
        var prev: Character?
        for ch in sport {
            if let p = prev, ch.isUppercase, !p.isUppercase { out.append(" ") }
            out.append(ch)
            prev = ch
        }
        return out
    }

    static func editableSport(_ sport: String) -> String {
        sport == "detected" ? "Activity" : splitCamelCase(sport)
    }

    static let dismissedDefaultsKey = "workouts.dismissedDetected"

    static func parseDismissedSpans(_ raw: [String]) -> [(start: Int, end: Int)] {
        raw.compactMap { s in
            let parts = s.split(separator: ":")
            guard parts.count == 2, let a = Int(parts[0]), let b = Int(parts[1]), b > a else { return nil }
            return (a, b)
        }
    }

    static func dismissedToken(for row: WorkoutRow) -> String { "\(row.startTs):\(row.endTs)" }

    static func isDismissed(_ row: WorkoutRow, spans: [(start: Int, end: Int)]) -> Bool {
        classify(row.source) == .detected
            && spans.contains { row.startTs < $0.end && $0.start < row.endTs }
    }

    static func sportKey(_ sport: String) -> String {
        editableSport(sport).lowercased().filter { !$0.isWhitespace }
    }

    private static let catalogSportKeys: Set<String> =
        Set(WorkoutCatalog.all.map { sportKey($0.name) })

    static func traceSportKey(_ sport: String) -> String {
        let key = sportKey(sport)
        if key == "activity" { return key }
        return catalogSportKeys.contains(key) ? key : "custom"
    }

    static func richness(_ row: WorkoutRow) -> Int {
        var n = 0
        if row.avgHr != nil { n += 1 }
        if row.maxHr != nil { n += 1 }
        if row.strain != nil { n += 1 }
        if let z = row.zonesJSON, !z.isEmpty { n += 1 }
        if let d = row.distanceM, d > 0 { n += 1 }
        if let k = row.energyKcal, k > 0 { n += 1 }
        return n
    }

    static func sameActivity(_ a: WorkoutRow, _ b: WorkoutRow) -> Bool {
        sportKey(a.sport) == sportKey(b.sport) && overlapsInTime(a, b)
    }

    private static func overlapsInTime(_ a: WorkoutRow, _ b: WorkoutRow) -> Bool {
        let overlap = min(a.endTs, b.endTs) - max(a.startTs, b.startTs)
        guard overlap > 0 else { return false }
        let shorter = max(1, min(a.endTs - a.startTs, b.endTs - b.startTs))
        return Double(overlap) > 0.5 * Double(shorter)
    }

    static func preferred(_ a: WorkoutRow, _ b: WorkoutRow) -> WorkoutRow {

        let ma = RouteStore.hasRoute(startTs: a.startTs, sport: a.sport)
        let mb = RouteStore.hasRoute(startTs: b.startTs, sport: b.sport)
        if ma != mb { return ma ? a : b }
        let ra = richness(a), rb = richness(b)
        if ra != rb { return ra > rb ? a : b }
        let ia = classify(a.source) == .apple, ib = classify(b.source) == .apple
        if ia != ib { return ia ? b : a }
        let da = a.endTs - a.startTs, db = b.endTs - b.startTs
        if da != db { return da > db ? a : b }
        return a
    }

    static func detectedShadowsReal(_ detected: WorkoutRow, _ real: WorkoutRow) -> Bool {
        let overlap = min(detected.endTs, real.endTs) - max(detected.startTs, real.startTs)
        guard overlap > 0 else { return false }
        let shorter = max(1, min(detected.endTs - detected.startTs, real.endTs - real.startTs))
        return Double(overlap) > 0.5 * Double(shorter)
    }

    static func dropDetectedShadows(_ rows: [WorkoutRow]) -> [WorkoutRow] {
        let reals = rows.enumerated()
            .filter { classify($0.element.source) != .detected }
            .sorted { lhs, rhs in
                lhs.element.startTs == rhs.element.startTs
                    ? lhs.offset < rhs.offset
                    : lhs.element.startTs < rhs.element.startTs
            }
        guard !reals.isEmpty else { return rows }
        var dropped = Set<Int>()
        var nextReal = 0
        var active: [(offset: Int, element: WorkoutRow)] = []
        for detected in rows.enumerated()
            .filter({ classify($0.element.source) == .detected })
            .sorted(by: { lhs, rhs in
                lhs.element.startTs == rhs.element.startTs
                    ? lhs.offset < rhs.offset
                    : lhs.element.startTs < rhs.element.startTs
            }) {
            while nextReal < reals.count, reals[nextReal].element.startTs < detected.element.endTs {
                active.append(reals[nextReal])
                nextReal += 1
            }
            active.removeAll { $0.element.endTs <= detected.element.startTs }
            if active.contains(where: { detectedShadowsReal(detected.element, $0.element) }) {
                dropped.insert(detected.offset)
            }
        }
        return rows.enumerated().compactMap { dropped.contains($0.offset) ? nil : $0.element }
    }

    static func dedupCrossSource(_ rows: [WorkoutRow]) -> [WorkoutRow] {
        collapseCrossSport(collapseCrossSource(dropDetectedShadows(rows)))
    }

    static let crossSportStartToleranceS = 60

    static func crossSportSameSession(_ a: WorkoutRow, _ b: WorkoutRow) -> Bool {
        guard sportKey(a.sport) != sportKey(b.sport) else { return false }
        guard Set([crossSportSide(a.source), crossSportSide(b.source)]) == [.phoneHealth, .ownCapture] else { return false }
        guard abs(a.startTs - b.startTs) <= crossSportStartToleranceS else { return false }
        return overlapsInTime(a, b)
    }

    enum CrossSportSide: Hashable { case phoneHealth, ownCapture, otherImport }

    static func crossSportSide(_ source: String) -> CrossSportSide {
        switch classify(source) {
        case .apple:                      return .phoneHealth
        case .whoop, .detected, .manual:  return .ownCapture
        case .lifting, .activityFile:     return .otherImport
        }
    }

    private static func collapseCrossSport(
        _ input: [WorkoutRow],
        onMerge: ((_ winner: WorkoutRow, _ loser: WorkoutRow) -> Void)? = nil
    ) -> [WorkoutRow] {
        guard input.count > 1 else { return input }
        let order = input.indices.sorted { lhs, rhs in
            input[lhs].startTs != input[rhs].startTs ? input[lhs].startTs < input[rhs].startTs : lhs < rhs
        }
        var removed = Set<Int>()
        var replacements: [Int: WorkoutRow] = [:]
        for (position, index) in order.enumerated() where !removed.contains(index) {
            for other in order[(position + 1)...] {
                guard input[other].startTs - input[index].startTs <= crossSportStartToleranceS else { break }
                if removed.contains(other) { continue }
                let current = replacements[index] ?? input[index]
                let candidate = replacements[other] ?? input[other]
                guard crossSportSameSession(current, candidate) else { continue }
                let winner = classify(current.source) == .apple ? candidate : current
                onMerge?(winner, winner == current ? candidate : current)
                let anchor = min(index, other), loserSlot = max(index, other)
                replacements[anchor] = winner
                replacements.removeValue(forKey: loserSlot)
                removed.insert(loserSlot)
            }
        }
        return input.indices.compactMap { removed.contains($0) ? nil : (replacements[$0] ?? input[$0]) }
    }

    private static func collapseCrossSource(
        _ input: [WorkoutRow],
        onMerge: ((_ winner: WorkoutRow, _ loser: WorkoutRow) -> Void)? = nil
    ) -> [WorkoutRow] {
        let buckets = Dictionary(grouping: input.indices, by: { sportKey(input[$0].sport) })
        var removed = Set<Int>()
        var replacements: [Int: WorkoutRow] = [:]

        for indices in buckets.values {
            let ordered = indices.sorted { lhs, rhs in
                if input[lhs].startTs != input[rhs].startTs { return input[lhs].startTs < input[rhs].startTs }
                if input[lhs].endTs != input[rhs].endTs { return input[lhs].endTs < input[rhs].endTs }
                return lhs < rhs
            }

            var active: [Int] = []
            for index in ordered {
                let row = input[index]
                active.removeAll { (replacements[$0] ?? input[$0]).endTs <= row.startTs }
                let matches = active.filter { overlapsInTime(replacements[$0] ?? input[$0], row) }
                guard let oldAnchor = matches.min() else {
                    active.append(index)
                    continue
                }

                let existing = replacements[oldAnchor] ?? input[oldAnchor]
                let winner = preferred(existing, row)
                onMerge?(winner, winner == existing ? row : existing)
                let anchor = min(oldAnchor, index)
                let loserSlot = max(oldAnchor, index)
                replacements[anchor] = winner
                removed.insert(loserSlot)
                if anchor != oldAnchor {
                    replacements.removeValue(forKey: oldAnchor)
                    if let position = active.firstIndex(of: oldAnchor) { active[position] = anchor }
                }
            }
        }
        return input.indices.compactMap { index in
            removed.contains(index) ? nil : (replacements[index] ?? input[index])
        }
    }

    static func sourceLabel(_ row: WorkoutRow) -> String {
        switch classify(row.source) {
        case .whoop:        return "strap"
        case .apple:        return "apple"
        case .detected:     return "detected"
        case .manual:       return "manual"
        case .lifting:      return "lifting"
        case .activityFile: return "activityFile"
        }
    }

    static func dedupCrossSourceTrace(_ rows: [WorkoutRow]) -> (kept: [WorkoutRow], trace: [String]) {
        var lines: [String] = []

        let reals = rows.filter { classify($0.source) != .detected }
        var input: [WorkoutRow] = []
        input.reserveCapacity(rows.count)
        for row in rows {
            if classify(row.source) == .detected,
               let hit = reals.first(where: { detectedShadowsReal(row, $0) }) {
                let durMin = max(0, (row.endTs - row.startTs) / 60)
                lines.append(WorkoutsTrace.detectedBoutLine(
                    verdict: "droppedShadow", durMin: durMin, avgBpm: row.avgHr ?? 0,
                    overlapSource: sourceLabel(hit)))
                continue
            }
            input.append(row)
        }

        let record: (WorkoutRow, WorkoutRow) -> Void = { winner, loser in
            lines.append(WorkoutsTrace.dedupLine(
                sportKey: traceSportKey(winner.sport),
                keptSource: sourceLabel(winner), droppedSource: sourceLabel(loser),
                keptRichness: richness(winner), droppedRichness: richness(loser)))
        }

        let kept = collapseCrossSport(collapseCrossSource(input, onMerge: record), onMerge: record)
        return (kept, lines)
    }

    static func preservingCaptured(_ row: WorkoutRow, from old: WorkoutRow?) -> WorkoutRow {
        guard let old else { return row }
        return WorkoutRow(startTs: row.startTs, endTs: row.endTs, sport: row.sport,
                          source: row.source, durationS: row.durationS,
                          energyKcal: row.energyKcal, avgHr: row.avgHr,
                          maxHr: old.maxHr, strain: old.strain, distanceM: row.distanceM,
                          zonesJSON: old.zonesJSON, notes: old.notes, steps: old.steps)
    }

    static let maxManualSpanSeconds = 24 * 60 * 60

    static let minManualSpanSeconds = 60

    static func endForDuration(start: Date, durationMin: Int) -> Date {
        Date(timeIntervalSince1970: start.timeIntervalSince1970 + TimeInterval(durationMin * 60))
    }

    static func spanDurationMin(start: Date, end: Date) -> Int {

        Int(((end.timeIntervalSince1970 - start.timeIntervalSince1970) / 60).rounded())
    }

    static func endAfterStartMove(oldStart: Date, oldEnd: Date, newStart: Date) -> Date {
        Date(timeIntervalSince1970: newStart.timeIntervalSince1970
             + (oldEnd.timeIntervalSince1970 - oldStart.timeIntervalSince1970))
    }

    static func buildManualRowFromSpan(start: Date, end: Date, sport: String,
                                       avgHr: Int?, energyKcal: Double?, distanceM: Double? = nil,
                                       now: Date = Date()) -> WorkoutRow? {
        let trimmed = sport.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, start <= now else { return nil }
        let s = Int(start.timeIntervalSince1970)
        let e = Int(end.timeIntervalSince1970)
        guard s > 0, e > s else { return nil }
        let spanSeconds = e - s
        guard spanSeconds >= minManualSpanSeconds else { return nil }
        guard spanSeconds <= maxManualSpanSeconds else { return nil }
        guard e <= Int(now.timeIntervalSince1970) else { return nil }
        if let hr = avgHr, !(25...250).contains(hr) { return nil }
        if let k = energyKcal, k < 0 || k > 20_000 { return nil }

        if let d = distanceM, d < 0 || d > 1_000_000 { return nil }
        return WorkoutRow(startTs: s, endTs: e, sport: trimmed, source: "manual",
                          durationS: Double(spanSeconds), energyKcal: energyKcal,
                          avgHr: avgHr, maxHr: nil, strain: nil, distanceM: distanceM,
                          zonesJSON: nil, notes: nil, steps: nil)
    }

    static func buildManualRow(start: Date, durationMin: Int, sport: String,
                               avgHr: Int?, energyKcal: Double?, distanceM: Double? = nil,
                               now: Date = Date()) -> WorkoutRow? {
        guard durationMin > 0, durationMin <= 24 * 60 else { return nil }
        let s = Int(start.timeIntervalSince1970)
        guard s > 0 else { return nil }

        let durationSeconds = durationMin * 60
        guard durationSeconds <= Int.max - s else { return nil }
        return buildManualRowFromSpan(
            start: start,
            end: Date(timeIntervalSince1970: TimeInterval(s + durationSeconds)),
            sport: sport, avgHr: avgHr, energyKcal: energyKcal, distanceM: distanceM, now: now)
    }
}

