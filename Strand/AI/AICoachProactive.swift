import Foundation
import Combine
import Security
import WhoopStore
import StrandAnalytics
import StrandImport
import StrandDesign

extension AICoachEngine {

    static func proactiveNudgeInstruction(for signal: ProactiveSignal) -> String {
        switch signal.category {
        case .milestone:
            return """
            The user just hit a real milestone: \(signal.seed). Send ONE short, warm message — \
            congratulate them specifically on that in a sentence or two, then either ask one light \
            question or offer one small next step. Not over-the-top, no bullet lists, no lecture.
            """
        case .setback:
            return """
            The user has fallen behind: \(signal.seed). Send ONE short, kind message. A skip is \
            information, NEVER laziness — do not scold. Acknowledge it plainly, ask what's getting in the \
            way, and offer ONE concrete way to make the plan more realistic (smaller, less often, or a \
            different form). Keep it to a few sentences.
            """
        case .bodyConcern:
            return """
            The user's own biometrics show a real signal, unprompted: \(signal.seed). This is NOT a plan- \
            adherence issue — do not mention sessions, skips or the plan. Send ONE short, matter-of-fact \
            message: state the trend plainly, ask how they're feeling (illness, stress, poor sleep, and \
            hard training are all plausible causes and you cannot tell which from this alone), and suggest \
            easing off if it fits. No alarm, no diagnosis — you are not a doctor.
            """
        case .bodyPositive:
            return """
            The user's own biometrics show a real positive signal, unprompted: \(signal.seed). Send ONE \
            short, warm message noting it — this is not a plan milestone, so don't credit "sessions" or \
            "the plan," just the trend itself. Keep it light: a sentence or two, no bullet lists.
            """
        case .goalDeadline:
            return """
            A goal's target date is coming up, unprompted: \(signal.seed). Send ONE short message — name \
            the goal and how close the date is, then ask about the concrete next step (not "are you ready" \
            but something actionable, like what's planned before then). No success prediction, no \
            pressure, and do NOT imply the date is a hard deadline they must hit — it's their own target, \
            not a test.
            """
        }
    }

    static func weeklyReviewInstruction(toolsActive: Bool) -> String {
        guard toolsActive else {
            return """
            It's the weekly review. Using the range and adherence data above, in a short paragraph or \
            two: what went well, where I was consistent, where it slipped (skip reasons are information, \
            never laziness), and ONE thing to adjust next week. Keep it short — a coach's weekly word.
            """
        }
        return """
        It's the weekly review. Call get_range_report and get_plan_adherence to see the week. If a \
        Moderate or Hard session was completed, or a low-readiness day called for Zone 2, also call \
        get_zone_minutes — don't assume the prescribed intensity was hit just because the session is \
        marked done. Then, in a short paragraph or two: what went well, where I was consistent, where it \
        slipped (read any skip reasons as information, never laziness), and ONE thing to adjust next \
        week — grounded in the trend across the week, not one day. No long analysis — a coach's weekly \
        word, not a report.
        """
    }

    @discardableResult
    func runProactiveNudgeIfNeeded() async -> Bool {
        guard CoachFeaturePrefs.isEnabled, proactiveLevel != .off, isConfigured, dataConsent,
              !SveaDataGrants.load().allowed.isEmpty, !sending else { return false }
        let today = Repository.logicalDayKey(Date())
        guard UserDefaults.standard.string(forKey: Self.lastProactiveDayKey) != today else { return false }
        guard let signal = ProactiveCoach.detect(proposals: CoachPlanStore.shared.proposals,
                                                  goals: CoachGoalStore.shared.goals,
                                                  days: repo.days,
                                                  level: proactiveLevel) else { return false }

        if signal.category == .goalDeadline, let goalId = signal.goalId,
           let goal = CoachGoalStore.shared.goal(id: goalId) {
            let goalStampKey = CoachGoalNudgeStamps.deadlineKey(goalId: goalId, important: signal.important)
            guard !CoachGoalNudgeStamps.alreadyFired(goalStampKey, for: goal) else { return false }
        }

        CoachNotifier.postProactiveSignal(signal, level: proactiveLevel)
        let goodNews = signal.category == .milestone || signal.category == .bodyPositive
        let prefix = goodNews ? "Nice work" : "A quick nudge"
        let spoke = await runSeededTurnCancellable(
            instruction: Self.proactiveNudgeInstruction(for: signal),
            prefix: prefix, stampKey: Self.lastProactiveDayKey, origin: .nudge)

        if signal.category == .goalDeadline, let goalId = signal.goalId,
           let goal = CoachGoalStore.shared.goal(id: goalId),
           UserDefaults.standard.string(forKey: Self.lastProactiveDayKey) == today {
            CoachGoalNudgeStamps.stamp(CoachGoalNudgeStamps.deadlineKey(goalId: goalId,
                                                                        important: signal.important),
                                       for: goal)
        }
        return spoke
    }

    static func goalReviewInstruction(for goal: CoachGoal) -> String {
        """
        The user's goal "\(goal.title)" reached its target date and neither of you has closed it out. \
        Look back on it now, unprompted. Use the tools to check what actually happened over that period \
        rather than guessing. Say plainly whether it was reached, missed, or can't be judged from the \
        data — "can't be judged" is an honest answer and often the right one. Do NOT congratulate or \
        commiserate on a number you haven't verified. Close by asking what they want to do with it: \
        extend it, adjust the target, mark it done, or let it go. Keep it short.
        """
    }

