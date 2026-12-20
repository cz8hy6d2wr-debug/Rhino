import Foundation

public enum BackupAuraState {
    public static let canonicalKey = "aura.state"

    public static let keys = [
        "noop.gear.list", "noop.gear.picks",
        "noop.sport.details",
        "noop.goals.v1", "noop.chests.presented", "noop.goals.celebrated", "noop.goals.moments",
        "noop.goals.seenStreak", "noop.goals.seenStreakDay", "noop.goals.freezeFelt", "noop.goals.freezeFirstRead",
        "noop.goals.promptDone", "noop.streaks.introSeen",
        "noop.biscuit.pokes", "noop.biscuit.toasted", "noop.flame.skin", "noop.orb.skin",
        "noop.log.pinned", "noop.log.hidden", "noop.log.cupMl", "noop.log.cupHints",
        "fitness.program.answers", "fitness.settings.v1", "noop.trends.pinnedMarkers", "fitness.soreness.v1",

        "noop.experiments.v1", "noop.nutrition.dots.percent",

        "water.ownBaseML",

        "noop.foodTracking",

        "lift.exerciseNotes",

        "noop.widget.face", "noop.chest.scenesOpened", "noop.appIcon",
        "noop.biscuit.style.name", "noop.biscuit.style.coat", "noop.biscuit.style.glow", "noop.biscuit.style.always",
        "noop.biscuit.style.autoOff", "noop.biscuit.style.temper", "noop.biscuit.style.liveliness",
        "noop.biscuit.style.haptics", "noop.biscuit.style.talk",

        "noop.nutrition.goals", "noop.sleepNeed.userMinutes", "units.skinTempDisplay",

        "noop.plans", "noop.stacks.v1", "noop.log.habits", "noop.ages.targets.v1",
    ] + pageLayoutKeys + alarmKeys

    public static let alarmKeys = [
        "behavior.smartAlarmMinutes", "behavior.smartAlarmWeekdays", "windDown.perDayWakeMinutes",
        "alarm.extraSchedules", "alarm.snoozeMinutes", "alarm.phoneRings", "alarm.strapOffsetMinutes",
        "behavior.wakeWindowMinutes",
    ]
    static let alarmOnKey = "behavior.smartAlarmEnabled"
    static let extrasKey = "alarm.extraSchedules"

    public static let pageLayoutKeys: [String] = ["today", "rest", "trends", "fitness", "you", "recovery", "strain", "nutrition"]
        .flatMap { ["noop.layout.\($0)", "noop.layout.\($0).known", "noop.layout.\($0).version"] }

    public static func encode(from defaults: UserDefaults) -> String? {
        var values: [String: Any] = [:]
        for key in keys {
            if let value = defaults.object(forKey: key) { values[key] = value }
        }
        guard !values.isEmpty,
              let data = try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        else { return nil }
        return data.base64EncodedString()
    }

    public static func apply(_ encoded: String, to defaults: UserDefaults) {
        let values = decode(encoded)
        let alarmSet = defaults.bool(forKey: alarmOnKey) || hasEnabledExtra(defaults.data(forKey: extrasKey))
        for key in keys {
            guard var value = values[key] else { continue }
            if alarmKeys.contains(key) {
                if alarmSet { continue }
                if key == extrasKey, let data = value as? Data { value = switchedOff(data) }
            }
            defaults.set(value, forKey: key)
        }
    }

    static func switchedOff(_ data: Data) -> Data {
        guard var list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return data }
        for i in list.indices { list[i]["enabled"] = false }
        return (try? JSONSerialization.data(withJSONObject: list)) ?? data
    }

    private static func hasEnabledExtra(_ data: Data?) -> Bool {
        guard let data, let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return false }
        return list.contains { ($0["enabled"] as? Bool) ?? true }
    }

    public static func decode(_ encoded: String) -> [String: Any] {
        guard let data = Data(base64Encoded: encoded),
              let values = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
        else { return [:] }
        return values
    }
}
