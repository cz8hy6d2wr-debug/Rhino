import Foundation
import WhoopProtocol
#if os(iOS)
import UserNotifications
#endif

enum UpdateAvailability {

    static let defaultEnabled = true

    static let checkInterval: TimeInterval = 24 * 60 * 60

    static let auraCheckInterval: TimeInterval = 6 * 60 * 60

    static func shouldCheckNow(enabled: Bool,
                               lastCheckedAt: TimeInterval,
                               now: TimeInterval,
                               interval: TimeInterval = checkInterval) -> Bool {
        guard enabled else { return false }
        if lastCheckedAt <= 0 { return true }
        if now < lastCheckedAt { return true }
        return now - lastCheckedAt >= interval
    }

    static func shouldPost(latest: String, current: String, lastPostedVersion: String?) -> Bool {
        guard VersionCheck.isNewer(latest, than: current) else { return false }
        return latest != lastPostedVersion
    }

    static func shouldPruneAnnouncement(lastPostedVersion: String?, current: String) -> Bool {
        guard let posted = lastPostedVersion, !posted.isEmpty else { return false }
        return !VersionCheck.isNewer(posted, than: current)
    }

    static func composeMessage(body: String, sideload: String?, notes: String) -> String {
        var s = body
        if let sideload, !sideload.isEmpty { s += " " + sideload }
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { s += "\n\n" + trimmed }
        return s
    }
}

enum UpdateWatch {

    enum Keys {

        static let enabled = "updates.autoCheck"
        static let lastCheckedAt = "updates.lastCheckedAt"
        static let lastPostedVersion = "updates.lastPostedVersion"
    }

    static var installedVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? AppChangelog.currentVersion
    }

    @MainActor private static var inFlight = false

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Keys.enabled) as? Bool ?? UpdateAvailability.defaultEnabled
    }

    @MainActor
    static func runIfDue(currentVersion: String, sideloadHint: Bool, now: Date = Date()) {
        #if os(iOS)
        runAuraIfDue(now: now)
        return
        #endif
        let d = UserDefaults.standard

        if UpdateAvailability.shouldPruneAnnouncement(
            lastPostedVersion: d.string(forKey: Keys.lastPostedVersion), current: currentVersion) {
            for item in UpdateStore.shared.items where item.kind == .newVersion {
                UpdateStore.shared.remove(item.id)
            }
            d.removeObject(forKey: Keys.lastPostedVersion)
        }
        guard !inFlight else { return }
        guard UpdateAvailability.shouldCheckNow(enabled: isEnabled,
                                                lastCheckedAt: d.double(forKey: Keys.lastCheckedAt),
                                                now: now.timeIntervalSince1970) else { return }
        inFlight = true
        Task {
            defer { inFlight = false }

            d.set(now.timeIntervalSince1970, forKey: Keys.lastCheckedAt)
            guard let release = await UpdateChecker.fetchLatest() else { return }
            guard UpdateAvailability.shouldPost(latest: release.version,
                                                current: currentVersion,
                                                lastPostedVersion: d.string(forKey: Keys.lastPostedVersion))
            else { return }
            d.set(release.version, forKey: Keys.lastPostedVersion)

            let body = String(localized: "You're on \(currentVersion). Open Settings and use Check for updates to see what's new and download \(release.version).")
            let sideload = sideloadHint
                ? String(localized: "AltStore or SideStore can install it for you automatically if you added NOOP's source; a direct .ipa still has to be signed on your device.")
                : nil
            UpdateStore.shared.post(UpdateItem(
                kind: .newVersion,
                title: String(localized: "NOOP \(release.version) is available"),
                message: UpdateAvailability.composeMessage(body: body,
                                                           sideload: sideload,
                                                           notes: release.notes)))
        }
    }
}

#if os(iOS)

extension UpdateWatch {

