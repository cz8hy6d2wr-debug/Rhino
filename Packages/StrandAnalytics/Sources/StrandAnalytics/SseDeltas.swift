import Foundation

public enum SseDeltas {

    public static let doneMarker = "[DONE]"

    public static func dataPayload(fromLine line: String) -> String? {

        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        if trimmed.hasPrefix(":") { return nil }

        if trimmed.hasPrefix("data:") {
            var payload = String(trimmed.dropFirst("data:".count))
            if payload.hasPrefix(" ") { payload = String(payload.dropFirst()) }
            return payload
        }

        return nil
    }

    public static func isDone(_ payload: String) -> Bool {
        payload.trimmingCharacters(in: .whitespacesAndNewlines) == doneMarker
    }

    public static func openAiDelta(_ payload: String) -> String? {
        if isDone(payload) { return nil }
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first,
              let delta = first["delta"] as? [String: Any],
              let content = delta["content"] as? String else { return nil }

        return content.isEmpty ? nil : content
    }

    public static func geminiDelta(_ payload: String) -> String? {
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = obj["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else { return nil }
        let text = parts.compactMap { $0["text"] as? String }.joined()
        return text.isEmpty ? nil : text
    }

    public static func anthropicDelta(_ payload: String) -> String? {
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String,
              type == "content_block_delta",
              let delta = obj["delta"] as? [String: Any],
              let deltaType = delta["type"] as? String,
              deltaType == "text_delta",
              let text = delta["text"] as? String else { return nil }

        return text.isEmpty ? nil : text
    }

    public static func reassemble(lines: [String], provider: SseProvider) -> String {
        var out = ""
        for line in lines {
            guard let payload = dataPayload(fromLine: line) else { continue }
            let delta: String?
            switch provider {
            case .openAi, .custom:  delta = openAiDelta(payload)
            case .gemini:           delta = geminiDelta(payload)
            case .anthropic:        delta = anthropicDelta(payload)
            }
            if let d = delta { out += d }
        }
        return out
    }
}

public enum SseProvider {
    case openAi, custom, gemini, anthropic
}
