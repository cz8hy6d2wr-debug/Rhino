#if OURA_CLOUD_IMPORT
import Foundation
import Combine
import AuthenticationServices
import WhoopStore
#if os(iOS)
import UIKit
#endif

@MainActor
final class OuraConnectModel: ObservableObject {
    @Published var busy = false
    @Published var statusText: String?
    @Published var isConnected = OuraTokenStore.isConnected

    var isConfigured: Bool { OuraCredentials.fromBundle != nil }

    func connectAndImport(repo: Repository) {
        guard let creds = OuraCredentials.fromBundle else {
            statusText = "Add your Oura app's client_id/secret to OuraSecrets.xcconfig first."; return
        }
        setBusy(true); statusText = "Connecting to Oura…"
        Task {
            do {
                let provider = OuraOAuthProvider(credentials: creds)
                try await provider.authorize(presentationAnchor: ouraPresentationAnchor())
                isConnected = true
                guard let store = await repo.storeHandle() else { fail("No local store."); return }
                let client = OuraAPIClient(auth: provider, environment: .production)
                let coord = OuraSyncCoordinator(fetcher: client, store: store)
                let today = Self.dayFormatter.string(from: Date())
                statusText = "Importing your Oura history…"
                let s = try await coord.runFullImport(today: today) { [weak self] p in
                    Task { @MainActor in
                        if p.endpoint == "saving" { self?.statusText = "Saving to your database…" }
                        else { self?.statusText = "Importing \(p.endpoint)\(p.detail.map { " (\($0))" } ?? "")…" }
                    }
                }
                await repo.refresh()
                var line = "Imported \(s.days) days · \(s.sleeps) sleeps · \(s.workouts) workouts · \(s.hrSamples) HR samples"
                if !s.skippedEndpoints.isEmpty {
                    line += " · skipped: \(s.skippedEndpoints.joined(separator: ", ")) — tap Sync again to retry"
                }
                statusText = line
            } catch { fail((error as? LocalizedError)?.errorDescription ?? error.localizedDescription) }
            setBusy(false)
        }
    }

    func disconnect(repo: Repository) {
        busy = true
        Task {
            OuraOAuthProvider(credentials: OuraCredentials.fromBundle ?? .init(clientId: "", clientSecret: "", redirectURI: "")).signOut()
            if let store = await repo.storeHandle() {
                do {
                    try await store.deleteAllData(deviceId: "oura-api")
                    IntelligenceEngine.forgetAnalyzeWatermark()
                    try await store.deleteOuraRaw(deviceId: "oura-api")

                    try DeviceRegistryStore(dbQueue: store.registryWriter).archive("oura-api")
                    statusText = "Disconnected."
                } catch {
                    statusText = "Disconnected, but couldn't fully clear local Oura data: \(error.localizedDescription)"
                }
                await repo.refresh()
            } else {
                statusText = "Disconnected."
            }
            isConnected = false; busy = false
        }
    }

    private func fail(_ m: String) { statusText = m; setBusy(false) }

    private func setBusy(_ b: Bool) {
        busy = b
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = b
        #endif
    }
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"; return f
    }()
}
#endif
