import Foundation

struct OpenRouterKeyInfo: Equatable {

    let usageUSD: Double

    let limitUSD: Double?
    let isFreeTier: Bool
}

struct OpenRouterModel: Identifiable, Equatable {
    let id: String
    let name: String
    let contextLength: Int?

    let promptPricePerMillion: Double?
    let completionPricePerMillion: Double?

    let supportsTools: Bool
}

struct OpenRouterClient: AIProviderClient {

    func send(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        session: URLSession
    ) async throws -> String {
        var wire: [[String: Any]] = [["role": "system", "content": systemPrompt]]
        for m in messages { wire.append(["role": m.role.rawValue, "content": m.content]) }

        let body: [String: Any] = [
            "model": model,
            "messages": wire,
            "temperature": 0.6,
            "max_tokens": CoachOutputBudget.maxTokens,

            "provider": ["data_collection": "deny"]
        ]

        var req = URLRequest(url: AIProvider.openRouter.endpoint)
        req.httpMethod = "POST"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let json = try await performRequest(req, session: session)
        return try parseChatContent(json)
    }

    func parseChatContent(_ json: [String: Any]) throws -> String {
        guard let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw AICoachError.decode
        }
        if (first["finish_reason"] as? String)?.lowercased() == "length" {
            return content + "\n\n---\n*Reply cut off: that's the reply length rather than the "
                + "context window — ask a narrower question, or pick a model with a higher output limit.*"
        }
        return content
    }

    func fetchModels(key: String, session: URLSession) async throws -> [String] {
        try await fetchModelDetails(key: key, session: session).map { $0.id }
    }

    func fetchKeyInfo(key: String, session: URLSession) async throws -> OpenRouterKeyInfo {
        var req = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/auth/key")!)
        req.httpMethod = "GET"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let json = try await performRequest(req, session: session)
        return try Self.parseKeyInfo(json)
    }

    static func parseKeyInfo(_ json: [String: Any]) throws -> OpenRouterKeyInfo {
        guard let data = json["data"] as? [String: Any],
              let usage = data["usage"] as? Double else {
            throw AICoachError.decode
        }
        return OpenRouterKeyInfo(
            usageUSD: usage,
            limitUSD: data["limit"] as? Double,
            isFreeTier: data["is_free_tier"] as? Bool ?? false
        )
    }

    func fetchModelDetails(key: String, session: URLSession) async throws -> [OpenRouterModel] {
        var req = URLRequest(url: AIProvider.openRouter.modelsEndpoint)
        req.httpMethod = "GET"
        if !key.isEmpty { req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return parseModelDetails(try await performRequest(req, session: session))
    }

    func parseModelDetails(_ json: [String: Any]) -> [OpenRouterModel] {
        guard let list = json["data"] as? [[String: Any]] else { return [] }
        return list.compactMap { row in
            guard let id = row["id"] as? String, !id.isEmpty else { return nil }
            let name = row["name"] as? String ?? id
            let contextLength = row["context_length"] as? Int
            let pricing = row["pricing"] as? [String: Any]
            let promptPrice = (pricing?["prompt"] as? String).flatMap(Double.init).map { $0 * 1_000_000 }
            let completionPrice = (pricing?["completion"] as? String).flatMap(Double.init).map { $0 * 1_000_000 }
            let supportsTools = (row["supported_parameters"] as? [String])?.contains("tools") ?? false
            return OpenRouterModel(id: id, name: name, contextLength: contextLength,
                                   promptPricePerMillion: promptPrice,
                                   completionPricePerMillion: completionPrice,
                                   supportsTools: supportsTools)
        }
    }
}
