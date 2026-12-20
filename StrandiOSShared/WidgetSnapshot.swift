import Foundation

public struct NoopWidgetFamilyDefinition: Identifiable, Hashable, Sendable {
    public enum ID: String, CaseIterable, Sendable {
        case glanceable
        case liveHeartRate
        case stress
        case liftSession
        case energy
        case rings
        case sleep
        case steps
        case vitals
        case weight
        case workouts
        case train
        case consistency
        case goal
        case alarm
        case food
        case water
        case strain
        case recoveryLock, sleepScoreLock, hrvLock, restingHrLock, stressLock, strapBatteryLock
    }

    public let id: ID
    public let title: String
    public let detail: String
    public let configurationKind: String
    public let isNew: Bool

    public init(id: ID, title: String, detail: String, configurationKind: String,
                isNew: Bool = false) {
        self.id = id
        self.title = title
        self.detail = detail
        self.configurationKind = configurationKind
        self.isNew = isNew
    }
}

public enum NoopWidgetFamilyRegistry {
    public static let families: [NoopWidgetFamilyDefinition] = [
        .init(
            id: .glanceable,
            title: String(localized: "Glanceable"),
            detail: String(localized: "the night, then the day — the three faces above"),
            configurationKind: "NOOPWidget"
        ),
        .init(
            id: .liveHeartRate,
            title: String(localized: "Live heart rate"),
            detail: String(localized: "one figure, mid-session, at arm’s length"),
            configurationKind: "HeartRateWidget"
        ),
        .init(
            id: .stress,
            title: String(localized: "Stress"),
            detail: String(localized: "a word and a ladder, never a percentage"),
            configurationKind: "StressWidget"
        ),
        .init(
            id: .liftSession,
            title: String(localized: "Lift session"),
            detail: String(localized: "the next session as a name and its lines"),
            configurationKind: "LiftLiveActivity"
        ),
        .init(
            id: .energy,
            title: String(localized: "Energy"),
            detail: String(localized: "what today has cost, and where it is heading"),
            configurationKind: "EnergyWidget",
            isNew: true
        ),
        .init(
            id: .rings,
            title: String(localized: "Rings"),
            detail: String(localized: "recovery, strain and sleep seen at once"),
            configurationKind: "NOOPRingsWidget",
            isNew: true
        ),
        .init(
            id: .sleep,
            title: String(localized: "Sleep"),
            detail: String(localized: "last night against your need, stage by stage"),
            configurationKind: "SleepWidget",
            isNew: true
        ),
        .init(
            id: .steps,
            title: String(localized: "Steps"),
            detail: String(localized: "today against your target, the week beside it"),
            configurationKind: "StepsWidget",
            isNew: true
        ),
        .init(
            id: .vitals,
            title: String(localized: "Vitals"),
            detail: String(localized: "five overnight readings, each in or out of your zone"),
            configurationKind: "VitalsWidget",
            isNew: true
        ),
        .init(
            id: .weight,
            title: String(localized: "Weight"),
            detail: String(localized: "the latest weigh-in and the trend it sits on"),
            configurationKind: "WeightWidget",
            isNew: true
        ),
        .init(
            id: .workouts,
            title: String(localized: "Workouts"),
            detail: String(localized: "this week's sessions and the last one"),
            configurationKind: "WorkoutsWidget",
            isNew: true
        ),
        .init(
            id: .train,
            title: String(localized: "Train"),
            detail: String(localized: "start a sport or a routine in one tap, beside your streak"),
            configurationKind: "TrainWidget",
            isNew: true
        ),
        .init(
            id: .consistency,
            title: String(localized: "Consistency"),
            detail: String(localized: "twelve weeks of training days, rest days included"),
            configurationKind: "ConsistencyWidget",
            isNew: true
        ),
        .init(
            id: .goal,
            title: String(localized: "Goal"),
            detail: String(localized: "how far along, the verdict, and what today asks"),
            configurationKind: "GoalWidget",
            isNew: true
        ),
        .init(
            id: .alarm,
            title: String(localized: "Alarm"),
            detail: String(localized: "your next alarm on the Lock Screen and in Control Center"),
            configurationKind: "AlarmWidget",
            isNew: true
        ),
        .init(
            id: .food,
            title: String(localized: "Food"),
            detail: String(localized: "calories left of today's goal, and the protein to go"),
            configurationKind: "FoodWidget",
            isNew: true
        ),
        .init(
            id: .water,
            title: String(localized: "Water"),
            detail: String(localized: "today's water against your pace, and one tap for your usual glass"),
            configurationKind: "WaterWidget",
            isNew: true
        ),
        .init(
            id: .strain,
            title: String(localized: "Strain"),
            detail: String(localized: "today's strain as a ring on your Lock Screen"),
            configurationKind: "StrainWidget",
            isNew: true
        ),
        .init(
            id: .recoveryLock,
            title: String(localized: "Recovery"),
            detail: String(localized: "this morning's recovery as a ring on your Lock Screen"),
            configurationKind: "RecoveryLockWidget",
            isNew: true
        ),
        .init(
            id: .sleepScoreLock,
            title: String(localized: "Sleep score"),
            detail: String(localized: "last night's sleep score as a ring on your Lock Screen"),
            configurationKind: "SleepScoreLockWidget",
            isNew: true
        ),
        .init(
            id: .hrvLock,
            title: String(localized: "HRV"),
            detail: String(localized: "last night's HRV on your Lock Screen"),
            configurationKind: "HrvLockWidget",
            isNew: true
        ),
        .init(
            id: .restingHrLock,
            title: String(localized: "Resting HR"),
            detail: String(localized: "your resting heart rate on your Lock Screen"),
            configurationKind: "RestingHrLockWidget",
            isNew: true
        ),
        .init(
            id: .stressLock,
            title: String(localized: "Stress level"),
            detail: String(localized: "today's stress level as a ring on your Lock Screen"),
            configurationKind: "StressLockWidget",
            isNew: true
        ),
        .init(
            id: .strapBatteryLock,
            title: String(localized: "Strap battery"),
            detail: String(localized: "your strap's battery as a ring on your Lock Screen"),
            configurationKind: "StrapBatteryLockWidget",
            isNew: true
        ),
    ]

