#if OURA_CLOUD_IMPORT
import Foundation

struct OuraCredentials: Equatable {
    let clientId: String
    let clientSecret: String
    let redirectURI: String

    static func from(_ info: [String: Any]) -> OuraCredentials? {
        func nonBlank(_ key: String) -> String? {
            guard let s = (info[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !s.isEmpty else { return nil }
            return s
        }
        guard let id = nonBlank("OURA_CLIENT_ID"),
              let secret = nonBlank("OURA_CLIENT_SECRET"),
              let redirect = nonBlank("OURA_REDIRECT_URI") else { return nil }
        return OuraCredentials(clientId: id, clientSecret: secret, redirectURI: redirect)
    }

    static var fromBundle: OuraCredentials? { from(Bundle.main.infoDictionary ?? [:]) }
}
#endif
