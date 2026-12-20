import Foundation

public struct HumeDara2Driver: ScaleGattDriver {
    public let id = "hume-dara2", displayName = "Hume Health Dara 2.0"
    private static let service = "FFF0", writeCharacteristic = "FFF1", notifyCharacteristic = "FFF4"
    private static let plausibleImpedance = 300.0...900.0
    private var lastFrame: [UInt8]?
    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool { ad.name.lowercased() == "dara 2.0" }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        lastFrame = nil
        return ScaleGattOutput(commands: [
            .write(service: Self.service, characteristic: Self.writeCharacteristic,
                   bytes: Self.buildUserConfig(context.user), withResponse: true),
            .subscribe(service: Self.service, characteristic: Self.notifyCharacteristic),
        ])
    }

    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        guard characteristic.uppercased() == Self.notifyCharacteristic, bytes.count == 11, bytes[0] == 0xCF,
              Int(bytes[10]) == Self.checksum(bytes), let kg = Self.weightKg(bytes) else { return ScaleGattOutput() }
        guard Self.isLocked(bytes) else { return ScaleGattOutput(liveKg: kg > 0 ? kg : nil) }
        if lastFrame == bytes { return ScaleGattOutput() }
        lastFrame = bytes

        var m = ScaleMeasurement(weightKg: kg)
        if let ohms = Self.impedanceOhms(bytes), Self.plausibleImpedance.contains(ohms), context.user.heightCm > 0 {
            StandardImpedance.apply(to: &m, resistance: ohms, user: context.user)
        }
        return ScaleGattOutput(measurements: [m], finished: true)
    }

    static func weightKg(_ frame: [UInt8]) -> Double? { ScaleBytes.u16le(frame, 3).map { Double($0) / 100 } }
    static func impedanceOhms(_ frame: [UInt8]) -> Double? { ScaleBytes.u16be(frame, 1).map { Double($0) / 100 } }
    static func checksum(_ frame: [UInt8]) -> Int { Int(frame.prefix(10).reduce(0, ^)) }

    static func isLocked(_ frame: [UInt8]) -> Bool {
        frame.count > 7 && frame[1] | frame[2] | frame[5] | frame[6] | frame[7] != 0
    }

    static func buildUserConfig(_ user: ScaleUser) -> [UInt8] {
        let height = BatchEMath.clamp(BatchEMath.round(user.heightCm.isFinite ? Float(user.heightCm) : 0), 0, 255)
        let body: [UInt8] = [0x01, user.male ? 1 : 0, 0, UInt8(height), UInt8(BatchEMath.clamp(user.age, 0, 255)), 0x01]
        return [0xFE] + body + [body.reduce(0, ^)]
    }
}

public struct FitTrackDaraDriver: ScaleGattDriver {
    public let id = "fittrack-dara", displayName = "FitTrack Dara 2.0"

    enum Unit: Int { case kg = 0, lb = 1, st = 2 }

    private static let service = "FFB0", configCharacteristic = "FFB1", dataCharacteristic = "FFB2"
    private static let stableFrames = 4
    static let dumpGrace: TimeInterval = 10
    private static let header: UInt8 = 0xAC, chanCommand: UInt8 = 0xCC, chanLive: UInt8 = 0xCE
    private static let chanStable: UInt8 = 0xCA, chanDump: UInt8 = 0xCB

    private var pendingWeightKg = 0.0
    private var stableCount = 0
    private var lastDeci = -1
    private var published = false
    private var graceArmed = false
    private var graceDeadline: Date?
    private var pending = ScaleMeasurement(weightKg: 0)

    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool { ad.name.uppercased().hasPrefix("FITTRACK") }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        pendingWeightKg = 0
        stableCount = 0
        lastDeci = -1
        published = false
        graceArmed = false
        graceDeadline = nil
        pending = ScaleMeasurement(weightKg: 0)

