import Foundation

public enum HuaweiKeys {

    public static let address = "huawei.address"

    public static let userSlot = "huawei.userSlot"

    public static let lastWeightKg = "huawei.lastWeightKg"

    public static let cak = "huawei.cak", c1 = "huawei.c1", c2 = "huawei.c2"
}

enum HuaweiAESCTR {
    static func apply(_ data: [UInt8], key: [UInt8], iv: [UInt8]) -> [UInt8]? {
        guard key.count == 16 else { return nil }
        let schedule = expandKey(key)
        var counter = Array(iv.prefix(16)) + [UInt8](repeating: 0, count: max(0, 16 - iv.count))
        var out = [UInt8]()
        out.reserveCapacity(data.count)
        var index = 0
        while index < data.count {
            let stream = encrypt(counter, schedule)
            for j in 0..<min(16, data.count - index) { out.append(data[index + j] ^ stream[j]) }
            index += 16
            var i = 15
            while i >= 0 {
                counter[i] &+= 1
                if counter[i] != 0 { break }
                i -= 1
            }
        }
        return out
    }

    private static let sbox: [UInt8] = {
        var table = [UInt8](repeating: 0, count: 256)
        var p: UInt8 = 1, q: UInt8 = 1
        repeat {
            p = p ^ (p << 1) ^ (p & 0x80 != 0 ? 0x1B : 0)
            q ^= q << 1; q ^= q << 2; q ^= q << 4
            if q & 0x80 != 0 { q ^= 0x09 }
            let x = q ^ rotl(q, 1) ^ rotl(q, 2) ^ rotl(q, 3) ^ rotl(q, 4)
            table[Int(p)] = x ^ 0x63
        } while p != 1
        table[0] = 0x63
        return table
    }()

    private static func rotl(_ x: UInt8, _ n: UInt8) -> UInt8 { (x << n) | (x >> (8 - n)) }
    private static func xtime(_ x: UInt8) -> UInt8 { (x << 1) ^ (x & 0x80 != 0 ? 0x1B : 0) }

    private static func expandKey(_ key: [UInt8]) -> [UInt8] {
        var w = key
        var rcon: UInt8 = 1
        while w.count < 176 {
            var t = Array(w[(w.count - 4)...])
            if w.count % 16 == 0 {
                t = [sbox[Int(t[1])] ^ rcon, sbox[Int(t[2])], sbox[Int(t[3])], sbox[Int(t[0])]]
                rcon = xtime(rcon)
            }
            for j in 0..<4 { w.append(w[w.count - 16] ^ t[j]) }
        }
        return w
    }

    private static func encrypt(_ block: [UInt8], _ w: [UInt8]) -> [UInt8] {
        var s = block
        for i in 0..<16 { s[i] ^= w[i] }
        for round in 1...10 {
            for i in 0..<16 { s[i] = sbox[Int(s[i])] }
            s = [s[0], s[5], s[10], s[15], s[4], s[9], s[14], s[3], s[8], s[13], s[2], s[7], s[12], s[1], s[6], s[11]]
            if round < 10 {
                for c in stride(from: 0, to: 16, by: 4) {
                    let a = s[c], b = s[c + 1], d = s[c + 2], e = s[c + 3], all = a ^ b ^ d ^ e
                    s[c] = a ^ all ^ xtime(a ^ b)
                    s[c + 1] = b ^ all ^ xtime(b ^ d)
                    s[c + 2] = d ^ all ^ xtime(d ^ e)
                    s[c + 3] = e ^ all ^ xtime(e ^ a)
                }
            }
            for i in 0..<16 { s[i] ^= w[round * 16 + i] }
        }
        return s
    }
}

func huaweiClockPayload(_ date: Date) -> [UInt8] {
    let c = Calendar(identifier: .gregorian).dateComponents(
        [.year, .month, .day, .hour, .minute, .second, .weekday], from: date)
    let year = c.year ?? 0
    return [UInt8(year & 0xFF), UInt8((year >> 8) & 0xFF), UInt8(truncatingIfNeeded: c.month ?? 0),
            UInt8(truncatingIfNeeded: c.day ?? 0), UInt8(truncatingIfNeeded: c.hour ?? 0),
            UInt8(truncatingIfNeeded: c.minute ?? 0), UInt8(truncatingIfNeeded: c.second ?? 0),
            UInt8(truncatingIfNeeded: (((c.weekday ?? 1) + 5) % 7) + 1)]
}

