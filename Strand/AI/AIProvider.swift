import Foundation
import StrandAnalytics

enum AIProvider: String, CaseIterable, Identifiable {
    case openAI
    case anthropic
    case gemini
    case openRouter
    case custom

    case appleOnDevice

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openAI:     return "OpenAI"
        case .anthropic:  return "Anthropic"
        case .gemini:     return "Google Gemini"
        case .openRouter: return "OpenRouter"
        case .custom:     return "Custom (OpenAI-compatible)"
        case .appleOnDevice: return "Apple, on this iPhone"
        }
    }

    var defaultModel: String {
        switch self {
        case .openAI:     return "gpt-6.1-sol"
        case .anthropic:  return "claude-sonnet-5-5"
        case .gemini:     return "gemini-3.8-flash"
        case .openRouter: return "anthropic/claude-sonnet-5.5"
        case .custom:     return ""
        case .appleOnDevice: return "apple-on-device"
        }
    }

    var cheapModel: String {
        switch self {
        case .openAI:     return "gpt-6-luna"
        case .anthropic:  return "claude-haiku-5-5"
        case .gemini:     return "gemini-3.5-flash-lite"
        case .openRouter: return "anthropic/claude-haiku-5.5"
        case .custom:     return ""
        case .appleOnDevice: return "apple-on-device"
        }
    }

    var suggestedDeepModel: String {
        switch self {
        case .openAI:     return "gpt-6-astra"
        case .anthropic:  return "claude-opus-5-5"
        case .gemini:     return "gemini-4-argon"
        case .openRouter: return "anthropic/claude-opus-5.5"
        case .custom, .appleOnDevice: return ""
        }
    }

    static let retiredModels: Set<String> = [
        "gpt-4o", "gpt-4o-mini", "gpt-4.1", "gpt-4.1-mini", "gpt-4.1-nano",
        "claude-opus-4-8", "claude-sonnet-4-6", "claude-haiku-4-5-20251001", "claude-3-7-sonnet-latest",
        "claude-3-5-sonnet-latest", "claude-3-5-haiku-latest", "claude-3-opus-latest",
        "gemini-pro-latest", "gemini-flash-latest", "gemini-flash-lite-latest",
        "anthropic/claude-sonnet-4.6", "openai/gpt-4o-mini", "google/gemini-2.5-flash",
        "deepseek/deepseek-chat", "meta-llama/llama-3.3-70b-instruct"
    ]

    func defaultModel(for role: CoachModelRole) -> String {
        switch role {
        case .chat:                     return defaultModel
        case .summary:                  return cheapModel

        case .deepAnalysis:             return ""
        }
    }

    var modelOptions: [String] {
        switch self {
        case .openAI:
            return ["gpt-6-astra", "gpt-6.1-sol", "gpt-6.1-terra", "gpt-6-luna"]
        case .anthropic:
            return [
                "claude-fable-5-1",
                "claude-opus-5-5",
                "claude-sonnet-5-5",
                "claude-haiku-5-5"
            ]
        case .gemini:

            return [
                "gemini-4-argon",
                "gemini-3.8-flash",
                "gemini-3.5-flash",
                "gemini-3.5-flash-lite"
            ]
        case .openRouter:

            return [
                "anthropic/claude-sonnet-5.5",
                "anthropic/claude-opus-5.5",
                "anthropic/claude-haiku-5.5",
                "openai/gpt-6.1-sol",
                "google/gemini-3.8-flash",
                "deepseek/deepseek-v4.1-flash",
                "meta-llama/llama-4-maverick"
            ]
        case .custom:
            return []
        case .appleOnDevice:
            return ["apple-on-device"]
        }
    }

    var endpoint: URL {
        switch self {
        case .openAI:     return URL(string: "https://api.openai.com/v1/chat/completions")!
        case .anthropic:  return URL(string: "https://api.anthropic.com/v1/messages")!
        case .gemini:     return URL(string: "https://generativelanguage.googleapis.com/v1beta/models")!
        case .openRouter: return URL(string: "https://openrouter.ai/api/v1/chat/completions")!
        case .custom, .appleOnDevice: return AIProvider.customURL(path: "/chat/completions")
        }
    }

    var modelsEndpoint: URL {
        switch self {
        case .openAI:     return URL(string: "https://api.openai.com/v1/models")!
        case .anthropic:  return URL(string: "https://api.anthropic.com/v1/models")!
        case .gemini:     return URL(string: "https://generativelanguage.googleapis.com/v1beta/models")!
        case .openRouter: return URL(string: "https://openrouter.ai/api/v1/models")!
        case .custom, .appleOnDevice: return AIProvider.customURL(path: "/models")
        }
    }

    var client: any AIProviderClient {
        switch self {
        case .openAI:     return OpenAIClient()
        case .anthropic:  return AnthropicClient()
        case .gemini:     return GeminiClient()
        case .openRouter: return OpenRouterClient()
        case .custom:     return CustomClient()
        case .appleOnDevice: return AppleOnDeviceClient()
        }
    }

    static let customBaseURLKey = "ai.customBaseURL"
    static let customAuthHeaderKey = "ai.customAuthHeader"

    static var customBaseURL: String {
        normalizeCustomBaseURL(UserDefaults.standard.string(forKey: customBaseURLKey) ?? "")
    }

    static func normalizeCustomBaseURL(_ url: String) -> String {
        var base = url.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        for suffix in ["/chat/completions", "/completions"] {
            if base.lowercased().hasSuffix(suffix) {
                base.removeLast(suffix.count)
                while base.hasSuffix("/") { base.removeLast() }
                break
            }
        }
        return base
    }

    static var customAuthHeader: CustomAIAuthHeader {
        let raw = UserDefaults.standard.string(forKey: customAuthHeaderKey)
        return CustomAIAuthHeader(rawValue: raw ?? "") ?? .bearer
    }

    static func applyCustomAuthHeader(_ key: String, to request: inout URLRequest) {
        guard !key.isEmpty else { return }
        switch customAuthHeader {
        case .bearer:
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        case .xAPIKey:
            request.setValue(key, forHTTPHeaderField: "x-api-key")
        }
    }

    static func customURL(path: String) -> URL {
        var base = customBaseURL
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + path) ?? URL(string: "http://localhost" + path)!
    }

    static func guardCustomBaseURL() throws {
        let base = customBaseURL
        guard let comps = URLComponents(string: base),
              let host = comps.host, !host.isEmpty,
              let scheme = comps.scheme?.lowercased(), !scheme.isEmpty else {
            throw AICoachError.badCustomURL(
                "That server URL isn't valid. Use http://<host>:<port> for a local server, or https://… for a remote one.")
        }
        if scheme == "https" { return }
        guard scheme == "http" else {
            throw AICoachError.badCustomURL(
                "Unsupported URL scheme \"\(scheme)\". Use http:// for a local server or https:// for a remote one.")
        }
        guard isPrivateLANOrLoopback(host) else {
            throw AICoachError.badCustomURL(
                "Plain http:// is only allowed to a local-network server (localhost, 10.x, 172.16-31.x, "
                + "192.168.x, 169.254.x, or a .local name). Use https:// to reach \"\(host)\".")
        }
    }

    static func isPrivateLANOrLoopback(_ host: String) -> Bool {
        let raw = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let h = raw.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
        if h.isEmpty { return false }

        let isIPv6Literal = raw.hasPrefix("[") || h.contains(":")
        if isIPv6Literal {
            if h == "::1" { return true }
            if h.hasPrefix("fc") || h.hasPrefix("fd") || h.hasPrefix("fe80:") { return true }
            return false
        }
        if h == "localhost" || h.hasSuffix(".localhost") { return true }
        if h.hasSuffix(".local") && h.count > ".local".count { return true }
        let parts = h.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if parts.count != 4 { return false }
        let octets = parts.map { Int($0) ?? -1 }
        if octets.contains(where: { $0 < 0 || $0 > 255 }) { return false }
        let a = octets[0], b = octets[1]
        switch true {
        case a == 127: return true
        case a == 10: return true
        case a == 172 && (16...31).contains(b): return true
        case a == 192 && b == 168: return true
        case a == 169 && b == 254: return true
        default: return false
        }
    }
}