    public static var count: Int { families.count }

    public static func family(_ id: NoopWidgetFamilyDefinition.ID) -> NoopWidgetFamilyDefinition {

        guard let family = families.first(where: { $0.id == id }) else {
            preconditionFailure("No widget family registered for \(id.rawValue)")
        }
        return family
    }
}

public struct NoopWidgetEnergySnapshot: Codable, Equatable, Sendable {
    public var estimatedBMR24h: Int?
    public var basalBurnedSoFar: Int?
    public var activeBurnedSoFar: Int?
    public var totalBurnedSoFar: Int?
    public var projectedLow: Int?
    public var projectedHigh: Int?
    public var coverage: Double?
    public var source: String?

    public var profileConfirmed: Bool?

    public init(estimatedBMR24h: Int? = nil, basalBurnedSoFar: Int? = nil,
                activeBurnedSoFar: Int? = nil, totalBurnedSoFar: Int? = nil,
                projectedLow: Int? = nil, projectedHigh: Int? = nil,
                coverage: Double? = nil, source: String? = nil,
                profileConfirmed: Bool? = nil) {
        self.estimatedBMR24h = estimatedBMR24h
        self.basalBurnedSoFar = basalBurnedSoFar
        self.activeBurnedSoFar = activeBurnedSoFar
        self.totalBurnedSoFar = totalBurnedSoFar
        self.projectedLow = projectedLow
        self.projectedHigh = projectedHigh
        self.coverage = coverage
        self.source = source
        self.profileConfirmed = profileConfirmed
    }
}

public struct WidgetSnapshot: Codable, Equatable {

    public var recovery: Int?

    public var chargeSource: String?
    public static let intradayChargeSource = "intraday-ledger-v1"

    public static let morningRecoverySource = "morning-recovery-v1"
    public var bpm: Int?
    public var batteryPct: Int?
    public var bonded: Bool
    public var updated: Date

    public var effort: Int?
    public var rest: Int?
    public var hrv: Int?
    public var restingHr: Int?

    public var restingHrWeek: [Int?]?

    public var energy: NoopWidgetEnergySnapshot?

    public var effortDisplay: String?

    public var effortWhoop: Bool?

    public var hrSeries: [HrPoint]?

    public var stressSeries: [StressPoint]?

    public var stressDay: Int?