        let user = context.user
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: context.now)
        let height = BatchEMath.clamp(BatchEMath.truncate(user.heightCm), 0, 255)

        let writes: [[Int]] = [
            [0xF7, 0, 0, 0],
            [0xFA, 0, 0, 0],
            [0xFB, user.male ? 1 : 2, BatchEMath.clamp(user.age, 0, 255), height],
            [0xFD, BatchEMath.clamp((parts.year ?? 2000) - 2000, 0, 99), parts.month ?? 1, parts.day ?? 1],
            [0xFC, parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0],

            [0xFE, 6, Unit.kg.rawValue, 0],
        ]
        var commands: [ScaleGattCommand] = [.subscribe(service: Self.service, characteristic: Self.dataCharacteristic)]
        for w in writes {
            commands.append(.write(service: Self.service, characteristic: Self.configCharacteristic,
                                   bytes: Self.configFrame(w[0], w[1], w[2], w[3]), withResponse: false))
        }
        return ScaleGattOutput(commands: commands)
    }

    public mutating func received(characteristic: String, bytes data: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        guard characteristic.uppercased() == Self.dataCharacteristic else { return out }
        handle(data, context.now, &out)
        if !published, let graceDeadline { out.wakeAfter = max(graceDeadline.timeIntervalSince(context.now), 0) }
        return out
    }

    private mutating func handle(_ data: [UInt8], _ now: Date, _ out: inout ScaleGattOutput) {

        if data.count >= 20, data[0] == 0x01, data[1] == 0x00 {
            publishFinal(&out)
            return
        }
        guard data.count >= 8, data[0] == Self.header else { return }

        let b2 = data[2], chan = data[6]
        if data.count >= 20, b2 == 0xFF {
            for (index, offset) in [(0, 12), (1, 14), (2, 16), (3, 18)] {
                applyDumpIndex(index, ScaleBytes.u16be(data, offset) ?? 0)
            }
            armGrace(now)
            return
        }
        if data.count == 8, Self.checksum8(data) != Int(data[7]) { return }

        switch chan {
        case Self.chanLive: handleWeight(data, stable: false, now, &out)
        case Self.chanStable: handleWeight(data, stable: true, now, &out)
        case Self.chanDump:
            if b2 == 0xFE { applyDumpIndex(Int(data[3]), ScaleBytes.u16be(data, 4) ?? 0) }
        default: break
        }
    }

    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        guard let deadline = graceDeadline else { return out }
        if deadline > context.now {
            out.wakeAfter = deadline.timeIntervalSince(context.now)
            return out
        }
        graceDeadline = nil
        if !published, pendingWeightKg > 0 { publishFinal(&out) }
        return out
    }

    public mutating func disconnected(_ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        graceDeadline = nil
        if !published { publishFinal(&out) }
        out.finished = false
        return out
    }

    private mutating func handleWeight(_ data: [UInt8], stable: Bool, _ now: Date, _ out: inout ScaleGattOutput) {
        let deci = ScaleBytes.u16be(data, 2) ?? 0
        guard deci > 0, deci < 6000 else { return }
        let kg = Self.kilograms(deci: deci, unit: .kg)
        pendingWeightKg = kg
        out.liveKg = kg
        stableCount = deci == lastDeci ? stableCount + 1 : 1
        lastDeci = deci
        if stable || stableCount >= Self.stableFrames { armGrace(now) }
    }

    private mutating func armGrace(_ now: Date) {
        if graceArmed || published { return }
        graceArmed = true
        graceDeadline = now.addingTimeInterval(Self.dumpGrace)
    }

    private mutating func applyDumpIndex(_ index: Int, _ value: Int) {
        let tenth = Double(value) / 10
        switch index {
        case 0: pending.weightKg = tenth
        case 2: pending.bodyFatPercent = tenth
        case 4: pending.visceralFat = Double(value)
        case 5: pending.fatFreeMassKg = tenth
        case 7: pending.boneKg = tenth
        case 8: pending.waterPercent = tenth
        default: break
        }
    }

    private mutating func publishFinal(_ out: inout ScaleGattOutput) {
        if published { return }
        let kg = pending.weightKg > 0 ? pending.weightKg : pendingWeightKg
        guard kg > 0 else { return }
        published = true
        graceDeadline = nil
        pending.weightKg = kg
        out.measurements.append(pending)
        out.finished = true
    }

    static func checksum8(_ b: [UInt8]) -> Int {
        guard b.count >= 7 else { return 0 }
        return b[2...6].reduce(0) { $0 + Int($1) } & 0xFF
    }

    static func weightDeciUnits(_ hi: UInt8, _ lo: UInt8) -> Int { Int(hi) << 8 | Int(lo) }

    static func kilograms(deci: Int, unit: Unit) -> Double {
        switch unit {
        case .kg: return Double(deci) / 10
        case .lb: return Double(Float(deci) / 10 / 2.20462)
        case .st: return Double(Float(deci) / 10 / 0.157473)
        }
    }

    static func configFrame(_ b2: Int, _ b3: Int, _ b4: Int, _ b5: Int) -> [UInt8] {
        var buf: [UInt8] = [Self.header, 0x02, UInt8(truncatingIfNeeded: b2), UInt8(truncatingIfNeeded: b3),
                            UInt8(truncatingIfNeeded: b4), UInt8(truncatingIfNeeded: b5), Self.chanCommand, 0]
        buf[7] = UInt8(checksum8(buf))
        return buf
    }
}
