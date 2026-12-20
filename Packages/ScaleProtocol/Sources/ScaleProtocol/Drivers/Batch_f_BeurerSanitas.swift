import Foundation

public struct BeurerSanitasDriver: ScaleGattDriver {
    public enum Family: Equatable, Sendable {
        case bf700Bf800RtLibra, bf710, sbf70

        public init?(name: String) {
            let n = name.lowercased()
            if ["bf-700", "beurer bf700", "bf-800", "beurer bf800", "rt-libra-b", "rt-libra-w", "libra-b", "libra-w"].contains(where: n.contains) {
                self = .bf700Bf800RtLibra
            } else if n.contains("bf700") || n.contains("beurer bf710") {
                self = .bf710
            } else if n.contains("sanitas sbf70") || n.contains("sbf75") || n.contains("aicdscale1") {
                self = .sbf70
            } else {
                return nil
            }
        }
    }

    private static let service = "FFE0", chr = "FFE1"
    private static let nibbleInit = 6, nibbleSetTime = 9
    private static let setUnit: UInt8 = 0x4D, status: UInt8 = 0x4F
    private static let userAdd: UInt8 = 0x31, userList: UInt8 = 0x33, userInfo: UInt8 = 0x34, userDetails: UInt8 = 0x36
    private static let doMeasurement: UInt8 = 0x40, getSaved: UInt8 = 0x41, savedMeasurement: UInt8 = 0x42
    private static let weightMeasurement: UInt8 = 0x58, measurement: UInt8 = 0x59
    private static let scaleAck: UInt8 = 0xF0, appAck: UInt8 = 0xF1

    private struct RemoteUser: Equatable, Sendable {
        var id: UInt64
        var name: String
        var year: Int
        var mine = false
        var isNew = false
    }

    public let id = "beurer-sanitas"
    public var displayName: String {
        switch family {
        case .bf700Bf800RtLibra: return "Beurer BF700/800 / Runtastic Libra"
        case .bf710: return "Beurer BF710"
        case .sbf70: return "Sanitas SBF70 / SilverCrest SBF75 / Crane"
        case nil: return "Beurer / Sanitas"
        }
    }

    public let family: Family?
    public var profile: ScaleUserProfile?
    public private(set) var pendingInteraction: ScaleUserInteraction?
    public private(set) var issue: ScaleUserIssue?

    private var startByte: UInt8 = 0xE7
    private var waitForDataInStep = -1
    private var step = 0
    private var remoteUsers: [RemoteUser] = []
    private var currentRemote: RemoteUser?
    private var measurementData: [UInt8]?
    private var storedData: [UInt8]?
    private var readyForData = false
    private var dataReceived = false
    private var localSaved: [String: String] = [:]

    public init(advertisedName: String = "", profile: ScaleUserProfile? = nil) {
        family = Family(name: advertisedName)
        self.profile = profile
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool { Family(name: ad.name) != nil }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        startByte = family == .bf700Bf800RtLibra ? 0xF7 : 0xE7
        remoteUsers = []
        currentRemote = nil
        measurementData = nil
        storedData = nil
        readyForData = false
        dataReceived = false
        waitForDataInStep = -1
        step = 0
        pendingInteraction = nil
        issue = nil

        var out = ScaleGattOutput(commands: [.subscribe(service: Self.service, characteristic: Self.chr)])
        proceed(to: 1, context, &out)
        return out
    }

    public mutating func received(characteristic: String, bytes d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        guard StandardWeightCore.short(characteristic) == Self.chr, let first = d.first else { return out }
        if first == alternativeStart(Self.nibbleInit) {
            waitForDataInStep = -1
            proceed(to: 2, context, &out)
            return out
        }
        guard first == startByte, d.count >= 2 else { return out }
        switch d[1] {
        case Self.userInfo: processUserInfo(d, context, &out)
        case Self.savedMeasurement: processSaved(d, context, &out)
        case Self.weightMeasurement: processWeight(d, &out)
        case Self.measurement: processMeasurement(d, context, &out)
        case Self.scaleAck: processAck(d, context, &out)
        default: break
        }
        return out
    }

