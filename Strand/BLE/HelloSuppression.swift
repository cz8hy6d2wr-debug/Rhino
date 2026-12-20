import Foundation
import WhoopProtocol

func shouldSendClientHello(suppressedForDevice: Bool, userInitiated: Bool) -> Bool {
    !suppressedForDevice || userInitiated
}

let unansweredGiveUpThreshold = 3

func giveUpThresholdFor(authRefusal: Bool, pauseThreshold: Int) -> Int {
    authRefusal ? pauseThreshold : unansweredGiveUpThreshold
}

func giveUpSuppressesHello(authRefusal: Bool) -> Bool { !authRefusal }

func countsAsBondRefusal(
    isAuthRefusalStatus: Bool,
    helloUnacked: Bool,
    alreadyBonded: Bool,
    family: DeviceFamily
) -> Bool {
    if alreadyBonded { return false }
    if family != .whoop5 { return false }
    return isAuthRefusalStatus || helloUnacked
}

func helloSuppressionPrefKey(_ peripheralId: String?) -> String? {
    guard let raw = peripheralId?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
        return nil
    }
    return "noop.helloUnanswered.\(raw.lowercased())"
}

enum HelloSuppressionStore {
    static func suppressed(_ peripheralId: String?) -> Bool {
        guard let key = helloSuppressionPrefKey(peripheralId) else { return false }
        return UserDefaults.standard.bool(forKey: key)
    }

    static func setSuppressed(_ peripheralId: String?, _ suppressed: Bool) {
        guard let key = helloSuppressionPrefKey(peripheralId) else { return }
        if suppressed {
            UserDefaults.standard.set(true, forKey: key)
        } else {

            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

func rssiReadingIsUsable(_ rssi: Int) -> Bool { (-127...20).contains(rssi) }

func keepAliveMayRun(connected: Bool, didBond: Bool, bonded: Bool, family: DeviceFamily) -> Bool {
    guard connected else { return false }
    if didBond { return true }
    return bonded && family == .whoop5
}