enum HuaweiAhCh100Wire {
    static let initialKey = ScaleBytes.hex("3DA2784AFB87B12A980FDE3456732156")
    static let initialIV = ScaleBytes.hex("4EF764322FDA7632123DEB8790FEA219")

    static let framePlain: UInt8 = 0xDB, frameEncrypted: UInt8 = 0xDC
    static let frameNotifyEncrypted: UInt8 = 0xBC, frameNotifyPlain: UInt8 = 0xBD

    static let ntfyWakeup: UInt8 = 0x00, ntfyMeasurement: UInt8 = 0x0E, ntfyMeasurement2: UInt8 = 0x8E
    static let ntfyHistory: UInt8 = 0x10, ntfyHistory2: UInt8 = 0x90, ntfyUserChanged: UInt8 = 0x20
    static let ntfyAuthResult: UInt8 = 0x26, ntfyBindOK: UInt8 = 0x27

    static let cmdSetUnit: UInt8 = 2, cmdSetClock: UInt8 = 8, cmdUserInfo: UInt8 = 9, cmdGetRecord: UInt8 = 11
    static let cmdGetVersion: UInt8 = 12, cmdFatResultAck: UInt8 = 19, cmdAuth: UInt8 = 36, cmdBindUser: UInt8 = 37

    static let userInfoTrailer = 2

    struct Measurement: Equatable {
        var userId: Int, weightTenthKg: Int, fatTenthPercent: Int, impedanceOhm: Int
        var date: Date?
        var rawDecrypted: [UInt8]
        var weightKg: Double { Double(weightTenthKg) / 10 }
        var fatPercent: Double { Double(fatTenthPercent) / 10 }
    }

    static func obfuscate(_ data: [UInt8], mac: [UInt8]) -> [UInt8] {
        guard !mac.isEmpty else { return data }
        return data.enumerated().map { $1 ^ mac[$0 % mac.count] }
    }

    static func xorChecksum(_ b: [UInt8]) -> UInt8 { b.reduce(0, ^) }

    static func buildAuthToken(userId: Int) -> [UInt8] {
        var auth: [UInt8] = [0x11, 0x22, 0x33, 0x44, 0x55, 0x00, UInt8(truncatingIfNeeded: userId)]
        auth[5] = xorChecksum(auth)
        return auth
    }

    static func deriveMagicKey(authCode: [UInt8], mac: [UInt8]) -> [UInt8]? {
        guard authCode.count == 7 else { return nil }
        return obfuscate(authCode, mac: mac) + initialKey[7...]
    }

    static func buildPlainCommand(_ cmd: UInt8, payload: [UInt8], mac: [UInt8], explicitLen: Int? = nil) -> [UInt8] {
        [framePlain, UInt8(truncatingIfNeeded: explicitLen ?? payload.count + 1), cmd] + obfuscate(payload, mac: mac)
    }

    static func buildEncryptedCommand(_ cmd: UInt8, payload: [UInt8], magicKey: [UInt8], mac: [UInt8],
                                      explicitLen: Int? = nil) -> [UInt8]? {
        guard let encrypted = HuaweiAESCTR.apply(payload, key: magicKey, iv: initialIV) else { return nil }
        return [frameEncrypted, UInt8(truncatingIfNeeded: explicitLen ?? payload.count), cmd] + obfuscate(encrypted, mac: mac)
    }

    static func deobfuscateTail(_ frame: [UInt8], mac: [UInt8]) -> [UInt8] {
        frame.count > 3 ? obfuscate(Array(frame[3...]), mac: mac) : []
    }

    static func parseMeasurement(_ d: [UInt8]) -> Measurement? {
        guard d.count >= 15, let weight = ScaleBytes.u16le(d, 1), let fat = ScaleBytes.u16le(d, 3),
              let year = ScaleBytes.u16le(d, 5), let impedance = ScaleBytes.u16le(d, 13) else { return nil }
        var c = DateComponents()
        c.year = year; c.month = min(max(Int(d[7]), 1), 12); c.day = Int(d[8])
        c.hour = Int(d[9]); c.minute = Int(d[10]); c.second = Int(d[11])
        return Measurement(userId: Int(d[0]), weightTenthKg: weight, fatTenthPercent: fat, impedanceOhm: impedance,
                           date: Calendar(identifier: .gregorian).date(from: c), rawDecrypted: d)
    }