    public mutating func chooseUser(remoteId: UInt64?, _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        guard step == 6, waitForDataInStep == 6, case .chooseUser? = pendingInteraction else { return out }
        if let remoteId {
            guard let i = remoteUsers.firstIndex(where: { $0.id == remoteId }) else { return out }
            pendingInteraction = nil
            remoteUsers[i].mine = true
            currentRemote = remoteUsers[i]
            save("remoteUserId", String(remoteId), &out)
            proceed(to: 7, context, &out)
        } else {
            guard let profile, !Self.scaleName(profile.name).isEmpty else {
                issue = .profileRequired
                return out
            }
            pendingInteraction = nil
            createRemoteUser(profile, context, &out)
        }
        return out
    }

    private mutating func proceed(to next: Int, _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        step = next
        switch step {
        case 1:
            waitForDataInStep = 1
            sendAlternative(Self.nibbleInit, [0x01], &out)
        case 2:
            let unix = Int(context.now.timeIntervalSince1970)
            sendAlternative(Self.nibbleSetTime, Self.be32(unix), &out)
            proceed(to: 3, context, &out)
        case 3:
            waitForDataInStep = 3
            send(Self.status, Self.encode(nil), &out)
        case 4:
            waitForDataInStep = 4
            send(Self.userList, [], &out)
        case 5:
            let start = remoteUsers.firstIndex { $0 == currentRemote }.map { $0 + 1 } ?? 0
            currentRemote = nil
            if start < remoteUsers.count, let user = remoteUsers[start...].first(where: { $0.mine }) {
                currentRemote = user
                waitForDataInStep = 5
                send(Self.getSaved, Self.encode(user), &out)
            } else {
                proceed(to: 6, context, &out)
            }
        case 6:
            if let mapped = remoteUsers.first(where: { $0.mine }) {
                currentRemote = mapped
                proceed(to: 7, context, &out)
            } else {

                waitForDataInStep = 6
                pendingInteraction = .chooseUser(slots: remoteUsers.enumerated().map {
                    ScaleUserSlot(index: $0.offset + 1, remoteId: $0.element.id, initials: $0.element.name, birthYear: $0.element.year)
                })
            }
        case 7:
            if let user = currentRemote {
                waitForDataInStep = 7
                send(Self.userDetails, Self.encode(user), &out)
            } else {
                proceed(to: 8, context, &out)
            }
        case 8:
            if let stored = storedData {
                add(stored, mine: currentRemote?.mine ?? true, context, &out)
                storedData = nil
                out.finished = true
            } else if !dataReceived, let user = currentRemote, !user.isNew {
                waitForDataInStep = 8
                send(Self.doMeasurement, Self.encode(user), &out)
            } else {
                out.finished = true
            }
        default:
            break
        }
    }

    private mutating func processUserInfo(_ d: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard d.count >= 16 else { return }
        let count = Int(d[2]), current = Int(d[3])
        if remoteUsers.count == current - 1, let uid = Self.decodeId(d, 4) {
            remoteUsers.append(RemoteUser(id: uid, name: Self.decodeString(d, 12, 3), year: 1900 + Int(d[15])))
        }
        sendAck(d, &out)
        guard current == count else { return }

        let linked = (localSaved["remoteUserId"] ?? context.saved["remoteUserId"]).flatMap(UInt64.init)
        let localName = profile.map { Self.scaleName($0.name) }
        if let i = remoteUsers.firstIndex(where: { $0.id == linked }) {
            remoteUsers[i].mine = true
        } else if let localName, !localName.isEmpty, let year = profile?.birthYear {

            let lower = localName.lowercased()
            if let i = remoteUsers.firstIndex(where: { lower.hasPrefix($0.name.lowercased()) && year == $0.year }) {
                remoteUsers[i].mine = true
            }
        }
        waitForDataInStep = -1
        proceed(to: 5, context, &out)
    }

    private mutating func processSaved(_ d: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard d.count >= 4 else { return }
        let count = Int(d[2]), current = Int(d[3])
        processData(d, firstPart: current % 2 == 1, saved: true, context, &out)
        sendAck(d, &out)
        guard current == count else { return }
        guard waitForDataInStep == 5 else {
            if waitForDataInStep >= 0 { proceed(to: max(step - 1, 1), context, &out) }
            return
        }

        readyForData = true
        waitForDataInStep = -1
        proceed(to: 6, context, &out)
    }

    private func processWeight(_ d: [UInt8], _ out: inout ScaleGattOutput) {
        guard d.count >= 5, d[2] != 0, let kg = Self.kilograms(d, 3) else { return }
        out.liveKg = kg
    }