enum CoachModelRole: String, CaseIterable, Identifiable {
    case chat
    case summary

    case deepAnalysis

    var id: String { rawValue }

    var overrideDefaultsKey: String? {
        switch self {
        case .chat:         return nil
        case .summary:      return "ai.memoryModel"
        case .deepAnalysis: return "ai.deepModel"
        }
    }
}

enum CustomAIAuthHeader: String, CaseIterable, Identifiable {
    case bearer
    case xAPIKey

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .bearer: return "Bearer"
        case .xAPIKey: return "x-api-key"
        }
    }
}

protocol AIProviderClient {

    func send(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        session: URLSession
    ) async throws -> String

    func fetchModels(key: String, session: URLSession) async throws -> [String]

    func stream(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        session: URLSession,
        onDelta: (String) -> Void
    ) async throws

    func streamWithImage(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        inlineImage: String?,
        session: URLSession,
        onDelta: (String) -> Void
    ) async throws
}

extension AIProviderClient {

    func streamWithImage(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        inlineImage: String?,
        session: URLSession,
        onDelta: (String) -> Void
    ) async throws {
        try await stream(key: key, model: model, systemPrompt: systemPrompt,
                         messages: messages, session: session, onDelta: onDelta)
    }
}

extension AIProviderClient {

    func stream(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        session: URLSession,
        onDelta: (String) -> Void
    ) async throws {
        let reply = try await send(key: key, model: model, systemPrompt: systemPrompt,
                                    messages: messages, session: session)
        onDelta(reply)
    }
}

