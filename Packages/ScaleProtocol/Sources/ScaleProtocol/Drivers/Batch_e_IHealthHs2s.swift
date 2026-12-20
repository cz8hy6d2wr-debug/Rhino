import Foundation

enum IHealthHs2sLib {
    static let deviceByte: UInt8 = 0xA9, hdrHost: UInt8 = 0xB0, hdrScale: UInt8 = 0xA0
    static let maxChunk = 20

    static let cmdAuthR1 = 0xFA, cmdAuthFB = 0xFB, cmdAuthFC = 0xFC, cmdAuthOK = 0xFD, cmdAuthFail = 0xFE
    static let cmdDeviceInfo = 0x10, cmdUserUpdate = 0x21, cmdUserOnline = 0x23, cmdMeasureFinished = 0x24
    static let cmdOfflineData = 0x31, cmdLiveWeight = 0x40, cmdStableWeight = 0x41, cmdResult = 0x42

    enum Variant: CaseIterable, Sendable {
        case hs2s, hs2sPro, wyzeWhscl1

        var displayName: String {
            switch self {
            case .hs2s: "iHealth HS2S"
            case .hs2sPro: "iHealth HS2S Pro"
            case .wyzeWhscl1: "Wyze Scale (WHSCL1)"
            }
        }

        var protocolName: String {
            switch self {
            case .hs2s: "com.jiuan.BFSV22"
            case .hs2sPro: "com.jiuan.HS2S02"
            case .wyzeWhscl1: "com.jiuan.BFSV21"
            }
        }

        var modelKey: [UInt8]? {
            let signed: [Int8]?
            switch self {
            case .hs2s: signed = [46, -27, -49, 66, -121, 28, -10, -101, -43, 1, 4, -56, 43, -128, -126, 122]
            case .hs2sPro: signed = [-77, -55, -46, 61, 21, 95, -50, 94, 81, -25, -56, -94, -2, -44, -114, -119]
            case .wyzeWhscl1: signed = nil
            }
            return signed?.map { UInt8(bitPattern: $0) }
        }

        var impedanceCount: Int { self == .wyzeWhscl1 ? 4 : 6 }

        var hasBodyTypeByte: Bool { self == .wyzeWhscl1 }
        var userRecordHasHrFlag: Bool { self != .hs2s }

        var recordSize: Int { self == .wyzeWhscl1 ? 35 : 56 }

        var service: String { asciiUuid(protocolName) }
        var notifyChar: String { asciiUuid("sed" + protocolName.dropFirst(3)) }
        var writeChar: String { asciiUuid("rec" + protocolName.dropFirst(3)) }
    }

    static func variantForService(_ uuid: String) -> Variant? {
        Variant.allCases.first { $0.service == uuid.uppercased() }
    }

    static func asciiUuid(_ s: String) -> String {
        let h = Array(s.utf8).map { String(format: "%02X", $0) }.joined()
        let c = Array(h)
        return [c[0..<8], c[8..<12], c[12..<16], c[16..<20], c[20..<32]].map { String($0) }.joined(separator: "-")
    }

    static func buildFrame(seq: Int, cmd: Int, payload: [UInt8] = []) -> [UInt8] {
        let body = [UInt8(truncatingIfNeeded: seq >> 8), UInt8(truncatingIfNeeded: seq), deviceByte, UInt8(truncatingIfNeeded: cmd)] + payload
        return [hdrHost, UInt8(truncatingIfNeeded: body.count)] + body + [checksum(body)]
    }

    static func chunk(_ frame: [UInt8]) -> [[UInt8]] {
        stride(from: 0, to: frame.count, by: maxChunk).map { Array(frame[$0..<min($0 + maxChunk, frame.count)]) }
    }

    static func checksum(_ body: [UInt8]) -> UInt8 { body.reduce(0, &+) }

    struct Frame: Equatable, Sendable {
        var cmd: Int
        var payload: [UInt8]
    }