    private mutating func processMeasurement(_ d: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard d.count >= 4 else { return }
        let count = Int(d[2]), current = Int(d[3])
        if current == 1 {
            guard let uid = Self.decodeId(d, 5) else { return }
            currentRemote = remoteUsers.first { $0.id == uid }
        } else {
            processData(d, firstPart: current == 2, saved: false, context, &out)
        }
        sendAck(d, &out)
        guard current == count else { return }

        if currentRemote != nil, readyForData {

            waitForDataInStep = -1
            proceed(to: step < 6 ? 6 : 8, context, &out)
            return
        }
        if waitForDataInStep == 6 || waitForDataInStep == 8 {
            proceed(to: step + 1, context, &out)
        } else if waitForDataInStep >= 0 {
            proceed(to: max(step - 1, 1), context, &out)
        }
    }

    private mutating func processAck(_ d: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard d.count >= 3 else { return }
        switch d[2] {
        case Self.status:
            guard d.count >= 8 else { return }
            if let unit = profile?.displayUnit, unit.rawValue != Int(d[7]) {
                send(Self.setUnit, [UInt8(unit.rawValue)], &out)
            } else {
                waitForDataInStep = -1
                proceed(to: 4, context, &out)
            }
        case Self.setUnit:
            waitForDataInStep = -1
            proceed(to: 4, context, &out)
        case Self.userList:
            guard d.count >= 5 else { return }
            if d[4] == 0 {
                waitForDataInStep = -1
                proceed(to: 5, context, &out)
            }
        case Self.getSaved:
            guard d.count >= 4 else { return }
            if d[3] == 0 {
                readyForData = true
                waitForDataInStep = -1
                proceed(to: 6, context, &out)
            }
        case Self.userAdd:
            guard d.count >= 4 else { return }
            guard d[3] == 0 else {
                issue = .registerFailed(code: Int(d[3]))
                return
            }
            guard var user = currentRemote else {
                proceed(to: 7, context, &out)
                return
            }
            user.isNew = true
            currentRemote = user
            save("remoteUserId", String(user.id), &out)
            if let stored = storedData {
                add(stored, mine: user.mine, context, &out)
                storedData = nil
            }
            readyForData = true
            pendingInteraction = .stepOnForReference
            send(Self.doMeasurement, Self.encode(user), &out)
            waitForDataInStep = 6
        case Self.doMeasurement:
            guard d.count >= 4 else { return }
            if d[3] != 0 {
                waitForDataInStep = -1
                proceed(to: 7, context, &out)
            }
        case Self.userDetails:
            waitForDataInStep = -1
            proceed(to: 8, context, &out)
        default:
            break
        }
    }

    private mutating func processData(_ d: [UInt8], firstPart: Bool, saved: Bool, _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard d.count >= 4 else { return }
        let payload = Array(d[4...])
        if firstPart {
            measurementData = payload
            return
        }
        guard let existing = measurementData else { return }
        let merged = existing + payload
        measurementData = merged

        if let user = currentRemote, readyForData || saved {
            let timestamp = Self.timestamp(merged)
            let imported = (localSaved["lastTimestamp"] ?? context.saved["lastTimestamp"]).flatMap(Int.init) ?? 0
            if !saved || (timestamp ?? 0) > imported {
                add(merged, mine: user.mine, context, &out)
                dataReceived = true
            }
            measurementData = nil
            storedData = nil
        } else if !saved {
            storedData = merged
        } else {
            measurementData = nil
        }
    }

    private mutating func add(_ b: [UInt8], mine: Bool, _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard mine, b.count >= 16, let seconds = Self.timestamp(b), let weight = Self.kilograms(b, 4),
              weight > 0, let impedance = ScaleBytes.u16be(b, 6) else { return }
        var m = ScaleMeasurement(weightKg: weight)
        m.timestamp = Date(timeIntervalSince1970: TimeInterval(seconds))
        m.bodyFatPercent = Self.positive(Self.percent(b, 8))
        m.waterPercent = Self.positive(Self.percent(b, 10))
        m.musclePercent = Self.positive(Self.percent(b, 12))
        m.boneKg = Self.positive(Self.kilograms(b, 14))
        if impedance > 0 { m.resistanceOhm = Double(impedance) }
        out.measurements.append(m)
        let imported = (localSaved["lastTimestamp"] ?? context.saved["lastTimestamp"]).flatMap(Int.init) ?? 0
        if seconds > imported { save("lastTimestamp", String(seconds), &out) }
    }