func performRequest(_ req: URLRequest, session: URLSession) async throws -> [String: Any] {
    let data: Data
    let response: URLResponse

    do {
        (data, response) = try await session.data(for: req)
    } catch {
        throw coachTransportError(error)
    }

    guard let http = response as? HTTPURLResponse else {
        throw AICoachError.network("no HTTP response")
    }

    switch http.statusCode {
    case 200...299:
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AICoachError.decode
        }

        return obj
    case 401, 403:
        throw AICoachError.badKey
    case 429:
        throw AICoachError.rateLimited(retryAfter: retryAfterSeconds(http))
    default:
        throw AICoachError.server(http.statusCode, providerErrorMessage(from: data))
    }
}

func coachTransportError(_ error: Error) -> AICoachError {
    guard let urlError = error as? URLError else {
        return AICoachError.network(error.localizedDescription)
    }
    switch urlError.code {
    case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
         .internationalRoamingOff, .cannotConnectToHost, .cannotFindHost:
        return .offline
    default:
        return .network(urlError.localizedDescription)
    }
}

func retryAfterSeconds(_ response: HTTPURLResponse) -> Int? {
    guard let raw = (response.value(forHTTPHeaderField: "Retry-After")
                        ?? response.value(forHTTPHeaderField: "retry-after"))?
        .trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
    if let seconds = Int(raw) { return seconds > 0 ? seconds : nil }

    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "GMT")
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
    guard let date = formatter.date(from: raw) else { return nil }
    let delta = Int(date.timeIntervalSinceNow.rounded())
    return delta > 0 ? delta : nil
}

func providerErrorMessage(from data: Data) -> String {
    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }

    if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String { return msg }
    if let msg = obj["message"] as? String { return msg }

    return ""
}

func emptyReplyError(_ json: [String: Any]) -> AICoachError {
    if let err = json["error"] as? [String: Any], let msg = err["message"] as? String, !msg.isEmpty {
        return .emptyReply("The provider returned an error: \(msg)")
    }
    return .emptyReply("The provider returned an empty reply. If you set a custom model by hand, check "
        + "that the model name is one the provider actually offers.")
}

func performStreamingRequest(
    _ req: URLRequest,
    session: URLSession,
    onLine: (String) -> Void
) async throws {
    let bytes: (URLSession.AsyncBytes, URLResponse)
    do {
        bytes = try await session.bytes(for: req)
    } catch {
        throw coachTransportError(error)
    }

    guard let http = bytes.1 as? HTTPURLResponse else {
        throw AICoachError.network("no HTTP response")
    }

    switch http.statusCode {
    case 200...299:

        for try await line in bytes.0.lines {
            if let payload = SseDeltas.dataPayload(fromLine: line) {
                onLine(payload)
            }
        }
    case 401, 403:
        throw AICoachError.badKey
    case 429:
        var body = ""
        for try await line in bytes.0.lines { body += line }
        throw AICoachError.rateLimited(retryAfter: retryAfterSeconds(http))
    default:

        var body = ""
        for try await line in bytes.0.lines { body += line }
        throw AICoachError.server(http.statusCode, providerErrorMessage(from: Data(body.utf8)))
    }
}