    static func decodeFirstHalf(_ frame: [UInt8], magicKey: [UInt8], mac: [UInt8]) -> Measurement? {
        HuaweiAESCTR.apply(deobfuscateTail(frame, mac: mac), key: magicKey, iv: initialIV).flatMap(parseMeasurement)
    }

    static func macBytes(_ text: String) -> [UInt8]? {
        let clean = text.filter { $0 != ":" && $0 != "-" }
        guard clean.count == 12, clean.allSatisfy(\.isHexDigit) else { return nil }
        return ScaleBytes.hex(clean)
    }
}

struct HuaweiAhCh100Core: Sendable {
    private static let service = "FAA0", tx = "FAA1", rx = "FAA2"

    private var mac: [UInt8] = []
    private var authCode: [UInt8] = []
    private var magicKey: [UInt8]?
    private var triesAuth = 0
    private var authorised = false
    private var lastWeightTenthKg = -1
    private var pendingFirst: [UInt8]?
    private var pendingType: UInt8 = 0
    private var out = ScaleGattOutput()
    private var context = ScaleGattContext(user: ScaleUser(age: 0, male: true, heightCm: 0))

    static func matches(name: String, model: String) -> Bool {
        let cleaned = name.replacingOccurrences(of: "\u{0}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        func dropPrefix(_ p: String) -> String {
            (cleaned.hasPrefix(p) ? String(cleaned.dropFirst(p.count)) : cleaned).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func before(_ c: Character) -> String { cleaned.split(separator: c, maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? cleaned }
        return [cleaned, dropPrefix("HUAWEI "), dropPrefix("HONOR "), before("-"), before("_"), before(" ")].contains(model)
    }

    mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        guard let mac = context.saved[HuaweiKeys.address].flatMap(HuaweiAhCh100Wire.macBytes) else {
            return ScaleGattOutput(finished: true)
        }
        self.mac = mac
        authCode = HuaweiAhCh100Wire.buildAuthToken(userId: context.saved[HuaweiKeys.userSlot].flatMap(Int.init) ?? 1)
        triesAuth = 0; authorised = false; magicKey = nil; pendingFirst = nil; pendingType = 0
        return ScaleGattOutput(commands: [.subscribe(service: Self.service, characteristic: Self.rx)])
    }

    mutating func received(characteristic: String, bytes data: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        guard characteristic.uppercased() == Self.rx, data.count >= 3, !mac.isEmpty else { return ScaleGattOutput() }
        self.context = context
        out = ScaleGattOutput()
        let op = data[2]
        let tail = HuaweiAhCh100Wire.deobfuscateTail(data, mac: mac)

        switch op {
        case HuaweiAhCh100Wire.ntfyWakeup:
            if !authorised { sendAuth() }
        case HuaweiAhCh100Wire.ntfyAuthResult:
            if tail.first == 1 {
                authorised = true
                magicKey = HuaweiAhCh100Wire.deriveMagicKey(authCode: authCode, mac: mac)
                sendCmd(HuaweiAhCh100Wire.cmdSetUnit, [0x01])
                sendCmd(HuaweiAhCh100Wire.cmdSetClock, huaweiClockPayload(context.now))
                sendUserInfo()
                sendCmd(HuaweiAhCh100Wire.cmdGetVersion, [])
            } else if triesAuth < 2 {
                triesAuth += 1
                sendAuth()
            } else {

                triesAuth += 1
                sendCmd(HuaweiAhCh100Wire.cmdBindUser, authCode)
            }
        case HuaweiAhCh100Wire.ntfyBindOK:
            sendAuth()
        case HuaweiAhCh100Wire.ntfyMeasurement, HuaweiAhCh100Wire.ntfyHistory:
            guard data[0] == HuaweiAhCh100Wire.frameNotifyEncrypted else { break }
            pendingType = op
            pendingFirst = data

            if tail.count >= 15, let key = magicKey,
               let m = HuaweiAhCh100Wire.decodeFirstHalf(data, magicKey: key, mac: mac) {
                publish(m)
                pendingFirst = nil
                pendingType = 0
                if op == HuaweiAhCh100Wire.ntfyHistory { sendCmd(HuaweiAhCh100Wire.cmdGetRecord, [0x01]) }
            }
        case HuaweiAhCh100Wire.ntfyMeasurement2, HuaweiAhCh100Wire.ntfyHistory2:
            guard data[0] == HuaweiAhCh100Wire.frameNotifyEncrypted else { break }
            let first = pendingFirst, type = pendingType
            pendingFirst = nil
            pendingType = 0
            guard let first, let key = magicKey,
                  let m = HuaweiAhCh100Wire.decodeFirstHalf(first, magicKey: key, mac: mac) else { break }
            publish(m)
            if type == HuaweiAhCh100Wire.ntfyHistory { sendCmd(HuaweiAhCh100Wire.cmdGetRecord, [0x01]) }
        case HuaweiAhCh100Wire.ntfyUserChanged:
            if authorised { sendUserInfo() }
        default:
            break
        }
        return out
    }

    private mutating func publish(_ m: HuaweiAhCh100Wire.Measurement) {
        lastWeightTenthKg = m.weightTenthKg
        sendCmd(HuaweiAhCh100Wire.cmdFatResultAck, [0x00])
        guard m.weightTenthKg > 0 else { return }
        var result = ScaleMeasurement(weightKg: m.weightKg)
        result.bodyFatPercent = m.fatPercent
        result.timestamp = m.date
        if (1...3999).contains(m.impedanceOhm) { result.resistanceOhm = Double(m.impedanceOhm) }
        out.measurements.append(result)
        out.save[HuaweiKeys.lastWeightKg] = String(m.weightKg)
    }

    private mutating func sendAuth() { sendCmd(HuaweiAhCh100Wire.cmdAuth, authCode) }

    private mutating func sendCmd(_ cmd: UInt8, _ payload: [UInt8]) {
        write(HuaweiAhCh100Wire.buildPlainCommand(cmd, payload: payload, mac: mac))
    }

    private mutating func write(_ bytes: [UInt8]) {
        out.commands.append(.write(service: Self.service, characteristic: Self.tx, bytes: bytes, withResponse: true))
    }

    private mutating func sendUserInfo() {
        guard let key = magicKey else { return }
        let user = context.user
        let age = UInt8(truncatingIfNeeded: user.age) | (user.male ? 0 : 0x80)
        let height = user.heightCm.isFinite ? UInt8(truncatingIfNeeded: Int(min(max(user.heightCm, -1e9), 1e9))) : 0
        let weight = max(lastWeightTenthKg > 0 ? lastWeightTenthKg : profileWeightTenthKg(), 1)
        let payload = authCode + [age, height, 0, UInt8(weight & 0xFF), UInt8((weight >> 8) & 0xFF), 0xFF, 0xFF, 0x1C, 0xE2]
        if let frame = HuaweiAhCh100Wire.buildEncryptedCommand(
            HuaweiAhCh100Wire.cmdUserInfo, payload: payload, magicKey: key, mac: mac,
            explicitLen: payload.count - HuaweiAhCh100Wire.userInfoTrailer) {
            write(frame)
        }
    }

    private func profileWeightTenthKg() -> Int {
        if let saved = context.saved[HuaweiKeys.lastWeightKg].flatMap(Float.init), saved.isFinite, saved > 0, saved < 6000 {
            return Int(saved * 10)
        }
        let heightM = Float(context.user.heightCm) / 100
        let kg: Float = heightM.isFinite && heightM > 0.5 && heightM < 10 ? 22 * heightM * heightM : 70
        return Int(kg * 10)
    }
}

public struct HuaweiAH100Driver: ScaleGattDriver {
    public let id = "huawei-ah100", displayName = "Huawei AH100"
    var core = HuaweiAhCh100Core()
    public init() {}
    public func matches(_ ad: ScaleAdvertisement) -> Bool { HuaweiAhCh100Core.matches(name: ad.name, model: "AH100") }
    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput { core.connected(context) }
    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        core.received(characteristic: characteristic, bytes: bytes, context)
    }
}

public struct HuaweiCH100Driver: ScaleGattDriver {
    public let id = "huawei-ch100", displayName = "Huawei CH100"
    var core = HuaweiAhCh100Core()
    public init() {}
    public func matches(_ ad: ScaleAdvertisement) -> Bool { HuaweiAhCh100Core.matches(name: ad.name, model: "CH100") }
    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput { core.connected(context) }
    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        core.received(characteristic: characteristic, bytes: bytes, context)
    }
}
