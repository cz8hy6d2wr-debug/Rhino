#if os(iOS)
import Foundation
import SwiftUI
import WhoopProtocol

@MainActor
enum NoopDefaults {

    nonisolated static func unitSystem(for measurement: Locale.MeasurementSystem) -> UnitSystem {
        measurement == .us ? .imperial : .metric
    }

    nonisolated static var regionUnitSystem: UnitSystem { unitSystem(for: Locale.current.measurementSystem) }

    nonisolated static func register() {

        UserDefaults.standard.register(defaults: [UnitPrefs.systemKey: regionUnitSystem.rawValue, DaySky.enabledKey: true])
    }

    static var pageCatalogs: [(page: String, catalog: [NoopPageSection])] {
        [
            ("today", NoopAct2Screens.todaySections),
            ("rest", NoopAct1Screens.restSections),
            ("trends", NoopTrendsCatalog.sections),
            ("fitness", NoopFitnessSettings.Section.allCases.map { NoopPageSection(id: $0.rawValue, title: $0.title, detail: "", onByDefault: $0.onByDefault) }),
            ("recovery", NoopRecoveryPage.sections),
            ("strain", NoopStrainPage.sections)
        ]
    }

    static let lookChoiceKey = "noop.defaults.lookChoice.1219"

    static var needsLookChoice: Bool {
        guard UserDefaults.standard.string(forKey: lookChoiceKey) == nil else { return false }
        return pageCatalogs.contains { NoopPageLayout.hasArrangement(page: $0.page, catalog: $0.catalog) }
    }

    static let lookChoicePendingAtLaunch: Bool = {
        let pending = needsLookChoice
        if !pending, UserDefaults.standard.string(forKey: lookChoiceKey) == nil {
            UserDefaults.standard.set("new", forKey: lookChoiceKey)
        }
        return pending
    }()

    static func useNewLook() {
        UserDefaults.standard.set("new", forKey: lookChoiceKey)
        NoopPageLayout.resetAllToDefault(pages: pageCatalogs.map(\.page))
    }

    static func keepPages() {
        UserDefaults.standard.set("kept", forKey: lookChoiceKey)
    }
}

struct NoopNewLookCard: View {
    let onAnswer: () -> Void

    var body: some View {
        NoopNoticeCard(tint: NoopHTMLColor.blue, title: "Aura has a new default look",
                       message: "Calmer pages with the essentials first. Everything else is still one tap away in Add. Your own arrangement stays unless you switch.",
                       decline: "Keep my pages", accept: "Use the new look",
                       onDecline: {
                           NoopHaptics.play(.cancel)
                           NoopDefaults.keepPages()
                           onAnswer()
                       },
                       onAccept: {
                           NoopHaptics.play(.save)
                           noopWithAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { NoopDefaults.useNewLook() }
                           onAnswer()
                       }) {
            Image(systemName: "rectangle.stack").font(.system(size: 15, weight: .semibold))
        }
    }
}

struct NoopCycleDayCard: View {
    static let seenKey = "noop.cycleDay.cardSeen"
    static var laterThisLaunch = false

    static var isDue: Bool { !laterThisLaunch && !UserDefaults.standard.bool(forKey: seenKey) }

    let onAnswer: () -> Void

    var body: some View {
        NoopNoticeCard(tint: NoopHTMLColor.night, title: "Your day ends when you sleep",
                       message: "Not at midnight. Until you sleep, Today stays on the day you're in, so a late workout or coffee counts there. Night shifts too.",
                       decline: "Later", accept: "Got it",
                       onDecline: {
                           NoopHaptics.play(.cancel)
                           Self.laterThisLaunch = true
                           onAnswer()
                       },
                       onAccept: {
                           NoopHaptics.play(.save)
                           UserDefaults.standard.set(true, forKey: Self.seenKey)
                           onAnswer()
                       }) {
            Image(systemName: "moon.haze").font(.system(size: 15, weight: .semibold))
        }
    }
}

struct NoopBedtimeOfferCard: View {
    let onAnswer: (Bool) -> Void

