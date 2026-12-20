import Foundation
import Combine
import Security
import WhoopStore
import StrandAnalytics
import StrandImport
import StrandDesign

extension AICoachEngine {

    func recentSummariesDigest(limit: Int = 5) -> String {
        Self.summariesDigest(conversations, activeID: activeConversationID, limit: limit)
    }

    static func summariesDigest(_ conversations: [CoachConversation], activeID: UUID?, limit: Int = 5) -> String {
        let recent = conversations
            .filter { $0.id != activeID && $0.isUnsaved != true && !($0.summary ?? "").isEmpty }
            .prefix(limit)
        guard !recent.isEmpty else { return "" }
        var lines = ["SUMMARIES OF THE USER'S RECENT PAST CONVERSATIONS (for continuity):"]
        for c in recent {
            let date = c.updatedAt.formatted(date: .abbreviated, time: .omitted)
            lines.append("• [\(date)] \(c.summary ?? "")")
        }
        return lines.joined(separator: "\n")
    }

    func recentThreadsIndex(limit: Int = 5) -> String {
        Self.threadsIndex(conversations, activeID: activeConversationID, limit: limit)
    }

    static func threadsIndex(_ conversations: [CoachConversation],
                             activeID: UUID?,
                             limit: Int = 5,
                             now: Date = Date()) -> String {
        let recent = conversations
            .filter { $0.id != activeID && !$0.messages.isEmpty }
            .prefix(limit)
        guard !recent.isEmpty else { return "" }
        var lines = ["THE USER'S RECENT THREADS WITH YOU (titles only — use search_past_conversations "
                     + "to read one):"]
        for c in recent {
            lines.append("• \(relativeStamp(c.updatedAt, now: now)) — "
                         + (c.title.isEmpty ? "Untitled" : c.title))
        }
        return lines.joined(separator: "\n")
    }

    func searchPastConversations(query: String = "",
                                 sinceDays: Int? = nil,
                                 onDaysAgo: Int? = nil,
                                 limit: Int = 3) -> String {
        Self.recallText(conversations, activeID: activeConversationID, query: query,
                        sinceDays: sinceDays, onDaysAgo: onDaysAgo, limit: limit)
    }

    static func recallText(_ conversations: [CoachConversation],
                           activeID: UUID?,
                           query: String = "",
                           sinceDays: Int? = nil,
                           onDaysAgo: Int? = nil,
                           limit: Int = 3,
                           now: Date = Date()) -> String {
        let qTokens = CoachMemory.tokens(query)
        let hasTimeFilter = sinceDays != nil || onDaysAgo != nil
        let candidates = conversations.filter { $0.id != activeID }

        func messagesInWindow(_ convo: CoachConversation) -> [ChatMessage] {
            guard hasTimeFilter else { return convo.messages }
            return convo.messages.filter { msg in
                let age = daysAgo(msg.date, now: now)
                if let exact = onDaysAgo { return age == exact }
                if let since = sinceDays { return age <= since && age >= 0 }
                return true
            }
        }

        var hits: [(convo: CoachConversation, window: [ChatMessage], score: Int)] = []
        for convo in candidates {
            let window = messagesInWindow(convo)
            if hasTimeFilter && window.isEmpty { continue }
            let hay = ([convo.title, convo.summary ?? ""] + window.map(\.text)).joined(separator: " ")
            let score = qTokens.isEmpty ? 0 : CoachMemory.tokens(hay).intersection(qTokens).count

            if !hasTimeFilter && score == 0 { continue }
            hits.append((convo, window, score))
        }

        guard !hits.isEmpty else {
            return noRecallMatch(query: query, sinceDays: sinceDays, onDaysAgo: onDaysAgo)
        }

        if qTokens.isEmpty {
            hits.sort { $0.convo.updatedAt > $1.convo.updatedAt }
        } else {
            hits.sort { $0.score > $1.score }
        }

        var lines = ["Relevant past conversations:"]
        for hit in hits.prefix(limit) {
            let title = hit.convo.title.isEmpty ? "Untitled" : hit.convo.title
            lines.append("• [\(title), \(relativeStamp(hit.convo.updatedAt, now: now))]")
            let asked = hit.window.filter { $0.role == .user && !$0.text.isEmpty }
            for msg in asked.prefix(recallUserTurnsPerThread) {
                lines.append("    the user asked: \"\(trimmed(msg.text, to: 160))\"")
            }
            if asked.isEmpty {

                lines.append("    (no questions from the user in this thread — coach-initiated)")
            }
            if let summary = hit.convo.summary, !summary.isEmpty {
                lines.append("    summary: \(trimmed(summary, to: 240))")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static let recallUserTurnsPerThread = 3

    private static func noRecallMatch(query: String, sinceDays: Int?, onDaysAgo: Int?) -> String {
        if let exact = onDaysAgo {
            let when = exact == 0 ? "today" : (exact == 1 ? "yesterday" : "\(exact) days ago")
            return "No conversations from \(when)."
        }
        if let since = sinceDays { return "No conversations in the last \(since) days." }
        if query.isEmpty { return "No past conversations stored yet." }
        return "No past conversations match \"\(query)\"."
    }

    private static func relativeStamp(_ date: Date, now: Date = Date()) -> String {
        let age = daysAgo(date, now: now)
        let withTime = date.formatted(date: .abbreviated, time: .shortened)
        switch age {
        case 0: return "today (\(withTime))"
        case 1: return "yesterday (\(withTime))"
        default: return date.formatted(date: .abbreviated, time: .omitted)
        }
    }

    private static func trimmed(_ text: String, to limit: Int) -> String {
        let oneLine = text.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return oneLine.count > limit ? String(oneLine.prefix(limit)) + "…" : oneLine
    }

    func model(for role: CoachModelRole) -> String {
        func firstNonEmpty(_ values: String...) -> String {
            values.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? ""
        }
        switch role {
        case .chat:
            return firstNonEmpty(model, provider.defaultModel)
        case .summary:
            return firstNonEmpty(memoryModel, provider.cheapModel, model, provider.defaultModel)
        case .deepAnalysis:

            return firstNonEmpty(deepModel, model, provider.defaultModel)
        }
    }

    func fetchedModelsForWatch() async -> [String]? {
        guard let key = resolvedKey else { return nil }
        return try? await provider.client.fetchModels(key: key, session: session)
    }

    func cheapComplete(system: String, user: String, role: CoachModelRole = .summary) async -> String? {

        if case .summary = role { return nil }
        return await sendCheap(system: system, user: user, role: role)
    }

    func sendCheap(system: String, user: String, role: CoachModelRole = .summary) async -> String? {
        guard let key = resolvedKey else { return nil }
        do {
            return try await provider.client.send(
                key: key, model: model(for: role), systemPrompt: system,
                messages: [(role: .user, content: user)], session: session
            )
        } catch { return nil }
    }

    func applySummary(conversationID id: UUID, summary: String, summarizedCount: Int, title: String? = nil) {
        guard let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        if !summary.isEmpty { conversations[idx].summary = summary }
        if let title, !title.isEmpty, !conversations[idx].titleByUser { conversations[idx].title = title }
        conversations[idx].summarizedCount = summarizedCount
    }
}
