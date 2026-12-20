import Foundation

enum CoachHistoryBudget {

    static let minMessages = 10

    static let conservativeTokens = 1_200

    static let spaciousTokens = 12_000

    static func estimateTokens(_ text: String) -> Int {
        (text.count + 3) / 4
    }

    static func tokens(provider: AIProvider, model: String) -> Int {
        switch provider {
        case .anthropic, .openAI, .gemini:
            return spaciousTokens
        case .openRouter, .custom:
            return isKnownLargeWindow(model) ? spaciousTokens : conservativeTokens
        case .appleOnDevice:
            return conservativeTokens
        }
    }

    static func isKnownLargeWindow(_ model: String) -> Bool {
        let id = model.lowercased()
        return ["claude", "gpt-4o", "gpt-4.1", "gpt-5", "gpt-6", "gemini", "mistral-large", "deepseek",
                "qwen2.5", "qwen3", "command-r"].contains { id.contains($0) }
    }
}