    var body: some View {
        NoopNoticeCard(tint: NoopHTMLColor.night, title: "Aura has learned your nights",
                       message: "Want a quiet nudge thirty minutes before the bedtime that gets you your own sleep need? It follows your usual wake, weekday by weekday.",
                       decline: "Not now", accept: "Nudge me",
                       onDecline: {
                           NoopHaptics.play(.cancel)
                           onAnswer(false)
                       },
                       onAccept: {
                           NoopHaptics.play(.save)
                           onAnswer(true)
                       }) {
            Image(systemName: "moon.stars").font(.system(size: 15, weight: .semibold))
        }
    }
}

struct NoopNewReleaseCard: View {
    static let laterKey = "noop.update.card.later"

    static func isDue(_ release: AuraRelease?) -> Bool {
        guard let release else { return false }
        return UserDefaults.standard.integer(forKey: laterKey) < release.build
    }

    let release: AuraRelease
    let onOpen: () -> Void
    let onLater: () -> Void

    var body: some View {
        NoopNoticeCard(tint: NoopHTMLColor.blue,
                       title: String(localized: "Aura \(release.version)\(release.prerelease ? " Beta" : "") is out"),
                       message: "See what's new and download it. Install it over this one: your data stays.",
                       decline: "Later", accept: "See what's new",
                       onDecline: {
                           NoopHaptics.play(.cancel)
                           UserDefaults.standard.set(release.build, forKey: Self.laterKey)
                           onLater()
                       },
                       onAccept: {
                           NoopHaptics.play(.tick)
                           onOpen()
                       }) {
            Image(systemName: "arrow.down.circle").font(.system(size: 15, weight: .semibold))
        }
    }
}

struct NoopBackupPlaceCard: View {
    static let laterKey = "noop.backupPlace.laterAt"

    static func isDue(nights: Int, now: Date = Date()) -> Bool {
        guard nights >= 3, FolderBackup.isPhoneOnly || !FolderBackup.hasFolder else { return false }

        if FolderBackup.pickerFailed, let copy = FolderBackup.lastCopy, now.timeIntervalSince(copy) < 7 * 86_400 { return false }
        let later = UserDefaults.standard.double(forKey: laterKey)
        return later == 0 || now.timeIntervalSince1970 - later >= 7 * 86_400
    }

    let onMove: () -> Void
    let onLater: () -> Void

    var body: some View {
        NoopNoticeCard(tint: NoopHTMLColor.warm,
                       title: FolderBackup.isPhoneOnly ? "Your backups are on this phone only" : "Keep a backup",
                       message: FolderBackup.pickerFailed
                           ? "Deleting Aura deletes them too. Save a copy to iCloud Drive each week so it survives a reinstall."
                           : FolderBackup.isPhoneOnly
                           ? "Deleting Aura deletes them too. Move them to iCloud Drive so they survive a reinstall."
                           : "Choose a folder in iCloud Drive and Aura saves a backup there every day.",
                       decline: "Not now", accept: FolderBackup.pickerFailed ? "Save a copy" : FolderBackup.isPhoneOnly ? "Move now" : "Choose",
                       onDecline: {
                           NoopHaptics.play(.cancel)
                           UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.laterKey)
                           onLater()
                       },
                       onAccept: {
                           NoopHaptics.play(.tick)
                           onMove()
                       }) {
            Image(systemName: "externaldrive.badge.icloud").font(.system(size: 15, weight: .semibold))
        }
    }
}

struct NoopPairStrapCard: View {

    static var deferredThisLaunch = false

    let onPair: () -> Void
    let onLater: () -> Void

    var body: some View {
        NoopNoticeCard(tint: NoopHTMLColor.blue, title: "Pair your strap",
                       message: "Recovery, sleep and strain start from the first night you wear it.",
                       decline: "Not now", accept: "Pair",
                       onDecline: {
                           NoopHaptics.play(.cancel)
                           onLater()
                       },
                       onAccept: {
                           NoopHaptics.play(.tick)
                           onPair()
                       }) {
            NoopCanonicalGlyph(name: .watch, size: 16, color: NoopHTMLColor.canvas)
        }
    }
}
#endif
