import Foundation

public struct ScaleUserProfile: Equatable, Sendable {
    public enum DisplayUnit: Int, Sendable { case kg = 1, lb = 2, st = 4 }

    public var name: String
    public var birthYear: Int
    public var birthMonth: Int
    public var birthDay: Int

    public var activityLevel: Int
    public var goalWeightKg: Double?

    public var displayUnit: DisplayUnit?

    public init(name: String, birthYear: Int, birthMonth: Int, birthDay: Int, activityLevel: Int = 0,
                goalWeightKg: Double? = nil, displayUnit: DisplayUnit? = nil) {
        self.name = name; self.birthYear = birthYear; self.birthMonth = birthMonth; self.birthDay = birthDay
        self.activityLevel = activityLevel; self.goalWeightKg = goalWeightKg; self.displayUnit = displayUnit
    }
}

public struct ScaleUserSlot: Equatable, Sendable {
    public var index: Int
    public var remoteId: UInt64?
    public var initials: String?
    public var birthYear: Int?
    public var birthMonth: Int?
    public var birthDay: Int?
    public var heightCm: Int?
    public var male: Bool?
    public var activityLevel: Int?

    public init(index: Int, remoteId: UInt64? = nil, initials: String? = nil, birthYear: Int? = nil,
                birthMonth: Int? = nil, birthDay: Int? = nil, heightCm: Int? = nil, male: Bool? = nil,
                activityLevel: Int? = nil) {
        self.index = index; self.remoteId = remoteId; self.initials = initials; self.birthYear = birthYear
        self.birthMonth = birthMonth; self.birthDay = birthDay; self.heightCm = heightCm
        self.male = male; self.activityLevel = activityLevel
    }
}

public enum ScaleUserInteraction: Equatable, Sendable {

    case chooseUser(slots: [ScaleUserSlot])

    case enterConsent(slot: Int)
    case stepOnForReference
}

public enum ScaleUserIssue: Equatable, Sendable {
    case profileRequired

    case registerFailed(code: Int)
    case consentRejected
    case noSlotChosen
}

struct StandardWeightCore: Sendable {
    struct VendorCharacteristics: Equatable, Sendable {
        var service: String
        var userList: String
        var activity: String?
        var takeMeasurement: String
        var initials: String?
        var targetWeight: String?
    }

    static let svcWeight = "181D", chrWeight = "2A9D"
    static let svcBody = "181B", chrBody = "2A9C"
    static let svcUser = "181C", chrChange = "2A99", chrControl = "2A9F"
    static let chrBirth = "2A85", chrGender = "2A8C", chrHeight = "2A8E"
    static let svcBattery = "180F", chrBattery = "2A19"
    static let svcTime = "1805", chrTime = "2A2B"
    static let svcInfo = "180A", chrMaker = "2A29", chrModel = "2A24"

    static let flushDelay: TimeInterval = 5

    var vendor: VendorCharacteristics?
    var profile: ScaleUserProfile?
    var interaction: ScaleUserInteraction?
    var issue: ScaleUserIssue?

    private var pending: ScaleMeasurement?
    private var pendingForeign = false
    private var pendingConsent: Int?
    private var newUserPending = false
    private var localSaved: [String: String] = [:]

    init(vendor: VendorCharacteristics? = nil, profile: ScaleUserProfile? = nil) {
        self.vendor = vendor; self.profile = profile
    }

    func savedInt(_ key: String, _ context: ScaleGattContext) -> Int? {
        guard let value = Int(localSaved[key] ?? context.saved[key] ?? ""), value >= 0 else { return nil }
        return value
    }

    mutating func save(_ key: String, _ value: Int, _ out: inout ScaleGattOutput) {
        localSaved[key] = String(value)
        out.save[key] = String(value)
    }

    func knownConsent(_ context: ScaleGattContext) -> Int? {
        savedInt("slot", context).flatMap { savedInt("consent.\($0)", context) }
    }

    mutating func clearMapping(_ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard let slot = savedInt("slot", context) else { return }
        save("slot", -1, &out)
        save("consent.\(slot)", -1, &out)
    }

    mutating func present(_ slots: [ScaleUserSlot]) {
        if slots.isEmpty, case .chooseUser(let shown)? = interaction, !shown.isEmpty { return }
        interaction = .chooseUser(slots: slots)
    }

