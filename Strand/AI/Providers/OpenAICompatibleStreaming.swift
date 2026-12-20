import Foundation

struct StreamedToolCall: Equatable {
    var id: String
    var name: String
    var arguments: String
}

struct StreamedRound {
    var text: String = ""
    var toolCalls: [StreamedToolCall] = []
    var finishReason: String?

    var sawReasoning = false

    var usage: CoachUsageLog.Round?
}

protocol OpenAICompatibleStreamingClient: StreamingToolClient {
    var streamChatEndpoint: URL { get }
    func authorizeStreamRequest(_ req: inout URLRequest, key: String)

    func preflightStream() throws

    func lengthCutoffNote() -> String?
}

extension OpenAICompatibleStreamingClient {
    func preflightStream() throws {}
    func lengthCutoffNote() -> String? { nil }
}

extension OpenAIClient: OpenAICompatibleStreamingClient {
    var streamChatEndpoint: URL { AIProvider.openAI.endpoint }
    func authorizeStreamRequest(_ req: inout URLRequest, key: String) {
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    }
}

extension OpenRouterClient: OpenAICompatibleStreamingClient {
    var streamChatEndpoint: URL { AIProvider.openRouter.endpoint }
    func authorizeStreamRequest(_ req: inout URLRequest, key: String) {
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    }
}

extension CustomClient: OpenAICompatibleStreamingClient {
    var streamChatEndpoint: URL { AIProvider.custom.endpoint }

    func authorizeStreamRequest(_ req: inout URLRequest, key: String) {
        if !key.isEmpty { req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
    }
    func preflightStream() throws { try AIProvider.guardCustomBaseURL() }
    func lengthCutoffNote() -> String? {
        CustomClient.truncationNote(isLocalServer: CustomClient.isLocalCustomServer)
    }
}

extension OpenAICompatibleStreamingClient {

    static var maxStreamToolRounds: Int { 5 }

    func streamWithTools(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        tools: [CoachTool],
        runTool: (String, [String: Any]) async -> String,
        onDelta: @MainActor (String) -> Void,
        session: URLSession
    ) async throws -> CoachToolReply {
        try preflightStream()

        var wire: [[String: Any]] = [["role": "system", "content": systemPrompt]]
        for m in messages { wire.append(["role": m.role.rawValue, "content": m.content]) }
        let toolSpecs = tools.map { $0.openAIFunctionSpec }
        var fullText = ""
        var calledTools: [String] = []

        var modernParams = false

        await CoachUsageLog.beginTurnFromProvider()

        for _ in 0..<Self.maxStreamToolRounds {
            let round = try await streamRound(
                key: key, model: model, wire: wire, tools: toolSpecs,
                modernParams: &modernParams, session: session
            ) { delta in
                fullText += delta
                await onDelta(delta)
            }
            if let usage = round.usage { await CoachUsageLog.recordFromProvider(usage) }

            guard !round.toolCalls.isEmpty else {

                if round.finishReason == "length", let note = lengthCutoffNote() {
                    await onDelta(note)
                    fullText += note
                }

                if fullText.isEmpty, round.sawReasoning {
                    let note = Self.reasoningWithoutAnswerNote
                    await onDelta(note)
                    fullText += note
                }
                return CoachToolReply(text: fullText, toolsUsed: calledTools)
            }

            wire.append(Self.assistantToolCallTurn(text: round.text, calls: round.toolCalls))
            for call in round.toolCalls {
                let input = Self.decodeArguments(call.arguments)
                let output = await runTool(call.name, input)
                calledTools.append(call.name)
                wire.append(["role": "tool", "tool_call_id": call.id, "content": output])
            }
        }

        _ = try await streamRound(
            key: key, model: model, wire: OpenAIClient.closingWire(from: wire), tools: [],
            modernParams: &modernParams, session: session
        ) { delta in
            fullText += delta
            await onDelta(delta)
        }
        return CoachToolReply(text: fullText, toolsUsed: calledTools)
    }

    private func streamRound(
        key: String, model: String, wire: [[String: Any]], tools: [[String: Any]],
        modernParams: inout Bool, session: URLSession,
        onDelta: (String) async -> Void
    ) async throws -> StreamedRound {
        do {
            return try await openStream(key: key, model: model, wire: wire, tools: tools,
                                        modernParams: modernParams, session: session, onDelta: onDelta)
        } catch let AICoachError.server(code, detail) where code == 400 && !modernParams {

            let d = detail.lowercased()
            guard d.contains("max_completion_tokens") || d.contains("max_tokens")
                || d.contains("temperature") || d.contains("unsupported") else {
                throw AICoachError.server(code, detail)
            }
            modernParams = true
            return try await openStream(key: key, model: model, wire: wire, tools: tools,
                                        modernParams: true, session: session, onDelta: onDelta)
        }
    }