    struct FrameAssembler: Sendable {
        private var buf: [UInt8] = []
        private(set) var badFrames = 0

        mutating func feed(_ data: [UInt8]) -> [Frame] {
            buf += data
            var out: [Frame] = []
            while buf.count >= 2 {
                let total = Int(buf[1]) + 3
                if buf.count < total { break }
                let f = Array(buf[0..<total])
                buf.removeFirst(total)
                let body = Array(f[2..<(total - 1)])
                if body.count < 4 || IHealthHs2sLib.checksum(body) != f[total - 1] {
                    badFrames += 1
                    continue
                }
                out.append(Frame(cmd: Int(body[3]), payload: Array(body[4...])))
            }
            return out
        }

        mutating func reset() { buf = [] }
    }

    struct AuthChallenge: Equatable {
        var r2: [UInt8]
        var r1Encrypted: [UInt8]
        var seed: [UInt8]
    }

    static func parseAuthChallenge(_ payload: [UInt8]) -> AuthChallenge? {
        guard payload.count >= 52 else { return nil }
        return AuthChallenge(r2: Array(payload[0..<16]), r1Encrypted: Array(payload[16..<36]), seed: Array(payload[36..<52]))
    }

    static func deriveKey(seed: [UInt8], modelKey: [UInt8]) -> [UInt8] {
        padded(xxteaEncrypt(seed, key: modelKey), 16)
    }

    static func answerChallenge(_ challenge: AuthChallenge, r1: [UInt8], key: [UInt8]) -> [UInt8]? {
        guard let back = xxteaDecrypt(challenge.r1Encrypted, key: key), back == r1 else { return nil }
        return xxteaEncrypt(challenge.r2, key: key)
    }

