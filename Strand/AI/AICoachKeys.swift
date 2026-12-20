import Foundation
import Combine
import Security
import WhoopStore
import StrandAnalytics
import StrandImport
import StrandDesign

enum AIKeyStore {
    private static let service = "com.noop.aicoach"

    private static let legacyAccount = "api-key"
    private static let legacyOwnerKey = "ai.keyProvider"
    #if targetEnvironment(simulator)
    private static let simulatorKey = "ai.simulatorKey"
    private static func simulatorKey(_ owner: String) -> String { "\(simulatorKey).\(owner)" }
    #endif

    private static func query(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private static func account(_ owner: String) -> String { "\(legacyAccount).\(owner)" }

    @discardableResult
    static func save(_ key: String, owner: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { clear(owner: owner); return true }
        guard let data = trimmed.data(using: .utf8) else { return false }

        SecItemDelete(query(account: account(owner)) as CFDictionary)

        var attrs = query(account: account(owner))
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        #if targetEnvironment(simulator)

        SecItemAdd(attrs as CFDictionary, nil)
        UserDefaults.standard.set(trimmed, forKey: simulatorKey(owner))
        return true
        #else
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
        #endif
    }

    static func read(for owner: String) -> String? {
        if let key = readItem(account: account(owner)) { return key }
        #if targetEnvironment(simulator)
        if let key = UserDefaults.standard.string(forKey: simulatorKey(owner)), !key.isEmpty { return key }
        #endif
        return migrateLegacyKey(to: owner)
    }

    static func clear(owner: String) {
        SecItemDelete(query(account: account(owner)) as CFDictionary)
        #if targetEnvironment(simulator)
        UserDefaults.standard.removeObject(forKey: simulatorKey(owner))
        #endif
    }

    static func clearAll() {

        SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ] as CFDictionary)
        #if targetEnvironment(simulator)
        let defaults = UserDefaults.standard
        for name in defaults.dictionaryRepresentation().keys where name.hasPrefix(simulatorKey) {
            defaults.removeObject(forKey: name)
        }
        #endif
        UserDefaults.standard.removeObject(forKey: legacyOwnerKey)
    }

    private static func readItem(account: String) -> String? {
        var request = query(account: account)
        request[kSecReturnData as String] = kCFBooleanTrue
        request[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let str = String(data: data, encoding: .utf8),
              !str.isEmpty else { return nil }
        return str
    }

    private static func migrateLegacyKey(to owner: String) -> String? {
        let legacyOwner = UserDefaults.standard.string(forKey: legacyOwnerKey)
        guard legacyOwner == owner || (legacyOwner == nil && owner != AIProvider.custom.rawValue) else { return nil }
        #if targetEnvironment(simulator)
        let stored = readItem(account: legacyAccount) ?? UserDefaults.standard.string(forKey: simulatorKey)
        #else
        let stored = readItem(account: legacyAccount)
        #endif
        guard let legacy = stored, !legacy.isEmpty else { return nil }
        guard save(legacy, owner: owner) else { return legacy }
        SecItemDelete(query(account: legacyAccount) as CFDictionary)
        #if targetEnvironment(simulator)
        UserDefaults.standard.removeObject(forKey: simulatorKey)
        #endif
        UserDefaults.standard.removeObject(forKey: legacyOwnerKey)
        return legacy
    }
}

extension AICoachEngine {

    var hasKey: Bool { AIKeyStore.read(for: provider.rawValue) != nil }

    var isConfigured: Bool {
        switch provider {
        case .custom: return customConnected
        case .appleOnDevice: return AppleOnDeviceClient.isAvailable
        default: return hasKey && !explicitlyDisconnected
        }
    }

    var resolvedKey: String? {
        if provider == .appleOnDevice { return "" }
        return AIKeyStore.read(for: provider.rawValue) ?? (provider == .custom ? "" : nil)
    }

    func connectCustom() {
        let url = customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        clearError()
        customConnected = true

        Task {
            await refreshModels()
            if model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let first = availableModels.first {
                model = first
            }
        }
    }

    func disconnect() {
        if provider == .custom {
            customConnected = false
        } else {
            explicitlyDisconnected = true
        }
        objectWillChange.send()
    }

    func reconnect() {
        explicitlyDisconnected = false
        objectWillChange.send()
    }

    func setKey(_ key: String) {
        guard AIKeyStore.save(key, owner: provider.rawValue) else {
            setError(AICoachError.keySaveFailed)
            objectWillChange.send()
            return
        }

        explicitlyDisconnected = false
        clearError()
        objectWillChange.send()

    }

    func clearKey() {
        AIKeyStore.clearAll()
        objectWillChange.send()
    }

