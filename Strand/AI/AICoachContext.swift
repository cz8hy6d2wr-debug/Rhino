import Foundation
import Combine
import Security
import WhoopStore
import StrandAnalytics
import StrandImport
import StrandDesign

extension AICoachEngine {

    func buildFullContext() async -> String {
        await buildSveaGrantedContext(SveaDataGrants.load()).text
    }

    struct PreparedNonToolContext {
        let text: String
        let categories: [ChatMessage.LocalContextCategory]
    }

    func buildNonToolContext(for _: String) async -> PreparedNonToolContext {
        await buildSveaGrantedContext(SveaDataGrants.load())
    }

    func questionSnapshot() async -> String {
        let granted = SveaDataGrants.load().allowed.subtracting([.journal, .tender, .labs])
        guard dataConsent, !granted.isEmpty else { return "" }
        let shared = SveaDataGrants(allowed: granted)
        var blocks = ["SNAPSHOT: what this phone holds about them now. Answer from it when it has what you need."]
        blocks.append(await buildSveaGrantedContext(shared).text)
        if shared.allows(.vitals) { blocks.append(readinessBlock()) }
        let charts = SveaDataGrant.allCases.filter(shared.allows).flatMap { chartsDigest[$0] ?? [] }
        if !charts.isEmpty {
            blocks.append("EVERY CHART IN THE APP (latest; usual range and average over 30 days; 90-day average; "
                + "7-day average against the 30 days):\n" + charts.joined(separator: "\n"))
        }
        let profile = await profileBlock(grants: SveaDataGrants.load())
        if !profile.isEmpty { blocks.append(profile) }
        let advice = adviceCheckBlock(grants: SveaDataGrants.load())
        if !advice.isEmpty { blocks.append(advice) }

        let patterns = PersonalInsightsStore.allowed(
            await repo.personalInsights(), grants: Set(SveaDataGrants.load().allowed.map(\.rawValue)))
        if !patterns.isEmpty {
            blocks.append("THEIR PERSONAL PATTERNS (computed on this phone from their own days, strongest first; "
                + "use one when it explains the question, give its day counts, never call it a cause):\n"
                + patterns.prefix(5).map { "• " + $0.sentence() }.joined(separator: "\n"))
        }
        let notes = SveaPageNotes.shared.notes.values
            .filter { shared.allows($0.page == "sleep" ? .sleep : .vitals) }
            .sorted { $0.page < $1.page }
            .map { "\($0.page.capitalized), \($0.writtenAt.formatted(date: .omitted, time: .shortened)): \($0.title). \($0.text)" }
        if !notes.isEmpty {
            blocks.append("YOUR NOTES ON THEIR PAGES (they may have read these; stay consistent with them):\n"
                + notes.joined(separator: "\n"))
        }
        return blocks.joined(separator: "\n\n")
    }

    private func buildSveaGrantedContext(_ grants: SveaDataGrants) async -> PreparedNonToolContext {
        guard dataConsent else {
            return PreparedNonToolContext(text: noConsentNote, categories: [])
        }
        guard !grants.allowed.isEmpty else {
            return PreparedNonToolContext(
                text: "NOTE: The user has not shared any health-data category. Do not infer personal metrics.",
                categories: []
            )
        }

        var blocks = [clockLine()]
        var categories: [ChatMessage.LocalContextCategory] = []
        if grants.allows(.sleep) {
            blocks.append(await sleepDetailTool(nights: 14, includeVitals: false))
            categories.append(.biometricSnapshot)
        }
        if grants.allows(.effort) {
            blocks.append(await recentWorkoutsBlock())
            categories.append(.recentWorkouts)
        }
        if grants.allows(.vitals) {
            blocks.append(sveaVitalsBlock())
            if let stress = await stressIndexLine() { blocks.append(stress) }
            categories.append(.biometricSnapshot)
        }
        if grants.allows(.journal) {
            blocks.append(await myLogsTool(kind: "journal", days: 14))
            categories.append(.personalPatterns)
        }
        if grants.allows(.tender) {
            blocks.append(await myLogsTool(kind: "journal", days: 14, onlySensitive: true))
            categories.append(.personalPatterns)
        }
        if grants.allows(.ages) {
            blocks.append(await sveaAgesBlock())

            let plan = SveaAgesPlan.block()
            if !plan.isEmpty { blocks.append(plan) }
            categories.append(.longTermHistory)
        }
        if grants.allows(.labs) {
            blocks.append(await myLogsTool(kind: "lab", days: 90))
            categories.append(.personalPatterns)
        }

        if grants.allows(.vitals), let confidence = await chargeConfidenceBlock() {
            blocks.append(confidence)
        }
        return PreparedNonToolContext(text: blocks.joined(separator: "\n\n"),
                                      categories: Array(Set(categories)))
    }

    private func sveaVitalsBlock() -> String {
        let recent = Array(repo.days.suffix(14))
        guard !recent.isEmpty else { return "VITALS: no recorded data yet." }
        var lines = ["VITALS (last 14 recorded days; no sleep, workout, journal, age or lab data):"]
        if let latest = recent.last {
            let hrv = latest.avgHrv.map { "\(Int($0.rounded())) ms" } ?? "—"
            let rhr = latest.restingHr.map(String.init) ?? "—"
            let spo2 = latest.spo2Pct.map { String(format: "%.0f%%", $0) } ?? "—"
            let respiration = latest.respRateBpm.map { String(format: "%.1f/min", $0) } ?? "—"
            let temperature = latest.skinTempDevC.map { String(format: "%+.1f°C", $0) } ?? "—"
            lines.append("Latest (\(latest.day)): HRV \(hrv), resting pulse \(rhr) bpm, "
                         + "SpO2 \(spo2), respiration \(respiration), "
                         + "skin-temperature deviation \(temperature).")
        }
        lines.append("14-day averages: HRV \(avgInt(recent.compactMap { $0.avgHrv })) ms, "
                     + "resting pulse \(avgInt(recent.compactMap { $0.restingHr.map(Double.init) })) bpm, "
                     + "SpO2 \(avgInt(recent.compactMap { $0.spo2Pct }))%, "
                     + "respiration \(avgOne(recent.compactMap { $0.respRateBpm }))/min, "
                     + "skin-temperature deviation \(avgOne(recent.compactMap { $0.skinTempDevC }))°C.")
        return lines.joined(separator: "\n")
    }