    private func openStream(
        key: String, model: String, wire: [[String: Any]], tools: [[String: Any]],
        modernParams: Bool, session: URLSession,
        onDelta: (String) async -> Void
    ) async throws -> StreamedRound {
        var body: [String: Any] = ["model": model, "messages": wire, "stream": true]

        if self is OpenRouterClient { body["provider"] = ["data_collection": "deny"] }

        body["stream_options"] = ["include_usage": true]
        if !tools.isEmpty { body["tools"] = tools }
        if modernParams {
            body["max_completion_tokens"] = CoachOutputBudget.maxTokens
        } else {
            body["temperature"] = 0.6
            body["max_tokens"] = CoachOutputBudget.maxTokens
        }

        var req = URLRequest(url: streamChatEndpoint)
        req.httpMethod = "POST"
        authorizeStreamRequest(&req, key: key)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await session.bytes(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw AICoachError.network("no HTTP response")
        }
        guard (200...299).contains(http.statusCode) else {

            var raw = ""
            for try await line in bytes.lines { raw += line }
            switch http.statusCode {
            case 401, 403: throw AICoachError.badKey
            case 429: throw AICoachError.rateLimited(retryAfter: retryAfterSeconds(http))
            default: throw AICoachError.server(http.statusCode,
                                               providerErrorMessage(from: Data(raw.utf8)))
            }
        }

        var round = StreamedRound()
        var partial: [Int: StreamedToolCall] = [:]
        var sawTerminator = false

        for try await line in bytes.lines {
            guard let payload = Self.ssePayload(line) else { continue }
            if payload == "[DONE]" { sawTerminator = true; break }
            guard let data = payload.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

            let chunk = Self.parseChunk(obj)
            if let text = chunk.text, !text.isEmpty {
                round.text += text
                await onDelta(text)
            }

            if chunk.sawReasoning { round.sawReasoning = true }
            for delta in chunk.toolCallDeltas {
                Self.merge(delta, into: &partial)
            }
            if let usage = chunk.usage { round.usage = usage }
            if let reason = chunk.finishReason {
                round.finishReason = reason
                sawTerminator = true
            }
        }

        guard sawTerminator else {
            throw AICoachError.network("The reply was cut off mid-stream — what streamed so far may be "
                                       + "incomplete.")
        }

        round.toolCalls = partial.keys.sorted().compactMap { partial[$0] }
            .filter { !$0.name.isEmpty }
        return round
    }

    static func ssePayload(_ line: String) -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
        return payload.isEmpty ? nil : payload
    }

    static func parseChunk(_ obj: [String: Any])
        -> (text: String?, toolCallDeltas: [[String: Any]], finishReason: String?,
            sawReasoning: Bool, usage: CoachUsageLog.Round?) {
        let usage = (obj["usage"] as? [String: Any]).map(parseOpenAIUsage)
        guard let choices = obj["choices"] as? [[String: Any]], let first = choices.first else {
            return (nil, [], nil, false, usage)
        }
        let delta = first["delta"] as? [String: Any] ?? [:]

        let reasoning = (delta["reasoning"] as? String) ?? (delta["reasoning_content"] as? String)
        return (delta["content"] as? String,
                delta["tool_calls"] as? [[String: Any]] ?? [],
                first["finish_reason"] as? String,
                !(reasoning ?? "").isEmpty,
                usage)
    }

    static func parseOpenAIUsage(_ usage: [String: Any]) -> CoachUsageLog.Round {
        let prompt = usage["prompt_tokens"] as? Int ?? 0
        let cached = ((usage["prompt_tokens_details"] as? [String: Any])?["cached_tokens"] as? Int) ?? 0
        return CoachUsageLog.Round(
            inputTokens: max(0, prompt - cached),
            cacheReadTokens: cached,
            cacheWriteTokens: 0,
            outputTokens: usage["completion_tokens"] as? Int ?? 0
        )
    }

    static var reasoningWithoutAnswerNote: String {
        "*The model spent its whole reply budget on internal reasoning and never got to an answer. "
            + "Ask something narrower, or pick a model that reasons less.*"
    }

    static func merge(_ delta: [String: Any], into partial: inout [Int: StreamedToolCall]) {
        let index = (delta["index"] as? Int) ?? 0
        var call = partial[index] ?? StreamedToolCall(id: "", name: "", arguments: "")
        if let id = delta["id"] as? String, !id.isEmpty { call.id = id }
        if let fn = delta["function"] as? [String: Any] {
            if let name = fn["name"] as? String, !name.isEmpty { call.name = name }
            if let args = fn["arguments"] as? String { call.arguments += args }
        }
        partial[index] = call
    }

    static func decodeArguments(_ raw: String) -> [String: Any] {
        guard !raw.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else {
            return [:]
        }
        return obj
    }

    static func assistantToolCallTurn(text: String, calls: [StreamedToolCall]) -> [String: Any] {
        [
            "role": "assistant",
            "content": text.isEmpty ? NSNull() : text,
            "tool_calls": calls.map { call in
                ["id": call.id, "type": "function",
                 "function": ["name": call.name, "arguments": call.arguments]] as [String: Any]
            }
        ]
    }
}
