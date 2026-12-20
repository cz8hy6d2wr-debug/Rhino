#if OURA_CLOUD_IMPORT
import Foundation

enum OuraOAuth {
    static let authorizeEndpoint = URL(string: "https://cloud.ouraring.com/oauth/authorize")!
    static let tokenEndpoint = URL(string: "https://api.ouraring.com/oauth/token")!

    static let scopes = ["email", "personal", "daily", "heartrate", "workout", "tag", "session", "spo2"]

    static func authorizeURL(credentials: OuraCredentials, state: String) -> URL {
        var comps = URLComponents(url: authorizeEndpoint, resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: credentials.clientId),
            .init(name: "redirect_uri", value: credentials.redirectURI),
            .init(name: "scope", value: scopes.joined(separator: " ")),
            .init(name: "state", value: state),
        ]
        return comps.url!
    }

    static func tokenExchangeRequest(credentials: OuraCredentials, code: String) -> URLRequest {
        form(tokenEndpoint, [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": credentials.redirectURI,
            "client_id": credentials.clientId,
            "client_secret": credentials.clientSecret,
        ])
    }

    static func refreshRequest(credentials: OuraCredentials, refreshToken: String) -> URLRequest {
        form(tokenEndpoint, [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": credentials.clientId,
            "client_secret": credentials.clientSecret,
        ])
    }

    static func parseTokenResponse(_ data: Data, now: Date) throws -> OuraTokens {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = obj["access_token"] as? String, !access.isEmpty else {
            let detail = String(data: data, encoding: .utf8) ?? ""
            throw OuraError.tokenExchangeFailed(detail)
        }
        let refresh = obj["refresh_token"] as? String
        let expiresIn = (obj["expires_in"] as? Double) ?? (obj["expires_in"] as? Int).map(Double.init) ?? 2_592_000
        return OuraTokens(accessToken: access, refreshToken: refresh,
                          expiresAt: now.addingTimeInterval(expiresIn))
    }

    private static func form(_ url: URL, _ fields: [String: String]) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s }
        req.httpBody = fields.map { "\(enc($0.key))=\(enc($0.value))" }
            .joined(separator: "&").data(using: .utf8)
        return req
    }
}
#endif
