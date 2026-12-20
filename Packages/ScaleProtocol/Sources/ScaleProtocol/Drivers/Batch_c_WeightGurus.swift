import Foundation

public struct WeightGurusA3Driver: ScaleGattDriver {
    public let id = "weightgurus-a3", displayName = "Weight Gurus Smart Scale 0376"

    private static let service = "0D005750-C36B-11E3-9C1A-0800200C9A66"
    private static let weightChar = "8A24", appendChar = "8A22", commandChar = "8A81", eventChar = "8A82"
    private static let tsOffset = 1_262_304_000
    static let passwordKey = "weightgurus/password", slotKey = "weightgurus/slot"
    private static let lastSlot = 8, defaultSlot = 1, nameLength = 18
    private static let pairingFallback: TimeInterval = 15
    private static let pendingFlush: TimeInterval = 5

    private let userName: String
    private let accountID: Int
    private let timeZone: TimeZone

    private var password: [UInt8]?
    private var storedSlot: Int?
    private var pendingWeight: ScaleMeasurement?
    private var pendingTimestamp: Int?
    private var publishedAt = Set<Int>()
    private var slotAcked = false, setupFinished = false, profileSent = false, pairing = false
    private var freeSlots = Set<Int>()
    private var slotNames: [Int: String] = [:]
    private var pairingDeadline: Date?