    private mutating func save(_ key: String, _ value: String, _ out: inout ScaleGattOutput) {
        localSaved[key] = value
        out.save[key] = value
    }

    private static func positive(_ value: Double?) -> Double? {
        guard let value, value > 0 else { return nil }
        return value
    }

    private static func timestamp(_ b: [UInt8]) -> Int? { ScaleBytes.u32be(b, 0).map { $0 & 0x7FFF_FFFF } }

    private static func kilograms(_ b: [UInt8], _ i: Int) -> Double? {
        ScaleBytes.u16be(b, i).map { Double($0) * 50 / 1000 }
    }

    private static func percent(_ b: [UInt8], _ i: Int) -> Double? {
        ScaleBytes.u16be(b, i).map { Double($0) / 10 }
    }

    private static func decodeId(_ b: [UInt8], _ i: Int) -> UInt64? {
        guard let high = ScaleBytes.u32be(b, i), let low = ScaleBytes.u32be(b, i + 4) else { return nil }
        return UInt64(high) << 32 | UInt64(low)
    }

    private static func encode(_ user: RemoteUser?) -> [UInt8] {
        let id = user?.id ?? 0
        return (0..<8).map { UInt8(truncatingIfNeeded: id >> (56 - UInt64($0) * 8)) }
    }

    private static func be32(_ value: Int) -> [UInt8] {
        (0..<4).map { UInt8(truncatingIfNeeded: value >> (24 - $0 * 8)) }
    }

    private static func decodeString(_ b: [UInt8], _ offset: Int, _ maxLength: Int) -> String {
        String(decoding: b[offset..<min(offset + maxLength, b.count)].prefix { $0 != 0 }, as: UTF8.self)
    }

    private static func scaleName(_ name: String) -> String {
        name.decomposedStringWithCanonicalMapping.unicodeScalars
            .filter { $0.isASCII && (CharacterSet.alphanumerics.contains($0)) }
            .reduce(into: "") { $0.unicodeScalars.append($1) }
            .uppercased()
    }

    private func alternativeStart(_ nibble: Int) -> UInt8 { startByte & 0xF0 | UInt8(nibble & 0x0F) }

    private func write(_ bytes: [UInt8], _ out: inout ScaleGattOutput) {
        out.commands.append(.write(service: Self.service, characteristic: Self.chr, bytes: bytes, withResponse: true))
    }

    private func send(_ command: UInt8, _ parameters: [UInt8], _ out: inout ScaleGattOutput) {
        write([startByte, command] + parameters, &out)
    }

    private func sendAck(_ incoming: [UInt8], _ out: inout ScaleGattOutput) {
        guard incoming.count >= 4 else { return }
        write([startByte, Self.appAck] + incoming[1..<4], &out)
    }

    private func sendAlternative(_ nibble: Int, _ payload: [UInt8], _ out: inout ScaleGattOutput) {
        write([alternativeStart(nibble)] + payload, &out)
    }

    private mutating func createRemoteUser(_ profile: ScaleUserProfile, _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        var nick = Array(Self.scaleName(profile.name).utf8.prefix(3))
        while nick.count < 3 { nick.append(0) }
        let year = UInt8(truncatingIfNeeded: profile.birthYear - 1900)
        let month = UInt8(truncatingIfNeeded: profile.birthMonth - 1)
        let day = UInt8(truncatingIfNeeded: profile.birthDay)
        let height = UInt8(truncatingIfNeeded: Int(context.user.heightCm))
        let sex: UInt8 = context.user.male ? 0x80 : 0x00
        let activity = UInt8(truncatingIfNeeded: profile.activityLevel + 1)

        let highest = remoteUsers.isEmpty ? 100 : remoteUsers.map(\.id).max() ?? 0
        let user = RemoteUser(id: highest &+ 1, name: String(decoding: nick.prefix { $0 != 0 }, as: UTF8.self),
                              year: 1900 + Int(year), mine: true, isNew: true)
        currentRemote = user
        send(Self.userAdd, Self.encode(user) + nick + [year, month, day, height, sex | activity], &out)
    }
}
