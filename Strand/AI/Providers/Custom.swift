import Foundation
import StrandAnalytics

struct CustomClient: AIProviderClient {

    func send(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        session: URLSession
    ) async throws -> String {
        try AIProvider.guardCustomBaseURL()
        var wire: [[String: Any]] = [["role": "system", "content": systemPrompt]]
        for m in messages { wire.append(["role": m.role.rawValue, "content": m.content]) }

        do {
            return try await chat(key: key, model: model, wire: wire, modernParams: false, session: session)
        } catch let AICoachError.server(code, detail) where code == 400 {
            let d = detail.lowercased()
            if d.contains("max_completion_tokens") || d.contains("max_tokens")
                || d.contains("temperature") || d.contains("unsupported") {
                return try await chat(key: key, model: model, wire: wire, modernParams: true, session: session)
            }
            throw AICoachError.server(code, detail)
        }
    }

    func stream(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        session: URLSession,
        onDelta: (String) -> Void
    ) async throws {
        try AIProvider.guardCustomBaseURL()
        var wire: [[String: Any]] = [["role": "system", "content": systemPrompt]]
        for m in messages { wire.append(["role": m.role.rawValue, "content": m.content]) }

        let body: [String: Any] = [
            "model": model,
            "messages": wire,
            "temperature": 0.6,
            "max_tokens": 4096,
            "stream": true
        ]

        var req = URLRequest(url: AIProvider.custom.endpoint)
        req.httpMethod = "POST"
        AIProvider.applyCustomAuthHeader(key, to: &req)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        try await performStreamingRequest(req, session: session) { payload in
            if let delta = SseDeltas.openAiDelta(payload) {
                onDelta(delta)
            }
        }
    }

    static func truncationNote(isLocalServer: Bool) -> String {
        let head = "\n\n---\n*Reply cut off: the model stopped at a length limit. "
        if isLocalServer {
            return head + "On a local server like Ollama (default context 2048 tokens), raise it - "
                + "create a Modelfile with `PARAMETER num_ctx 8192` and select that model, or set "
                + "`OLLAMA_CONTEXT_LENGTH=8192` and relaunch Ollama - then ask again.*"
        }
        return head + "That's usually the reply length rather than the context window: ask a narrower "
            + "question, or pick a model with a higher output limit.*"
    }

    static var isLocalCustomServer: Bool {
        guard let host = URLComponents(string: AIProvider.customBaseURL)?.host else { return false }
        return AIProvider.isPrivateLANOrLoopback(host)
    }

    func parseChatContent(_ json: [String: Any], isLocalServer: Bool = Self.isLocalCustomServer) throws -> String {
        guard let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = (message["content"] as? String)?
                  .trimmingCharacters(in: .whitespacesAndNewlines), !content.isEmpty else {
            throw emptyReplyError(json)
        }
        if (first["finish_reason"] as? String)?.lowercased() == "length" {
            return content + Self.truncationNote(isLocalServer: isLocalServer)
        }
        return content
    }

    func fetchModels(key: String, session: URLSession) async throws -> [String] {
        try AIProvider.guardCustomBaseURL()
        var req = URLRequest(url: AIProvider.custom.modelsEndpoint)
        req.httpMethod = "GET"
        AIProvider.applyCustomAuthHeader(key, to: &req)

        return parseModels(try await performRequest(req, session: session))
    }

    func parseModels(_ json: [String: Any]) -> [String] {
        if let list = json["data"] as? [[String: Any]] {
            return list.compactMap { row in
                guard let id = row["id"] as? String, !id.isEmpty else { return nil }
                return id
            }
        }
        guard let catalog = json["catalog"] as? [[String: Any]] else { return [] }
        var seen = Set<String>()
        return catalog.flatMap { row -> [String] in
            guard let models = row["models"] as? [String] else { return [] }
            return models.filter { !$0.isEmpty }
        }.filter { id in
            if seen.contains(id) { return false }
            seen.insert(id)
            return true
        }
    }

    private func chat(
        key: String,
        model: String,
        wire: [[String: Any]],
        modernParams: Bool,
        session: URLSession
    ) async throws -> String {
        var body: [String: Any] = ["model": model, "messages": wire]

        if modernParams {
            body["max_completion_tokens"] = 4096
        } else {
            body["temperature"] = 0.6
            body["max_tokens"] = 4096
        }

        var req = URLRequest(url: AIProvider.custom.endpoint)
        req.httpMethod = "POST"
        AIProvider.applyCustomAuthHeader(key, to: &req)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let json = try await performRequest(req, session: session)
        return try parseChatContent(json)
    }
}
