#if AURA_CLOUD_CONNECT
import AuthenticationServices
import Foundation
import Security
import UIKit

enum CloudService: String, CaseIterable, Identifiable, Sendable {
    case strava, withings

    var id: String { rawValue }
    var name: String { self == .strava ? "Strava" : "Withings" }
    var keyPrefix: String { rawValue.uppercased() }

    var authorizeEndpoint: URL {
        switch self {

        case .strava: return URL(string: "https://www.strava.com/oauth/mobile/authorize")!

        case .withings: return URL(string: "https://account.withings.com/oauth2_user/authorize2")!
        }
    }

    var tokenEndpoint: URL {
        switch self {
        case .strava: return URL(string: "https://www.strava.com/oauth/token")!
        case .withings: return URL(string: "https://wbsapi.withings.net/v2/oauth2")!
        }
    }

    var scope: String {
        switch self {
        case .strava: return "activity:read_all"
        case .withings: return "user.metrics,user.activity"
        }
    }
}

struct CloudCredentials: Equatable, Sendable {
    let clientId: String
    let clientSecret: String
    let redirectURI: String

    static func of(_ service: CloudService, info: [String: Any] = Bundle.main.infoDictionary ?? [:]) -> CloudCredentials? {
        func value(_ suffix: String) -> String? {
            guard let s = (info["\(service.keyPrefix)_\(suffix)"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !s.isEmpty else { return nil }
            return s
        }
        guard let id = value("CLIENT_ID"), let secret = value("CLIENT_SECRET"), let redirect = value("REDIRECT_URI") else { return nil }
        return CloudCredentials(clientId: id, clientSecret: secret, redirectURI: redirect)
    }
}

struct CloudTokens: Codable, Equatable, Sendable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date
    var isExpired: Bool { Date() >= expiresAt.addingTimeInterval(-60) }
}

enum CloudError: LocalizedError {
    case notConnected, cancelled
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return String(localized: "Not connected yet.")
        case .cancelled: return String(localized: "Connecting was cancelled.")
        case .failed(let why): return why
        }
    }
}

enum CloudTokenStore {
    private static func query(_ service: CloudService) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.noop.cloud.\(service.rawValue)",
         kSecAttrAccount as String: "oauth-tokens"]
    }

    @discardableResult
    static func save(_ tokens: CloudTokens, for service: CloudService) -> Bool {
        guard let data = try? JSONEncoder().encode(tokens) else { return false }
        SecItemDelete(query(service) as CFDictionary)
        var attrs = query(service)
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    static func load(_ service: CloudService) -> CloudTokens? {
        var q = query(service)
        q[kSecReturnData as String] = kCFBooleanTrue
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(CloudTokens.self, from: data)
    }

    static func clear(_ service: CloudService) { SecItemDelete(query(service) as CFDictionary) }
}

