import Foundation
import UserNotifications

enum CoachModelWatch {

    private static let notChat = ["embedding", "embed", "audio", "realtime", "tts", "whisper", "transcribe",
                                  "image", "imagen", "dall-e", "sora", "moderation", "search", "aqa", "veo"]

    static func isChatRelease(_ id: String) -> Bool {
        let lower = id.lowercased()
        if lower.contains(":") || notChat.contains(where: lower.contains) { return false }
        return lower.range(of: #"-\d{4}(-\d{2}-\d{2}|\d{2,4})?$"#, options: .regularExpression) == nil
    }

    static func isTheirs(_ id: String, provider: AIProvider, currentModel: String) -> Bool {
        guard provider == .openRouter else { return true }
        guard let vendor = currentModel.split(separator: "/").first else { return false }
        return id.lowercased().hasPrefix(vendor.lowercased() + "/")
    }

    static func news(fetched: [String], known: Set<String>?, provider: AIProvider, currentModel: String) -> [String] {
        guard let known else { return [] }
        return fetched
            .filter { !known.contains($0) && isChatRelease($0) && isTheirs($0, provider: provider, currentModel: currentModel) }
            .sorted()
    }

    static func knownKey(_ provider: AIProvider) -> String { "ai.modelWatch.known.\(provider.rawValue)" }
    static let lastCheckKey = "ai.modelWatch.lastCheck"
    static let interval: TimeInterval = 24 * 3_600

    static func message(for ids: [String], provider: AIProvider, using current: String) -> (title: String, body: String) {
        let company = provider == .openRouter ? (current.split(separator: "/").first.map(String.init) ?? provider.displayName)
                                              : provider.displayName
        let title = ids.count == 1 ? "A new \(company) model" : "New \(company) models"
        let names = ids.prefix(3).joined(separator: ", ") + (ids.count > 3 ? " and \(ids.count - 3) more" : "")
        return (title, "\(names) is out. Svea stays on \(current) until you choose in Settings, AI.")
    }
}

extension AICoachEngine {

    func checkForNewModels(now: Date = Date()) async {
        let defaults = UserDefaults.standard
        guard CoachBriefScheduler.coachMasterEnabled, isConfigured, provider != .custom, provider != .appleOnDevice else { return }
        if let last = defaults.object(forKey: CoachModelWatch.lastCheckKey) as? Date,
           now.timeIntervalSince(last) < CoachModelWatch.interval { return }
        let asked = provider
        guard let fetched = await fetchedModelsForWatch(), provider == asked else { return }

        defaults.set(now, forKey: CoachModelWatch.lastCheckKey)
        let key = CoachModelWatch.knownKey(asked)
        let known = (defaults.array(forKey: key) as? [String]).map(Set.init)
        let current = model(for: .chat)
        let news = CoachModelWatch.news(fetched: fetched, known: known, provider: asked, currentModel: current)
        defaults.set(Array((known ?? []).union(fetched)), forKey: key)
        guard !news.isEmpty else { return }

        let text = CoachModelWatch.message(for: news, provider: asked, using: current)
        UpdateStore.shared.post(UpdateItem(
            kind: .reading, title: text.title, message: text.body, date: now,
            deepLink: "model-watch:\(news[0])", category: .informative, priority: .normal,
            expiresAt: nil, actionRequired: false, showOnToday: false))

        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "model-watch-\(news[0])", content: content, trigger: nil))
    }
}