    static func parseHexKey(_ hex: String) -> [UInt8]? {
        let h = hex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard h.count == 32, h.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) }) else { return nil }
        return ScaleBytes.hex(h)
    }

    private static let delta: UInt32 = 0x9E37_79B9

    static func xxteaEncrypt(_ data: [UInt8], key: [UInt8]) -> [UInt8] {
        if data.isEmpty { return data }
        var v = toWords(data, appendLength: true)
        let k = toWords(padded(key, 16), appendLength: false)
        let n = v.count - 1
        var rounds = 6 + 52 / (n + 1)
        var sum: UInt32 = 0
        var z = v[n]
        while rounds > 0 {
            rounds -= 1
            sum &+= delta
            let e = Int(sum >> 2 & 3)
            for p in 0..<n {
                v[p] &+= mx(sum, v[p + 1], z, p, e, k)
                z = v[p]
            }
            v[n] &+= mx(sum, v[0], z, n, e, k)
            z = v[n]
        }
        return toBytes(v, stripLength: false) ?? []
    }

    static func xxteaDecrypt(_ data: [UInt8], key: [UInt8]) -> [UInt8]? {
        guard !data.isEmpty, data.count % 4 == 0 else { return nil }
        var v = toWords(data, appendLength: false)
        let k = toWords(padded(key, 16), appendLength: false)
        let n = v.count - 1
        guard n >= 1 else { return nil }
        let rounds = 6 + 52 / (n + 1)
        var sum = UInt32(rounds) &* delta
        var y = v[0]
        while sum != 0 {
            let e = Int(sum >> 2 & 3)
            for p in stride(from: n, through: 1, by: -1) {
                v[p] &-= mx(sum, y, v[p - 1], p, e, k)
                y = v[p]
            }
            v[0] &-= mx(sum, y, v[n], 0, e, k)
            y = v[0]
            sum &-= delta
        }
        return toBytes(v, stripLength: true)
    }

    private static func mx(_ sum: UInt32, _ y: UInt32, _ z: UInt32, _ p: Int, _ e: Int, _ k: [UInt32]) -> UInt32 {
        let left: UInt32 = (z >> 5 ^ y << 2) &+ (y >> 3 ^ z << 4)
        let right: UInt32 = (sum ^ y) &+ (k[(p & 3) ^ e] ^ z)
        return left ^ right
    }

    private static func toWords(_ b: [UInt8], appendLength: Bool) -> [UInt32] {
        let n = (b.count + 3) / 4
        var out = [UInt32](repeating: 0, count: appendLength ? n + 1 : n)
        for i in b.indices { out[i >> 2] |= UInt32(b[i]) << UInt32((i & 3) << 3) }
        if appendLength { out[n] = UInt32(b.count) }
        return out
    }

    private static func toBytes(_ v: [UInt32], stripLength: Bool) -> [UInt8]? {
        var len = v.count << 2
        if stripLength {
            let m = Int(Int32(bitPattern: v[v.count - 1]))
            let limit = len - 4
            if m < limit - 3 || m > limit { return nil }
            len = m
        }
        return (0..<len).map { UInt8(truncatingIfNeeded: v[$0 >> 2] >> UInt32(($0 & 3) << 3)) }
    }

    static func padded(_ b: [UInt8], _ size: Int) -> [UInt8] {
        b.count >= size ? Array(b[0..<size]) : b + [UInt8](repeating: 0, count: size - b.count)
    }

    static func userIdFor(_ appUserId: Int) -> [UInt8] { Array(String(format: "openScale%07d", appUserId).utf8) }

    static func buildUserRecord(variant: Variant, userId: [UInt8], epochSeconds: Int, weightKg: Float, male: Bool,
                                age: Int, heightCm: Int, athlete: Bool = false) -> [UInt8] {
        let w = BatchEMath.clamp(BatchEMath.round(weightKg * 100), 0, 0xFFFF)
        let tail: [UInt8] = [UInt8(w >> 8), UInt8(w & 0xFF), male ? 1 : 0, UInt8(BatchEMath.clamp(age, 0, 255)),
                             UInt8(BatchEMath.clamp(heightCm, 0, 255)), 1, athlete ? 1 : 0]
        let base = padded(userId, 16) + be32(epochSeconds) + tail
        return variant.userRecordHasHrFlag ? base + [0] : base
    }

    static func offlineDataRequest(userId: [UInt8], alreadyRead: Int) -> [UInt8] {
        padded(userId, 16) + [UInt8(truncatingIfNeeded: alreadyRead >> 8), UInt8(truncatingIfNeeded: alreadyRead)]
    }

    static func be32(_ v: Int) -> [UInt8] {
        [UInt8(truncatingIfNeeded: v >> 24), UInt8(truncatingIfNeeded: v >> 16), UInt8(truncatingIfNeeded: v >> 8), UInt8(truncatingIfNeeded: v)]
    }

    struct Record: Equatable {
        var weightKg: Double
        var impedances: [Int]
        var gender: Int
        var age: Int
        var heightCm: Int
        var epochSeconds: Int
        var timeValid: Bool
        var hasBodyComposition: Bool
        var fatPercent: Double?
        var muscleKg: Double?
        var boneKg: Double?
        var waterPercent: Double?
        var proteinPercent: Double?
        var visceralFat: Double?
    }

    static func parseRecord(_ variant: Variant, _ r: [UInt8]) -> Record? {
        guard r.count >= variant.recordSize else { return nil }
        func u16(_ i: Int) -> Int { ScaleBytes.u16be(r, i) ?? 0 }
        let bodyFat = r[0] == 1
        let imp = variant.impedanceCount
        let after = 3 + imp * 2
        let time = after + 4
        var o = time + 6
        if variant.hasBodyTypeByte { o += 1 }
        var rec = Record(weightKg: Double(u16(1)) / 100, impedances: (0..<imp).map { u16(3 + $0 * 2) },
                         gender: Int(r[after + 1]), age: Int(r[after + 2]), heightCm: Int(r[after + 3]),
                         epochSeconds: ScaleBytes.u32be(r, time) ?? 0, timeValid: r[time + 4] == 1, hasBodyComposition: bodyFat)
        guard bodyFat else { return rec }
        rec.fatPercent = Double(u16(o)) / 10
        rec.muscleKg = Double(u16(o + 2)) / 10
        rec.boneKg = Double(r[o + 4]) / 10
        rec.waterPercent = Double(u16(o + 5)) / 10
        rec.proteinPercent = Double(u16(o + 7)) / 10

        rec.visceralFat = variant.hasBodyTypeByte ? nil : Double(u16(o + 13)) / 10
        return rec
    }

    static func parseResult(_ variant: Variant, _ payload: [UInt8]) -> Record? {
        guard payload.first == 0 else { return nil }
        return parseRecord(variant, Array(payload[1...]))
    }

    struct OfflineBatch: Equatable {
        var records: [Record]
        var moreAvailable: Bool
    }

    static func parseOfflineData(_ variant: Variant, _ payload: [UInt8]) -> OfflineBatch {
        guard payload.count >= 4 else { return OfflineBatch(records: [], moreAvailable: false) }
        let records: [Record] = (0..<Int(payload[2])).compactMap {
            let start = 3 + $0 * variant.recordSize
            let end = start + variant.recordSize
            return end > payload.count - 1 ? nil : parseRecord(variant, Array(payload[start..<end]))
        }
        return OfflineBatch(records: records, moreAvailable: payload.last == 1)
    }

    static func wyzeVisceralFat(weightKg: Float, fatPercent: Float, heightCm: Float) -> Float {
        let lbm: Float = weightKg * (100 - fatPercent) / 100
        let h: Float = heightCm / 100
        let bmi: Float = weightKg / (h * h)
        let raw: Float = lbm * 0.142 - 11.218 + bmi * 0.433
        return BatchEMath.clamp(Float(BatchEMath.round(raw)), 1, 59)
    }

    static func wyzeBmr(weightKg: Float, fatPercent: Float) -> Float {
        let lean: Float = 21.6 * weightKg * (100 - fatPercent) / 100
        return 370 + lean
    }

    static func measurement(_ r: Record) -> ScaleMeasurement {
        var m = ScaleMeasurement(weightKg: r.weightKg)
        if r.timeValid { m.timestamp = Date(timeIntervalSince1970: TimeInterval(r.epochSeconds)) }
        if let first = r.impedances.first { m.resistanceOhm = Double(first) }
        if r.hasBodyComposition, let fat = r.fatPercent, r.weightKg > 0 {
            m.bodyFatPercent = fat
            m.waterPercent = r.waterPercent
            if let muscle = r.muscleKg { m.musclePercent = muscle / r.weightKg * 100 }
            m.boneKg = r.boneKg
            m.fatFreeMassKg = r.weightKg * (100 - fat) / 100
            m.basalMetabolismKcal = Double(wyzeBmr(weightKg: Float(r.weightKg), fatPercent: Float(fat)))
            m.visceralFat = r.visceralFat
                ?? Double(wyzeVisceralFat(weightKg: Float(r.weightKg), fatPercent: Float(fat), heightCm: Float(r.heightCm)))
        }
        return m
    }
}