enum CloudOAuth {
    static func authorizeURL(_ service: CloudService, _ credentials: CloudCredentials, state: String) -> URL {
        var comps = URLComponents(url: service.authorizeEndpoint, resolvingAgainstBaseURL: false)!
        var items: [URLQueryItem] = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: credentials.clientId),
            .init(name: "redirect_uri", value: credentials.redirectURI),
            .init(name: "scope", value: service.scope),
            .init(name: "state", value: state),
        ]
        if service == .strava { items.append(.init(name: "approval_prompt", value: "auto")) }
        comps.queryItems = items
        return comps.url!
    }

    static func tokenRequest(_ service: CloudService, _ credentials: CloudCredentials,
                             code: String? = nil, refreshToken: String? = nil) -> URLRequest {
        var fields = ["client_id": credentials.clientId, "client_secret": credentials.clientSecret]
        if let code {
            fields["grant_type"] = "authorization_code"
            fields["code"] = code
            fields["redirect_uri"] = credentials.redirectURI
        } else if let refreshToken {
            fields["grant_type"] = "refresh_token"
            fields["refresh_token"] = refreshToken
        }
        if service == .withings { fields["action"] = "requesttoken" }
        return form(service.tokenEndpoint, fields)
    }

    static func parseTokens(_ service: CloudService, _ data: Data, now: Date = Date()) throws -> CloudTokens {
        guard var obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CloudError.failed(String(localized: "\(service.name) sent an answer Aura could not read."))
        }
        if service == .withings {
            guard (obj["status"] as? NSNumber)?.intValue == 0, let body = obj["body"] as? [String: Any] else {
                throw CloudError.failed(String(localized: "Withings refused the sign-in (status \((obj["status"] as? NSNumber)?.intValue ?? -1))."))
            }
            obj = body
        }
        guard let access = obj["access_token"] as? String, let refresh = obj["refresh_token"] as? String else {
            throw CloudError.failed(String(localized: "\(service.name) did not hand over a sign-in."))
        }
        let expires: Date
        if let at = (obj["expires_at"] as? NSNumber)?.doubleValue {
            expires = Date(timeIntervalSince1970: at)
        } else {
            expires = now.addingTimeInterval((obj["expires_in"] as? NSNumber)?.doubleValue ?? 3600)
        }
        return CloudTokens(accessToken: access, refreshToken: refresh, expiresAt: expires)
    }

    static func form(_ url: URL, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s }
        request.httpBody = fields.sorted { $0.key < $1.key }.map { "\(enc($0.key))=\(enc($0.value))" }
            .joined(separator: "&").data(using: .utf8)
        return request
    }
}

@MainActor
final class CloudConnector: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = CloudConnector()

    func isConnected(_ service: CloudService) -> Bool { CloudTokenStore.load(service) != nil }

    func disconnect(_ service: CloudService) { CloudTokenStore.clear(service) }

    func connect(_ service: CloudService) async throws {
        guard let credentials = CloudCredentials.of(service) else { throw CloudError.notConnected }
        let state = UUID().uuidString
        let scheme = URL(string: credentials.redirectURI)?.scheme
        let callback: URL = try await withCheckedThrowingContinuation { cont in
            let session = ASWebAuthenticationSession(url: CloudOAuth.authorizeURL(service, credentials, state: state),
                                                     callbackURLScheme: scheme) { url, error in
                if let url { cont.resume(returning: url) }
                else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { cont.resume(throwing: CloudError.cancelled) }
                else { cont.resume(throwing: CloudError.failed(error?.localizedDescription ?? "")) }
            }
            session.presentationContextProvider = self
            if !session.start() { cont.resume(throwing: CloudError.failed(String(localized: "The sign-in page did not open."))) }
        }
        let q = Dictionary((URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        guard q["state"] == state else { throw CloudError.failed(String(localized: "The sign-in came back for another request.")) }
        guard let code = q["code"], !code.isEmpty else {
            throw CloudError.failed(q["error"].map { String(localized: "\(service.name) said: \($0)") } ?? String(localized: "No sign-in came back."))
        }
        let tokens = try await exchange(service, CloudOAuth.tokenRequest(service, credentials, code: code))
        guard CloudTokenStore.save(tokens, for: service) else { throw CloudError.failed(String(localized: "The sign-in could not be saved.")) }
    }

    nonisolated func accessToken(_ service: CloudService) async throws -> String {
        guard let tokens = CloudTokenStore.load(service) else { throw CloudError.notConnected }
        if !tokens.isExpired { return tokens.accessToken }
        guard let credentials = CloudCredentials.of(service) else { throw CloudError.notConnected }
        let fresh = try await exchange(service, CloudOAuth.tokenRequest(service, credentials, refreshToken: tokens.refreshToken))
        CloudTokenStore.save(fresh, for: service)
        return fresh.accessToken
    }

    nonisolated private func exchange(_ service: CloudService, _ request: URLRequest) async throws -> CloudTokens {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) else {
            throw CloudError.failed(String(localized: "\(service.name) refused the sign-in."))
        }
        return try CloudOAuth.parseTokens(service, data)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.keyWindow ?? scene?.windows.first ?? ASPresentationAnchor()
    }
}
#endif
