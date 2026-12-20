import Foundation

public enum OuraDecoders {

    public static let minTrailingUnwritten = 6

    @inline(__always) static func u16le(_ b: [UInt8], _ i: Int) -> Int {
        Int(b[i]) | (Int(b[i + 1]) << 8)
    }
    @inline(__always) static func u16be(_ b: [UInt8], _ i: Int) -> Int {
        (Int(b[i]) << 8) | Int(b[i + 1])
    }
    @inline(__always) static func i16le(_ b: [UInt8], _ i: Int) -> Int {
        Int(Int16(bitPattern: UInt16(b[i]) | (UInt16(b[i + 1]) << 8)))
    }
    @inline(__always) static func u24le(_ b: [UInt8], _ i: Int) -> Int {
        Int(b[i]) | (Int(b[i + 1]) << 8) | (Int(b[i + 2]) << 16)
    }
    @inline(__always) static func u32le(_ b: [UInt8], _ i: Int) -> Int {
        Int(b[i]) | (Int(b[i + 1]) << 8) | (Int(b[i + 2]) << 16) | (Int(b[i + 3]) << 24)
    }

    public static func productInfoString(_ body: [UInt8]) -> String? {
        guard body.count > 1 else { return nil }
        let ascii = body.dropFirst().prefix(while: { $0 != 0x00 })
        guard !ascii.isEmpty, ascii.allSatisfy({ (0x20...0x7e).contains($0) }) else { return nil }
        return String(bytes: ascii, encoding: .ascii)
    }

    public static func decodeLiveHRPush(_ body: [UInt8], ringTimestamp: UInt32) -> OuraHR? {
        guard body.count >= 7 else { return nil }
        let ibi = ((Int(body[6]) & 0x0F) << 8) | Int(body[5])
        guard ibi > 0 else { return nil }
        let bpm = Int((60000.0 / Double(ibi)).rounded())
        guard bpm > 0 && bpm < 300 else { return nil }
        return OuraHR(ringTimestamp: ringTimestamp, bpm: bpm, ibiMs: ibi)
    }

    public static func decodeIBIAmplitude(_ rec: OuraRecord,
                                          channel: OuraIBIChannel = .ibiAmplitude) -> [OuraIBI]? {
        let b = rec.payload
        guard b.count >= 14 else { return nil }
        let b12 = Int(b[12]), b13 = Int(b[13])
        let n = b13 & 0x0F
        let shift = (n == 7) ? 0 : (n + 1)
        let ibi = [
            (Int(b[6])  & 1) | (Int(b[0]) << 3) | ((b12 >> 5) & 6),
            (Int(b[7])  & 1) | (Int(b[1]) << 3) | ((b12 >> 3) & 6),
            (Int(b[8])  & 1) | (Int(b[2]) << 3) | ((b12 >> 1) & 6),
            (Int(b[9])  & 1) | (Int(b[3]) << 3) | ((b12 & 3) << 1),
            (Int(b[10]) & 1) | (Int(b[4]) << 3) | ((b13 >> 5) & 6),
            (Int(b[11]) & 1) | (Int(b[5]) << 3) | ((b13 >> 3) & 6),
        ]
        var out: [OuraIBI] = []
        for k in 0..<6 {
            guard ibi[k] > 0 else { continue }
            let amp = (Int(b[6 + k]) >> 1) << shift
            out.append(OuraIBI(ringTimestamp: rec.ringTimestamp, ibiMs: ibi[k], amplitude: amp,
                               channel: channel))
        }
        return out.isEmpty ? nil : out
    }

    public static func decodeGreenIBIAmpCandidate(payload p: [UInt8], ringTimestamp: UInt32)
        -> (shift: Int, samples: [OuraIBI])? {
        guard p.count == 14 else { return nil }
        let b13 = Int(p[13])
        guard (b13 >> 3) & 1 == 0 else { return nil }
        let s = b13 & 7
        let shift = (s == 7) ? 0 : s + 1
        let b12 = Int(p[12])

        let ds = [
            (Int(p[10]) & 1) | (Int(p[4]) << 3) | ((b13 >> 5) & 6),
            (Int(p[9]) & 1) | (Int(p[3]) << 3) | ((b12 & 3) << 1),
            (Int(p[8]) & 1) | (Int(p[2]) << 3) | ((b12 >> 1) & 6),
            (Int(p[7]) & 1) | (Int(p[1]) << 3) | ((b12 >> 3) & 6),
            (Int(p[6]) & 1) | (Int(p[0]) << 3) | ((b12 >> 5) & 6),
        ]
        let amps = (6...10).map { (Int(p[$0]) >> 1) << shift }
        var samples = [OuraIBI(ringTimestamp: ringTimestamp, ibiMs: 0, amplitude: amps[0])]
        for i in 0..<5 {
            samples.append(OuraIBI(ringTimestamp: ringTimestamp, ibiMs: ds[i], amplitude: amps[i]))
        }
        return (shift, samples)
    }

