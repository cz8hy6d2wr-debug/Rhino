import Foundation

protocol OpenAICompatibleToolClient: ToolCallingClient {
    var toolChatEndpoint: URL { get }
    func authorizeToolRequest(_ req: inout URLRequest, key: String)
}

extension OpenAIClient: OpenAICompatibleToolClient {
    var toolChatEndpoint: URL { AIProvider.openAI.endpoint }
    func authorizeToolRequest(_ req: inout URLRequest, key: String) {
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    }
}

extension OpenRouterClient: OpenAICompatibleToolClient {
    var toolChatEndpoint: URL { AIProvider.openRouter.endpoint }
    func authorizeToolRequest(_ req: inout URLRequest, key: String) {
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    }
}

extension OpenAICompatibleToolClient {

    static var maxToolRounds: Int { 5 }

    func sendWithTools(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        tools: [CoachTool],
        runTool: (String, [String: Any]) async -> String,
        session: URLSession
    ) async throws -> CoachToolReply {
        var wire: [[String: Any]] = [["role": "system", "content": systemPrompt]]
        for m in messages { wire.append(["role": m.role.rawValue, "content": m.content]) }
        let toolSpecs = tools.map { $0.openAIFunctionSpec }

        var modernParams = false

        var calledTools: [String] = []

        for _ in 0..<Self.maxToolRounds {
            let message = try await roundOrRetry(key: key, model: model, wire: wire, tools: toolSpecs,
                                                 modernParams: &modernParams, session: session)

            let calls = Self.toolCalls(in: message)
            if !calls.isEmpty {

                wire.append(message)
                for call in calls {
                    guard let parsed = Self.parseToolCall(call) else { continue }
                    let output = await runTool(parsed.name, parsed.input)
                    calledTools.append(parsed.name)
                    wire.append(["role": "tool", "tool_call_id": parsed.id, "content": output])
                }
                continue
            }
            return CoachToolReply(text: (message["content"] as? String) ?? "", toolsUsed: calledTools)
        }

        let closing = try await roundOrRetry(key: key, model: model, wire: Self.closingWire(from: wire),
                                             tools: [], modernParams: &modernParams, session: session)
        return CoachToolReply(text: (closing["content"] as? String) ?? "", toolsUsed: calledTools)
    }

    private func roundOrRetry(
        key: String, model: String, wire: [[String: Any]], tools: [[String: Any]],
        modernParams: inout Bool, session: URLSession
    ) async throws -> [String: Any] {
        do {
            return try await chatRound(key: key, model: model, wire: wire, tools: tools,
                                       modernParams: modernParams, session: session)
        } catch let AICoachError.server(code, detail) where code == 400 && !modernParams {
            let d = detail.lowercased()
            guard d.contains("max_completion_tokens") || d.contains("max_tokens")
                || d.contains("temperature") || d.contains("unsupported") else {
                throw AICoachError.server(code, detail)
            }
            modernParams = true
            return try await chatRound(key: key, model: model, wire: wire, tools: tools,
                                       modernParams: modernParams, session: session)
        }
    }

    private func chatRound(
        key: String, model: String, wire: [[String: Any]], tools: [[String: Any]],
        modernParams: Bool, session: URLSession
    ) async throws -> [String: Any] {
        var body: [String: Any] = ["model": model, "messages": wire]

        if self is OpenRouterClient { body["provider"] = ["data_collection": "deny"] }
        if !tools.isEmpty { body["tools"] = tools }
        if modernParams {
            body["max_completion_tokens"] = CoachOutputBudget.maxTokens
        } else {
            body["temperature"] = 0.6
            body["max_tokens"] = CoachOutputBudget.maxTokens
        }

        var req = URLRequest(url: toolChatEndpoint)
        req.httpMethod = "POST"
        authorizeToolRequest(&req, key: key)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let json = try await performRequest(req, session: session)
        guard let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw AICoachError.decode
        }
        return message
    }

    static func toolCalls(in message: [String: Any]) -> [[String: Any]] {
        (message["tool_calls"] as? [[String: Any]]) ?? []
    }

    static func parseToolCall(_ call: [String: Any]) -> (id: String, name: String, input: [String: Any])? {
        guard let id = call["id"] as? String,
              let fn = call["function"] as? [String: Any],
              let name = fn["name"] as? String else { return nil }
        let argsString = fn["arguments"] as? String ?? "{}"
        let input = (try? JSONSerialization.jsonObject(with: Data(argsString.utf8))) as? [String: Any] ?? [:]
        return (id, name, input)
    }

    static func closingWire(from wire: [[String: Any]]) -> [[String: Any]] {
        var out: [[String: Any]] = []
        var gathered: [String] = []
        for turn in wire {
            guard let role = turn["role"] as? String else { continue }
            if role == "tool" {
                if let c = turn["content"] as? String, !c.isEmpty { gathered.append(c) }
                continue
            }

            if let s = turn["content"] as? String, !s.isEmpty {
                out.append(["role": role, "content": s])
            }
        }
        var closing = "Answer now using the data gathered above. Do not request more tools."
        if !gathered.isEmpty {
            closing = "Data gathered by the tools so far:\n\n" + gathered.joined(separator: "\n\n")
                + "\n\n" + closing
        }
        out.append(["role": "user", "content": closing])
        return out
    }
}
