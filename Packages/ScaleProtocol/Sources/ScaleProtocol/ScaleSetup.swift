import Foundation

public struct ScaleSetupField: Equatable, Sendable {
    public let key: String
    public let title: String
    public let hint: String
    public let required: Bool
    public let secret: Bool
}

public extension ScaleCatalogEntry {

    static let allowProfileKey = "allowRegister"

    var setupFields: [ScaleSetupField] {
        let address = ScaleSetupField(key: HuaweiKeys.address, title: "Scale address",
                                      hint: "AA:BB:CC:DD:EE:FF", required: true, secret: false)
        func key(_ key: String, _ title: String) -> ScaleSetupField {
            ScaleSetupField(key: key, title: title, hint: "32 letters and numbers", required: true, secret: true)
        }
        switch id {
        case "xiaomi-s800":
            return [ScaleSetupField(key: ScaleDriverFactory.s800KeyField, title: "Scale key",
                                    hint: "32 letters and numbers", required: true, secret: true)]
        case "huawei-ah100", "huawei-ch100":
            return [address]
        case "huawei-scale-3", "huawei-scale-3-pro", "huawei-scale-2-pro", "honor-scale-2", "huawei-hagrid-wsp":
            return [address, key(HuaweiKeys.cak, "CAK key"), key(HuaweiKeys.c1, "C1 key"), key(HuaweiKeys.c2, "C2 key")]
        case "omron-wlc":
            return [ScaleSetupField(key: OmronWlcDriver.slotKey, title: "User number on the scale",
                                    hint: "Starts at 0. Leave empty to see each user's last weight first.", required: false, secret: false)]
        default:
            return []
        }
    }

    func isReady(saved: [String: String]) -> Bool {
        guard writes != .userProfile || saved[Self.allowProfileKey] == "true" else { return false }
        return setupFields.allSatisfy { !$0.required || !(saved[$0.key] ?? "").isEmpty }
    }
}

public enum ScaleDriverFactory {
    static let s800KeyField = "xiaomi-s800.bindKey"

    public static func make(_ entry: ScaleCatalogEntry, user: ScaleUser, saved: [String: String], now: Date = Date()) -> ScaleDriverInstance {
        let birthYear = Calendar(identifier: .gregorian).component(.year, from: now) - user.age
        let profile = ScaleUserProfile(name: "Noop", birthYear: birthYear, birthMonth: 7, birthDay: 1)
        switch entry.id {
        case "xiaomi-s800": return .broadcast(XiaomiS800Driver(bindKeyHex: saved[s800KeyField]))
        case "beurer-sanitas": return .gatt(BeurerSanitasDriver(profile: profile))
        case "standard-beurer-sanitas": return .gatt(StandardBeurerSanitasDriver(profile: profile))
        case "standard-weight": return .gatt(StandardWeightDriver(profile: profile))
        default: return entry.make()
        }
    }
}

public extension ScaleGattDriver {

    mutating func answerPendingUserQuestion(_ context: ScaleGattContext) -> ScaleGattOutput? {
        guard context.saved[ScaleCatalogEntry.allowProfileKey] == "true" else { return nil }
        if var driver = self as? StandardWeightDriver, case .chooseUser? = driver.pendingInteraction {
            let out = driver.chooseUser(slot: nil, context)
            self = driver as! Self
            return out
        }
        if var driver = self as? StandardBeurerSanitasDriver, case .chooseUser? = driver.pendingInteraction {
            let out = driver.chooseUser(slot: nil, context)
            self = driver as! Self
            return out
        }
        if var driver = self as? BeurerSanitasDriver, case .chooseUser? = driver.pendingInteraction {
            let out = driver.chooseUser(remoteId: nil, context)
            self = driver as! Self
            return out
        }
        return nil
    }
}
