import Foundation

public enum BackupSettings {

    public static let entryName = "settings.json"

    public enum Kind: Sendable {
        case int, double, string
    }

    public static let whitelist: [String: Kind] = [
        "profile.age": .int,
        "profile.sex": .string,
        "profile.weightKg": .double,
        "profile.heightCm": .double,
        "profile.waistCm": .double,
        "profile.hrMax": .int,

        "profile.zoneMode": .string,
        "profile.zonePercentEdges": .string,
        "profile.zoneBpmEdges": .string,

        "profile.hrZoneThresholds": .string,

        "profile.hrMaxSource": .string,
        "profile.hrMaxMeasuredDay": .string,
        "profile.hrMaxDeclined": .int,
        "units.system": .string,
        "units.distance": .string,
        "units.temperature": .string,
        "effort.scale": .string,
        "dayCycle.mode": .string,

        "tabs.fourth": .string,
        "today.hostedCards": .string,

        "journal.customBehaviors": .string,

        "aura.state": .string,
    ]

    public static let appleDefaultsKey: [String: String] = [
        "profile.age": "profile.age",
        "profile.sex": "profile.sex",
        "profile.weightKg": "profile.weightKg",
        "profile.heightCm": "profile.heightCm",
        "profile.waistCm": "profile.waistCm",
        "profile.hrMax": "profile.hrMaxOverride",
        "profile.zoneMode": "profile.zoneMode",
        "profile.zonePercentEdges": "profile.zonePercentEdges",
        "profile.zoneBpmEdges": "profile.zoneBpmEdges",
        "profile.hrZoneThresholds": "profile.hrZoneThresholds",
        "profile.hrMaxSource": "profile.hrMaxSource",
        "profile.hrMaxMeasuredDay": "profile.hrMaxMeasuredDay",
        "profile.hrMaxDeclined": "profile.hrMaxDeclined",
        "units.system": "units.system",
        "units.distance": "units.distance",
        "units.temperature": "units.temperature",
        "effort.scale": "effort.scale",
        "dayCycle.mode": "noop.dayCycleMode",

        "tabs.fourth": "noop.fourthTab",
        "today.hostedCards": "today.hostedCards",
    ]

    public static func snapshot(from defaults: UserDefaults) -> [String: Any] {
        var out: [String: Any] = [:]
        for (canonical, kind) in whitelist {
            guard let storageKey = appleDefaultsKey[canonical],
                  let raw = defaults.object(forKey: storageKey),
                  let coerced = coerce(raw, to: kind) else { continue }
            out[canonical] = coerced
        }
        return out
    }

    public static func apply(_ values: [String: Any], to defaults: UserDefaults) {
        for (canonical, kind) in whitelist {
            guard let raw = values[canonical],
                  let coerced = coerce(raw, to: kind),
                  let storageKey = appleDefaultsKey[canonical] else { continue }
            defaults.set(coerced, forKey: storageKey)
        }

        if values["profile.age"] != nil {
            defaults.removeObject(forKey: dobDefaultsKey)
        }
    }

    static let dobDefaultsKey = "profile.dateOfBirth"

    public static func encode(_ values: [String: Any]) -> Data? {
        var filtered: [String: Any] = [:]
        for (key, kind) in whitelist {
            guard let raw = values[key], let coerced = coerce(raw, to: kind) else { continue }
            filtered[key] = coerced
        }
        guard !filtered.isEmpty else { return nil }
        return try? JSONSerialization.data(withJSONObject: filtered, options: [.sortedKeys])
    }

    public static func decode(_ data: Data) -> [String: Any] {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        var out: [String: Any] = [:]
        for (key, kind) in whitelist {
            guard let raw = obj[key], let coerced = coerce(raw, to: kind) else { continue }
            out[key] = coerced
        }
        return out
    }

    private static func coerce(_ value: Any, to kind: Kind) -> Any? {
        switch kind {
        case .string:
            return value as? String
        case .int:
            guard let n = value as? NSNumber, !isBoolean(n) else { return nil }
            return n.intValue
        case .double:
            guard let n = value as? NSNumber, !isBoolean(n) else { return nil }
            return n.doubleValue
        }
    }

    private static func isBoolean(_ n: NSNumber) -> Bool {
#if canImport(Darwin)
        CFGetTypeID(n) == CFBooleanGetTypeID()
#else

        String(cString: n.objCType) == "c"
#endif
    }
}
