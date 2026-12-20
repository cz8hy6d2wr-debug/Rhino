import SwiftUI

enum CoachFeaturePrefs {
    static let enabledKey = "coach.featureEnabled"

    static var isEnabled: Bool { isEnabled(defaults: .standard) }

    static func isEnabled(defaults: UserDefaults) -> Bool {
        #if os(iOS)

        if defaults.bool(forKey: "noop.ai.companion") { return true }
        #endif
        return defaults.object(forKey: enabledKey) == nil
            ? false
            : defaults.bool(forKey: enabledKey)
    }
}

enum CoachEntryPrefs {

    static let bannerKey = "coach.entry.banner"

    static let headerIconKey = "coach.entry.headerIcon"

    static let floatingButtonKey = "coach.entry.floatingButton"

    private static let legacyModeKey = "coach.entryMode"

    static func migrateIfNeeded(defaults: UserDefaults = .standard) {
        guard let legacy = defaults.string(forKey: legacyModeKey),
              defaults.object(forKey: bannerKey) == nil,
              defaults.object(forKey: headerIconKey) == nil,
              defaults.object(forKey: floatingButtonKey) == nil else { return }
        let showedCard = legacy == "card" || legacy == "both"
        let showedButton = legacy == "button" || legacy == "both"
        defaults.set(true, forKey: bannerKey)
        defaults.set(showedCard, forKey: headerIconKey)
        defaults.set(showedButton, forKey: floatingButtonKey)
    }
}

#if os(iOS)
#endif