    mutating func connected(_ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        out.commands += [
            .subscribe(service: Self.svcWeight, characteristic: Self.chrWeight),
            .subscribe(service: Self.svcBody, characteristic: Self.chrBody),
            .subscribe(service: Self.svcUser, characteristic: Self.chrChange),
            .subscribe(service: Self.svcUser, characteristic: Self.chrControl),
            .subscribe(service: Self.svcBattery, characteristic: Self.chrBattery),
            .write(service: Self.svcTime, characteristic: Self.chrTime, bytes: Self.timePayload(context.now), withResponse: true),
            .read(service: Self.svcInfo, characteristic: Self.chrMaker),
            .read(service: Self.svcInfo, characteristic: Self.chrModel),
            .read(service: Self.svcBattery, characteristic: Self.chrBattery),
        ]
        if let slot = savedInt("slot", context) {
            if let consent = savedInt("consent.\(slot)", context) {
                sendConsent(slot: slot, code: consent, &out)
            } else {
                interaction = .enterConsent(slot: slot)
            }
        } else {
            writeControl([0x04], &out)
        }
    }

    mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        switch characteristic {
        case Self.chrWeight:
            guard let parsed = Self.parseWeight(bytes) else { return }
            accept(parsed.measurement, slot: parsed.slot, context, &out)
        case Self.chrBody:
            guard let parsed = Self.parseBody(bytes, pendingWeight: pending?.weightKg ?? 0) else { return }
            accept(parsed.measurement, slot: parsed.slot, context, &out)
        case Self.chrControl:
            handleControl(bytes, context, &out)
        default:
            break
        }
    }

    mutating func flush(_ out: inout ScaleGattOutput) {
        guard let m = pending else { return }
        pending = nil
        publish(m, &out)
    }

    private mutating func accept(_ new: ScaleMeasurement, slot: Int?, _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {

        var foreign = false
        if let slot, slot != 0xFF, let mine = savedInt("slot", context), slot != mine { foreign = true }

        guard var previous = pending else {
            pending = new
            pendingForeign = foreign
            out.wakeAfter = Self.flushDelay
            return
        }
        Self.merge(new, into: &previous)
        pendingForeign = pendingForeign || foreign
        if previous.weightKg > 0 {
            pending = nil
            publish(previous, &out)
        } else {
            pending = previous
            out.wakeAfter = Self.flushDelay
        }
    }

    private mutating func publish(_ raw: ScaleMeasurement, _ out: inout ScaleGattOutput) {
        let foreign = pendingForeign
        pendingForeign = false
        guard !foreign, raw.weightKg > 0 else { return }
        var m = raw

        if let waterKg = m.waterPercent { m.waterPercent = waterKg / m.weightKg * 100 }
        out.measurements.append(m)
    }

    private static func merge(_ other: ScaleMeasurement, into m: inout ScaleMeasurement) {
        if m.weightKg <= 0 { m.weightKg = other.weightKg }
        m.bodyFatPercent = m.bodyFatPercent ?? other.bodyFatPercent
        m.musclePercent = m.musclePercent ?? other.musclePercent
        m.waterPercent = m.waterPercent ?? other.waterPercent
        m.resistanceOhm = m.resistanceOhm ?? other.resistanceOhm
        m.fatFreeMassKg = m.fatFreeMassKg ?? other.fatFreeMassKg
        m.boneKg = m.boneKg ?? other.boneKg
        m.timestamp = m.timestamp ?? other.timestamp
    }

    private static func positive(_ value: Double) -> Double? { value > 0 ? value : nil }

    private static func mass(_ raw: Int, kg: Bool) -> Double {
        kg ? Double(raw) * 0.005 : Double(raw) * 0.01 / 2.20462
    }

    static func dateTime(_ b: [UInt8], _ i: Int) -> Date? {
        guard i + 6 < b.count, let year = ScaleBytes.u16le(b, i) else { return nil }
        let month = Int(b[i + 2]), day = Int(b[i + 3])
        guard year != 0, month != 0, day != 0 else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        var parts = DateComponents(year: year, month: month, day: day,
                                   hour: Int(b[i + 4]), minute: Int(b[i + 5]), second: Int(b[i + 6]))
        parts.timeZone = TimeZone.current
        guard parts.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: parts)
    }

    static func parseWeight(_ v: [UInt8]) -> (measurement: ScaleMeasurement, slot: Int?)? {
        guard let flags = v.first.map(Int.init), let raw = ScaleBytes.u16le(v, 1) else { return nil }
        var offset = 3
        var m = ScaleMeasurement(weightKg: max(mass(raw, kg: flags & 0x01 == 0), 0))
        var slot: Int?
        if flags & 0x02 != 0 {
            guard offset + 7 <= v.count else { return nil }
            m.timestamp = dateTime(v, offset)
            offset += 7
        }
        if flags & 0x04 != 0 {
            guard offset < v.count else { return nil }
            slot = Int(v[offset])
            offset += 1
        }
        if flags & 0x08 != 0 {
            guard offset + 4 <= v.count else { return nil }
        }
        return (m, slot)
    }

    static func parseBody(_ v: [UInt8], pendingWeight: Double) -> (measurement: ScaleMeasurement, slot: Int?)? {
        guard v.count >= 4, let flags = ScaleBytes.u16le(v, 0), let fatRaw = ScaleBytes.u16le(v, 2) else { return nil }
        let kg = flags & 0x0001 == 0
        var offset = 4
        var slot: Int?
        var m = ScaleMeasurement(weightKg: 0)
        m.bodyFatPercent = positive(Double(fatRaw) * 0.1)

        func next() -> Int? {
            defer { offset += 2 }
            return ScaleBytes.u16le(v, offset)
        }

        if flags & 0x0002 != 0 {
            guard offset + 7 <= v.count else { return nil }
            m.timestamp = dateTime(v, offset)
            offset += 7
        }
        if flags & 0x0004 != 0 {
            guard offset < v.count else { return nil }
            slot = Int(v[offset])
            offset += 1
        }
        if flags & 0x0008 != 0 { guard next() != nil else { return nil } }
        if flags & 0x0010 != 0 {
            guard let raw = next() else { return nil }
            m.musclePercent = positive(Double(raw) * 0.1)
        }
        if flags & 0x0020 != 0 { guard next() != nil else { return nil } }
        if flags & 0x0040 != 0 { guard next() != nil else { return nil } }
        var softLean = 0.0
        if flags & 0x0080 != 0 {
            guard let raw = next() else { return nil }
            softLean = mass(raw, kg: kg)
        }
        if flags & 0x0100 != 0 {
            guard let raw = next() else { return nil }
            m.waterPercent = positive(mass(raw, kg: kg))
        }
        if flags & 0x0200 != 0 {
            guard let raw = next() else { return nil }
            m.resistanceOhm = positive(Double(raw) * 0.1)
        }
        if flags & 0x0400 != 0 {
            guard let raw = next() else { return nil }
            m.weightKg = mass(raw, kg: kg)
        } else if pendingWeight > 0 {
            m.weightKg = pendingWeight
        }
        if flags & 0x0800 != 0 { guard next() != nil else { return nil } }

        if m.weightKg > 0, let fat = m.bodyFatPercent, softLean > 0 {
            let lean = m.weightKg - m.weightKg * (fat / 100)
            m.fatFreeMassKg = positive(lean)
            m.boneKg = positive(lean - softLean)
        }
        return (m, slot)
    }

    private mutating func handleControl(_ v: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard v.count >= 3, v[0] == 0x20 else { return }
        let request = v[1], result = Int(v[2])
        switch request {
        case 0x01:
            guard result == 1, v.count >= 4 else {
                issue = .registerFailed(code: result)
                newUserPending = false
                return
            }
            let slot = Int(v[3])
            save("slot", slot, &out)
            if let code = pendingConsent { save("consent.\(slot)", code, &out) }
            let consent: Int
            if let known = savedInt("consent.\(slot)", context) {
                consent = known
            } else {
                consent = Int.random(in: 0..<10_000)
                save("consent.\(slot)", consent, &out)
            }
            sendConsent(slot: slot, code: consent, &out)
            newUserPending = true
            pendingConsent = nil
        case 0x02:
            if result == 1 {
                issue = nil
                if newUserPending {
                    interaction = .stepOnForReference
                    writeUserData(context, &out)
                    newUserPending = false
                }
                if let vendor {
                    out.commands.append(.write(service: vendor.service, characteristic: vendor.takeMeasurement, bytes: [0x00], withResponse: true))
                }
            } else if result == 5 {
                issue = .consentRejected
                if let slot = savedInt("slot", context) {
                    save("consent.\(slot)", -1, &out)
                    interaction = .enterConsent(slot: slot)
                }
            }
        case 0x04:
            guard result == 1, v.count >= 4 else {
                present([])
                return
            }
            let count = Int(v[3])
            if count > 0, v.count >= 4 + count {
                present(v[4..<(4 + count)].map { ScaleUserSlot(index: Int($0)) })
            } else {
                if savedInt("slot", context) != nil { save("slot", -1, &out) }
                present([])
            }
        default:
            break
        }
    }

    mutating func chooseUser(slot: Int?, _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard let slot else {
            guard profile != nil else {
                issue = .profileRequired
                return
            }
            interaction = nil
            let consent = Int.random(in: 0..<10_000)
            pendingConsent = consent
            writeControl([0x01, UInt8(consent & 0xFF), UInt8(consent >> 8 & 0xFF)], &out)
            return
        }
        save("slot", slot, &out)
        if let consent = savedInt("consent.\(slot)", context) {
            interaction = nil
            sendConsent(slot: slot, code: consent, &out)
        } else {
            interaction = .enterConsent(slot: slot)
        }
    }

    mutating func enterConsent(code: Int, slot: Int?, _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard (0...0xFFFF).contains(code) else { return }
        guard let target = slot ?? savedInt("slot", context) else {
            issue = .noSlotChosen
            return
        }
        interaction = nil
        if slot != nil { save("slot", target, &out) }
        save("consent.\(target)", code, &out)
        sendConsent(slot: target, code: code, &out)
    }

    private func writeControl(_ bytes: [UInt8], _ out: inout ScaleGattOutput) {
        out.commands.append(.write(service: Self.svcUser, characteristic: Self.chrControl, bytes: bytes, withResponse: true))
    }

    private func sendConsent(slot: Int, code: Int, _ out: inout ScaleGattOutput) {
        writeControl([0x02, UInt8(slot & 0xFF), UInt8(code & 0xFF), UInt8(code >> 8 & 0xFF)], &out)
    }

    private func writeUserData(_ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        func write(_ service: String, _ characteristic: String, _ bytes: [UInt8]) {
            out.commands.append(.write(service: service, characteristic: characteristic, bytes: bytes, withResponse: true))
        }
        let user = context.user
        if let profile {
            let year = profile.birthYear
            write(Self.svcUser, Self.chrBirth, [UInt8(year & 0xFF), UInt8(year >> 8 & 0xFF),
                                                UInt8(truncatingIfNeeded: profile.birthMonth), UInt8(truncatingIfNeeded: profile.birthDay)])
        }
        write(Self.svcUser, Self.chrGender, [user.male ? 0 : 1])
        let height = min(max(Int(user.heightCm), 0), 300)
        write(Self.svcUser, Self.chrHeight, [UInt8(height & 0xFF), UInt8(height >> 8)])
        write(Self.svcUser, Self.chrChange, [1, 0, 0, 0])

        guard let vendor, let profile else { return }
        if let chr = vendor.activity {
            write(vendor.service, chr, [UInt8(min(max(profile.activityLevel + 1, 1), 5))])
        }
        if let chr = vendor.initials {
            let initials = profile.name.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(3)
            if !initials.isEmpty { write(vendor.service, chr, Array(String(initials).utf8)) }
        }
        if let chr = vendor.targetWeight, let goal = profile.goalWeightKg {
            let value = Int(goal)
            write(vendor.service, chr, [UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)])
        }
    }

    static func timePayload(_ now: Date) -> [UInt8] {
        let calendar = Calendar(identifier: .gregorian)
        let c = calendar.dateComponents(in: TimeZone.current, from: now)
        let year = c.year ?? 0
        let weekday = ((c.weekday ?? 1) + 5) % 7 + 1
        return [UInt8(year & 0xFF), UInt8(year >> 8 & 0xFF), UInt8(c.month ?? 0), UInt8(c.day ?? 0),
                UInt8(c.hour ?? 0), UInt8(c.minute ?? 0), UInt8(c.second ?? 0), UInt8(weekday), 0, 0]
    }

    static func available(_ out: ScaleGattOutput, _ context: ScaleGattContext) -> ScaleGattOutput {
        guard !context.characteristics.isEmpty else { return out }
        let present = Set(context.characteristics.map { $0.uppercased() })
        var result = out
        result.commands = out.commands.filter {
            switch $0 {
            case .subscribe(_, let c), .read(_, let c), .write(_, let c, _, _): return present.contains(c)
            case .disconnect: return true
            }
        }
        return result
    }

    static func short(_ uuid: String) -> String {
        let u = uuid.uppercased()
        if u.count == 36, u.hasPrefix("0000"), u.hasSuffix("-0000-1000-8000-00805F9B34FB") {
            return String(u.dropFirst(4).prefix(4))
        }
        return u
    }
}

