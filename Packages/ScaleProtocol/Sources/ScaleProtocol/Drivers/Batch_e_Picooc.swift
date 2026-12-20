import Foundation

public struct PicoocDriver: ScaleGattDriver {
    public let id = "picooc", displayName = "Picooc"

    static let service = "FFF0", notifyCharacteristic = "FFF1", writeCharacteristic = "FFF2"
    static let prefixLatin = 0xF1, prefixModern = 0xA1
    static let opUserRequest = 0x30, opUserProfile = 0x31, opBodyComposition = 0x32, opTimeSync = 0x35
    static let opHistory = 0x36, opHistoryDone = 0x37, opLiveWeight = 0x39, opHandshake = 0x3A
    static let opLowBattery = 0x3B, opHeartRate = 0x3C, opMultiFreqBIA = 0x3E, opBalanceTest = 0x3F
    static let opTimeRequestAlt = 0x51, opLiveWeightAlt = 0x52
    static let heartRateMeasuring = 1, heartRateFinal = 2
    static let profileDelay: TimeInterval = 0.1, settleWait: TimeInterval = 8

    private static let weightRange = 2.0...250.0, impedanceRange = 100.0...1500.0, fatRange = 3.0...75.0

    private var ackPrefix = PicoocDriver.prefixLatin
    private var pendingWeightKg = 0.0
    private var pendingImpedance = 0.0
    private var pendingHeartRate = 0
    private var pendingComposition: Composition?
    private var published = false
    private var profilePushed = false
    private var profileDeadlines: [Date] = []
    private var settleDeadline: Date?

    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        let name = ad.name.lowercased()