    public static func decodeGreenIBIQuality(_ rec: OuraRecord) -> [OuraIBI]? {
        let b = rec.payload
        guard b.count >= 2 else { return nil }
        let maxSamples = 7
        var out: [OuraIBI] = []
        var i = 0
        var sampleCount = 0
        while i + 1 < b.count && sampleCount < maxSamples {
            let ibi = (Int(b[i + 1]) & 0x07) | (Int(b[i]) << 3)
            let quality = (Int(b[i + 1]) >> 3) & 0x03
            if quality == 1 && ibi >= 300 && ibi <= 2000 {
                out.append(OuraIBI(ringTimestamp: rec.ringTimestamp, ibiMs: ibi,
                                   channel: .greenQuality))
            }
            i += 2
            sampleCount += 1
        }
        return out.isEmpty ? nil : out
    }

    public static func decodeSpO2IBI(_ rec: OuraRecord) -> [OuraIBI]? {
        let b = rec.payload

        guard b.count >= 6 else { return nil }
        var out: [OuraIBI] = []
        var idx = 5
        while idx >= 1 {
            let ibi = Int(b[idx]) * 8
            if ibi > 0 {
                out.append(OuraIBI(ringTimestamp: rec.ringTimestamp, ibiMs: ibi, channel: .spo2Ibi))
            }
            idx -= 1
        }
        return out.isEmpty ? nil : out
    }

    public static func decodeHRV(_ rec: OuraRecord) -> [OuraHRV]? {
        let b = rec.payload
        guard b.count >= 2, b.count % 2 == 0 else { return nil }
        let pairCount = b.count / 2
        var out: [OuraHRV] = []
        var i = 0
        var index = 0
        while i + 2 <= b.count {
            let hr = Int(b[i]), rmssd = Int(b[i + 1])
            if !(hr == 0 && rmssd == 0) {
                out.append(OuraHRV(ringTimestamp: rec.ringTimestamp, index: index,
                                   hrBpm: hr, rmssdMs: rmssd, count: pairCount))
            }
            i += 2
            index += 1
        }
        return out.isEmpty ? nil : out
    }

    public static func decodeSpO2PerSample(_ rec: OuraRecord) -> [OuraSpO2]? {
        let b = rec.payload
        guard b.count >= 2 else { return nil }

        var out: [OuraSpO2] = []
        var i = 1
        while i < b.count {
            let raw = Int(b[i])
            if raw == 0xFF { break }

            out.append(OuraSpO2(ringTimestamp: rec.ringTimestamp, value: raw, index: out.count))
            i += 1
        }
        return out.isEmpty ? nil : stampSampleCount(out)
    }

    private static func stampSampleCount(_ samples: [OuraSpO2]) -> [OuraSpO2] {
        let n = samples.count
        return samples.map {
            OuraSpO2(ringTimestamp: $0.ringTimestamp, value: $0.value, unit: $0.unit, index: $0.index, count: n)
        }
    }

    public static func decodeSpO2Stable(_ rec: OuraRecord) -> OuraSpO2? {
        let b = rec.payload
        guard b.count >= 2 else { return nil }
        let value = u16be(b, 0)
        return OuraSpO2(ringTimestamp: rec.ringTimestamp, value: value)
    }

    public static func decodeSpO2DC(_ rec: OuraRecord) -> [OuraSpO2]? {
        let b = rec.payload
        guard b.count >= 1 else { return nil }
        let header = Int(b[0])
        let hasBase = (header & 0x40) != 0
        let scale = (header >> 4) & 0x03
        var i = 1
        var acc = 0
        if hasBase {
            guard b.count >= 4 else { return nil }
            acc = u24le(b, 1)
            i = 4
        }
        var out: [OuraSpO2] = []
        if hasBase {
            out.append(OuraSpO2(ringTimestamp: rec.ringTimestamp, value: acc, unit: "dc_raw", index: 0))
        }
        while i < b.count {
            let v = Int(Int8(bitPattern: b[i]))
            let mag = abs(v) << scale
            acc += (v < 0) ? -mag : mag

            out.append(OuraSpO2(ringTimestamp: rec.ringTimestamp, value: acc, unit: "dc_raw", index: out.count))
            i += 1
        }
        return out.isEmpty ? nil : stampSampleCount(out)
    }

