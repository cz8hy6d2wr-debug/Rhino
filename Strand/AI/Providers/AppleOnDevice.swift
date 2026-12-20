import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

struct AppleOnDeviceClient: AIProviderClient {
    private static let instructions = """
    You are a health coach reading one person's own data. Only state numbers that appear in the text you \
    are given, with their day. If a number is not there, say you do not have it. Never guess or diagnose. \
    Keep answers under 100 words.
    """

    private static let maxInput = 7_000

    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    func send(key: String, model: String, systemPrompt: String,
              messages: [(role: ChatMessage.Role, content: String)], session: URLSession) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), Self.isAvailable {
            let text = messages.suffix(3).map(\.content).joined(separator: "\n\n")
            let languageSession = LanguageModelSession(instructions: Self.instructions)
            return try await languageSession.respond(to: String(text.suffix(Self.maxInput))).content
        }
        #endif
        throw AICoachError.noKey
    }

    func fetchModels(key: String, session: URLSession) async throws -> [String] { [AIProvider.appleOnDevice.defaultModel] }
}