public struct IHealthHs2sDriver: ScaleGattDriver {

    public static let deviceKeySaveKey = "hs2s_device_key"
    static let userIdSaveKey = "hs2s_user_id", lastWeightSaveKey = "hs2s_last_weight", lastEpochSaveKey = "hs2s_last_epoch"
    static let disconnectDelay: TimeInterval = 1

    public enum Failure: Equatable, Sendable {
        case unknownModel, missingDeviceKey, wrongDeviceKey, rejectedByScale
    }

    public let id = "ihealth-hs2s", displayName = "iHealth HS2S / Wyze Scale"

    public private(set) var failure: Failure?

    private var variant: IHealthHs2sLib.Variant?
    private var assembler = IHealthHs2sLib.FrameAssembler()
    private var fixedR1: [UInt8]?
    private var r1: [UInt8] = []
    private var seq = 1
    private var scaleUserId: [UInt8] = []
    private var offlineRead = 0
    private var pendingOnlineUser = false
    private var highWaterAtStart = 0
    private var seenEpochs: Set<Int> = []
    private var disconnectAt: Date?

    public init() {}

    init(variant: IHealthHs2sLib.Variant?, r1: [UInt8]?) {
        self.variant = variant; fixedR1 = r1
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        if ad.serviceUUIDs.contains(where: { IHealthHs2sLib.variantForService($0) != nil }) { return true }
        let name = ad.name.uppercased()
        return name == "WHSCL1" || name.hasPrefix("HS2S")
    }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        failure = nil
        let known = Set(context.characteristics.map { $0.uppercased() })
        guard let v = variant ?? IHealthHs2sLib.Variant.allCases.first(where: { known.contains($0.notifyChar) }) else {
            failure = .unknownModel
            out.finished = true
            return out
        }
        variant = v
        seq = 1
        offlineRead = 0
        pendingOnlineUser = false
        assembler.reset()
        seenEpochs = []
        disconnectAt = nil
        highWaterAtStart = Int(context.saved[Self.lastEpochSaveKey] ?? "") ?? 0