    func sveaAgesBlock() async -> String {
        async let body = repo.exploreSeries(key: "body_age", source: Repository.whoopSource, days: 365)
        async let fitness = repo.exploreSeries(key: "fitness_age", source: Repository.whoopSource, days: 365)
        async let vitality = repo.exploreSeries(key: "vitality", source: Repository.whoopSource, days: 365)
        let (bodyRows, fitnessRows, vitalityRows) = await (body, fitness, vitality)
        let latestBody = bodyRows.last
        let latestFitness = fitnessRows.last
        let latestVitality = vitalityRows.last
        var parts: [String] = []
        if let value = latestBody?.value { parts.append(String(format: "body age %.1f years", value)) }
        if let value = latestFitness?.value { parts.append(String(format: "fitness age %.1f years", value)) }
        if let value = latestVitality?.value { parts.append(String(format: "vitality %.0f/100", value)) }
        return parts.isEmpty
            ? "AGES: no body-age or fitness-age estimate is available yet."
            : "AGES (latest local estimates; not diagnoses): " + parts.joined(separator: ", ") + "."
    }

    func readinessBlock() -> String {
        let readiness = ReadinessEngine.evaluate(days: repo.days, today: Repository.logicalDayKey(Date()))
        var lines = ["READINESS (\(readiness.level.rawValue)): \(readiness.headline)", readiness.summary]
        if let acwr = readiness.acwr {
            lines.append(String(format: "Acute:chronic workload ratio: %.2f", acwr))
        }
        if let monotony = readiness.monotony {
            lines.append(String(format: "Training monotony: %.2f", monotony))
        }
        if !readiness.signals.isEmpty {
            lines.append("Signals:")
            for s in readiness.signals { lines.append("  \(s.label): \(s.detail)") }
        }
        if let illness = illnessSignalProvider?(), illness.level != .quiet {
            lines.append("")
            lines.append("HEALTH SIGNAL: \(illness.copy)")
            lines.append("SAFETY: do not suggest increasing training load or intensity while this signal "
                         + "is present; favor rest, recovery, and seeing a professional if warranted.")
        }

        if UserDefaults.standard.bool(forKey: AppModel.cycleAwarenessKey) {
            let (nights, baselineUsable) = Self.cyclePhaseNights(days: repo.days)
            let phase = CyclePhaseEngine.classify(nights, baselineUsable: baselineUsable)
            if phase.phase != .learning, phase.phase != .unknown {
                lines.append("")
                lines.append("Cycle phase (\(phase.confidence.rawValue) confidence): \(phase.note)")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func cyclePhaseNights(days: [DailyMetric]) -> (nights: [CyclePhaseEngine.Night], baselineUsable: Bool) {
        guard let tempCfg = Baselines.metricCfg["skin_temp"],
              let rhrCfg = Baselines.metricCfg["resting_hr"],
              let hrvCfg = Baselines.metricCfg["hrv"] else { return ([], false) }
        let sorted = days.sorted { $0.day < $1.day }
        let skinState = Baselines.foldHistory(sorted.map { $0.skinTempDevC }, cfg: tempCfg)
        let rhrState = Baselines.foldHistory(sorted.map { $0.restingHr.map(Double.init) }, cfg: rhrCfg)
        let hrvState = Baselines.foldHistory(sorted.map { $0.avgHrv }, cfg: hrvCfg)
        let nights: [CyclePhaseEngine.Night] = sorted.map { d in
            let tempZ = d.skinTempDevC.map {
                skinState.usable ? Baselines.deviation($0, state: skinState).z : $0 / 0.3
            }
            let rhrZ = rhrState.usable ? d.restingHr.map { Baselines.deviation(Double($0), state: rhrState).z } : nil
            let hrvZ = hrvState.usable ? d.avgHrv.map { Baselines.deviation($0, state: hrvState).z } : nil
            return CyclePhaseEngine.Night(day: d.day, tempZ: tempZ, rhrZ: rhrZ, hrvZ: hrvZ)
        }
        return (nights, skinState.usable)
    }

    static func restQualityTerm(_ daily: DailyMetric) -> Double? {
        AnalyticsEngine.Rest.shownComposite(daily: daily).map { $0 / 100.0 } ?? daily.efficiency
    }

    static func chargeBreakdownRow(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        let today = days.last { $0.day == todayKey }
        if let today, today.recovery != nil { return today }
        return days.last { $0.recovery != nil } ?? today ?? days.last
    }

    func chargeDriversBlock() -> String {
        let days = repo.days
        let todayKey = Repository.logicalDayKey(Date())
        guard let today = Self.chargeBreakdownRow(days: days, todayKey: todayKey),
              let hrv = today.avgHrv, let rhr = today.restingHr else {
            return "Not enough data yet to break down today's Charge."
        }
        let hrvBase = Baselines.foldHistory(days.map(\.avgHrv), cfg: Baselines.hrvCfg)
        guard hrvBase.usable else { return "Still calibrating the HRV baseline — no Charge breakdown yet." }
        let rhrBase = Baselines.foldHistory(days.map { $0.restingHr.map(Double.init) },
                                            cfg: Baselines.restingHRCfg)
        let respBase = Baselines.foldHistory(days.map(\.respRateBpm), cfg: Baselines.respCfg)
        let drivers = RecoveryScorer.chargeDrivers(
            hrv: hrv, rhr: Double(rhr), resp: today.respRateBpm,
            hrvBaseline: hrvBase,
            rhrBaseline: rhrBase.usable ? rhrBase : nil,
            respBaseline: respBase.usable ? respBase : nil,
            sleepPerf: Self.restQualityTerm(today), skinTempDev: today.skinTempDevC)
        guard !drivers.isEmpty else { return "No Charge breakdown available yet." }
        var lines = ["WHY TODAY'S CHARGE IS WHAT IT IS (signed points, biggest mover first):"]
        for d in drivers {
            let sign = d.deltaPoints >= 0 ? "+" : ""
            let vsBaseline = d.baselineText.isEmpty ? "" : " vs \(d.baselineText)"
            lines.append("  \(d.label): \(sign)\(d.deltaPoints) pts — \(d.valueText)\(vsBaseline) — \(d.verdict)")
        }
        return lines.joined(separator: "\n")
    }

    func lastNightSettledness() async -> SleepWindowSettledness.Verdict {
        guard let night = repo.sleeps.max(by: { $0.endTs < $1.endTs }) else { return .settled }
        return SleepWindowSettledness.verdict(
            sessionEndTs: night.endTs,
            lastHrSampleTs: await repo.latestHRSampleTs(),
            nowTs: Int(Date().timeIntervalSince1970),
            habitualWakeSec: await repo.habitualWakeSec(),
            offsetSec: TimeZone.current.secondsFromGMT())
    }

    func chargeConfidenceBlock() async -> String? {
        let parts = [chargeConfidenceLine(), Self.wakeTimeCaveat(await lastNightSettledness())]
            .compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    static let briefDeadlineSeconds = 3 * 60 * 60

    func unconfirmedWakeNeedingReview(now: Date = Date()) async -> Int? {
        guard let night = repo.sleeps.max(by: { $0.endTs < $1.endTs }) else { return nil }
        guard !CoachBriefStamp.wakeConfirmed(today: Repository.logicalDayKey(now)) else { return nil }
        let nowTs = Int(now.timeIntervalSince1970)
        guard nowTs - night.endTs < Self.briefDeadlineSeconds else { return nil }
        let verdict = SleepWindowSettledness.verdict(
            sessionEndTs: night.endTs,
            lastHrSampleTs: await repo.latestHRSampleTs(),
            nowTs: nowTs,
            habitualWakeSec: await repo.habitualWakeSec(),
            offsetSec: TimeZone.current.secondsFromGMT())
        return verdict == .awaitingSync ? night.endTs : nil
    }

    nonisolated static func wakeTimeCaveat(_ verdict: SleepWindowSettledness.Verdict) -> String? {
        switch verdict {
        case .settled:
            return nil
        case .awaitingSync:
            return "CAUTION: last night's sleep window ends exactly where the synced data ends, so the "
                + "strap has probably not finished offloading and the recorded wake time is too early. "
                + "Today's Charge is computed on that truncated night. Say so before drawing conclusions "
                + "from it, and suggest syncing the strap."
        case .wakeLooksEarly:
            return "CAUTION: last night's recorded wake time looks earlier than this user's own pattern, "
                + "or their heart rate kept recording long after it. Today's Charge may be computed on a "
                + "short night. Mention the doubt and invite them to correct the wake time on the Sleep "
                + "screen before treating the number as settled."
        }
    }

    func chargeConfidenceLine() -> String? {
        let days = repo.days
        let todayKey = Repository.logicalDayKey(Date())
        guard let today = days.last(where: { $0.day == todayKey }) ?? days.last else { return nil }
        let hrvBase = Baselines.foldHistory(days.map(\.avgHrv), cfg: Baselines.hrvCfg)
        let confidence = ScoreConfidence.charge(recovery: today.recovery, hrvBaseline: hrvBase)
        var line = "Charge confidence today: \(confidence.rawValue)"
        if confidence == .calibrating {
            line += " (not a real score yet — the HRV baseline is still building; do not state progress, "
                  + "trends or comparisons off this number)"
        }
        return line
    }

    private func goalsBlock(profile: ProfileStore) -> String? {
        let store = CoachGoalStore.shared
        let recencyCutoff = Date().addingTimeInterval(-14 * 24 * 3600)
        let recentlyClosed = store.goals.filter { g in
            (g.status == .achieved || g.status == .abandoned)
                && (g.history.last?.date ?? .distantPast) >= recencyCutoff
        }
        let blocks = (store.activeGoals + recentlyClosed).compactMap { goalBlock(for: $0, profile: profile) }
        let pendingSetups = CoachGoalSetupProposalStore.shared.pending
        guard !blocks.isEmpty || !pendingSetups.isEmpty else { return nil }

        var result = blocks.joined(separator: "\n\n")
        if !pendingSetups.isEmpty {
            result += (result.isEmpty ? "" : "\n\n")
                + "PENDING GOAL/ROUTINE DRAFTS: \(pendingSetups.count). Do not create a duplicate; "
                + "remind the user that the newest draft is waiting for review."
        }
        if store.activeGoals.count > 1 {
            result += "\n\nThe user has \(store.activeGoals.count) active goals above — weigh and "
                    + "prioritise across ALL of them in your recommendations (e.g. don't suggest a hard "
                    + "run day that conflicts with a strength day both goals need); do not address only "
                    + "one and ignore the rest."
        }
        return result
    }

    private func goalBlock(for goal: CoachGoal, profile: ProfileStore) -> String? {
        let title = goal.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        switch goal.status {
        case .achieved:
            return "Goal: \"\(title)\" — ACHIEVED (the user marked it done). Congratulate them when it "
                 + "fits naturally, and ask what's next before proposing any new target yourself."
        case .abandoned:
            return "The user's previous goal \"\(title)\" was set aside by them. Do not nag about it or "
                 + "treat it as a failure; whether and when to set a new goal is their call."
        case .paused:
            return "Goal [id \(goal.id.uuidString)]: \"\(title)\" is PAUSED by the user. Do not push "
                 + "progression or treat protected weeks as misses; existing calendar commitments may still need their decision."
        case .archived:
            return nil
        case .active:
            break
        }

        var parts = ["Goal [id \(goal.id.uuidString)]: \(title)"]
        if goal.kind.isQuantified, let target = goal.target {
            var quantified = String(format: "target %g %@", target, goal.kind.unit)
            if let baseline = goal.baseline {
                quantified += String(format: " (from %g %@)", baseline, goal.kind.unit)
            }
            parts.append(quantified)
        }
        if let weeks = goal.weeksRemaining() {
            if weeks < 0 {
                parts.append("target date has PASSED")
            } else {
                parts.append(String(format: "%.0f weeks remaining", weeks.rounded()))
            }
        }
        if let phase = goal.phase() { parts.append("phase: \(phase)") }
        var lines = [parts.joined(separator: " — ")]
        if let tracking = GoalTrackingStore.shared.snapshot(for: goal.id) {
            lines.append("DETERMINISTIC GOAL STATUS: \(tracking.health.label); "
                         + "this week plan \(tracking.currentWeek.planCompleted)/\(tracking.currentWeek.planPlanned), "
                         + "daily actions \(tracking.currentWeek.actionCompleted)/\(tracking.currentWeek.actionPlanned); "
                         + "current flexible series \(tracking.currentStreak), best \(tracking.bestStreak).")
            lines.append("Reason: \(tracking.reason) Next action: \(tracking.nextAction)")
            lines.append("Treat these as computed facts. Do not calculate a different streak or risk label yourself.")
        }
        let linkedActions = GoalActionStore.shared.actions.filter { $0.isActive && $0.goalIds.contains(goal.id) }
        if !linkedActions.isEmpty {
            let today = Dictionary(uniqueKeysWithValues: GoalTrackingStore.shared.todayActions.map {
                ($0.action.id, $0.isCompleted)
            })
            lines.append("CONFIRMED DAILY ACTIONS (execution evidence, never outcome proof): "
                         + linkedActions.map { action in
                            "\(action.title) [id \(action.id.uuidString), today: \(today[action.id] == true ? "done" : "open")]"
                         }.joined(separator: "; "))
        }
        let contributions = GoalContributionStore.shared.contributions
            .filter { $0.goalIds.contains(goal.id) }
            .sorted { $0.workout.startTs > $1.workout.startTs }
            .prefix(5)
        if !contributions.isEmpty {
            lines.append("CONFIRMED SUPPORTING ACTIVITIES (not outcome proof): "
                         + contributions.map { $0.workout.sport }.joined(separator: ", "))
        }

        let gate = GoalSafetyGate.assess(goal: goal, bodyWeightKg: profile.weightKg)
        if let warning = gate.warning {
            lines.append("GOAL PACE (\(gate.verdict.rawValue)): \(warning)")
        }
        if let ack = goal.acknowledgedRisk {
            let when = ack.date.formatted(date: .abbreviated, time: .omitted)
            lines.append("The user acknowledged this pace on \(when): \"\(ack.reason)\". Respect that "
                         + "decision — coach them through it rather than relitigating it, and keep "
                         + "flagging recovery signals honestly.")
        }
        if goal.kind == .weight {
            lines.append("NOTE: Noop holds no nutrition data. Plan TRAINING around this goal and say "
                         + "plainly that diet is outside what you can see.")
        }

        if !goal.motivationTags.isEmpty {
            let tags = goal.motivationTags.map(\.label).joined(separator: ", ")
            lines.append("What they're after: \(tags). Frame progress and suggestions around these.")
        }
        if goal.shareMotivation {
            let motivation = goal.motivation.trimmingCharacters(in: .whitespacesAndNewlines)
            if !motivation.isEmpty { lines.append("Why it matters to them: \(motivation)") }
        }
        return lines.joined(separator: "\n")
    }

    func currentReadiness() -> ReadinessEngine.Readiness {
        ReadinessEngine.evaluate(days: repo.days, today: Repository.logicalDayKey(Date()))
    }

    func latestLoggedWeightKg() async -> Double? {
        let rows = await repo.series(key: "weight", source: "apple-health", days: 365)
        return rows.sorted(by: { $0.day < $1.day }).last?.value
    }

    func meanTrustedCharge(lastDays days: Int, endingDaysAgo offset: Int = 0) -> Double? {
        let sorted = repo.days.sorted { $0.day < $1.day }
        guard !sorted.isEmpty else { return nil }
        let endIndex = sorted.count - offset
        guard endIndex > 0 else { return nil }
        let window = sorted[max(0, endIndex - days)..<endIndex]
        guard !window.isEmpty else { return nil }
        let hrvBase = Baselines.foldHistory(sorted.map(\.avgHrv), cfg: Baselines.hrvCfg)
        let trusted = window.compactMap { row -> Double? in
            guard let r = row.recovery,
                  ScoreConfidence.charge(recovery: r, hrvBaseline: hrvBase) != .calibrating else { return nil }
            return r
        }
        guard !trusted.isEmpty else { return nil }
        return trusted.reduce(0, +) / Double(trusted.count)
    }

    func planInputs() async -> PlanConsequence.Inputs {
        let days = repo.days
        var inputs = PlanConsequence.Inputs()
        inputs.recoveryByDay = Dictionary(days.compactMap { d in d.recovery.map { (d.day, $0) } },
                                          uniquingKeysWith: { _, last in last })
        inputs.recentCharge = days.compactMap { $0.recovery }
        inputs.recentEffort = days.compactMap { $0.strain }

        let sleeps = days.suffix(RecoveryForecaster.baselineWindow).compactMap { $0.totalSleepMin }
        if !sleeps.isEmpty {
            inputs.typicalSleepHours = (sleeps.reduce(0, +) / Double(sleeps.count)) / 60
            inputs.sleepNights = sleeps.count
        }

        let rows = await repo.workoutRows(days: 365)
        var bySport: [String: Set<String>] = [:]
        for w in rows {
            bySport[w.sport, default: []].insert(dateString(w.startTs))
        }
        inputs.activityDaysBySport = bySport
        return inputs
    }

    func planAdherenceBlock(days: Int = 7) async -> String {
        let store = CoachPlanStore.shared
        let cal = Calendar.current
        let from = cal.date(byAdding: .day, value: -max(1, days), to: Date()) ?? Date()
        let fromKey = Repository.localDayKey(from)
        let relevant = store.proposals
            .filter { $0.day >= fromKey && $0.status.isDecided }
            .sorted { $0.day > $1.day }
        guard !relevant.isEmpty else {
            return "PLAN: nothing has been proposed or agreed in the last \(days) days."
        }

        let hrvBase = Baselines.foldHistory(repo.days.map(\.avgHrv), cfg: Baselines.hrvCfg)
        let byDay = Dictionary(repo.days.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
        let unresolved = Set(store.reconciliationResolutions.map(\.proposalId))

        var lines = ["PLAN vs WHAT HAPPENED (last \(days) days):"]
        for p in relevant.prefix(14) {
            var line = "  \(p.day): \(p.summary()) — \(p.status.rawValue)"
            if let reason = p.skipReason { line += " (\(reason.label))" }
            if unresolved.contains(p.id) {
                line += " — awaiting the user's confirmation; this is NOT a miss"
            }
            if let actual = p.completionEvidence {
                line += " — matched actual: \(actual.sport)"
                if let duration = actual.durationS {
                    line += " \(Int((duration / 60).rounded())) min"
                }
                if let strain = actual.strain { line += String(format: ", effort %.1f", strain) }
                line += " (\(actual.method.rawValue))"
            }

            if let row = byDay[p.day] {
                let confidence = ScoreConfidence.charge(recovery: row.recovery, hrvBaseline: hrvBase)
                if confidence == .calibrating {
                    line += " — that day's data is still calibrating, so don't read progress into it"
                } else if let effort = row.strain {
                    line += String(format: " — actual effort %.1f", effort)
                }
            }
            lines.append(line)
        }

        if store.declineStreak >= CoachPlanStore.declineStreakFloor {
            lines.append("NOTE: the user has declined \(store.declineStreak) suggestions in a row. Don't "
                         + "just keep making them easier — ask what's actually getting in the way "
                         + "(time, motivation, the sessions themselves), and keep offering real work "
                         + "once you know.")
        }
        if let caution = store.recentCautionSkip() {
            lines.append("CAUTION: a recent session was skipped due to \(caution.skipReason?.label ?? "pain/illness"). "
                         + "Do not propose an escalation; check in on it first.")
        }
        return lines.joined(separator: "\n")
    }

    func planContextBlock(store: CoachPlanStore = .shared) -> String? {
        let today = Repository.localDayKey(Date())
        var lines: [String] = []
        let pending = store.pending.filter { $0.day >= today }
        if !pending.isEmpty {
            lines.append("AWAITING THE USER'S DECISION (you proposed these; they haven't answered):")
            for p in pending.prefix(5) { lines.append("  \(p.day): \(p.summary())") }
        }
        let committed = store.commitments(fromDay: today)
        if !committed.isEmpty {
            lines.append("THE USER HAS COMMITTED TO (do NOT propose any of these again — comment on them, "
                         + "adjust them if asked, but they're already on the table):")
            for p in committed.prefix(7) {
                var line = "  \(p.day): \(p.summary())"

                switch p.source {
                case .userCreated: line += " — the user's own session"
                case .userSwapped: line += p.swappedFrom.map { " (swapped from \($0))" } ?? ""
                case .coachProposed: line += p.swappedFrom.map { " (swapped from \($0))" } ?? ""
                }
                if let from = p.rescheduledFrom { line += " (moved from \(from))" }
                lines.append(line)
            }
        }
        if let pattern = Self.skipPatternLine(store.proposals) { lines.append(pattern) }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func skipPatternLine(_ proposals: [PlanProposal], minimum: Int = 3) -> String? {
        let skipped = proposals.filter { $0.status == .skipped }
        var counts: [PlanProposal.SkipReason: Int] = [:]
        for p in skipped {

            guard let reason = p.skipReason, !reason.triggersCaution else { continue }
            counts[reason, default: 0] += 1
        }
        guard let (reason, count) = counts.max(by: { $0.value < $1.value }), count >= minimum else {
            return nil
        }
        return "PATTERN: the user's last \(count) skipped sessions were \"\(reason.label)\". State this "
            + "plainly if you propose something similar, and ask what would actually fit — do not "
            + "quietly stop suggesting that kind of session."
    }

    func proposePlanTool(day: String?, sport: String, intent: String,
                         targetEffort: Double?, rationale: String, time: String?,
                         zone: Int? = nil, durationMin: Int? = nil,
                         goalId: String? = nil, goalIds: [String]? = nil) async -> String {
        let trimmedSport = sport.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSport.isEmpty else { return "Nothing proposed: name the activity." }
        guard let parsedIntent = PlanProposal.Intent(rawValue: intent.lowercased()) else {
            return "Nothing proposed: intent must be one of rest, easy, moderate, hard, mobility."
        }
        let requestedDay = (day ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let dayKey = requestedDay.isEmpty ? Repository.localDayKey(Date()) : requestedDay

        var when: Date?
        if let time, !time.isEmpty {
            let df = DateFormatter()

            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy-MM-dd HH:mm"
            df.timeZone = .current
            when = df.date(from: "\(dayKey) \(time)")
        }

        let adaptation = CoachRecommendationAdaptation.advice(
            sport: trimmedSport,
            intent: parsedIntent,
            day: dayKey,
            proposedTime: when,
            history: CoachPlanStore.shared.proposals
        )
        if let reason = adaptation.blockReason {
            return "Not proposed because of the user's local feedback: \(reason)"
        }
        if when == nil { when = adaptation.preferredTime }

        let activeGoals = CoachGoalStore.shared.activeGoals
        let rawGoalIds = (goalIds ?? []) + (goalId.map { [$0] } ?? [])
        var requestedGoals: [UUID] = []
        for raw in rawGoalIds where !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = UUID(uuidString: raw), activeGoals.contains(where: { $0.id == parsed }) else {
                return "Nothing proposed: goal_ids must name active goals using exact ids from the goal context."
            }
            if !requestedGoals.contains(parsed) { requestedGoals.append(parsed) }
        }
        if requestedGoals.isEmpty, activeGoals.count == 1 {
            requestedGoals = [activeGoals[0].id]
        }

        let cleanZone = zone.flatMap { (1...5).contains($0) ? $0 : nil }
        let cleanDuration = durationMin.flatMap { $0 > 0 ? min($0, 600) : nil }
        var effort = targetEffort.map { max(0, min($0, 100)) }
        var correction: String?
        if let cleanZone, let cleanDuration,
           let range = EffortFeasibility.sessionEffortRange(
               zone: cleanZone, minutes: Double(cleanDuration),
               zoneSet: ProfileStore().hrZoneSet, restingHR: await recentRestingHR()) {
            let computed = (range.typical * 10).rounded() / 10
            if let given = effort, range.distanceFromTypical(given) <= EffortFeasibility.targetTolerance {

            } else {
                if let given = effort {
                    correction = String(format: "Your target of %.0f was replaced with %.0f: ", given, computed)
                        + EffortFeasibility.sentence(zone: cleanZone, minutes: Double(cleanDuration), range: range)
                        + " State \(Int(computed.rounded())), not \(Int(given.rounded()))."
                } else {
                    correction = EffortFeasibility.sentence(zone: cleanZone,
                                                            minutes: Double(cleanDuration), range: range)
                }
                effort = computed
            }
        }

        let proposal = PlanProposal(day: dayKey, time: when, sport: trimmedSport,
                                    intent: parsedIntent,
                                    targetEffort: effort,
                                    zone: cleanZone, durationMin: cleanDuration,
                                    rationale: rationale,
                                    goalIds: requestedGoals)
        guard CoachPlanStore.shared.propose(proposal) else {

            return "Not proposed: the user already has \(trimmedSport) committed for \(dayKey). "
                + "Acknowledge their existing plan rather than suggesting it again as if it were new."
        }
        CoachNotifier.postPlanProposal(proposal)
        let adapted = adaptation.evidenceNote.map { " Local adaptation: \($0)" } ?? ""
        let effortNote = correction.map { " \($0)" } ?? ""
        return "Proposed (NOT scheduled): \(proposal.summary()) on \(dayKey).\(adapted)\(effortNote) "
            + "It's waiting for the user to accept, change or decline it in the app — tell them it's "
            + "there for their yes, and don't refer to it as booked."
    }

    func recentRestingHR() async -> Double {
        let recent = repo.days.suffix(14).compactMap { $0.restingHr }.sorted()
        guard !recent.isEmpty else { return StrainScorer.defaultRestingHR }
        return Double(recent[recent.count / 2])
    }

    func sessionOutlookTool(sport: String, swapFrom: String?,
                            plannedEffort: Double?, plannedSleepHours: Double?) async -> String {
        let trimmed = sport.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Name the activity to size up." }
        let inputs = await planInputs()
        if let from = swapFrom?.trimmingCharacters(in: .whitespacesAndNewlines), !from.isEmpty {
            return PlanConsequence.compare(from: from, fromEffort: plannedEffort,
                                           to: trimmed, toEffort: plannedEffort,
                                           plannedSleepHours: plannedSleepHours,
                                           inputs: inputs).sentence()
        }
        return PlanConsequence.outlook(sport: trimmed, plannedEffort: plannedEffort,
                                       plannedSleepHours: plannedSleepHours,
                                       inputs: inputs).sentence()
    }

    func simulateDayTool(effort: Double?, sleepHours: Double?) async -> String {
        guard let sleepHours else { return "Tell me how many hours you plan to sleep and I'll project it." }
        let inputs = await planInputs()
        return PlanConsequence.simulate(todayEffort: effort.map { max(0, min($0, 100)) },
                                        plannedSleepHours: max(0, sleepHours),
                                        inputs: inputs)
            ?? "There isn't enough recent Charge history to project tomorrow honestly yet."
    }

    private func estimatedVO2max(days: [DailyMetric], profile: ProfileStore) -> Double? {
        let gate7 = Array(days.suffix(7))
        let rhrs = gate7.compactMap { $0.restingHr }.map(Double.init)
        guard !rhrs.isEmpty, profile.age > 0, profile.waistCm > 0 else { return nil }
        let strains = gate7.compactMap { $0.strain }.filter { $0 >= 30 }
        let meanStrain = strains.isEmpty ? 0 : strains.reduce(0, +) / Double(strains.count)
        let sorted = rhrs.sorted()
        let medianRHR = sorted.count % 2 == 1
            ? sorted[sorted.count / 2]
            : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
        return FitnessAgeEngine.compute(
            age: Double(profile.age), sex: profile.sex, restingHR: medianRHR,
            paIndex: FitnessAgeEngine.physicalActivityIndexFromStrain(
                activeDaysPerWeek: strains.count, meanActiveStrain: meanStrain),
            waistCm: profile.waistCm)?.vo2max
    }

    func goalEvidence() async -> GoalFeasibility.Evidence {
        let days = repo.days
        let profile = ProfileStore()
        var evidence = GoalFeasibility.Evidence()

        evidence.vo2max = estimatedVO2max(days: days, profile: profile)

        let rows = await repo.workoutRows(days: 30)
        let runDistances = rows
            .filter { $0.sport.lowercased().contains("run") }
            .compactMap { $0.distanceM }
            .map { $0 / 1000 }
        if let longest = runDistances.max(), longest > 0 { evidence.longestRecentRunKm = longest }
        if !rows.isEmpty { evidence.sessionsPerWeek = Double(rows.count) / (30.0 / 7.0) }

        let sleeps = days.suffix(14).compactMap { $0.totalSleepMin }
        if !sleeps.isEmpty {
            evidence.meanSleepHours = (sleeps.reduce(0, +) / Double(sleeps.count)) / 60
        }
        return evidence
    }

    func clockLine() -> String {
        let now = Date()
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEEE, yyyy-MM-dd"
        let hour = Calendar.current.component(.hour, from: now)
        let partOfDay: String
        switch hour {
        case 0..<5: partOfDay = "late night"
        case 5..<12: partOfDay = "morning"
        case 12..<17: partOfDay = "afternoon"
        case 17..<21: partOfDay = "evening"
        default: partOfDay = "night"
        }
        let line = "Right now: \(df.string(from: now)), \(partOfDay)."

        let appDay = NoopCycleDay.day(for: now)
        guard appDay != Repository.localDayKey(now), let start = NoopCycleDay.date(appDay) else { return line }
        return line + " The user has not slept yet, so in the app it is still \(df.string(from: start)): "
            + "\"today\" means that day, and logs go there unless the user names another day."
    }

    func daysAgo(_ ts: Int) -> Int {
        Self.daysAgo(Date(timeIntervalSince1970: TimeInterval(ts)))
    }

    static func daysAgo(_ date: Date, now: Date = Date()) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day],
                                  from: cal.startOfDay(for: date),
                                  to: cal.startOfDay(for: now)).day ?? 0
    }

    func stressIndexLine() async -> String? {

        let from = Int(NoopCycleDay.dayStart(for: Date()).timeIntervalSince1970)
        let to = Int(Date().timeIntervalSince1970)
        let rr = await repo.rrIntervals(from: from, to: to, limit: Int.max)
        guard let si = StressIndex.stressIndex(rr: rr) else { return nil }
        var line = Self.stressIndexSummary(si: si)

        let hr = await repo.hrSamples(from: from, to: to, limit: Int.max)
        let tz = TimeZone.current.secondsFromGMT(for: Date())
        let daytime = DaytimeStress.analyze(hr: hr, rr: rr, tzOffsetSeconds: tz)
        if let daytimeLine = Self.daytimeStressLine(daytime) { line += "\n" + daytimeLine }
        return line
    }

    static func stressIndexSummary(si: Double) -> String {
        "Stress (SI): \(Int(si.rounded())) (Baevsky Stress Index over today's R-R; higher means more sympathetic / under load; an autonomic-balance proxy, not a clinical figure)."
    }

    nonisolated static func daytimeStressLine(_ result: DaytimeStress.Result) -> String? {
        let scored = result.scored
        guard !scored.isEmpty else { return nil }
        let points = scored.map { String(format: "%02d:00 %.1f", $0.hour, $0.level ?? 0) }
            .joined(separator: ", ")
        var line = "Daytime stress (hourly, 0-3 proxy): \(points)"
        if let peak = result.peak {
            line += String(format: "; peak %02d:00 (%.1f)", peak.hour, peak.level ?? 0)
        }
        if result.sustainedHigh {
            line += "; sustained HIGH for the last \(result.sustainedRun) scored hours"
        }
        return line
    }

    func onDeviceSignalsBlock(limit: Int = 4, includeLabBook: Bool = true,
                              includeSensitiveLogs: Bool = false) async -> String {
        var lines: [String] = []

        let entries = (await repo.journalEntries()).filter {
            includeSensitiveLogs || !CoachSensitiveJournalPolicy.isSensitive(label: $0.question)
        }
        var byBehaviour: [String: Set<String>] = [:]
        for e in entries where e.answeredYes { byBehaviour[e.question, default: []].insert(e.day) }
        let recoveryByDay = Dictionary(
            repo.days.compactMap { d in d.recovery.map { (d.day, $0) } },
            uniquingKeysWith: { _, last in last })
        if !byBehaviour.isEmpty {
            let windows = CoachJournalPatternAnalyzer.analyze(entries: entries,
                                                               outcomeByDay: recoveryByDay,
                                                               outcomeName: "Charge")
            if !windows.isEmpty {
                lines.append("STRONGEST PERSONAL PATTERNS BY WINDOW:")
                for evidence in windows.prefix(max(1, min(4, limit))) {
                    lines.append("  • " + evidence.sentence)
                }
            }
        }

        let hrvByDay = Dictionary(
            repo.days.compactMap { d in d.avgHrv.map { (d.day, $0) } },
            uniquingKeysWith: { _, last in last })
        var doseRowsByBehavior: [DosedBehavior: [(day: String, value: Double)]] = [:]
        for behavior in DosedBehavior.allCases {
            let key = InsightsHubViewModel.doseKey(for: behavior)
            doseRowsByBehavior[behavior] = await repo.series(key: key, source: InsightsHubViewModel.doseSource)
        }
        let doseLines = Self.doseResponseLines(byBehaviour: byBehaviour, doseRowsByBehavior: doseRowsByBehavior,
                                               recoveryByDay: recoveryByDay, hrvByDay: hrvByDay)
        if !doseLines.isEmpty {
            lines.append("")
            lines.append("PERSONAL DOSE-RESPONSE (shrunk toward a documented prior until there's enough "
                         + "of the user's own data):")
            lines.append(contentsOf: doseLines)
        }

        if includeLabBook, let store = await repo.storeHandle() {
            var markerSummaries: [String] = []
            for category in LabMarkerCategory.allCases {
                let rows = (try? await store.labMarkers(category: category.rawValue)) ?? []
                let byKey = Dictionary(grouping: rows, by: { $0.markerKey })
                for (key, kRows) in byKey {
                    guard let latest = kRows.sorted(by: { $0.takenAt < $1.takenAt }).last else { continue }
                    let name = MarkerCatalog.definition(for: key)?.displayName ?? key
                    let value = latest.value.map { "\(LabBookFormat.value($0, key: key)) \(latest.unit)" } ?? latest.valueText ?? "—"
                    markerSummaries.append("\(name) \(value)")
                }
            }
            if !markerSummaries.isEmpty {
                lines.append("")
                lines.append("LAB BOOK (the user's own logged health numbers — not medical advice; do not interpret as clinical findings):")
                lines.append("  " + markerSummaries.prefix(8).joined(separator: ", "))
            }
        }

        return lines.joined(separator: "\n")
    }

    static func doseResponseLines(byBehaviour: [String: Set<String>],
                                  doseRowsByBehavior: [DosedBehavior: [(day: String, value: Double)]],
                                  recoveryByDay: [String: Double], hrvByDay: [String: Double]) -> [String] {
        var doseLines: [String] = []
        for behavior in DosedBehavior.allCases {
            var doses: [String: Int] = [:]
            for (question, days) in byBehaviour where InsightsHubViewModel.matches(behavior, question: question) {
                for day in days { doses[day] = max(doses[day] ?? 0, 1) }
            }
            for row in (doseRowsByBehavior[behavior] ?? []) { doses[row.day] = Int(row.value.rounded()) }
            guard !doses.isEmpty else { continue }
            let outcomeByDay = DoseResponsePriors.defaultOutcome(for: behavior) == "HRV" ? hrvByDay : recoveryByDay
            guard let response = DoseResponseEngine.estimate(
                behavior: behavior, doseByDay: doses, outcomeByDay: outcomeByDay) else { continue }
            doseLines.append("  • \(behavior.rawValue.capitalized): " + response.sentence())
        }
        return doseLines
    }

    func buildContext(includeGoals: Bool = true) -> String {
        let days = repo.days
        var lines: [String] = [clockLine(), "", "USER BIOMETRIC SUMMARY (the user's own wearable data):"]

        let profile = ProfileStore()
        var profileParts = ["age \(profile.age)", profile.sex,
                            "\(Int(profile.weightKg.rounded())) kg",
                            "\(Int(profile.heightCm.rounded())) cm",
                            "HRmax \(profile.hrMax) bpm"]
        lines.append("Profile: " + profileParts.joined(separator: ", "))

        if includeGoals, let goalsBlock = goalsBlock(profile: profile) { lines.append(goalsBlock) }

        guard !days.isEmpty else {

            lines.append("No wearable data is available yet. Acknowledge this and give general, "
                         + "encouraging guidance while inviting the user to sync their device so future "
                         + "advice can reference real numbers.")
            return lines.joined(separator: "\n")
        }

        let recent = Array(days.suffix(14)).reversed()
        lines.append("")
        lines.append("Recent days (newest first) — charge(0-100), effort(0-100), rest/sleep(h), HRV(ms), RHR(bpm):")
        for d in recent {
            lines.append("  " + dayLine(d))
        }

        let last30 = Array(days.suffix(30))

        let energySources = repo.energySources
        let body = UserProfile(weightKg: profile.weightKg, heightCm: profile.heightCm, age: Double(profile.age),
                               sex: profile.sex, stepTicksPerStep: profile.stepTicksPerStep)
        lines.append("")
        lines.append("30-day averages:")
        lines.append("  charge: \(avgInt(last30.compactMap { $0.recovery }))"
                     + ", effort: \(avgOne(last30.compactMap { $0.strain }))"
                     + ", sleep: \(avgSleepHours(last30))h"
                     + ", HRV: \(avgInt(last30.compactMap { $0.avgHrv })) ms"
                     + ", RHR: \(avgInt(last30.compactMap { $0.restingHr.map(Double.init) })) bpm")

        lines.append("  SpO2: \(avgInt(last30.compactMap { $0.spo2Pct }))%"
                     + ", respiration: \(avgOne(last30.compactMap { $0.respRateBpm }))/min"
                     + ", skin-temp deviation: \(avgOne(last30.compactMap { $0.skinTempDevC }))°C"
                     + ", steps: \(avgInt(last30.compactMap { $0.steps.map(Double.init) }))/day"
                     + ", active energy: \(avgInt(last30.compactMap { DayEnergy.activeKcal($0, sources: energySources, profile: body) }))kcal/day"
                     + ", total burn: \(avgInt(last30.compactMap { DayEnergy.totalKcal($0, sources: energySources, profile: body) }))kcal/day")
        if let vo2max = estimatedVO2max(days: days, profile: profile) {
            lines.append(String(format: "Estimated VO2max: %.1f ml/kg/min", vo2max))
        }

        return lines.joined(separator: "\n")
    }

    private func buildCompactContext() -> String {
        let days = repo.days
        var lines: [String] = [clockLine(), "", "USER BIOMETRIC SNAPSHOT (derived local summary):"]
        let profile = ProfileStore()
        lines.append("Profile: age \(profile.age), \(profile.sex), \(Int(profile.weightKg.rounded())) kg, "
                     + "\(Int(profile.heightCm.rounded())) cm, HRmax \(profile.hrMax) bpm")
        guard !days.isEmpty else {
            lines.append("No wearable data is available yet. Do not invent a trend or a recovery score.")
            return lines.joined(separator: "\n")
        }
        if let latest = days.last {
            lines.append("Latest recorded day: " + dayLine(latest))
        }
        let last7 = Array(days.suffix(7))
        lines.append("7-day averages: charge \(avgInt(last7.compactMap { $0.recovery })), "
                     + "effort \(avgOne(last7.compactMap { $0.strain })), "
                     + "sleep \(avgSleepHours(last7))h, HRV \(avgInt(last7.compactMap { $0.avgHrv })) ms, "
                     + "RHR \(avgInt(last7.compactMap { $0.restingHr.map(Double.init) })) bpm.")
        return lines.joined(separator: "\n")
    }

    func recentWorkoutsBlock(limit: Int = 6, days: Int = 30) async -> String {
        let window = max(1, min(days, 3_650))
        let rows = await repo.workoutRows(days: window)
        guard !rows.isEmpty else { return "Workout history: none recorded in the last \(window) days." }
        var lines: [String] = []
        if let mostRecent = rows.first {
            let n = daysAgo(mostRecent.startTs)
            let ago = n <= 0 ? "today" : (n == 1 ? "1 day ago" : "\(n) days ago")
            lines.append("Last trained: \(ago) (\(mostRecent.sport)).")
        }
        let oldest = rows.last.map { dateString($0.startTs) } ?? "—"
        let newest = rows.first.map { dateString($0.startTs) } ?? "—"
        lines.append("WORKOUT HISTORY: \(rows.count) sessions, \(oldest) → \(newest), searched \(window) days.")

        var sportCountByName: [String: Int] = [:]
        for row in rows {
            sportCountByName[row.sport, default: 0] += 1
        }
        var sportCounts: [(name: String, count: Int)] = []
        for (name, count) in sportCountByName {
            sportCounts.append((name: name, count: count))
        }
        sportCounts.sort { left, right in
            if left.count == right.count { return left.name < right.name }
            return left.count > right.count
        }
        if !sportCounts.isEmpty {
            lines.append("Sports: " + sportCounts.prefix(12)
                .map { "\($0.name) \($0.count)" }
                .joined(separator: ", "))
        }
        var sourceCountByLabel: [String: Int] = [:]
        for row in rows {
            sourceCountByLabel[CoachLocalSourceLabel.label(row.source), default: 0] += 1
        }
        var sourceCounts: [(label: String, count: Int)] = []
        for (label, count) in sourceCountByLabel {
            sourceCounts.append((label: label, count: count))
        }
        sourceCounts.sort { left, right in left.label < right.label }
        if !sourceCounts.isEmpty {
            lines.append("Local sources: " + sourceCounts
                .map { "\($0.label) \($0.count)" }
                .joined(separator: ", "))
        }
        lines.append("Newest sessions:")
        for w in rows.prefix(limit) {
            var parts = ["  \(dateString(w.startTs)) \(w.sport)"]
            if let dur = w.durationS { parts.append("\(Int((dur / 60).rounded())) min") }
            if let s = w.strain { parts.append("effort \(String(format: "%.1f", s))") }
            if let hr = w.avgHr { parts.append("avg HR \(hr)") }
            if let kcal = w.energyKcal { parts.append("\(Int(kcal.rounded())) kcal") }
            if let dist = w.distanceM { parts.append("\(String(format: "%.1f", dist / 1000)) km") }
            lines.append(parts.joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }

    private func dayLine(_ d: DailyMetric) -> String {
        var parts: [String] = [d.day + ":"]
        parts.append("charge " + (d.recovery.map { "\(Int($0.rounded()))" } ?? "—"))
        parts.append("effort " + (d.strain.map { String(format: "%.1f", $0) } ?? "—"))
        parts.append("rest " + (d.totalSleepMin.map { String(format: "%.1fh", $0 / 60) } ?? "—"))
        parts.append("HRV " + (d.avgHrv.map { "\(Int($0.rounded()))ms" } ?? "—"))
        parts.append("RHR " + (d.restingHr.map { "\($0)bpm" } ?? "—"))
        return parts.joined(separator: ", ")
    }

    func avgOne(_ xs: [Double]) -> String {
        guard !xs.isEmpty else { return "—" }
        return String(format: "%.1f", xs.reduce(0, +) / Double(xs.count))
    }

    func avgInt(_ xs: [Double]) -> String {
        guard !xs.isEmpty else { return "—" }
        return "\(Int((xs.reduce(0, +) / Double(xs.count)).rounded()))"
    }

    private func avgSleepHours(_ days: [DailyMetric]) -> String {
        let mins = days.compactMap { $0.totalSleepMin }
        guard !mins.isEmpty else { return "—" }
        return String(format: "%.1f", (mins.reduce(0, +) / Double(mins.count)) / 60)
    }

    private func dateString(_ ts: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }
}

struct CoachScreenContext: Equatable {
    let label: String
    let text: String

    var block: String { "WHAT THE USER IS LOOKING AT (\(label)), as the screen shows it:\n\(text)" }
}