        if name.hasPrefix("picooc-l") { return false }
        return name.hasPrefix("picooc") || name.hasPrefix("latin-")
    }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        resetSession()
        return ScaleGattOutput(commands: [.subscribe(service: Self.service, characteristic: Self.notifyCharacteristic)])
    }

    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        guard characteristic.uppercased() == Self.notifyCharacteristic, let first = bytes.first else { return out }
        let opcode = Int(first)
        let now = context.now

        switch opcode {
        case Self.opTimeRequestAlt:
            ackPrefix = Self.prefixModern
            out.commands.append(timeReply(Self.opHandshake, now))
            pushUserProfileOnce(now)
        case Self.opHandshake:
            out.commands.append(timeReply(Self.opHandshake, now))
            pushUserProfileOnce(now)
        case Self.opTimeSync:
            out.commands.append(timeReply(Self.opTimeSync, now))
        case Self.opUserRequest:
            out.commands.append(ack(Self.opUserRequest))
            profileDeadlines.append(now.addingTimeInterval(Self.profileDelay))
        case Self.opLiveWeightAlt:
            ackPrefix = Self.prefixModern
            handleLiveFrame(bytes, opcode, now, &out)
        case Self.opLiveWeight:
            handleLiveFrame(bytes, opcode, now, &out)
        case Self.opBodyComposition:
            out.commands.append(ack(Self.opBodyComposition))
            if let composition = Self.parseComposition(bytes) {
                pendingComposition = composition
                if Self.weightRange.contains(composition.weightKg) { pendingWeightKg = composition.weightKg }
                if composition.impedance > 0 { pendingImpedance = composition.impedance }
                armSettle(now)
            }
        case Self.opHeartRate:

            out.commands.append(ack(Self.opHeartRate))
            if let bpm = Self.parseHeartRate(bytes) { pendingHeartRate = bpm }
            armSettle(now)
        case Self.opHistory, Self.opHistoryDone, Self.opMultiFreqBIA, Self.opBalanceTest:

            out.commands.append(ack(opcode))
        default:
            break
        }
        out.wakeAfter = nextWake(now)
        return out
    }

    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        let now = context.now
        let due = profileDeadlines.filter { $0 <= now }
        profileDeadlines.removeAll { $0 <= now }
        for _ in due { out.commands.append(write(Self.buildUserProfile(context.user))) }
        if let settleDeadline, settleDeadline <= now, let m = publishSession(context.user) {
            out.measurements.append(m)
        }
        out.wakeAfter = nextWake(now)
        return out
    }

    public mutating func disconnected(_ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        if let m = publishSession(context.user) { out.measurements.append(m) }
        resetSession()
        return out
    }

    private mutating func pushUserProfileOnce(_ now: Date) {
        if profilePushed { return }
        profilePushed = true
        profileDeadlines.append(now.addingTimeInterval(Self.profileDelay))
    }

    private mutating func handleLiveFrame(_ data: [UInt8], _ opcode: Int, _ now: Date, _ out: inout ScaleGattOutput) {
        out.commands.append(ack(opcode))
        guard let frame = Self.parseLiveFrame(data) else { return }
        if Self.weightRange.contains(frame.weightKg) {
            pendingWeightKg = frame.weightKg
            out.liveKg = frame.weightKg
        }
        if frame.impedance > 0 { pendingImpedance = frame.impedance }
        if frame.complete { armSettle(now) }
    }

    private mutating func armSettle(_ now: Date) {
        if published || pendingWeightKg <= 0 { return }
        settleDeadline = now.addingTimeInterval(Self.settleWait)
    }

    private func nextWake(_ now: Date) -> TimeInterval? {
        let soonest = (profileDeadlines + [settleDeadline].compactMap { $0 }).min()
        return soonest.map { max($0.timeIntervalSince(now), 0) }
    }

    private mutating func publishSession(_ user: ScaleUser) -> ScaleMeasurement? {
        if published || pendingWeightKg <= 0 { return nil }
        published = true
        settleDeadline = nil

        let weight = pendingWeightKg
        var m = ScaleMeasurement(weightKg: weight)
        if pendingHeartRate > 0 { m.heartRate = pendingHeartRate }

        var estimate: ScaleMeasurement?
        if Self.impedanceRange.contains(pendingImpedance), user.heightCm > 0 {
            var lib = ScaleMeasurement(weightKg: weight)
            StandardImpedance.apply(to: &lib, resistance: pendingImpedance, user: user)
            estimate = lib
        }

        if let c = pendingComposition, Self.fatRange.contains(c.fatPercent) {

            m.bodyFatPercent = c.fatPercent
            m.waterPercent = BatchEMath.clamp(c.waterPercent, 0, 80)
            m.boneKg = BatchEMath.clamp(c.boneMassKg, 0, 10)
            m.visceralFat = Double(c.visceralFat)
            m.fatFreeMassKg = weight * (1 - c.fatPercent / 100)
            if let estimate {
                m.musclePercent = BatchEMath.clamp(estimate.musclePercent ?? 0, 0, 100)
                m.basalMetabolismKcal = BatchEMath.clamp(estimate.basalMetabolismKcal ?? 0, 0, 5000)
            }
        } else if let estimate {
            m.bodyFatPercent = BatchEMath.clamp(estimate.bodyFatPercent ?? 0, 0, 75)
            m.waterPercent = BatchEMath.clamp(estimate.waterPercent ?? 0, 0, 80)
            m.musclePercent = BatchEMath.clamp(estimate.musclePercent ?? 0, 0, 100)
            m.boneKg = BatchEMath.clamp(estimate.boneKg ?? 0, 0, 10)
            m.fatFreeMassKg = BatchEMath.clamp(estimate.fatFreeMassKg ?? 0, 0, 150)
            m.basalMetabolismKcal = BatchEMath.clamp(estimate.basalMetabolismKcal ?? 0, 0, 5000)
        }
        if pendingImpedance > 0 { m.resistanceOhm = pendingImpedance }
        return m
    }

    private mutating func resetSession() {
        ackPrefix = Self.prefixLatin
        pendingWeightKg = 0
        pendingImpedance = 0
        pendingHeartRate = 0
        pendingComposition = nil
        published = false
        profilePushed = false
        profileDeadlines = []
        settleDeadline = nil
    }

    private func write(_ bytes: [UInt8]) -> ScaleGattCommand {
        .write(service: Self.service, characteristic: Self.writeCharacteristic, bytes: bytes, withResponse: false)
    }

    private func ack(_ opcode: Int) -> ScaleGattCommand { write(Self.buildAck(ackPrefix, opcode)) }

    private func timeReply(_ opcode: Int, _ now: Date) -> ScaleGattCommand {

        write(Self.buildTimeReply(ackPrefix, opcode, epochSeconds: Int(now.timeIntervalSince1970), unit: 0))
    }

    struct LiveFrame: Equatable {
        var timestamp: Int
        var weightKg: Double
        var impedance: Double
        var weightLb: Double
        var unit: Int
        var phaseAngle: Double
        var complete: Bool

        var poundFlag: Bool
    }

    struct Composition: Equatable {
        var weightKg: Double
        var fatPercent: Double
        var waterPercent: Double
        var boneMassKg: Double
        var visceralFat: Int
        var bodyAge: Int
        var impedance: Double
        var unknown8: Int
        var unknown12: Int
    }

    struct BomInfo: Equatable {
        var version: Int
        var bomVersion: Int
        var year: Int
        var month: Int
        var modelId: Int
        var shortBom: Int
        var shortFactoryId: Int
    }

    static func buildAck(_ prefix: Int, _ opcode: Int) -> [UInt8] {
        [UInt8(truncatingIfNeeded: prefix), 0x03, UInt8(truncatingIfNeeded: opcode)]
    }

    static func buildTimeReply(_ prefix: Int, _ opcode: Int, epochSeconds: Int, unit: Int) -> [UInt8] {
        let s = UInt32(truncatingIfNeeded: epochSeconds)
        return [UInt8(truncatingIfNeeded: prefix), 0x0A, UInt8(truncatingIfNeeded: opcode),
                UInt8(s >> 24 & 0xFF), UInt8(s >> 16 & 0xFF), UInt8(s >> 8 & 0xFF), UInt8(s & 0xFF),
                0, UInt8(truncatingIfNeeded: unit), 0]
    }

    static func encodeHeight(_ heightCm: Double) -> Int {
        guard heightCm.isFinite else { return 0 }
        let cm = Float(heightCm)
        let steps: Float = (cm * 10 - 1000) / 5
        return BatchEMath.clamp(BatchEMath.round(steps), 0, 255)
    }

    static func buildUserProfile(_ user: ScaleUser) -> [UInt8] {
        [UInt8(opUserProfile), 0x06, 0x01, user.male ? 1 : 2,
         UInt8(encodeHeight(user.heightCm)), UInt8(BatchEMath.clamp(user.age, 18, 255))]
    }

    static func parseLiveFrame(_ data: [UInt8]) -> LiveFrame? {
        guard data.count >= 10, let timestamp = ScaleBytes.u32be(data, 2),
              let weightRaw = ScaleBytes.u16be(data, 6), let impedanceRaw = ScaleBytes.u16be(data, 8) else { return nil }
        let weightKg = Double(weightRaw) / 20, impedance = Double(impedanceRaw) / 10
        if data[1] == 10 {
            return LiveFrame(timestamp: timestamp, weightKg: weightKg, impedance: impedance, weightLb: weightKg * 2.20462,
                             unit: 0, phaseAngle: 0, complete: true, poundFlag: false)
        }
        let isMiniPro = data.count >= 13 && data[1] == 13
        guard isMiniPro || data.count >= 16, let pounds = ScaleBytes.u16be(data, 10) else { return nil }
        return LiveFrame(timestamp: timestamp, weightKg: weightKg, impedance: impedance,
                         weightLb: Double(pounds & 0x7FFF) / 10, unit: Int(data[12]),
                         phaseAngle: isMiniPro ? 0 : Double(ScaleBytes.u16be(data, 13) ?? 0) / 100,
                         complete: isMiniPro || data[15] == 0, poundFlag: data[10] & 0x80 != 0)
    }

    static func parseComposition(_ data: [UInt8]) -> Composition? {
        guard data.count >= 20 else { return nil }
        func u16(_ i: Int) -> Int { ScaleBytes.u16be(data, i) ?? 0 }
        return Composition(weightKg: Double(u16(2)) / 20, fatPercent: Double(u16(4)) / 10, waterPercent: Double(u16(6)) / 10,
                           boneMassKg: Double(u16(10)) / 20, visceralFat: Int(data[14]), bodyAge: Int(data[15]),
                           impedance: Double(u16(18)), unknown8: u16(8), unknown12: u16(12))
    }

    static func parseHeartRate(_ data: [UInt8]) -> Int? {
        let bpm: Int
        if data.count >= 5 {
            bpm = ScaleBytes.u16be(data, 2) ?? 0
        } else if data.count >= 3 {
            bpm = Int(data[2])
        } else {
            return nil
        }
        return (30...250).contains(bpm) ? bpm : nil
    }

    static func heartRateStatus(_ data: [UInt8]) -> Int? { data.count >= 5 ? Int(data[4]) : nil }

    static func heartRateCandidates(_ data: [UInt8]) -> [String: Int] {
        var out: [String: Int] = [:]
        if data.count >= 4 { out["u16be[2..3]"] = ScaleBytes.u16be(data, 2) }
        if data.count >= 3 { out["u8[2]"] = Int(data[2]) }
        if data.count >= 4 { out["u8[3]"] = Int(data[3]) }
        if data.count >= 5 { out["u16be[3..4]"] = ScaleBytes.u16be(data, 3) }
        if data.count >= 5 { out["u8[4]"] = Int(data[4]) }
        return out
    }

    static func parseBomInfo(_ data: [UInt8]) -> BomInfo? {
        guard data.count >= 17, data[11] >> 4 == 1 else { return nil }
        let b11 = Int(data[11]), b12 = Int(data[12]), b13 = Int(data[13]), b14 = Int(data[14]), b15 = Int(data[15]), b16 = Int(data[16])
        return BomInfo(version: b11 >> 4, bomVersion: b11 & 0x0F, year: b12 >> 4, month: b12 & 0x0F,
                       modelId: (b13 << 4) + (b14 >> 4),
                       shortBom: ((b14 & 0x0F) << 10) + (b15 << 2) + (b16 >> 6), shortFactoryId: b16 & 0x3F)
    }
}