        let slot: Int
        if let saved = context.saved[Self.userIdSaveKey].flatMap({ Int($0) }), (0...9_999_999).contains(saved) {
            slot = saved
        } else {
            slot = Int.random(in: 1...9_999_999)
            out.save[Self.userIdSaveKey] = String(slot)
        }
        scaleUserId = IHealthHs2sLib.userIdFor(slot)

        out.commands.append(.subscribe(service: v.service, characteristic: v.notifyChar))
        let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".utf8)
        r1 = fixedR1 ?? (0..<16).map { _ in alphabet.randomElement() ?? 0x61 }
        out.commands += send(v, IHealthHs2sLib.cmdAuthR1, r1)
        return out
    }

    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        guard let v = variant, characteristic.uppercased() == v.notifyChar else { return out }
        for frame in assembler.feed(bytes) { handle(v, frame, context, &out) }
        if let disconnectAt { out.wakeAfter = max(disconnectAt.timeIntervalSince(context.now), 0) }
        return out
    }

    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput {
        guard let disconnectAt else { return ScaleGattOutput() }
        if disconnectAt <= context.now { return ScaleGattOutput(finished: true) }
        return ScaleGattOutput(wakeAfter: disconnectAt.timeIntervalSince(context.now))
    }

    private mutating func handle(_ v: IHealthHs2sLib.Variant, _ frame: IHealthHs2sLib.Frame, _ context: ScaleGattContext,
                                 _ out: inout ScaleGattOutput) {
        typealias Lib = IHealthHs2sLib
        let p = frame.payload
        switch frame.cmd {
        case Lib.cmdAuthFB:
            answerChallenge(v, p, context, &out)
        case Lib.cmdAuthOK:
            out.commands += send(v, Lib.cmdDeviceInfo, Lib.be32(Int(context.now.timeIntervalSince1970)))
        case Lib.cmdAuthFail:
            failure = .rejectedByScale
            out.finished = true
        case Lib.cmdDeviceInfo:
            out.commands += send(v, Lib.cmdUserUpdate, userRecord(v, context))
        case Lib.cmdUserUpdate:
            out.commands += send(v, Lib.cmdUserOnline, [1] + userRecord(v, context))
        case Lib.cmdUserOnline:
            if p.first == 0 {
                pendingOnlineUser = false
                out.commands += send(v, Lib.cmdOfflineData, Lib.offlineDataRequest(userId: scaleUserId, alreadyRead: offlineRead))
            } else {

                pendingOnlineUser = true
            }
        case Lib.cmdMeasureFinished:
            out.commands += send(v, Lib.cmdMeasureFinished)
            if pendingOnlineUser { out.commands += send(v, Lib.cmdUserOnline, [1] + userRecord(v, context)) }
        case Lib.cmdOfflineData:
            let batch = Lib.parseOfflineData(v, p)
            let fresh = batch.records
                .filter { $0.timeValid && $0.epochSeconds > highWaterAtStart && !seenEpochs.contains($0.epochSeconds) }
                .sorted { $0.epochSeconds < $1.epochSeconds }
            for record in fresh where seenEpochs.insert(record.epochSeconds).inserted { publish(record, context, &out) }
            offlineRead += batch.records.count
            if batch.moreAvailable {
                out.commands += send(v, Lib.cmdOfflineData, Lib.offlineDataRequest(userId: scaleUserId, alreadyRead: offlineRead))
            }
        case Lib.cmdStableWeight:
            out.commands += send(v, Lib.cmdStableWeight)
        case Lib.cmdResult:
            out.commands += send(v, Lib.cmdResult)
            if let record = Lib.parseResult(v, p) {
                seenEpochs.insert(record.epochSeconds)
                publish(record, context, &out)
            }

            disconnectAt = context.now.addingTimeInterval(Self.disconnectDelay)
        default:
            break
        }
    }

    private mutating func answerChallenge(_ v: IHealthHs2sLib.Variant, _ payload: [UInt8], _ context: ScaleGattContext,
                                          _ out: inout ScaleGattOutput) {
        guard let challenge = IHealthHs2sLib.parseAuthChallenge(payload) else {
            out.finished = true
            return
        }
        let key: [UInt8]
        if let modelKey = v.modelKey {
            key = IHealthHs2sLib.deriveKey(seed: challenge.seed, modelKey: modelKey)
        } else if let saved = context.saved[Self.deviceKeySaveKey].flatMap(IHealthHs2sLib.parseHexKey) {
            key = saved
        } else {
            failure = .missingDeviceKey
            out.finished = true
            return
        }
        guard let answer = IHealthHs2sLib.answerChallenge(challenge, r1: r1, key: key) else {
            failure = .wrongDeviceKey
            out.finished = true
            return
        }
        out.commands += send(v, IHealthHs2sLib.cmdAuthFC, answer)
    }

    private func userRecord(_ v: IHealthHs2sLib.Variant, _ context: ScaleGattContext) -> [UInt8] {
        IHealthHs2sLib.buildUserRecord(variant: v, userId: scaleUserId, epochSeconds: Int(context.now.timeIntervalSince1970),
                                       weightKg: Float(context.saved[Self.lastWeightSaveKey] ?? "") ?? 0,
                                       male: context.user.male, age: context.user.age,
                                       heightCm: BatchEMath.truncate(context.user.heightCm))
    }

    private func publish(_ record: IHealthHs2sLib.Record, _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        out.measurements.append(IHealthHs2sLib.measurement(record))
        out.save[Self.lastWeightSaveKey] = String(record.weightKg)
        if record.timeValid {
            let highest = max(record.epochSeconds, Int(out.save[Self.lastEpochSaveKey] ?? "") ?? 0, highWaterAtStart)
            out.save[Self.lastEpochSaveKey] = String(highest)
        }
    }

    private mutating func send(_ v: IHealthHs2sLib.Variant, _ cmd: Int, _ payload: [UInt8] = []) -> [ScaleGattCommand] {
        let frame = IHealthHs2sLib.buildFrame(seq: seq, cmd: cmd, payload: payload)
        seq += 2
        return IHealthHs2sLib.chunk(frame).map {
            .write(service: v.service, characteristic: v.writeChar, bytes: $0, withResponse: false)
        }
    }
}
