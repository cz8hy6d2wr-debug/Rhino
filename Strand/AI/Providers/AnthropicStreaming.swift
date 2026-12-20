import Foundation

extension AnthropicClient: StreamingToolClient {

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
        var wire: [[String: Any]] = messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        let toolSpecs = tools.map { $0.anthropicSpec }
        var fullText = ""

        var calledTools: [String] = []
        await Self.beginUsageTurn()

        for _ in 0..<Self.maxToolRounds {

            var body: [String: Any] = [
                "model": model,
                "max_tokens": CoachOutputBudget.maxTokens,

                "system": toolSpecs.isEmpty ? systemPrompt : Self.cacheableSystem(systemPrompt),
                "messages": wire,
                "stream": true
            ]
            if !toolSpecs.isEmpty { body["tools"] = toolSpecs }

            var req = URLRequest(url: AIProvider.anthropic.endpoint)
            req.httpMethod = "POST"
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            let round = try await streamRound(req: req, session: session) { delta in
                fullText += delta
                await onDelta(delta)
            }
            await Self.recordUsage(round.usage)

            if round.stopReason == "tool_use" {
                wire.append(["role": "assistant", "content": round.content])
                var results: [[String: Any]] = []
                for block in round.content where (block["type"] as? String) == "tool_use" {
                    guard let id = block["id"] as? String, let name = block["name"] as? String else { continue }
                    let input = block["input"] as? [String: Any] ?? [:]
                    let output = await runTool(name, input)
                    calledTools.append(name)
                    results.append(["type": "tool_result", "tool_use_id": id, "content": output])
                }
                if results.isEmpty { return CoachToolReply(text: fullText, toolsUsed: calledTools) }
                wire.append(["role": "user", "content": results])
                continue
            }

            if !CoachFollowUps.split(fullText).body.isEmpty || calledTools.isEmpty {
                return CoachToolReply(text: fullText, toolsUsed: calledTools)
            }
            break
        }

        let closing = try await closingAnswer(key: key, model: model, systemPrompt: systemPrompt,
                                              wire: wire, session: session)
        let trimmed = closing.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let sep = fullText.isEmpty ? "" : "\n\n"
            await onDelta(sep + trimmed)
            fullText += sep + trimmed
        }
        return CoachToolReply(text: fullText, toolsUsed: calledTools)
    }

    private struct StreamedRound {
        var stopReason: String?
        var content: [[String: Any]]
        var usage: CoachUsageLog.Round = .init()
    }

    private func streamRound(
        req: URLRequest,
        session: URLSession,
        onDelta: (String) async -> Void
    ) async throws -> StreamedRound {
        let (bytes, response) = try await session.bytes(for: req)
        guard let http = response as? HTTPURLResponse else { throw AICoachError.network("no HTTP response") }
        guard (200...299).contains(http.statusCode) else {
            switch http.statusCode {
            case 401, 403: throw AICoachError.badKey
            case 429: throw AICoachError.rateLimited(retryAfter: retryAfterSeconds(http))
            default:

                var data = Data()
                for try await byte in bytes { data.append(byte) }
                throw AICoachError.server(http.statusCode, providerErrorMessage(from: data))
            }
        }

        var blocks: [Int: [String: Any]] = [:]
        var stopReason: String?

        var sawMessageStop = false

        var usage = CoachUsageLog.Round()

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
            guard let data = payload.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = obj["type"] as? String else { continue }

            switch type {
            case "content_block_start":
                guard let index = obj["index"] as? Int,
                      let cb = obj["content_block"] as? [String: Any] else { break }
                if (cb["type"] as? String) == "tool_use" {
                    blocks[index] = ["type": "tool_use", "id": cb["id"] ?? "", "name": cb["name"] ?? "", "__json": ""]
                } else {
                    blocks[index] = ["type": "text", "text": ""]
                }

            case "content_block_delta":
                guard let index = obj["index"] as? Int,
                      let delta = obj["delta"] as? [String: Any] else { break }
                switch delta["type"] as? String {
                case "text_delta":
                    if let t = delta["text"] as? String {
                        let existing = (blocks[index]?["text"] as? String) ?? ""
                        blocks[index] = ["type": "text", "text": existing + t]
                        await onDelta(t)
                    }
                case "input_json_delta":
                    if let pj = delta["partial_json"] as? String {
                        let existing = (blocks[index]?["__json"] as? String) ?? ""
                        var b = blocks[index] ?? ["type": "tool_use"]
                        b["__json"] = existing + pj
                        blocks[index] = b
                    }
                default:
                    break
                }

            case "content_block_stop":
                if let index = obj["index"] as? Int,
                   (blocks[index]?["type"] as? String) == "tool_use" {
                    let jsonStr = (blocks[index]?["__json"] as? String) ?? "{}"
                    let input = (try? JSONSerialization.jsonObject(with: Data(jsonStr.utf8))) as? [String: Any] ?? [:]
                    blocks[index]?["input"] = input
                    blocks[index]?["__json"] = nil
                }

            case "message_start":

                if let message = obj["message"] as? [String: Any],
                   let u = message["usage"] as? [String: Any] {
                    let parsed = Self.parseUsage(u)
                    usage.inputTokens = parsed.inputTokens
                    usage.cacheReadTokens = parsed.cacheReadTokens
                    usage.cacheWriteTokens = parsed.cacheWriteTokens
                }

            case "message_delta":
                if let delta = obj["delta"] as? [String: Any], let sr = delta["stop_reason"] as? String {
                    stopReason = sr
                }
                if let u = obj["usage"] as? [String: Any] {
                    usage.outputTokens = Self.parseUsage(u).outputTokens
                }

            case "message_stop":
                sawMessageStop = true

            default:
                break
            }
        }

        guard sawMessageStop else {
            throw AICoachError.network("The reply was cut off mid-stream — what streamed so far may be incomplete.")
        }

        let ordered = Self.replayableContent(blocks)
        return StreamedRound(stopReason: stopReason, content: ordered, usage: usage)
    }

    static func replayableContent(_ blocks: [Int: [String: Any]]) -> [[String: Any]] {
        blocks.keys.sorted().compactMap { idx in
            guard var b = blocks[idx] else { return nil }
            b.removeValue(forKey: "__json")
            if (b["type"] as? String) == "text",
               ((b["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
            return b
        }
    }
}