    public static func decodeTemp(_ rec: OuraRecord) -> [OuraTemp]? {
        let b = rec.payload
        guard b.count >= 2, b.count % 2 == 0 else { return nil }
        let maxSamples = 7
        var out: [OuraTemp] = []
        var i = 0
        while i + 1 < b.count && out.count < maxSamples {
            let c = Double(i16le(b, i)) / 100.0
            out.append(OuraTemp(ringTimestamp: rec.ringTimestamp, celsius: c))
            i += 2
        }
        return out.isEmpty ? nil : out
    }

    public static func decodeTempPeriod(_ rec: OuraRecord) -> OuraTemp? {
        let b = rec.payload
        guard b.count >= 2 else { return nil }
        return OuraTemp(ringTimestamp: rec.ringTimestamp, celsius: Double(i16le(b, 0)) / 100.0)
    }

    public static func decodeSleepTemp(_ rec: OuraRecord) -> [OuraTemp]? {
        let b = rec.payload
        guard b.count >= 2, b.count % 2 == 0 else { return nil }
        var out: [OuraTemp] = []
        var i = 0
        while i + 1 < b.count {
            let c = Double(u16le(b, i)) / 100.0
            out.append(OuraTemp(ringTimestamp: rec.ringTimestamp, celsius: c))
            i += 2
        }
        return out.isEmpty ? nil : out
    }

    public static func decodeBattery(_ body: [UInt8]) -> OuraBattery? {
        guard body.count >= 3 else { return nil }
        let percent = Int(body[0])
        guard percent <= 100 else { return nil }
        let chargingProgress = Int(body[1])
        let voltage: Int? = body.count >= 6 ? u16le(body, 4) : nil

        return OuraBattery(percent: percent, voltageMv: voltage, charging: chargingProgress > 0)
    }

    public static func decodeTimeSync(_ rec: OuraRecord) -> OuraTimeSync? {
        let b = rec.payload

        guard b.count >= 9 else { return nil }
        var epoch: UInt64 = 0
        for k in 0..<8 { epoch |= UInt64(b[k]) << (8 * k) }
        let tz = Int(Int8(bitPattern: b[8])) * 1800
        return OuraTimeSync(ringTimestamp: rec.ringTimestamp,
                            epochMs: Int64(bitPattern: epoch), tzOffsetSeconds: tz)
    }

    public static func decodeRtcBeacon(_ rec: OuraRecord) -> OuraRtcBeacon? {
        let b = rec.payload
        guard b.count >= 4 else { return nil }
        return OuraRtcBeacon(ringTimestamp: rec.ringTimestamp, unixSeconds: u32le(b, 0))
    }

    public static func decodeState(_ rec: OuraRecord) -> OuraState? {
        let b = rec.payload
        guard let code = b.first else { return nil }
        var text: String? = nil
        if b.count > 5 {
            text = String(bytes: b[1...], encoding: .utf8)?
                .trimmingCharacters(in: CharacterSet(charactersIn: "\u{0000}"))
        }
        return OuraState(ringTimestamp: rec.ringTimestamp, stateCode: Int(code), text: text)
    }

    public static func decodeFeatureStatus(_ subBody: [UInt8]) -> OuraFeatureStatus? {
        guard subBody.count >= 5 else { return nil }
        return OuraFeatureStatus(feature: Int(subBody[0]), mode: Int(subBody[1]),
                                 status: Int(subBody[2]), state: Int(subBody[3]),
                                 subscription: Int(subBody[4]))
    }

    public static func decodeDebugText(_ rec: OuraRecord) -> String? {
        guard !rec.payload.isEmpty else { return nil }
        return String(bytes: rec.payload, encoding: .utf8)
    }

    public static func decodeSleepPhase(_ rec: OuraRecord) -> [OuraSleepPhase]? {
        let b = rec.payload

        guard b.count >= 2 else { return nil }

        let codeBytes = b.dropFirst()
        let codeCount = codeBytes.count
        let allUnwritten = codeCount >= 2 && codeBytes.allSatisfy { $0 == 0xFF }

        let effectiveFloor = max(2, Self.minTrailingUnwritten)
        let trailingFF = codeBytes.reversed().prefix { $0 == 0xFF }.count
        let trailingStart = trailingFF >= effectiveFloor ? codeCount - trailingFF : codeCount
        var out: [OuraSleepPhase] = []
        var index = 0
        for k in 1..<b.count {
            let byte = b[k]

            let byteUnwritten = allUnwritten || (k - 1) >= trailingStart

            for shift in stride(from: 6, through: 0, by: -2) {
                let code = Int((byte >> UInt8(shift)) & 0x03)
                if let stage = OuraSleepStage(rawValue: code) {
                    out.append(OuraSleepPhase(ringTimestamp: rec.ringTimestamp, index: index,
                                              stage: stage, unwritten: byteUnwritten))
                    index += 1
                }
            }
        }
        return out.isEmpty ? nil : out
    }

