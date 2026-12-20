#if OURA_CLOUD_IMPORT
import Foundation
import AuthenticationServices

protocol AuthProvider {

    var isConnected: Bool { get }

    func validAccessToken() async throws -> String

    func refreshedAccessToken() async throws -> String

    @MainActor func authorize(presentationAnchor: ASPresentationAnchor) async throws

    func signOut()
}
#endif