    public init(userName: String = "Noop", accountID: Int? = nil, timeZone: TimeZone = .current) {
        self.userName = userName
        self.accountID = accountID ?? Int.random(in: 1..<Int(Int32.max))
        self.timeZone = timeZone
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        ad.name.hasPrefix("00376B") || ad.name.hasPrefix("10376B")
    }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        password = context.saved[Self.passwordKey].flatMap(Self.hexToBytes)
        storedSlot = context.saved[Self.slotKey].flatMap { Int($0) }.flatMap { (1...Self.lastSlot).contains($0) ? $0 : nil }
        pendingWeight = nil; pendingTimestamp = nil; publishedAt = []
        slotAcked = false; setupFinished = false; profileSent = false; pairing = false
        freeSlots = []; slotNames = [:]; pairingDeadline = nil
        var c: [ScaleGattCommand] = [Self.eventChar, Self.weightChar, Self.appendChar].map { .subscribe(service: Self.service, characteristic: $0) }
        c += ["2A23", "2A24", "2A25", "2A26", "2A27", "2A28", "2A29"].filter(context.characteristics.contains)
            .map { .read(service: "180A", characteristic: $0) }
        return ScaleGattOutput(commands: c)
    }

    public mutating func received(characteristic: String, bytes d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        switch characteristic {
        case Self.eventChar: return event(d, context)
        case Self.weightChar: return weight(d, context)
        case Self.appendChar: return append(d)
        default: return ScaleGattOutput()
        }
    }

    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput {
        var o = ScaleGattOutput()
        flushPending(&o)
        if let deadline = pairingDeadline {
            if context.now >= deadline {
                pairingDeadline = nil
                o.commands.append(.disconnect)
                o.finished = true
            } else {
                o.wakeAfter = deadline.timeIntervalSince(context.now)
            }
        }
        return o
    }

    private mutating func event(_ d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        switch d.first {
        case 0xA0:
            guard d.count >= 5 else { return ScaleGattOutput() }
            let pw = Array(d[1..<5])
            password = pw
            pairing = true
            pairingDeadline = context.now.addingTimeInterval(Self.pairingFallback)

            return ScaleGattOutput(commands: [command(0x21, BatchCAd.le32(accountID))], wakeAfter: Self.pairingFallback,
                                   save: [Self.passwordKey: Self.bytesToHex(pw)])
        case 0xA1:
            guard d.count >= 5 else { return ScaleGattOutput() }
            guard let pw = password else { return ScaleGattOutput(commands: [.disconnect], finished: true) }
            var c = [command(0x20, Self.xor(pw, Array(d[1..<5])))]
            if !pairing {
                c.append(command(0x02, BatchCAd.le32(deviceTime(context.now))))
                if let slot = storedSlot { c += profile(slot, context.user) }
            }
            return ScaleGattOutput(commands: c)
        case 0x83:
            return slotStatus(d, context)
        case 0xC0:
            return ScaleGattOutput(commands: pairing ? finishSetup() : [])
        default:
            return ScaleGattOutput()
        }
    }

    private mutating func slotStatus(_ d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        guard d.count >= 2 else { return ScaleGattOutput() }
        let slot = Int(d[1])
        if !d[2...].contains(where: { $0 != 0x00 && $0 != 0x20 }) { freeSlots.insert(slot) }
        slotNames[slot] = Self.decodeSlotName(d)
        guard slot == Self.lastSlot, !slotAcked else { return ScaleGattOutput() }
        slotAcked = true

        let wanted = String(userName.prefix(Self.nameLength)).trimmingCharacters(in: .whitespaces)
        let nameMatch = !wanted.isEmpty && slotNames.values.contains { $0.caseInsensitiveCompare(wanted) == .orderedSame }
        if storedSlot == nil, !nameMatch, freeSlots.isEmpty {

            return ScaleGattOutput(commands: [.disconnect], finished: true)
        }
        let chosen = Self.chooseSlot(stored: storedSlot ?? -1, userName: userName, slotNames: slotNames, freeSlots: freeSlots)
        storedSlot = chosen
        var c = [addUser(chosen)]
        c += profile(chosen, context.user)
        c.append(command(0x02, BatchCAd.le32(deviceTime(context.now))))
        c += finishSetup()
        return ScaleGattOutput(commands: c, save: [Self.slotKey: String(chosen)])
    }

    private mutating func finishSetup() -> [ScaleGattCommand] {
        if setupFinished { return [] }
        setupFinished = true
        return [command(0x22, [])]
    }

    private mutating func weight(_ d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        guard d.count >= 5 else { return ScaleGattOutput() }
        var o = ScaleGattOutput()
        flushPending(&o)
        let flags = d[0], kg = Self.floatFrom32(d, 1)
        guard kg > 0 else { return o }
        var off = 5
        var timestamp: Int?
        if flags & 0x01 != 0 {
            guard let raw = ScaleBytes.u32le(d, off) else { return o }
            timestamp = Int(Int32(truncatingIfNeeded: raw))
            off += 4
        }
        if flags & 0x02 != 0 { off += 4 }
        var impedance: Double?
        if flags & 0x04 != 0 {
            guard off + 4 <= d.count else { return o }
            impedance = Self.floatFrom32(d, off)
            off += 4
        }
        if flags & 0x08 != 0 { off += 1 }
        var hasAppend = false
        if flags & 0x10 != 0, off < d.count { hasAppend = d[off] & 0x10 != 0 }

        var m = ScaleMeasurement(weightKg: kg)
        m.resistanceOhm = impedance
        m.timestamp = timestamp.map { Date(timeIntervalSince1970: TimeInterval(wallClock($0))) }
        if hasAppend, let timestamp {
            pendingWeight = m; pendingTimestamp = timestamp
            o.wakeAfter = Self.pendingFlush
        } else {
            publish(m, context.now, &o)
        }
        return o
    }

    private mutating func append(_ d: [UInt8]) -> ScaleGattOutput {
        var o = ScaleGattOutput()
        guard d.count >= 5, var m = pendingWeight else { return o }
        let flags = d[0]
        guard Int(Int32(truncatingIfNeeded: ScaleBytes.u32le(d, 1)!)) == pendingTimestamp else {
            flushPending(&o)
            return o
        }
        var off = 5
        if flags & 0x01 != 0 { off += 1 }
        func field(_ bit: UInt8) -> Bool { flags & bit != 0 }
        if field(0x02) {
            guard let v = ScaleBytes.u16le(d, off) else { pendingWeight = m; return o }
            m.basalMetabolismKcal = Double(v); off += 2
        }
        if field(0x04) {
            guard off + 2 <= d.count else { pendingWeight = m; return o }
            m.bodyFatPercent = Self.sfloatFrom16(d, off); off += 2
        }
        if field(0x08) {
            guard off + 2 <= d.count else { pendingWeight = m; return o }
            m.waterPercent = Self.sfloatFrom16(d, off); off += 2
        }
        if field(0x10) {
            guard off + 2 <= d.count else { pendingWeight = m; return o }
            m.visceralFat = Self.sfloatFrom16(d, off); off += 2
        }
        if field(0x20) {
            guard off + 2 <= d.count else { pendingWeight = m; return o }
            m.musclePercent = Self.sfloatFrom16(d, off); off += 2
        }
        if field(0x40) {
            guard off + 2 <= d.count else { pendingWeight = m; return o }
            m.boneKg = Self.bonePercentToKg(Self.sfloatFrom16(d, off), weightKg: m.weightKg); off += 2
        }
        pendingWeight = nil; pendingTimestamp = nil
        publish(m, nil, &o)
        return o
    }

    private mutating func flushPending(_ o: inout ScaleGattOutput) {
        if let m = pendingWeight { publish(m, nil, &o) }
        pendingWeight = nil; pendingTimestamp = nil
    }

    private mutating func publish(_ m: ScaleMeasurement, _ now: Date?, _ o: inout ScaleGattOutput) {
        if let at = (m.timestamp ?? now).map({ Int($0.timeIntervalSince1970 * 1000) }), at != 0, !publishedAt.insert(at).inserted { return }
        o.measurements.append(m)
    }

    private func command(_ opcode: UInt8, _ payload: [UInt8]) -> ScaleGattCommand {
        .write(service: Self.service, characteristic: Self.commandChar, bytes: [opcode] + payload, withResponse: true)
    }

    private func addUser(_ slot: Int) -> ScaleGattCommand {
        var name = [UInt8](repeating: 0x20, count: Self.nameLength)
        for (i, c) in userName.prefix(Self.nameLength).enumerated() {
            if let a = c.asciiValue, (0x20...0x7E).contains(a) { name[i] = a }
        }
        return command(0x03, [UInt8(slot)] + name)
    }

    private mutating func profile(_ slot: Int, _ user: ScaleUser) -> [ScaleGattCommand] {
        if profileSent { return [] }
        profileSent = true
        let h = Self.encodeHeightCm(Int(user.heightCm))
        return [command(0x51, [0x17, UInt8(slot), user.male ? 0x01 : 0x02, UInt8(truncatingIfNeeded: user.age),
                               UInt8(h & 0xFF), UInt8(h >> 8 & 0xFF), 0x00])]
    }

    private func deviceTime(_ now: Date) -> Int {
        let ms = Int(now.timeIntervalSince1970 * 1000)
        return (ms + 500) / 1000 - Self.tsOffset + timeZone.secondsFromGMT(for: now)
    }

    private func wallClock(_ seconds: Int) -> Int {
        let approx = Self.tsOffset + seconds
        return approx - timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(approx)))
    }

    static func decodeSlotName(_ frame: [UInt8]) -> String {
        guard frame.count > 2 else { return "" }
        let chars = frame[2..<min(frame.count, 2 + nameLength)].filter { (0x20...0x7E).contains($0) }
        return String(decoding: chars, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }

    static func chooseSlot(stored: Int, userName: String, slotNames: [Int: String], freeSlots: Set<Int>) -> Int {
        if (1...lastSlot).contains(stored) { return stored }
        let wanted = String(userName.prefix(nameLength)).trimmingCharacters(in: .whitespaces)
        if !wanted.isEmpty, let match = slotNames.filter({ $0.value.caseInsensitiveCompare(wanted) == .orderedSame }).keys.min() {
            return match
        }
        return freeSlots.min() ?? defaultSlot
    }

    static func encodeHeightCm(_ cm: Int) -> Int { min(max(cm, 1), 204) * 10 | 0xD000 }

    static func floatFrom32(_ d: [UInt8], _ off: Int) -> Double {
        guard off >= 0, off + 4 <= d.count else { return 0 }
        let mantissa = Int(d[off]) | Int(d[off + 1]) << 8 | Int(d[off + 2]) << 16
        return Double(mantissa) * pow(10, Double(Int8(bitPattern: d[off + 3])))
    }

    static func sfloatFrom16(_ d: [UInt8], _ off: Int) -> Double {
        guard off >= 0, off + 2 <= d.count else { return 0 }
        let raw = Int(d[off + 1]) << 8 | Int(d[off])
        var exponent = (raw & 0xF000) >> 12
        if exponent >= 0x8 { exponent -= 0x10 }
        var mantissa = raw & 0x0FFF
        if mantissa >= 0x0800 { mantissa = (raw & 0x07FF) - 0x0800 }
        return Double(mantissa) * pow(10, Double(exponent))
    }

    static func bonePercentToKg(_ percent: Double, weightKg: Double) -> Double {
        weightKg <= 0 ? 0 : percent * weightKg / 100
    }

    static func xor(_ a: [UInt8], _ b: [UInt8]) -> [UInt8] { zip(a, b).map(^) }

    static func hexToBytes(_ hex: String) -> [UInt8]? {
        let c = Array(hex)
        guard c.count % 2 == 0 else { return nil }
        var out = [UInt8]()
        for i in stride(from: 0, to: c.count, by: 2) {
            guard let v = UInt8(String(c[i...i + 1]), radix: 16) else { return nil }
            out.append(v)
        }
        return out
    }

    static func bytesToHex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }
}