    public static func decodeSleepPeriodInfo(_ rec: OuraRecord) -> OuraSleepPeriodInfo? {
        let b = rec.payload
        guard b.count >= 10 else { return nil }
        let motionCount = Int(b[6])
        let sleepState = Int(b[7])
        guard motionCount < 121, sleepState <= 2 else { return nil }
        return OuraSleepPeriodInfo(
            ringTimestamp: rec.ringTimestamp,
            averageHrBpm: Double(b[0]) * 0.5,
            hrTrend: Double(Int8(bitPattern: b[1])) * 0.0625,
            mzci: Double(b[2]) * 0.0625,
            dzci: Double(b[3]) * 0.0625,
            breathsPerMin: Double(b[4]) / 8.0,
            breathVariability: Double(b[5]) / 8.0,
            motionCount: motionCount,
            sleepState: sleepState,
            cv: Double(u16le(b, 8)) / 65536.0)
    }

    public static func decodeMotionPeriod(_ rec: OuraRecord) -> [OuraMotion]? {
        let b = rec.payload
        guard b.count >= 2 else { return nil }
        let countField = Int((b[0] >> 4) & 0x03)
        let lastCount = countField == 0 ? 4 : countField
        var out: [OuraMotion] = []
        var index = 0
        for k in 1..<b.count {
            let n = (k == b.count - 1) ? lastCount : 4
            let byte = b[k]
            for j in 0..<n {
                let code = Int((byte >> UInt8(6 - 2 * j)) & 0x03)
                if let state = OuraMotionState(rawValue: code) {
                    out.append(OuraMotion(ringTimestamp: rec.ringTimestamp, index: index, state: state))
                    index += 1
                }
            }
        }
        return out.isEmpty ? nil : out
    }

    public static func decodeMotionEvents(_ rec: OuraRecord) -> OuraMotionEvent? {
        let b = rec.payload
        guard b.count >= 4 else { return nil }
        var low: Int? = nil
        if b.count >= 5 {
            guard b[4] & 0x40 == 0 else { return nil }
            low = Int(b[4] & 0x3f)
        }
        var high: Int? = nil
        if b.count >= 6 {
            guard b[5] & 0x40 == 0 else { return nil }
            high = Int(b[5] & 0x3f)
        }
        return OuraMotionEvent(
            ringTimestamp: rec.ringTimestamp,
            orientation: Int(b[0] >> 5),
            motionSeconds: Int(b[0] & 0x1f),
            avgX: Int(Int8(bitPattern: b[1])) * 8,
            avgY: Int(Int8(bitPattern: b[2])) * 8,
            avgZ: Int(Int8(bitPattern: b[3])) * 8,
            lowIntensity: low,
            highIntensity: high)
    }

    public static func decodeActivityInfo(_ rec: OuraRecord) -> OuraActivityInfo? {
        let b = rec.payload
        guard let state = b.first else { return nil }
        let met: [Double] = b.dropFirst().map { byte in
            let raw = byte < 0x80 ? Double(byte) * 0.1 : 12.8 + (Double(byte) - 128.0) * 0.2
            return (raw * 100).rounded() / 100
        }
        return OuraActivityInfo(ringTimestamp: rec.ringTimestamp, state: Int(state), met: met)
    }

    static func realStepsFieldOffset(forTag tag: UInt8) -> Int {
        tag == OuraEventTag.realSteps2.rawValue ? 2 : 0
    }

    public static func decodeRealStepsFields(_ rec: OuraRecord) -> OuraRealStepsFields? {
        let p = rec.payload
        guard p.count == 14 else { return nil }
        let off = realStepsFieldOffset(forTag: rec.type)
        func b(_ i: Int) -> Int { Int(p[off + i]) }
        var fields: [Int] = [
            (b(3) >> 7) | (b(0) << 1),
            b(1) << 1,
            b(2) << 1,
            b(3) & 0x7f,
            b(4), b(5), b(6), b(7),
            (b(11) >> 7) | (b(8) << 1),
            b(9) << 1,
            b(10) << 1,
            b(11) & 0x7f,
        ]

        if off == 0 {
            fields.append(b(12))
            fields.append(b(13))
        }
        return OuraRealStepsFields(tag: rec.type, ringTimestamp: rec.ringTimestamp, fields: fields)
    }
}