    static var installedBuild: Int {
        Int((Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "") ?? 0
    }

    private static let lastPostedBuildKey = "updates.aura.lastPostedBuild"
    private static let postedBuildsKey = "updates.aura.postedBuilds"

    @MainActor
    static func runAuraIfDue(now: Date) {
        let d = UserDefaults.standard
        let installed = installedBuild

        var posted = d.dictionary(forKey: postedBuildsKey) as? [String: Int] ?? [:]
        for item in UpdateStore.shared.items where item.kind == .newVersion {
            if let build = posted[item.id.uuidString], build > installed { continue }
            UpdateStore.shared.remove(item.id)
            posted[item.id.uuidString] = nil
        }
        d.set(posted, forKey: postedBuildsKey)
        Task { await checkAura(now: now) }
    }

    @MainActor
    static func checkAura(now: Date) async {
        let d = UserDefaults.standard
        guard !inFlight else { return }
        guard UpdateAvailability.shouldCheckNow(enabled: isEnabled,
                                                lastCheckedAt: d.double(forKey: Keys.lastCheckedAt),
                                                now: now.timeIntervalSince1970,
                                                interval: UpdateAvailability.auraCheckInterval) else { return }
        inFlight = true
        defer { inFlight = false }
        d.set(now.timeIntervalSince1970, forKey: Keys.lastCheckedAt)
        let installed = installedBuild
        let center = NoopUpdateCenter.shared
        await center.refresh()
        let releases = AuraRelease.onChannel(center.releases, betas: center.betas)
        let lastPosted = d.integer(forKey: lastPostedBuildKey)
        var posted = d.dictionary(forKey: postedBuildsKey) as? [String: Int] ?? [:]
        for release in AuraRelease.announcements(releases, installedBuild: installed).reversed()
        where release.build > lastPosted {

            for item in UpdateStore.shared.items where item.kind == .newVersion {
                let isBeta = item.title.contains("Beta")
                if isBeta == release.prerelease { UpdateStore.shared.remove(item.id); posted[item.id.uuidString] = nil }
            }
            let item = UpdateItem(kind: .newVersion, title: title(release),
                                  message: message(release), deepLink: "\(buildLinkPrefix)\(release.build)",
                                  priority: release.prerelease ? .normal : .high)
            UpdateStore.shared.post(item)
            posted[item.id.uuidString] = release.build
            d.set(max(d.integer(forKey: lastPostedBuildKey), release.build), forKey: lastPostedBuildKey)
            notify(id: "noop.update.new.\(release.build)", title: title(release),
                   body: release.prerelease ? String(localized: "A beta to try. Tap to read what changed.") : String(localized: "Tap to read what's new and download it."))
        }
        d.set(posted, forKey: postedBuildsKey)
    }

    static let buildLinkPrefix = "aura-build:"

    @MainActor
    static func channelChanged() {
        let d = UserDefaults.standard
        if !NoopUpdateCenter.shared.betas {
            for item in UpdateStore.shared.items where item.kind == .newVersion && item.title.contains("Beta") {
                UpdateStore.shared.remove(item.id)
            }

            d.removeObject(forKey: lastPostedBuildKey)
        }
        d.set(0.0, forKey: Keys.lastCheckedAt)
        runAuraIfDue(now: Date())
    }

    static func notify(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.interruptionLevel = .active
        content.opens("inbox")
        let center = UNUserNotificationCenter.current()

        Task { @MainActor in
            let status = await center.notificationSettings().authorizationStatus
            let allowed = status == .authorized || status == .provisional || status == .ephemeral
            do {
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
                AppModel.shared?.live.append(log: allowed ? "Update notice sent: \(title)"
                                             : "Update notice not shown: notifications are off for Aura (\(status.rawValue))")
            } catch {
                AppModel.shared?.live.append(log: "Update notice refused by iOS: \(error.localizedDescription)")
            }
        }
    }

    static func title(_ r: AuraRelease) -> String {
        switch r.kind(installedVersion: installedVersion) {
        case .beta: String(localized: "Noop Aura \(r.version) Beta (\(r.build)) is out")
        case .major: String(localized: "Noop Aura \(r.version) is out, a major release")
        case .release: String(localized: "Noop Aura \(r.version) (\(r.build)) is out")
        }
    }

    static func message(_ r: AuraRelease) -> String {
        let channel = r.prerelease ? String(localized: "A beta to try. ") : ""

        let highlights = AuraReleaseNotes(body: r.notes).highlights.map(\.title)
        if !highlights.isEmpty { return channel + highlights.joined(separator: " · ") }
        let lines = AuraReleaseNotes.withoutComments(r.notes).components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != r.name && !$0.hasPrefix("Noop Aura \(r.version)") }
        var summary = lines.prefix(3).joined(separator: " ")
        if summary.count > 240 { summary = String(summary.prefix(240)).trimmingCharacters(in: .whitespaces) + "…" }
        return channel + (summary.isEmpty ? String(localized: "Tap to read what changed.") : summary)
    }
}
#endif
