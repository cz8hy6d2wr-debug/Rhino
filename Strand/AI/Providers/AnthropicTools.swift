import Foundation

extension AnthropicClient: ToolCallingClient {

    static let maxToolRounds = 5

    func sendWithTools(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        tools: [CoachTool],
        runTool: (String, [String: Any]) async -> String,
        session: URLSession
    ) async throws -> CoachToolReply {

        var wire: [[String: Any]] = messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        let toolSpecs = tools.map { $0.anthropicSpec }

        var calledTools: [String] = []
        await Self.beginUsageTurn()

        for _ in 0..<Self.maxToolRounds {

            let body: [String: Any] = [
                "model": model,
                "max_tokens": CoachOutputBudget.maxTokens,
                "system": Self.cacheableSystem(systemPrompt),
                "messages": wire,
                "tools": toolSpecs
            ]

            var req = URLRequest(url: AIProvider.anthropic.endpoint)
            req.httpMethod = "POST"
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            let json = try await performRequest(req, session: session)
            if let usage = json["usage"] as? [String: Any] {
                await Self.recordUsage(Self.parseUsage(usage))
            }
            guard let content = json["content"] as? [[String: Any]] else { throw AICoachError.decode }

            if (json["stop_reason"] as? String) != "tool_use" {
                return CoachToolReply(text: Self.joinedText(from: content), toolsUsed: calledTools)
            }

            wire.append(["role": "assistant", "content": content])
            var results: [[String: Any]] = []
            for block in content where (block["type"] as? String) == "tool_use" {
                guard let id = block["id"] as? String, let name = block["name"] as? String else { continue }
                let toolInput = block["input"] as? [String: Any] ?? [:]
                let output = await runTool(name, toolInput)
                calledTools.append(name)
                results.append([
                    "type": "tool_result",
                    "tool_use_id": id,
                    "content": output
                ])
            }

            if results.isEmpty { return CoachToolReply(text: Self.joinedText(from: content), toolsUsed: calledTools) }
            wire.append(["role": "user", "content": results])
        }

        let closingText = try await closingAnswer(key: key, model: model, systemPrompt: systemPrompt,
                                                  wire: wire, session: session)
        return CoachToolReply(text: closingText, toolsUsed: calledTools)
    }

    func closingAnswer(key: String, model: String, systemPrompt: String, wire: [[String: Any]],
                       session: URLSession) async throws -> String {
        let first = try await send(key: key, model: model, systemPrompt: systemPrompt,
                                   messages: Self.messagesForFinal(wire: wire), session: session)
        if !CoachFollowUps.split(first).body.isEmpty { return first }
        return try await send(key: key, model: model, systemPrompt: systemPrompt,
                              messages: Self.messagesForFinal(wire: wire, retry: true), session: session)
    }

    private static func joinedText(from content: [[String: Any]]) -> String {
        let text = content
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n")
        return text
    }

    static func messagesForFinal(wire: [[String: Any]], retry: Bool = false) -> [(role: ChatMessage.Role, content: String)] {
        var out: [(role: ChatMessage.Role, content: String)] = []
        var gathered: [String] = []
        for turn in wire {
            guard let roleStr = turn["role"] as? String,
                  let role = ChatMessage.Role(rawValue: roleStr) else { continue }
            if let s = turn["content"] as? String {
                out.append((role, s))
            } else if let blocks = turn["content"] as? [[String: Any]] {
                for block in blocks {
                    switch block["type"] as? String {
                    case "text":

                        if let t = block["text"] as? String, !CoachFollowUps.split(t).body.isEmpty { out.append((role, t)) }
                    case "tool_result":
                        if let c = block["content"] as? String, !c.isEmpty { gathered.append(c) }
                    default:
                        break
                    }
                }
            }
        }
        var closing = "Answer now using the data gathered above. Do not request more tools."
        if retry {
            closing = "Your last reply held no answer. Answer the question first, in plain words, "
                + "using the data gathered above; only then the follow-up line. Do not request more tools."
        }
        if !gathered.isEmpty {
            closing = "Data gathered by the tools so far:\n\n"
                + gathered.joined(separator: "\n\n")
                + "\n\n" + closing
        }
        out.append((.user, closing))

        var merged: [(role: ChatMessage.Role, content: String)] = []
        for pair in out {
            if let last = merged.last, last.role == pair.role {
                merged[merged.count - 1].content += "\n\n" + pair.content
            } else {
                merged.append(pair)
            }
        }
        return merged
    }
}