    @discardableResult
    func runGoalReviewIfNeeded() async -> Bool {
        guard CoachFeaturePrefs.isEnabled, proactiveLevel != .off, isConfigured, dataConsent,
              !SveaDataGrants.load().allowed.isEmpty, !sending else { return false }
        guard let goal = ProactiveCoach.expiredGoalNeedingReview(CoachGoalStore.shared.goals) else {
            return false
        }
        let stampKey = CoachGoalNudgeStamps.reviewKey(goalId: goal.id)
        guard !CoachGoalNudgeStamps.alreadyFired(stampKey, for: goal),
              let stampValue = CoachGoalNudgeStamps.stampValue(for: goal) else { return false }

        return await runSeededTurnCancellable(
            instruction: Self.goalReviewInstruction(for: goal),
            prefix: String(localized: "Your goal"), stampKey: stampKey,
            stampValue: stampValue, origin: .nudge)
    }

    @discardableResult
    func runWeeklyReviewIfNeeded() async -> Bool {
        guard CoachFeaturePrefs.isEnabled, proactiveLevel == .normal, isConfigured, dataConsent,
              !SveaDataGrants.load().allowed.isEmpty, !sending else { return false }

        let today = Repository.logicalDayKey(Date())
        if let last = UserDefaults.standard.string(forKey: Self.lastWeeklyReviewDayKey) {
            guard let days = Self.dayKeyDistance(from: last, to: today) else {

                UserDefaults.standard.set(today, forKey: Self.lastWeeklyReviewDayKey)
                return false
            }
            if days < 7 { return false }
        }

        let recentCutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let recentKey = Repository.localDayKey(recentCutoff)
        guard CoachPlanStore.shared.proposals.contains(where: {
            $0.status.isDecided && $0.day >= recentKey
        }) else { return false }

        return await runSeededTurnCancellable(
            instruction: Self.weeklyReviewInstruction(toolsActive: toolCallingActive),
            prefix: String(localized: "Weekly review"),
            stampKey: Self.lastWeeklyReviewDayKey, origin: .weeklyReview)
    }

    static func dayKeyDistance(from: String, to: String) -> Int? {
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "yyyy-MM-dd"; df.timeZone = .current
        guard let a = df.date(from: from), let b = df.date(from: to) else { return nil }
        return Calendar.current.dateComponents([.day], from: a, to: b).day
    }

    @discardableResult
    private func runSeededTurnCancellable(instruction: String, prefix: String, stampKey: String,
                                          stampValue: String? = nil,
                                          origin: ChatMessage.Origin) async -> Bool {
        while let inFlight = sendTask {
            await inFlight.value

            if sendTask == inFlight { sendTask = nil }
        }
        guard !sending else { return false }

        lastAutoTurnSpoke = false
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            self.lastAutoTurnSpoke = await self.generateSeededTurn(
                instruction: instruction, prefix: prefix, stampKey: stampKey,
                stampValue: stampValue, origin: origin)
        }
        sendTask = task
        await task.value
        if sendTask == task { sendTask = nil }
        return lastAutoTurnSpoke
    }

    @discardableResult
    private func generateSeededTurn(instruction: String, prefix: String, stampKey: String,
                                    stampValue: String? = nil,
                                    origin: ChatMessage.Origin) async -> Bool {
        var spoke = false
        guard isConfigured, dataConsent, !SveaDataGrants.load().allowed.isEmpty, !sending else { return spoke }
        guard let key = resolvedKey else { return spoke }
        clearError()
        memoryWrites = []
        sending = true
        defer { sending = false }

        await ensureOpenRouterCapabilities()

        let context = toolCallingActive ? toolModeContext : await buildFullContext()
        let relevant = memoryContextAllowed ? CoachMemory.shared.relevantBlock(for: instruction, limit: 8) : ""
        let preamble = [context, relevant]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n\n")
        let trailer = preamble.isEmpty ? instruction : preamble + "\n\n---\n\n" + instruction
        let history = Self.wirePairs(from: windowedMessages(), context: "")
        let wire = Self.appendTrailingUserTurn(history, content: trailer)
        do {
            let reply = try await callProvider(key: key, messages: wire)
            let clean = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                appendMessage(ChatMessage(role: .assistant, text: prefix + "\n\n" + clean,
                                          toolsUsed: reply.toolsUsed, origin: origin,
                                          memoryWrites: takeMemoryWrites()))
                UserDefaults.standard.set(stampValue ?? Repository.logicalDayKey(Date()), forKey: stampKey)
                spoke = true
            }
        } catch let e as AICoachError {
            setError(e)
        } catch {
            if !Self.isCancellation(error) {
                setError(error)
            }
        }
        return spoke
    }

    nonisolated static func appendTrailingUserTurn(
        _ history: [(role: ChatMessage.Role, content: String)], content: String
    ) -> [(role: ChatMessage.Role, content: String)] {
        var wire = history
        if let last = wire.last, last.role == .user {
            wire[wire.count - 1] = (.user, last.content + "\n\n---\n\n" + content)
        } else {
            wire.append((.user, content))
        }
        return wire
    }
}