    public init(recovery: Int?, bpm: Int?, batteryPct: Int?, bonded: Bool, updated: Date,
                chargeSource: String? = nil,
                effort: Int? = nil, rest: Int? = nil, hrv: Int? = nil, restingHr: Int? = nil,
                restingHrWeek: [Int?]? = nil, energy: NoopWidgetEnergySnapshot? = nil,
                effortDisplay: String? = nil, effortWhoop: Bool? = nil,
                hrSeries: [HrPoint]? = nil, stressSeries: [StressPoint]? = nil,
                stressDay: Int? = nil) {
        self.recovery = recovery
        self.chargeSource = chargeSource
        self.bpm = bpm
        self.batteryPct = batteryPct
        self.bonded = bonded
        self.updated = updated
        self.effort = effort
        self.rest = rest
        self.hrv = hrv
        self.restingHr = restingHr
        self.restingHrWeek = restingHrWeek
        self.energy = energy
        self.effortDisplay = effortDisplay
        self.effortWhoop = effortWhoop
        self.hrSeries = hrSeries
        self.stressSeries = stressSeries
        self.stressDay = stressDay
    }

    public func stressCurve(now: Date = Date(), calendar: Calendar = .current) -> [StressPoint] {
        guard let stressDay, let stressSeries,
              stressDay == WidgetSnapshot.localDayNumber(now, calendar: calendar) else { return [] }
        return stressSeries
    }

    public static func localDayNumber(_ date: Date, calendar: Calendar = .current) -> Int {
        let epoch = calendar.startOfDay(for: Date(timeIntervalSince1970: 0))
        return calendar.dateComponents([.day], from: epoch,
                                       to: calendar.startOfDay(for: date)).day ?? 0
    }

