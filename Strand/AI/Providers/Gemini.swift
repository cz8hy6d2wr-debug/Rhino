import Foundation
import StrandAnalytics

struct GeminiClient: AIProviderClient {

    func send(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        session: URLSession
    ) async throws -> String {
        let contents = GeminiClient.buildContents(from: messages)
        let body: [String: Any] = [
            "system_instruction": ["parts": [["text": systemPrompt]]],
            "contents": contents,

            "generationConfig": ["temperature": 0.6, "maxOutputTokens": 4096]
        ]

        guard let url = URL(string: "\(AIProvider.gemini.endpoint.absoluteString)/\(model):generateContent") else {
            throw AICoachError.network("invalid model id")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let json = try await performRequest(req, session: session)

        guard let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw emptyReplyError(json)
        }
        let text = parts.compactMap { $0["text"] as? String }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw emptyReplyError(json) }
        return text
    }

    static func buildContents(from messages: [(role: ChatMessage.Role, content: String)]) -> [[String: Any]] {
        var contents: [[String: Any]] = []
        for m in messages {
            contents.append([
                "role": m.role == .assistant ? "model" : "user",
                "parts": [["text": m.content]]
            ])
        }
        return contents
    }

    static func appendImage(_ base64: String, mimeType: String, to contents: inout [[String: Any]]) {
        guard let lastUserIdx = contents.lastIndex(where: { ($0["role"] as? String) == "user" }) else { return }
        var parts = contents[lastUserIdx]["parts"] as? [[String: Any]] ?? []
        parts.append(["inline_data": ["mime_type": mimeType, "data": base64]])
        contents[lastUserIdx]["parts"] = parts
    }

    func stream(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        session: URLSession,
        onDelta: (String) -> Void
    ) async throws {
        let contents = GeminiClient.buildContents(from: messages)

        let body: [String: Any] = [
            "system_instruction": ["parts": [["text": systemPrompt]]],
            "contents": contents,
            "generationConfig": ["temperature": 0.6, "maxOutputTokens": 4096]
        ]

        guard let url = URL(string: "\(AIProvider.gemini.endpoint.absoluteString)/\(model):streamGenerateContent?alt=sse") else {
            throw AICoachError.network("invalid model id")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        try await performStreamingRequest(req, session: session) { payload in
            if let delta = SseDeltas.geminiDelta(payload) {
                onDelta(delta)
            }
        }
    }

    func streamWithImage(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        inlineImage: String?,
        session: URLSession,
        onDelta: (String) -> Void
    ) async throws {
        var contents = GeminiClient.buildContents(from: messages)
        if let image = inlineImage {
            GeminiClient.appendImage(image, mimeType: "image/png", to: &contents)
        }

        let body: [String: Any] = [
            "system_instruction": ["parts": [["text": systemPrompt]]],
            "contents": contents,
            "generationConfig": ["temperature": 0.6, "maxOutputTokens": 4096]
        ]

        guard let url = URL(string: "\(AIProvider.gemini.endpoint.absoluteString)/\(model):streamGenerateContent?alt=sse") else {
            throw AICoachError.network("invalid model id")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        try await performStreamingRequest(req, session: session) { payload in
            if let delta = SseDeltas.geminiDelta(payload) {
                onDelta(delta)
            }
        }
    }

    func fetchModels(key: String, session: URLSession) async throws -> [String] {        var req = URLRequest(url: AIProvider.gemini.modelsEndpoint)
        req.httpMethod = "GET"
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")

        return parseModels(try await performRequest(req, session: session))
    }

    func parseModels(_ json: [String: Any]) -> [String] {
        guard let list = json["models"] as? [[String: Any]] else { return [] }
        return list.compactMap { row in
            guard let name = row["name"] as? String, !name.isEmpty else { return nil }
            let id = name.hasPrefix("models/") ? String(name.dropFirst("models/".count)) : name
            guard id.hasPrefix("gemini"),
                  !id.contains("embedding"), !id.contains("aqa") else { return nil }
            return id
        }
    }
}
