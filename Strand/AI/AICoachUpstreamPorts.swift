import Foundation
import StrandAnalytics

extension AICoachEngine {

    var suggestions: [String] {

        if !followUps.isEmpty { return followUps }
        return CoachSuggestions.suggestions(for: repo.days.last, recent: repo.days)
    }

    static let followUpSuggestions: [String] = [
        "Tell me more about that",
        "What should I do next?",
        "How does today compare to this week?",
        "Give me a specific action plan",
    ]

    func estimatedTokens(forDraft draft: String) -> Int? {
        guard isConfigured else { return nil }
        let systemPromptTokens = systemPrompt(toolsActive: false).count / 4

        let contextTokens = dataConsent ? 750 : 50

        let windowed = Self.windowedMessages(
            messages,
            budgetTokens: CoachHistoryBudget.tokens(provider: provider, model: model))
        let historyTokens = windowed.reduce(0) { $0 + $1.text.count / 4 }
        return systemPromptTokens + contextTokens + historyTokens + draft.count / 4
    }

    nonisolated static func localEpochDay(_ date: Date = Date(), calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: date)
        let epoch = Date(timeIntervalSince1970: 0)
        return calendar.dateComponents([.day], from: epoch, to: start).day ?? 0
    }

    nonisolated static func isStaleConversation(lastEpochDay: Int?, todayEpochDay: Int) -> Bool {
        guard let lastEpochDay else { return false }
        return todayEpochDay > lastEpochDay
    }

    func retireConversationIfFromAnEarlierDay() {
        guard let active = activeConversation,
              let last = active.messages.last else { return }
        let lastDay = Self.localEpochDay(last.date)
        guard Self.isStaleConversation(lastEpochDay: lastDay,
                                       todayEpochDay: Self.localEpochDay()) else { return }
        newConversation()
    }

    func openTodaysChatIfNewDay(defaults: UserDefaults = .standard) {
        guard !sending else { return }
        let today = Self.localEpochDay()
        guard defaults.object(forKey: Self.dailyChatDayKey) as? Int != today else { return }
        defaults.set(today, forKey: Self.dailyChatDayKey)
        retireConversationIfFromAnEarlierDay()
    }

    private static let dailyChatDayKey = "coach.dailyChat.lastDay"

    func loadPersistedMessagesIfNeeded() async {
        retireConversationIfFromAnEarlierDay()
    }

    func clearConversation() {
        newConversation()
    }

    static func modelsRefreshedKey(_ provider: AIProvider) -> String {
        "ai.modelsRefreshed.\(provider.rawValue)"
    }

    static let modelRefreshInterval: TimeInterval = 7 * 24 * 60 * 60

    static func isCatalogueStale(last: TimeInterval, now: TimeInterval) -> Bool {
        now - last >= modelRefreshInterval
    }

    func refreshModelsIfStale() async {
        guard provider != .custom, hasKey else { return }
        let last = UserDefaults.standard.double(forKey: Self.modelsRefreshedKey(provider))
        guard Self.isCatalogueStale(last: last, now: Date().timeIntervalSince1970) else { return }
        await refreshModels()
        UserDefaults.standard.set(Date().timeIntervalSince1970,
                                  forKey: Self.modelsRefreshedKey(provider))
    }

    static let briefHeading = "Today's brief"

    func appendGeneratedBrief(_ text: String) {
        appendMessage(ChatMessage(role: .assistant, text: "\(Self.briefHeading)\n\n" + text))
    }

    func surfaceScheduledBrief(_ text: String) {
        guard messages.isEmpty else { return }
        appendMessage(ChatMessage(role: .assistant, text: "\(Self.briefHeading)\n\n" + text))
    }
}
