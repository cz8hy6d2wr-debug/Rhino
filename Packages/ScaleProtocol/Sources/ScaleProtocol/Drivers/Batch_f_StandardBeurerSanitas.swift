import Foundation

public enum BeurerBf1000Lib {
    public struct SegmentalFat: Equatable, Sendable {
        public let visceralFat, leftArm, rightArm, torso, leftLeg, rightLeg: Double
    }

    public struct SegmentalMuscle: Equatable, Sendable {
        public let leftArm, rightArm, torso, leftLeg, rightLeg: Double
    }

    private static func tenths(_ v: [UInt8], from offset: Int) -> [Double] {
        (0..<5).map { Double(ScaleBytes.u16le(v, offset + $0 * 2) ?? 0) * 0.1 }
    }

    public static func parseSegmentalFat(_ v: [UInt8]) -> SegmentalFat? {
        guard v.count >= 12, v[0] == 0x7E else { return nil }
        let f = tenths(v, from: 2)
        return SegmentalFat(visceralFat: Double(v[1]) * 0.1, leftArm: f[0], rightArm: f[1], torso: f[2], leftLeg: f[3], rightLeg: f[4])
    }

    public static func parseSegmentalMuscle(_ v: [UInt8]) -> SegmentalMuscle? {
        guard v.count >= 11, v[0] == 0x3E else { return nil }
        let m = tenths(v, from: 1)
        return SegmentalMuscle(leftArm: m[0], rightArm: m[1], torso: m[2], leftLeg: m[3], rightLeg: m[4])
    }
}

public struct StandardBeurerSanitasDriver: ScaleGattDriver {
    public enum Model: Equatable, Sendable {
        case bf105, bf1000, bf950, bf500, bf600

        public init?(name: String) {
            let n = name.lowercased()
            if n.contains("bf105") || n.contains("bf720") { self = .bf105 }
            else if n.contains("bf1000") { self = .bf1000 }
            else if n.contains("bf950") || n.contains("sbf77") || n.contains("sbf76") { self = .bf950 }
            else if n.contains("bf500") { self = .bf500 }
            else if n.contains("bf600") || n.contains("bf850") { self = .bf600 }
            else { return nil }
        }

        var characteristics: StandardWeightCore.VendorCharacteristics {
            switch self {
            case .bf105, .bf1000:
                return .init(service: "FFFF", userList: "0001", activity: "0004", takeMeasurement: "0006", initials: "0002", targetWeight: "0003")
            case .bf950:
                return .init(service: "FFFF", userList: "0001", activity: "0004", takeMeasurement: "0006", initials: "0002", targetWeight: nil)
            case .bf500:
                return .init(service: "FFFF", userList: "FFF1", activity: "FFF2", takeMeasurement: "FFF4", initials: nil, targetWeight: nil)
            case .bf600:
                return .init(service: "FFF0", userList: "FFF2", activity: "FFF3", takeMeasurement: "FFF4", initials: "FFF6", targetWeight: nil)
            }
        }
    }

    private static let bf1000Status = "0006", bf1000Fat = "0009", bf1000Muscle = "000A"

    public let id = "standard-beurer-sanitas", displayName = "Beurer / Sanitas"
    public let model: Model?
    private var core: StandardWeightCore
    private var slots: [ScaleUserSlot] = []
    private var ambiguous: [ScaleUserSlot] = []
    private var pendingVisceral = 0.0
    private var pendingSegmentals: [String: Double] = [:]

    public var pendingInteraction: ScaleUserInteraction? { core.interaction }
    public var issue: ScaleUserIssue? { core.issue }

    public private(set) var lastSegmentals: [String: Double] = [:]