public struct StandardWeightDriver: ScaleGattDriver {
    public let id = "standard-weight", displayName = "Bluetooth Standard Weight Profile"
    private var core: StandardWeightCore

    public var pendingInteraction: ScaleUserInteraction? { core.interaction }
    public var issue: ScaleUserIssue? { core.issue }

    public init(profile: ScaleUserProfile? = nil) { core = StandardWeightCore(profile: profile) }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        ad.serviceUUIDs.contains { ["181D", "181B", "181C"].contains(StandardWeightCore.short($0)) }
    }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        core.connected(context, &out)
        return StandardWeightCore.available(out, context)
    }

    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        core.received(characteristic: StandardWeightCore.short(characteristic), bytes: bytes, context, &out)
        return StandardWeightCore.available(out, context)
    }

    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        core.flush(&out)
        return out
    }

    public mutating func disconnected(_ context: ScaleGattContext) -> ScaleGattOutput { timerFired(context) }

    public mutating func chooseUser(slot: Int?, _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        core.chooseUser(slot: slot, context, &out)
        return StandardWeightCore.available(out, context)
    }

    public mutating func enterConsent(code: Int, slot: Int? = nil, _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        core.enterConsent(code: code, slot: slot, context, &out)
        return StandardWeightCore.available(out, context)
    }
}
