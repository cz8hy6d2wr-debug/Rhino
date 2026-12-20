#if os(iOS)
import UIKit
import WhoopStore

enum BackupMergeSettings {

    static func apply(_ settingsJSON: Data, to defaults: UserDefaults) {
        let backup = BackupSettings.decode(settingsJSON)
        applySettings(backup, to: defaults)
        if let joined = backup["journal.customBehaviors"] as? String {
            addJournalBehaviours(joined.split(separator: "\n").map(String.init), to: defaults)
        }
        if let aura = backup[BackupAuraState.canonicalKey] as? String {
            applyAura(BackupAuraState.decode(aura), to: defaults)
        }
    }

    private static let factory: [String: AnyHashable] = [
        "profile.age": 30, "profile.sex": "male", "profile.weightKg": 75.0, "profile.heightCm": 178.0,
        "profile.waistCm": 0.0, "profile.hrMax": 0, "profile.zoneMode": "auto",
    ]

    private static func applySettings(_ backup: [String: Any], to defaults: UserDefaults) {
        let registered = defaults.volatileDomain(forName: UserDefaults.registrationDomain)
        let wanted = backup.filter { canonical, _ in
            guard let key = BackupSettings.appleDefaultsKey[canonical] else { return false }
            guard let here = defaults.object(forKey: key) as? AnyHashable else { return true }
            return here == factory[canonical] || here == registered[key] as? AnyHashable || here == "" as AnyHashable
        }
        BackupSettings.apply(wanted, to: defaults)
    }

    private static func addJournalBehaviours(_ names: [String], to defaults: UserDefaults) {
        guard let blob = defaults.data(forKey: JournalCatalogBackupKeys.items),
              var items = try? JSONDecoder().decode([JournalCatalogItem].self, from: blob) else {
            let here = defaults.stringArray(forKey: JournalCatalogBackupKeys.legacyCustom) ?? []
            defaults.set(here + names.filter { !here.contains($0) }, forKey: JournalCatalogBackupKeys.legacyCustom)
            return
        }
        let known = Set(items.map(\.canonical))
        var next = (items.map(\.sortIndex).max() ?? -1) + 1
        for name in names where !name.isEmpty && !known.contains(name) {
            items.append(JournalCatalogItem(canonical: name, displayName: nil, kind: .bool, group: .other,
                                            sortIndex: next, hidden: false, custom: true))
            next += 1
        }
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: JournalCatalogBackupKeys.items) }
    }

    private static func applyAura(_ backup: [String: Any], to defaults: UserDefaults) {

        let pages = Set(BackupAuraState.pageLayoutKeys.map { $0.split(separator: ".").prefix(3).joined(separator: ".") })
        for page in pages where defaults.object(forKey: page) == nil && backup[page] != nil {
            for key in [page, page + ".known", page + ".version"] {
                if let value = backup[key] { defaults.set(value, forKey: key) }
            }
        }
        let pageKeys = Set(BackupAuraState.pageLayoutKeys)
        for key in BackupAuraState.keys where !pageKeys.contains(key) {
            guard let theirs = backup[key] else { continue }
            let ours = defaults.object(forKey: key)
            switch key {
            case NoopGoalsStore.storageKey:
                if let data = theirs as? Data,
                   let joined = NoopGoalsStore.merged(phone: ours as? Data, backup: data) {
                    defaults.set(joined, forKey: key)
                }

            case NoopGoalsStore.celebratedStorageKey:
                defaults.set(max(theirs as? Int ?? 0, ours as? Int ?? 0), forKey: key)
            case NoopGoalsStore.seenStreakStorageKey:
                if let count = theirs as? Int, count >= ours as? Int ?? 0 {
                    defaults.set(count, forKey: key)
                    defaults.set(backup[NoopGoalsStore.seenDayStorageKey], forKey: NoopGoalsStore.seenDayStorageKey)
                }
            case NoopGoalsStore.seenDayStorageKey:
                break
            case NoopGoalsStore.presentedStorageKey:
                let here = ours as? [String] ?? []
                defaults.set(here + (theirs as? [String] ?? []).filter { !here.contains($0) }, forKey: key)
            case NoopGoalsStore.goalMarksStorageKey:
                let here = ours as? [String: String] ?? [:]
                defaults.set(here.merging(theirs as? [String: String] ?? [:]) { mine, _ in mine }, forKey: key)
            case "noop.chest.scenesOpened":
                defaults.set(max(theirs as? Int ?? 0, ours as? Int ?? 0), forKey: key)
            case AppIconRecord.key:

                if (ours as? String ?? "").isEmpty, let name = theirs as? String, !name.isEmpty {
                    defaults.set(name, forKey: key)
                    AppIconRecord.restored(in: defaults)
                }
            default:
                if ours == nil { defaults.set(theirs, forKey: key) }
            }
        }
    }
}

enum AppIconRecord {
    static let key = "noop.appIcon"

    private static let pendingKey = "noop.appIcon.pending"
    @MainActor private static var checked = false

    static func restored(in defaults: UserDefaults) {
        if !(defaults.string(forKey: key) ?? "").isEmpty { defaults.set(true, forKey: pendingKey) }
    }

    static func chose(_ name: String?, in defaults: UserDefaults = .standard) {
        defaults.setIfChanged(name ?? "", forKey: key)
        defaults.removeIfPresent(forKey: pendingKey)
    }

    static func toApply(wanted: String?, current: String?, owned: [String]) -> String? {
        guard current == nil, let wanted, !wanted.isEmpty,
              NoopAppIconChoice.available(owned: owned).contains(where: { $0.alternateIconName == wanted })
        else { return nil }
        return wanted
    }

    @MainActor static func atLaunch(defaults: UserDefaults = .standard) {

        guard !checked, !LiveStoreReplacement.landed else { return }
        checked = true
        let current = UIApplication.shared.alternateIconName
        guard defaults.bool(forKey: pendingKey),
              let name = toApply(wanted: defaults.string(forKey: key), current: current,
                                 owned: NoopGoalsStore.shared.owned) else {
            return chose(current, in: defaults)
        }

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            UIApplication.shared.setAlternateIconName(name) { error in
                if error == nil { chose(name, in: defaults) }
            }
        }
    }
}
#endif