    public init(advertisedName: String = "", profile: ScaleUserProfile? = nil) {
        model = Model(name: advertisedName)
        core = StandardWeightCore(vendor: model?.characteristics, profile: profile)
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool { Model(name: ad.name) != nil }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        core.connected(context, &out)
        if let vendor = core.vendor {
            if core.knownConsent(context) == nil {
                if model == .bf1000 {
                    slots.removeAll()
                    ambiguous.removeAll()
                }
                out.commands.append(.subscribe(service: vendor.service, characteristic: vendor.userList))
                out.commands.append(.write(service: vendor.service, characteristic: vendor.userList, bytes: [0x00], withResponse: true))
            }
            if model == .bf1000 {
                for chr in [Self.bf1000Status, Self.bf1000Fat, Self.bf1000Muscle] {
                    out.commands.append(.subscribe(service: vendor.service, characteristic: chr))
                }
            }
        }
        return StandardWeightCore.available(out, context)
    }

    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        let chr = StandardWeightCore.short(characteristic)
        if chr == core.vendor?.userList {
            if model == .bf1000 { handleBf1000UserList(bytes, context, &out) } else { handleUserList(bytes, context, &out) }
        } else if model == .bf1000, [Self.bf1000Status, Self.bf1000Fat, Self.bf1000Muscle].contains(chr) {
            handleBf1000Measurement(chr, bytes)
        } else {
            core.received(characteristic: chr, bytes: bytes, context, &out)
            attachBf1000(&out)
        }
        return StandardWeightCore.available(out, context)
    }

    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        core.flush(&out)
        attachBf1000(&out)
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

    private mutating func handleBf1000Measurement(_ chr: String, _ bytes: [UInt8]) {
        if chr == Self.bf1000Fat, let f = BeurerBf1000Lib.parseSegmentalFat(bytes) {
            if f.visceralFat > 0 { pendingVisceral = f.visceralFat }
            buffer("segmental.fat.left_arm", f.leftArm)
            buffer("segmental.fat.right_arm", f.rightArm)
            buffer("segmental.fat.torso", f.torso)
            buffer("segmental.fat.left_leg", f.leftLeg)
            buffer("segmental.fat.right_leg", f.rightLeg)
        } else if chr == Self.bf1000Muscle, let m = BeurerBf1000Lib.parseSegmentalMuscle(bytes) {
            buffer("segmental.muscle.left_arm", m.leftArm)
            buffer("segmental.muscle.right_arm", m.rightArm)
            buffer("segmental.muscle.torso", m.torso)
            buffer("segmental.muscle.left_leg", m.leftLeg)
            buffer("segmental.muscle.right_leg", m.rightLeg)
        }
    }

    private mutating func buffer(_ key: String, _ percent: Double) {
        if percent > 0 { pendingSegmentals[key] = percent }
    }

    private mutating func attachBf1000(_ out: inout ScaleGattOutput) {
        guard model == .bf1000, !out.measurements.isEmpty else { return }
        let last = out.measurements.count - 1
        if out.measurements[last].visceralFat == nil, pendingVisceral > 0 {
            out.measurements[last].visceralFat = pendingVisceral
        }
        lastSegmentals = pendingSegmentals
        pendingSegmentals = [:]
        pendingVisceral = 0
    }

    private static func latin1(_ bytes: ArraySlice<UInt8>) -> String {
        String(String.UnicodeScalarView(bytes.map { Unicode.Scalar($0) }))
    }

    private mutating func handleUserList(_ d: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard let status = d.first else { return }
        switch status {
        case 2:
            core.clearMapping(context, &out)
            core.present([])
        case 1:
            if core.knownConsent(context) == nil { core.present(slots) }
        default:
            guard d.count >= 12, let year = ScaleBytes.u16le(d, 5) else { return }
            let raw = d[2..<5]
            let initials: String
            if raw.allSatisfy({ $0 == 0xFF }) {
                initials = "unknown"
            } else {
                initials = Self.latin1(raw.prefix { $0 != 0 })
            }
            slots.append(ScaleUserSlot(index: Int(d[1]), initials: initials, birthYear: year, birthMonth: Int(d[7]),
                                       birthDay: Int(d[8]), heightCm: Int(d[9]), male: d[10] == 0, activityLevel: Int(d[11]) - 1))
        }
    }

    private mutating func handleBf1000UserList(_ d: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard let first = d.first else { return }
        if d.count == 1 {
            if first == 2, slots.isEmpty, ambiguous.isEmpty {
                core.clearMapping(context, &out)
                core.present([])
            } else if first == 1 || first == 2 {
                resolveAmbiguous()
                if core.knownConsent(context) == nil { core.present(slots.sorted { $0.index < $1.index }) }
            }
            return
        }
        guard let parsed = Self.parseBf1000User(d) else { return }
        if parsed.authoritative { upsert(parsed.slot) } else { ambiguous.append(parsed.slot) }
    }

    private static func parseBf1000User(_ d: [UInt8]) -> (slot: ScaleUserSlot, authoritative: Bool)? {
        guard d.count >= 12, let year = ScaleBytes.u16le(d, 5) else { return nil }
        let authoritative = d[1] > 0
        let index: Int
        if authoritative {
            index = Int(d[1])
        } else if d[0] > 0, d[1] == 0 {

            index = Int(d[0])
        } else {
            return nil
        }
        let raw = d[2..<5]
        var initials = "unknown"
        if !raw.allSatisfy({ $0 == 0xFF }) {
            let text = String(decoding: raw.map { $0 < 0x80 ? $0 : 0xEF }, as: UTF8.self)
            let kept = String(text.filter { $0.isLetter || $0.isNumber }.prefix(3))
            if !kept.isEmpty { initials = kept }
        }
        return (ScaleUserSlot(index: index, initials: initials, birthYear: year, birthMonth: Int(d[7]), birthDay: Int(d[8]),
                              heightCm: Int(d[9]), male: d[10] == 0, activityLevel: Int(d[11]) - 1), authoritative)
    }

    private mutating func upsert(_ slot: ScaleUserSlot) {
        if let i = slots.firstIndex(where: { $0.index == slot.index }) { slots[i] = slot } else { slots.append(slot) }
    }

    private mutating func resolveAmbiguous() {
        for candidate in ambiguous {
            if slots.contains(where: { Self.sameProfile($0, candidate) }) { continue }
            let target = [candidate.index, candidate.index + 1]
                .filter { (1...255).contains($0) }
                .first { slot in !slots.contains { $0.index == slot } }
            if let target {
                var moved = candidate
                moved.index = target
                upsert(moved)
            }
        }
        ambiguous.removeAll()
    }

    private static func sameProfile(_ a: ScaleUserSlot, _ b: ScaleUserSlot) -> Bool {
        a.birthYear == b.birthYear && a.birthMonth == b.birthMonth && a.birthDay == b.birthDay
            && a.heightCm == b.heightCm && a.male == b.male && a.activityLevel == b.activityLevel
    }
}