    func setCustomModel(_ id: String) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !availableModels.contains(trimmed) {
            availableModels.insert(trimmed, at: 0)
        }
        model = trimmed
    }

    private func fetchOpenRouterModelDetails(key: String) async throws -> [OpenRouterModel] {
        #if DEBUG
        if let override = openRouterModelDetailsOverride { return try await override(key) }
        #endif
        return try await OpenRouterClient().fetchModelDetails(key: key, session: session)
    }

    func ensureOpenRouterCapabilities() async {
        guard provider == .openRouter, openRouterToolCapableModels.isEmpty else { return }
        guard let key = resolvedKey, !key.isEmpty else { return }
        guard let details = try? await fetchOpenRouterModelDetails(key: key) else { return }

        guard provider == .openRouter else { return }
        let capable = Set(details.filter { $0.supportsTools }.map { $0.id })
        guard !capable.isEmpty else { return }
        openRouterToolCapableModels = capable
    }

    func refreshModels() async {
        guard let key = resolvedKey else {
            setError(AICoachError.noKey)
            return
        }
        clearError()

        let capturedProvider = provider

        do {
            let ids: [String]

            var toolCapable: Set<String>?
            #if DEBUG
            if let override = fetchModelsOverride {
                ids = try await override(capturedProvider, key)
            } else if capturedProvider == .openRouter {
                let details = try await fetchOpenRouterModelDetails(key: key)
                ids = details.map { $0.id }
                toolCapable = Set(details.filter { $0.supportsTools }.map { $0.id })
            } else {
                ids = try await capturedProvider.client.fetchModels(key: key, session: session)
            }
            #else
            if capturedProvider == .openRouter {
                let details = try await fetchOpenRouterModelDetails(key: key)
                ids = details.map { $0.id }
                toolCapable = Set(details.filter { $0.supportsTools }.map { $0.id })
            } else {
                ids = try await capturedProvider.client.fetchModels(key: key, session: session)
            }
            #endif

            guard provider == capturedProvider else { return }
            if let toolCapable { openRouterToolCapableModels = toolCapable }

            guard !ids.isEmpty else {
                setError(AICoachError.decode)
                return
            }

            let builtin = capturedProvider.modelOptions
            let discovered = Set(ids).subtracting(builtin).sorted()
            var merged = builtin + discovered
            let current = model.trimmingCharacters(in: .whitespacesAndNewlines)
            if !current.isEmpty && !merged.contains(model) { merged.insert(model, at: 0) }
            availableModels = merged
        } catch {

            guard provider == capturedProvider else { return }
            setError(error)
            return
        }
    }

    func checkOpenRouterBalance() async {
        guard provider == .openRouter, let key = resolvedKey else {
            openRouterBalance = .failed(AICoachError.noKey.errorDescription ?? "")
            return
        }
        openRouterBalance = .checking
        do {
            let info = try await OpenRouterClient().fetchKeyInfo(key: key, session: session)
            openRouterBalance = .ok(info)
        } catch {
            let coachError = (error as? AICoachError) ?? coachTransportError(error)
            openRouterBalance = .failed(coachError.errorDescription ?? "")
        }
    }

    func testConnection() async {

        guard let key = resolvedKey else {
            connectionTest = .failed(AICoachError.noKey.errorDescription ?? "")
            return
        }
        guard !model.trimmingCharacters(in: .whitespaces).isEmpty else {
            connectionTest = .failed(AICoachError.noModel.errorDescription ?? "")
            return
        }

        connectionTest = .testing
        CoachUsageLog.shared.muted = true
        defer { CoachUsageLog.shared.muted = false }
        do {

            if let streamer = provider.client as? StreamingToolClient {
                let diagnosticTools = toolCallingActive ? coachTools(for: "ok") : []
                _ = try await streamer.streamWithTools(
                    key: key,
                    model: model,
                    systemPrompt: systemPrompt(toolsActive: !diagnosticTools.isEmpty),
                    messages: [(role: .user, content: "Reply with the single word: ok. Do not call tools.")],
                    tools: diagnosticTools,
                    runTool: { _, _ in "No tool is available during the connection test." },
                    onDelta: { _ in },
                    session: session
                )
            } else {
                _ = try await provider.client.send(
                    key: key,
                    model: model,
                    systemPrompt: "Reply with the single word: ok",
                    messages: [(role: .user, content: "ok")],
                    session: session
                )
            }
            connectionTest = .ok(model: model)
        } catch {

            let coachError = (error as? AICoachError) ?? coachTransportError(error)
            connectionTest = .failed(coachError.errorDescription ?? "")
        }
    }

    func resetConnectionTest() { connectionTest = .untested }
}