    public static let suiteName: String = {
        let profileData = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }
        return resolveSuiteName(
            infoDictionary: Bundle.main.infoDictionary ?? [:],
            provisionedGroups: applicationGroups(inProfile: profileData),
            signedGroups: signedGroups,
            isGranted: isGrantedBySignature
        )
    }()

    public static let signedGroups: [String]? = {
        guard let url = Bundle.main.executableURL else { return nil }
        return applicationGroups(inSignedExecutable: url)
    }()
    public static let storageKey = "noop.widget.snapshot"

    static func isGrantedBySignature(_ group: String) -> Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
    }

    public static let sharedStorageGranted: Bool = isGrantedBySignature(suiteName)

    static func applicationGroups(inSignedExecutable url: URL) -> [String]? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        func read(_ offset: UInt64, _ count: Int) -> Data? {
            guard (try? file.seek(toOffset: offset)) != nil, let d = try? file.read(upToCount: count), d.count == count else { return nil }
            return d
        }
        func le32(_ d: Data, _ at: Int) -> UInt32 { d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: UInt32.self) } }
        func be32(_ d: Data, _ at: Int) -> UInt32 { UInt32(bigEndian: le32(d, at)) }
        guard let head = read(0, 32) else { return nil }
        var base: UInt64 = 0
        if be32(head, 0) == 0xCAFE_BABE {

            let count = Int(be32(head, 4))
            guard count > 0, count < 16, let arch = read(8, count * 20) else { return nil }
            guard let i = (0..<count).first(where: { be32(arch, $0 * 20) == 0x0100_000C }) else { return nil }
            base = UInt64(be32(arch, i * 20 + 8))
        }
        guard let mach = read(base, 32), le32(mach, 0) == 0xFEED_FACF else { return nil }
        let ncmds = Int(le32(mach, 16)), sizeofcmds = Int(le32(mach, 20))
        guard sizeofcmds > 0, sizeofcmds < 1_000_000, let cmds = read(base + 32, sizeofcmds) else { return nil }
        var at = 0, sigOffset: UInt32 = 0, sigSize: UInt32 = 0
        for _ in 0..<ncmds where at + 8 <= cmds.count {
            let cmd = le32(cmds, at), size = Int(le32(cmds, at + 4))
            if cmd == 0x1D, at + 16 <= cmds.count { sigOffset = le32(cmds, at + 8); sigSize = le32(cmds, at + 12) }
            guard size > 0 else { break }
            at += size
        }
        guard sigSize > 12, sigSize < 4_000_000, let sig = read(base + UInt64(sigOffset), Int(sigSize)),
              be32(sig, 0) == 0xFADE_0CC0 else { return nil }
        let blobs = Int(be32(sig, 8))
        for i in 0..<min(blobs, 64) where 12 + i * 8 + 8 <= sig.count {
            let offset = Int(be32(sig, 12 + i * 8 + 4))
            guard offset + 8 <= sig.count, be32(sig, offset) == 0xFADE_7171 else { continue }
            let length = Int(be32(sig, offset + 4))
            guard length > 8, offset + length <= sig.count,
                  let plist = try? PropertyListSerialization.propertyList(
                    from: sig.subdata(in: (offset + 8)..<(offset + length)), options: [], format: nil) as? [String: Any]
            else { return nil }
            return plist["com.apple.security.application-groups"] as? [String] ?? []
        }
        return nil
    }

    public static var storageDetails: [String] {
        let info = Bundle.main.infoDictionary ?? [:]
        let profileData = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }
        func list(_ groups: [String]?) -> String { groups.map { $0.isEmpty ? "none" : $0.joined(separator: ", ") } ?? "unreadable" }
        return [
            "Asked for: \((info["AppGroupIdentifier"] as? String) ?? "none")",
            "Signer list (ALTAppGroups): \(list(info["ALTAppGroups"] as? [String]))",
            "Profile: \(profileData == nil ? "no profile" : list(applicationGroups(inProfile: profileData)))",
            "Signature: \(list(signedGroups))",
            "In use: \(suiteName) (\(sharedStorageGranted ? "granted" : "not granted"))",
        ]
    }

    static func applicationGroups(inProfile data: Data?) -> [String]? {
        guard let data,
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: data.subdata(in: start.lowerBound..<end.upperBound), options: [], format: nil
              ) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else { return nil }
        return groups
    }

    static func resolveSuiteName(infoDictionary: [String: Any], provisionedGroups: [String]? = nil,
                                 signedGroups: [String]? = nil, isGranted: ((String) -> Bool)?) -> String {
        let named = resolveSuiteName(infoDictionary: infoDictionary, provisionedGroups: provisionedGroups)
        guard let isGranted, !isGranted(named) else { return named }

        let signed = (signedGroups ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasPrefix("group.") && $0.count > "group.".count }
        if !signed.isEmpty {
            let configuredName = (infoDictionary["AppGroupIdentifier"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let remapped = signed.filter { !configuredName.isEmpty && $0.hasPrefix(configuredName + ".") }.sorted()
            let ordered = signed.filter { $0 == configuredName } + remapped
                + signed.filter { $0 != configuredName && !remapped.contains($0) }.sorted()
            if let granted = ordered.first(where: isGranted) { return granted }
        }
        let configured = (infoDictionary["AppGroupIdentifier"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let listed = Set(((provisionedGroups ?? []) + (infoDictionary["ALTAppGroups"] as? [String] ?? []))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasPrefix("group.") && $0.count > "group.".count })
        let remapped = configured.isEmpty ? [] : listed.filter { $0.hasPrefix(configured + ".") }.sorted()
        let others = listed.subtracting(remapped).subtracting([configured]).sorted()
        let candidates = (configured.isEmpty ? [] : [configured]) + remapped + others
        return candidates.first(where: isGranted) ?? named
    }

    static func resolveSuiteName(infoDictionary: [String: Any], provisionedGroups: [String]? = nil) -> String {
        let configured = (infoDictionary["AppGroupIdentifier"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        func validGroups(_ groups: [String]) -> [String] {
            Array(Set(groups.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.hasPrefix("group.") && $0.count > "group.".count })).sorted()
        }
        func matchingGroup(in groups: [String]) -> String? {
            let groups = validGroups(groups)
            if let configured, !configured.isEmpty {
                if groups.contains(configured) { return configured }
                let remapped = groups.filter { $0.hasPrefix(configured + ".") }
                if remapped.count == 1 { return remapped[0] }
            }
            return groups.count == 1 ? groups[0] : nil
        }
        if let provisionedGroups {

            return matchingGroup(in: provisionedGroups) ?? configured.flatMap { $0.isEmpty ? nil : $0 }
                ?? "group.com.noopapp.noop"
        }
        if let group = matchingGroup(in: infoDictionary["ALTAppGroups"] as? [String] ?? []) {
            return group
        }
        return configured.flatMap { $0.isEmpty ? nil : $0 } ?? "group.com.noopapp.noop"
    }

    public static func assertGroupProvisioned() {
        assert(UserDefaults(suiteName: suiteName) != nil,
               "App Group '\(suiteName)' not provisioned on this target — check the entitlement.")
    }

    public static var placeholder: WidgetSnapshot {
        #if DEBUG && targetEnvironment(simulator)

        WidgetSnapshot(recovery: 72, bpm: 58, batteryPct: 84, bonded: true, updated: Date(),
                       effort: 38, rest: 81, hrv: 64, restingHr: 52,
                       restingHrWeek: [51, 54, 50, 53, 52, 50, 52],
                       energy: .init(estimatedBMR24h: 1_650, basalBurnedSoFar: 890,
                                     activeBurnedSoFar: 390, totalBurnedSoFar: 1_280,
                                     projectedLow: 1_900, projectedHigh: 2_150,
                                     coverage: 0.86, source: "strapWornTime", profileConfirmed: true),
                       effortDisplay: "38", effortWhoop: false)
        #else

        return unavailable
        #endif
    }

    static var unavailable: WidgetSnapshot {
        WidgetSnapshot(recovery: nil, bpm: nil, batteryPct: nil, bonded: false, updated: .distantPast)
    }

    public static func load() -> WidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: suiteName) else { return nil }
        noteWidgetRead(defaults)
        guard let data = defaults.data(forKey: storageKey),
              let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return nil }
        return snap.verifiedForDisplay()
    }

    static let widgetSeenKey = "noop.widget.seen"

    public enum StorageStatus: Equatable, Sendable {

        case connected(lastRead: Date)

        case notShared

        case noWidgetRead
    }

    public static func storageStatus(defaults: UserDefaults? = UserDefaults(suiteName: suiteName),
                                     granted: Bool = sharedStorageGranted) -> StorageStatus {
        guard granted else { return .notShared }
        guard let seen = defaults?.object(forKey: widgetSeenKey) as? Date else { return .noWidgetRead }
        return .connected(lastRead: seen)
    }

    static func noteWidgetRead(_ defaults: UserDefaults, now: Date = Date(),
                               isWidget: Bool = isWidgetExtension) {
        guard isWidget else { return }
        if let last = defaults.object(forKey: widgetSeenKey) as? Date, now.timeIntervalSince(last) < 60 { return }
        defaults.set(now, forKey: widgetSeenKey)
    }

    static let isWidgetExtension = Bundle.main.bundleURL.pathExtension == "appex"

    func verifiedForDisplay() -> WidgetSnapshot {
        var verified = self
        if verified.chargeSource != Self.intradayChargeSource && verified.chargeSource != Self.morningRecoverySource {
            verified.recovery = nil
        }
        return verified
    }

    public func save() {
        save(previousSeries: WidgetSnapshot.load()?.hrSeries ?? [])
    }

    public func save(previousSeries: [HrPoint]) {
        guard let defaults = UserDefaults(suiteName: WidgetSnapshot.suiteName) else { return }
        var toStore = self
        let previous = previousSeries
        let nowSec = Int64(updated.timeIntervalSince1970)
        toStore.hrSeries = bpm.map { HrTrace.append(previous, ts: nowSec, bpm: $0, nowSec: nowSec) }
            ?? HrTrace.prune(previous, nowSec: nowSec)
        guard let data = try? JSONEncoder().encode(toStore) else { return }
        defaults.set(data, forKey: WidgetSnapshot.storageKey)
    }

    static func traceNeedsPoint(previous: WidgetSnapshot?, bpm: Int?, now: Date) -> Bool {
        guard let bpm, bpm > 0 else { return false }
        guard let last = previous?.hrSeries?.last else { return true }
        return Int64(now.timeIntervalSince1970) / HrTrace.bucketSec > last.ts / HrTrace.bucketSec
    }

    static func renderedContentChanged(from previous: WidgetSnapshot?, to next: WidgetSnapshot) -> Bool {
        guard let previous else { return true }
        return previous.recovery != next.recovery
            || previous.chargeSource != next.chargeSource
            || previous.bpm != next.bpm
            || previous.batteryPct != next.batteryPct
            || previous.bonded != next.bonded
            || previous.effort != next.effort
            || previous.rest != next.rest
            || previous.hrv != next.hrv
            || previous.restingHr != next.restingHr
            || previous.restingHrWeek != next.restingHrWeek
            || previous.energy != next.energy
            || previous.effortDisplay != next.effortDisplay
            || previous.effortWhoop != next.effortWhoop

            || previous.stressSeries != next.stressSeries
            || previous.stressDay != next.stressDay
    }

    static func liveUpdateRequiresFullBuild(previous: WidgetSnapshot?, now: Date,
                                            calendar: Calendar = .current) -> Bool {
        guard let previous else { return true }
        return !calendar.isDate(previous.updated, inSameDayAs: now)
    }
}
