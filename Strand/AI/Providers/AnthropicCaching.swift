import Foundation

extension AnthropicClient {

    static func cacheableSystem(_ systemPrompt: String) -> [[String: Any]] {
        [["type": "text", "text": systemPrompt, "cache_control": ["type": "ephemeral"]]]
    }

    static func parseUsage(_ usage: [String: Any]) -> CoachUsageLog.Round {
        CoachUsageLog.Round(
            inputTokens: usage["input_tokens"] as? Int ?? 0,
            cacheReadTokens: usage["cache_read_input_tokens"] as? Int ?? 0,
            cacheWriteTokens: usage["cache_creation_input_tokens"] as? Int ?? 0,
            outputTokens: usage["output_tokens"] as? Int ?? 0
        )
    }

    static func recordUsage(_ round: CoachUsageLog.Round) async {
        await MainActor.run { CoachUsageLog.shared.record(round) }
    }

    static func beginUsageTurn() async {
        await MainActor.run { CoachUsageLog.shared.beginTurn() }
    }
}
