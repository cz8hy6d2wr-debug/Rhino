import Foundation

public struct DecodedField: Codable, Equatable {
    public let off: Int
    public let len: Int
    public let name: String
    public let cat: String
    public let value: ParsedValue?
    public let raw: String
    public let note: String?
}

public struct ParsedFrame: Codable, Equatable {

    public let ok: Bool
    public let typeName: String
    public let seq: Int?
    public let cmdName: String?
    public let crcOK: Bool?
    public let lenBytes: Int
    public let rawHex: String
    public let fields: [DecodedField]
    public let parsed: [String: ParsedValue]

    public let rejectReason: FrameRejectReason

    public init(ok: Bool, typeName: String, seq: Int?, cmdName: String?, crcOK: Bool?,
                lenBytes: Int, rawHex: String, fields: [DecodedField],
                parsed: [String: ParsedValue], rejectReason: FrameRejectReason = .none) {
        self.ok = ok
        self.typeName = typeName
        self.seq = seq
        self.cmdName = cmdName
        self.crcOK = crcOK
        self.lenBytes = lenBytes
        self.rawHex = rawHex
        self.fields = fields
        self.parsed = parsed
        self.rejectReason = rejectReason
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decode(Bool.self, forKey: .ok)
        typeName = try c.decode(String.self, forKey: .typeName)
        seq = try c.decodeIfPresent(Int.self, forKey: .seq)
        cmdName = try c.decodeIfPresent(String.self, forKey: .cmdName)
        crcOK = try c.decodeIfPresent(Bool.self, forKey: .crcOK)
        lenBytes = try c.decode(Int.self, forKey: .lenBytes)
        rawHex = try c.decode(String.self, forKey: .rawHex)
        fields = try c.decode([DecodedField].self, forKey: .fields)
        parsed = try c.decode([String: ParsedValue].self, forKey: .parsed)
        rejectReason = try c.decodeIfPresent(FrameRejectReason.self, forKey: .rejectReason) ?? .none
    }
}

@inline(__always) private func readU8(_ f: [UInt8], _ off: Int, _ limit: Int) -> Int? {
    off >= 0 && off + 1 <= limit ? Int(f[off]) : nil
}
@inline(__always) private func readU16(_ f: [UInt8], _ off: Int, _ limit: Int) -> Int? {
    off >= 0 && off + 2 <= limit ? Int(f[off]) | (Int(f[off + 1]) << 8) : nil
}
@inline(__always) private func readU32(_ f: [UInt8], _ off: Int, _ limit: Int) -> Int? {
    guard off >= 0, off + 4 <= limit else { return nil }
    return Int(f[off]) | (Int(f[off + 1]) << 8) | (Int(f[off + 2]) << 16) | (Int(f[off + 3]) << 24)
}
@inline(__always) private func readI16(_ f: [UInt8], _ off: Int, _ limit: Int) -> Int? {
    guard off >= 0, off + 2 <= limit else { return nil }
    let raw = UInt16(f[off]) | (UInt16(f[off + 1]) << 8)
    return Int(Int16(bitPattern: raw))
}

@inline(__always) private func readF32(_ f: [UInt8], _ off: Int, _ limit: Int) -> Double? {
    guard off >= 0, off + 4 <= limit else { return nil }
    let bits = UInt32(f[off]) | (UInt32(f[off + 1]) << 8) | (UInt32(f[off + 2]) << 16) | (UInt32(f[off + 3]) << 24)
    return Double(Float(bitPattern: bits))
}

@inline(__always)
private func payloadLimit(_ frame: [UInt8], trailerStart: Int?) -> Int {
    guard let trailerStart = trailerStart else { return frame.count }
    return min(max(0, trailerStart), frame.count)
}

private func readDType(_ f: [UInt8], _ off: Int, _ dtype: String, _ limit: Int) -> Int? {
    switch dtype {
    case "u8": return readU8(f, off, limit)
    case "u16": return readU16(f, off, limit)
    case "u32": return readU32(f, off, limit)
    case "i16": return readI16(f, off, limit)
    default: return nil
    }
}

private func hexString(_ bytes: ArraySlice<UInt8>) -> String {
    bytes.map { String(format: "%02x", $0) }.joined()
}

final class FieldBuilder {
    let frame: [UInt8]
    let collectFields: Bool
    var fields: [DecodedField] = []
    var parsed: [String: ParsedValue] = [:]

    init(_ frame: [UInt8], collectFields: Bool = true) {
        self.frame = frame
        self.collectFields = collectFields
    }

    @discardableResult
    func add(_ off: Int, _ length: Int, _ name: String, _ cat: String,
             value: @autoclosure () -> ParsedValue? = nil,
             note: @autoclosure () -> String? = nil) -> FieldBuilder {
        let keepInParsed = cat != "frame" && cat != "unknown"
        if collectFields {
            let end = min(off + length, frame.count)
            let raw = off <= frame.count ? hexString(frame[max(0, off)..<max(off, end)]) : ""
            let v = value()
            fields.append(DecodedField(off: off, len: length, name: name, cat: cat,
                                       value: v, raw: raw, note: note()))
            if let v = v, keepInParsed {
                parsed[name] = v
            }
        } else if keepInParsed, let v = value() {
            parsed[name] = v
        }
        return self
    }

    func region(_ start: Int, _ end: Int, _ name: String, _ cat: String, note: String? = nil) {
        if start < end && end <= frame.count {
            add(start, end - start, name, cat, value: .string("[\(end - start) bytes]"), note: note)
        }
    }
}

public func parseFrame(_ frame: [UInt8], collectFields: Bool = false) -> ParsedFrame {

    let rawHex = collectFields ? frame.map { String(format: "%02x", $0) }.joined() : ""
    let check = verifyFrame(frame)

    if frame.count < FrameLimits.whoop4MinimumFrameBytes || frame[0] != 0xAA {
        return ParsedFrame(ok: false, typeName: "INVALID/FRAGMENT", seq: nil, cmdName: nil,
                           crcOK: nil, lenBytes: frame.count, rawHex: rawHex,
                           fields: [], parsed: [:], rejectReason: check.reason)
    }

    let schema = loadSchema()
    let length = check.length
    let crcOK = check.crc32OK

    let limit = payloadLimit(frame, trailerStart: length)

    let t = Int(frame[4])
    let typeName = schema.typeName(t)
    let seq = readU8(frame, 5, limit)

    let fb = FieldBuilder(frame, collectFields: collectFields)

    fb.add(0, 1, "SOF", "frame", value: .string("0xAA"))
    fb.add(1, 2, "length", "frame", value: length.map { .int($0) })
    fb.add(3, 1, "crc8", "frame", value: .string(String(format: "0x%02X", frame[3])))
    fb.add(4, 1, "packet_type", "frame", value: .string(typeName))
    if let seq = seq { fb.add(5, 1, "seq", "frame", value: .int(seq)) }

    let spec = schema.packet(forType: t)
    if spec == nil {
        fb.add(6, 1, "cmd", "cmd", value: readU8(frame, 6, limit).map { .int($0) })
        if let length = length { fb.region(7, length, "payload", "unknown") }
    } else {

        for fld in spec!.fields {
            guard let dtype = fld.dtype else { continue }
            guard let val = readDType(frame, fld.off, dtype, limit) else { continue }
            let value: ParsedValue
            if let enumKey = fld.`enum` {
                value = .string(schema.enumName(enumKey, val))
            } else {
                value = .int(val)
            }
            fb.add(fld.off, fld.len, fld.name, fld.cat, value: value, note: fld.note)
        }

        if let postName = spec!.post, let hook = postHooks[postName] {
            hook(fb, frame, length, schema)
        }
    }

    if let length = length, length + 4 <= frame.count {
        let crcVal = UInt32(frame[length]) | (UInt32(frame[length + 1]) << 8)
            | (UInt32(frame[length + 2]) << 16) | (UInt32(frame[length + 3]) << 24)
        fb.add(length, 4, "crc32", "frame", value: .string(String(format: "0x%08X", crcVal)),
               note: check.crc32OK == true ? "OK" : "MISMATCH")
    }

    let cmdByte = readU8(frame, 6, limit) ?? 0
    let cmdName = (t == 35 || t == 36) ? schema.enumName("CommandNumber", cmdByte) : nil

    return ParsedFrame(ok: check.ok, typeName: typeName, seq: seq, cmdName: cmdName,
                       crcOK: crcOK, lenBytes: frame.count, rawHex: rawHex,
                       fields: fb.fields, parsed: fb.parsed, rejectReason: check.reason)
}

public func frameTypeName(_ frame: [UInt8], family: DeviceFamily) -> String? {
    guard frame.first == 0xAA else { return nil }
    let schema = loadSchema()
    switch family {
    case .whoop4:

        guard frame.count >= FrameLimits.whoop4MinimumFrameBytes else { return nil }
        return schema.typeName(Int(frame[4]))
    case .whoop5:

        guard frame.count >= FrameLimits.whoop5MinimumFrameBytes else { return nil }
        return canonicalTypeName(Int(frame[8]), schema: schema)
    }
}

public func parseFrame(_ frame: [UInt8], family: DeviceFamily, collectFields: Bool = false) -> ParsedFrame {
    switch family {
    case .whoop4:
        return parseFrame(frame, collectFields: collectFields)
    case .whoop5:
        return parseFrameWhoop5(frame, collectFields: collectFields)
    }
}

private func parseFrameWhoop5(_ frame: [UInt8], collectFields: Bool) -> ParsedFrame {

    let rawHex = collectFields ? frame.map { String(format: "%02x", $0) }.joined() : ""
    let check = verifyFrame(frame, family: .whoop5)

    if frame.count < FrameLimits.whoop5MinimumFrameBytes || frame[0] != 0xAA {
        return ParsedFrame(ok: false, typeName: "INVALID/FRAGMENT", seq: nil, cmdName: nil,
                           crcOK: nil, lenBytes: frame.count, rawHex: rawHex,
                           fields: [], parsed: [:], rejectReason: check.reason)
    }

    let schema = loadSchema()
    let declaredLength = check.length
    let crcOK = check.crc32OK

    let innerStart = 8
    let payloadEnd = declaredLength.map { ($0 + 8) - 4 }

    let limit = payloadLimit(frame, trailerStart: payloadEnd)
    let t = Int(frame[innerStart])
    let typeName = canonicalTypeName(t, schema: schema)
    let seq = readU8(frame, innerStart + 1, limit)

    let fb = FieldBuilder(frame, collectFields: collectFields)

    fb.add(0, 1, "SOF", "frame", value: .string("0xAA"))
    fb.add(1, 1, "format", "frame", value: .int(Int(frame[1])))
    fb.add(2, 2, "length", "frame", value: declaredLength.map { .int($0) })
    fb.add(4, 2, "header", "frame", value: .string(hexFrameSlice(frame, 4, 6)))
    let hdrCRC = UInt16(frame[6]) | (UInt16(frame[7]) << 8)
    fb.add(6, 2, "crc16", "frame", value: .string(String(format: "0x%04X", hdrCRC)),
           note: check.crc8OK == true ? "OK" : "MISMATCH")
    fb.add(innerStart, 1, "packet_type", "frame", value: .string(typeName))
    if let seq = seq { fb.add(innerStart + 1, 1, "seq", "frame", value: .int(seq)) }

    let cmdByte = readU8(frame, innerStart + 2, limit) ?? 0
    let delta = innerStart - 4
    let spec = schema.packet(forType: t)
    if spec == nil {
        fb.add(innerStart + 2, 1, "cmd", "cmd",
               value: readU8(frame, innerStart + 2, limit).map { .int($0) })
        if let payloadEnd = payloadEnd, innerStart + 3 < payloadEnd, payloadEnd <= frame.count {
            fb.region(innerStart + 3, payloadEnd, "payload", "unknown")
        }
    } else {

        for fld in spec!.fields {
            guard let dtype = fld.dtype,
                  let val = readDType(frame, fld.off + delta, dtype, limit) else { continue }
            let value: ParsedValue = fld.`enum`.map { .string(schema.enumName($0, val)) } ?? .int(val)
            fb.add(fld.off + delta, fld.len, fld.name, fld.cat, value: value, note: fld.note)
        }
        if spec!.post == "realtime_data" {

            let rrn = readDType(frame, 13 + delta, "u8", limit) ?? 0
            var rrs: [Int] = []
            var rawTicks: [Int] = []
            for i in 0..<rrn {
                let off = 14 + delta + i * 2
                guard off + 2 <= limit else { break }
                if let v = readDType(frame, off, "u16", limit), v > 0 {
                    let ms = Whoop5RR.milliseconds(ticks: UInt16(v))
                    fb.add(off, 2, "rr[\(i)]", "rr", value: .int(ms), note: "ms from 1/1024 s ticks")
                    rawTicks.append(v)
                    rrs.append(ms)
                }
            }
            fb.parsed["rr_intervals"] = .intArray(rrs)
            fb.parsed["rr_raw_ticks"] = .intArray(rawTicks)
            fb.parsed["rr_source_channel"] = .int(RRSourceChannel.whoop5Realtime.rawValue)
        } else if spec!.post == "historical_data" {
            decodeWhoop5Historical(frame, fb: fb, payloadEnd: payloadEnd, limit: limit)
        } else if spec!.post == "metadata" {
            decodeWhoop5Metadata(frame, fb: fb, limit: limit)
        } else if spec!.post == "command_response" {
            decodeWhoop5CommandResponse(frame, fb: fb, schema: schema, payloadEnd: payloadEnd,
                                        limit: limit)
        } else if spec!.post == "event" {
            decodeWhoop5Event(frame, fb: fb, schema: schema, limit: limit)
        } else if spec!.post == "console_logs" {
            decodeWhoop5ConsoleLogs(frame, fb: fb, payloadEnd: payloadEnd, limit: limit)
        } else if let payloadEnd = payloadEnd, innerStart + 3 < payloadEnd, payloadEnd <= frame.count {

            fb.region(innerStart + 3, payloadEnd, "payload", "unknown")
        }
    }

    if let payloadEnd = payloadEnd, payloadEnd + 4 <= frame.count {
        let crcVal = UInt32(frame[payloadEnd]) | (UInt32(frame[payloadEnd + 1]) << 8)
            | (UInt32(frame[payloadEnd + 2]) << 16) | (UInt32(frame[payloadEnd + 3]) << 24)
        fb.add(payloadEnd, 4, "crc32", "frame",
               value: .string(String(format: "0x%08X", crcVal)),
               note: check.crc32OK == true ? "OK" : "MISMATCH")
    }

    let cmdName = (t == 35 || t == 36 || t == PuffinPacketType.puffinCommandResponse)
        ? schema.enumName("CommandNumber", cmdByte) : nil

    return ParsedFrame(ok: check.ok, typeName: typeName, seq: seq, cmdName: cmdName,
                       crcOK: crcOK, lenBytes: frame.count, rawHex: rawHex,
                       fields: fb.fields, parsed: fb.parsed, rejectReason: check.reason)
}

public let mappedWhoop5HistoricalVersions: Set<Int> = [18, 20, 21, 26]

public func isUnmappedWhoop5HistoricalRecord(_ frame: [UInt8]) -> Bool {
    guard frame.count > 9, Int(frame[8]) == 47 else { return false }
    return !mappedWhoop5HistoricalVersions.contains(Int(frame[9]))
}

private func decodeWhoop5Historical(_ frame: [UInt8], fb: FieldBuilder, payloadEnd: Int?,
                                    limit: Int) {

    let version = readU8(frame, 9, limit) ?? -1
    fb.parsed["hist_version"] = .int(version)
    if version >= 0 { fb.add(9, 1, "hist_version", "meta", value: .int(version)) }

    switch version {
    case 26:
        decodeWhoop5HistoricalV26(frame, fb: fb, limit: limit)
        return
    case 20, 21:
        decodeWhoop5HistoricalV2021(frame, fb: fb, version: version, payloadEnd: payloadEnd,
                                    limit: limit)
        return
    case 18:
        break
    default:

        if let payloadEnd = payloadEnd, 11 < payloadEnd, payloadEnd <= frame.count {
            fb.region(11, payloadEnd, "HISTORICAL_DATA v\(version) (unmapped layout)", "unknown")
        }
        return
    }
    if let idx = readDType(frame, 11, "u32", limit) {

        fb.add(11, 4, "record_index", "meta", value: .int(idx), note: "per-record counter")
    }
    if let unix = readDType(frame, 15, "u32", limit) {
        fb.add(15, 4, "unix", "time", value: .int(unix), note: "real unix seconds")
    }
    if let hr = readDType(frame, 22, "u8", limit) {
        fb.add(22, 1, "heart_rate", "hr", value: .int(hr), note: "bpm")
    }
    let rrn = readDType(frame, 23, "u8", limit) ?? 0
    fb.add(23, 1, "rr_count", "rr", value: .int(rrn))
    var rrs: [Int] = []
    var rawTicks: [Int] = []
    for i in 0..<min(rrn, 4) {
        let off = 24 + i * 2
        guard off + 2 <= limit else { break }
        if let v = readDType(frame, off, "u16", limit), v > 0 {
            let ms = Whoop5RR.milliseconds(ticks: UInt16(v))
            fb.add(off, 2, "rr[\(i)]", "rr", value: .int(ms), note: "ms from 1/1024 s ticks")
            rawTicks.append(v)
            rrs.append(ms)
        }
    }
    fb.parsed["rr_intervals"] = .intArray(rrs)
    fb.parsed["rr_raw_ticks"] = .intArray(rawTicks)
    fb.parsed["rr_source_channel"] = .int(RRSourceChannel.whoop5Historical.rawValue)

    if let v = readDType(frame, 33, "u8", limit) {
        fb.add(33, 1, "cardiac_flags", "cardiac", value: .int(v), note: "raw byte near the HR fields")
    }

    if let v = readDType(frame, 36, "u8", limit) {
        fb.add(36, 1, "hr_quality_flags", "hr", value: .int(v),
               note: "flag byte (raw); bit7 = HR/R-R valid, bit4 never set; NOT a fixed-point HR")
    }

    if let v = readDType(frame, 37, "u8", limit) {
        fb.add(37, 1, "heart_rate_alt", "hr", value: .int(v),
               note: "bpm; duplicate of heart_rate@22 (99.6% exact); trust only when hr_quality_flags bit7 is set")
    }
    if let v = readDType(frame, 38, "u16", limit) {
        fb.add(38, 2, "rr_packed", "rr", value: .int(v), note: "raw u16 near the R-R fields; meaning not pinned")
    }
    if let v = readDType(frame, 40, "u8", limit) {
        fb.add(40, 1, "cardiac_status", "cardiac", value: .int(v), note: "raw status-like byte near the HR fields")
    }
    for (name, off) in [("gravity_x", 45), ("gravity_y", 49), ("gravity_z", 53)] {
        if let d = readF32(frame, off, limit) {
            fb.add(off, 4, name, "accel", value: .double(d), note: "g")
        }
    }

    if let d = readF32(frame, 41, limit), d.isFinite, (0...8).contains(d) {
        fb.add(41, 4, "dynamic_acceleration", "accel", value: .double(d), note: "g, gravity-removed magnitude")
    }
    if let raw = readDType(frame, 57, "u16", limit) {

        fb.add(57, 2, "step_motion_counter", "activity", value: .int(raw), note: "cumulative motion counter")
    }
    if let cad = readDType(frame, 59, "u8", limit) {

        fb.add(59, 1, "step_cadence", "activity", value: .int(cad), note: "cadence-like byte (raw)")
    }
    if let wear = readDType(frame, 63, "u8", limit), (0...2).contains(wear) {
        fb.add(63, 1, "motion_wear_quality", "quality", value: .int(wear), note: "0=still/good, 1, 2=poor contact")
    }

    if let cls = readDType(frame, 63, "u8", limit), cls == 0 || cls == 1 || cls == 2 {
        fb.add(63, 1, "activity_class", "activity", value: .int(cls), note: "0=still, 1=walk, 2=run (0xFF=invalid)")
    }

    if let v = readI16(frame, 69, limit), (0...60).contains(Double(v) / 10.0) {
        fb.add(69, 2, "temp_aux_1_raw", "temp", value: .int(v),
               note: "secondary temperature channel; °C = value/10; tracks skin_temp (corr ~0.92) with the same diurnal curve")
    }
    if let v = readI16(frame, 71, limit), (0...60).contains(Double(v) / 10.0) {
        fb.add(71, 2, "temp_aux_2_raw", "temp", value: .int(v),
               note: "secondary temperature channel; °C = value/10; tracks skin_temp (corr ~0.97) with the same diurnal curve")
    }
    if let raw = readDType(frame, 73, "u16", limit) {

        let celsius = Double(raw) / 100.0
        if (5...45).contains(celsius) {
            fb.add(73, 2, "skin_temp_raw", "temp", value: .int(raw),
                   note: "raw register; °C = raw/100 (≈30.6 worn / ~22.5 ambient; on-wrist warming curve)")
        }
    }
    if let raw = readDType(frame, 75, "u16", limit) {

        fb.add(75, 2, "status_word", "status", value: .int(raw), note: "packed status word; not deep-sleep")
    }
    if let v = readDType(frame, 77, "u16", limit) {
        fb.add(77, 2, "status_word_1", "status", value: .int(v),
               note: "raw; near-static sibling of status_word@75 (low nibble = 1)")
    }
    if let v = readDType(frame, 79, "u16", limit) {
        fb.add(79, 2, "status_word_2", "status", value: .int(v),
               note: "raw; sibling of @75 (low nibble = 2)")
    }
    if let sb = readDType(frame, 81, "u8", limit) {

        let state = (sb >> 4) & 3
        fb.add(81, 1, "sleep_state", "sleep", value: .int(state),
               note: "0 wake/1 still/2 asleep/3 up (band state; not deep/REM/light)")
        fb.add(81, 1, "onwrist", "sleep", value: .int(sb & 3),
               note: "on-wrist/validity flag (b0-1)")
        fb.add(81, 1, "wake_quality", "sleep", value: .int((sb >> 2) & 3),
               note: "quality code (b2-3); observed nonzero only in wake")

        fb.add(81, 1, "sleep_state_byte", "sleep", value: .int(sb),
               note: "the RAW @81 flag byte, all 8 bits (b0-1 onwrist, b2-3 wake_quality, b4-5 sleep_state, b6-7 reserved)")
    }
    if let v = readDType(frame, 82, "u8", limit) {
        fb.add(82, 1, "aux_byte_82", "status", value: .int(v),
               note: "raw; nonzero only while sleep_state = asleep; tri-mode, see spo2_candidate_82")

        if (70...100).contains(v) {
            fb.add(82, 1, "spo2_candidate_82", "spo2", value: .int(v),
                   note: "in-band (70–100) @82 reading; candidate strap-computed SpO2 % (#103) — instrumentation only, cross-device evidence still split, not a shipped metric")
        }
    }

    for (name, off) in [("optical_baseline_a", 106), ("optical_baseline_b", 107)] {
        if let v = readDType(frame, off, "u8", limit) {
            fb.add(off, 1, name, "optical", value: .int(v),
                   note: "u8 optical/ADC baseline channel; wanders overnight, 0 = off-wrist; raw, not pinned")
        }
    }

    if let a = readDType(frame, 108, "u8", limit) {
        fb.add(108, 1, "optical_amp_a", "optical", value: .int(a),
               note: "paired optical channel A (≈ optical_amp_b@109); tracks motion, not HR; 128 = record-level signal-quality sentinel; raw")
    }
    if let b = readDType(frame, 109, "u8", limit) {
        fb.add(109, 1, "optical_amp_b", "optical", value: .int(b),
               note: "paired optical channel B (see optical_amp_a@108); 128 = record-level sentinel, always together with @108; raw")
    }
    if let d = readF32(frame, 113, limit), d.isFinite {

        fb.add(113, 4, "unknown_f32_113", "aux", value: .double(d), note: "float32, purpose unknown")
    }

    if let payloadEnd = payloadEnd, 82 < payloadEnd, payloadEnd <= frame.count {
        fb.region(82, payloadEnd, "optical/tail (mostly zero padding; see @106/@107/@108/@109/@113)", "unknown")
    }
}

private func decodeWhoop5HistoricalV26(_ frame: [UInt8], fb: FieldBuilder, limit: Int) {

    if let bi = readDType(frame, 21, "u16", limit), bi > 0 {
        fb.add(21, 2, "burst_index", "ppg", value: .int(bi),
               note: "per-burst counter (raw, u16 LE); NOT a channel id")
    }

    if let idx = readDType(frame, 11, "u32", limit) {
        fb.add(11, 4, "record_index", "meta", value: .int(idx), note: "monotonic lifetime record index")
    }
    if let unix = readDType(frame, 15, "u32", limit) {
        fb.add(15, 4, "unix", "time", value: .int(unix), note: "real unix seconds")
    }

    if let base = readDType(frame, 23, "u32", limit) {
        fb.add(23, 4, "ppg_base_code", "ppg", value: .int(base),
               note: "absolute optical ADC code; ppg_waveform holds the deltas from it")
    }
    var samples: [Int] = []
    for off in stride(from: 27, to: 75, by: 2) {
        guard let v = readI16(frame, off, limit) else { break }
        samples.append(v)
    }
    if !samples.isEmpty {
        fb.add(27, samples.count * 2, "ppg_waveform", "ppg", value: .intArray(samples),
               note: "optical PPG DELTAS, LE-i16; absolute sample i+1 = base + running sum")
        fb.parsed["ppg_sample_count"] = .int(samples.count)
    }

    for (name, off) in [("raw_u8_19", 19),
                        ("raw_u8_75", 75), ("raw_u8_79", 79), ("raw_u8_81", 81), ("raw_u8_82", 82)] {
        if let v = readDType(frame, off, "u8", limit) {
            fb.add(off, 1, name, "raw", value: .int(v), note: "raw byte @\(off); meaning not pinned")
        }
    }
}

private func decodeWhoop5HistoricalV2021(_ frame: [UInt8], fb: FieldBuilder, version: Int,
                                         payloadEnd: Int?, limit: Int) {
    if let marker = readU8(frame, 10, limit) {
        fb.add(10, 1, "layout_marker", "meta", value: .int(marker))
    }
    if let idx = readU32(frame, 11, limit) {
        fb.add(11, 4, "record_index", "meta", value: .int(idx), note: "monotonic lifetime record index")
    }
    if let unix = readU32(frame, 15, limit) {
        fb.add(15, 4, "unix", "time", value: .int(unix), note: "real unix seconds")
    }
    if version == 21 {

        let channels: [(name: String, start: Int)] = [
            ("accel_x", 28), ("accel_y", 228), ("accel_z", 428),
            ("gyro_x", 640), ("gyro_y", 840), ("gyro_z", 1040),
        ]
        for (name, start) in channels {
            var samples: [Int] = []
            for i in 0..<100 {
                guard let v = readI16(frame, start + i * 2, limit) else { break }
                samples.append(v)
            }
            if samples.count == 100 {
                fb.add(start, 200, name, "imu", value: .intArray(samples),
                       note: "raw i16 samples (scale via Whoop5RawImu: 1/4096 g accel, 2000/32768 dps gyro)")
            }
        }
        fb.parsed["sensor_channel_samples"] = .int(100)
        return
    }

    guard let optical = Whoop5RawOptical.decode(frame) else { return }
    fb.parsed["sensor_block_count"] = .int(optical.blocks.count)
    var present = 0
    for block in optical.blocks {
        let start = Whoop5RawOptical.blockStart + block.index * Whoop5RawOptical.blockLength
        fb.add(start, Whoop5RawOptical.headerLength, "block_b\(block.index)_header", "optical_config",
               value: .intArray(block.rawHeader.map(Int.init)),
               note: "raw: sample count + shared metadata + two 7-byte channel descriptors")
        fb.parsed["block_b\(block.index)_sample_count"] = .int(block.sampleCount)
        guard block.sampleCount > 0 else { continue }
        for (channelIndex, channel) in block.channels.enumerated() {
            let sampleStart = start + Whoop5RawOptical.headerLength
                + channelIndex * Whoop5RawOptical.channelSlotLength
            fb.add(sampleStart, block.sampleCount * 4,
                   "channel_b\(block.index)_\(channelIndex)", "sensor",
                   value: .intArray(channel.samples.map(Int.init)),
                   note: "raw signed i32 samples; paired under one block config; no wavelength or absolute unit asserted")
            present += 1
        }
    }
    fb.parsed["sensor_channel_samples"] = .int(optical.blocks.map(\.sampleCount).max() ?? 0)
    fb.parsed["sensor_channels_present"] = .int(present)
}

private func decodeWhoop5Metadata(_ frame: [UInt8], fb: FieldBuilder, limit: Int) {
    if let unix = readDType(frame, 11, "u32", limit) { fb.add(11, 4, "unix", "time", value: .int(unix)) }
    if let ss = readDType(frame, 15, "u16", limit) { fb.add(15, 2, "subsec", "time", value: .int(ss)) }
    if let trim = readDType(frame, 21, "u32", limit) {
        fb.add(21, 4, "trim_cursor", "meta", value: .int(trim), note: "ack with this to advance")
    }
}

public func whoop5HistoricalAckFrame(endData: [UInt8], seq: UInt8) -> [UInt8] {
    puffinCommandFrame(cmd: 23, seq: seq, payload: [0x01] + endData)
}

private func decodeWhoop5CommandResponse(_ frame: [UInt8], fb: FieldBuilder, schema: Schema,
                                         payloadEnd: Int?, limit: Int) {
    guard let payloadEnd = payloadEnd, 11 < payloadEnd, payloadEnd <= frame.count else { return }
    guard let respCmd = readU8(frame, 10, limit) else { return }
    let name = schema.enumName("CommandNumber", respCmd)
    let pay = Array(frame[11..<payloadEnd])
    fb.region(11, payloadEnd, "response payload", "cmd")

    if pay.count >= 1 { fb.add(11, 1, "resp_seq", "cmd", value: .int(Int(pay[0]))) }
    if pay.count >= 2 {
        fb.add(12, 1, "result", "cmd", value: .string(schema.enumName("CommandResult", Int(pay[1]))))
    }
    if name.hasPrefix("GET_BATTERY_LEVEL"), pay.count >= 3 {

        fb.add(11 + 2, 1, "battery_pct", "battery", value: .double(Double(pay[2])), note: "%")
    } else if name.hasPrefix("GET_DATA_RANGE"), pay.count >= 7 {

        var oldest = UInt32.max, newest: UInt32 = 0
        var o = 3
        while o + 4 <= pay.count {
            let v = UInt32(pay[o]) | (UInt32(pay[o + 1]) << 8) | (UInt32(pay[o + 2]) << 16) | (UInt32(pay[o + 3]) << 24)
            if v >= 1_600_000_000 && v <= 1_800_000_000 { oldest = min(oldest, v); newest = max(newest, v) }
            o += 4
        }
        if newest > 0 {
            fb.parsed["history_oldest"] = .int(Int(oldest))
            fb.parsed["history_newest"] = .int(Int(newest))
        }
    } else if respCmd == 145, pay.count >= 26 {

        var nameBytes: [UInt8] = []
        var i = 16
        while i < pay.count, pay[i] != 0, (32...126).contains(pay[i]), nameBytes.count < 24 {
            nameBytes.append(pay[i]); i += 1
        }
        if nameBytes.count >= 6 {
            fb.parsed["device_name"] = .string(String(decoding: nameBytes, as: UTF8.self))
        }
        if pay.count >= 97, pay[93] == 50 {
            fb.parsed["fw_version"] = .string("\(pay[93]).\(pay[94]).\(pay[95]).\(pay[96])")
        } else {

            fb.parsed["fw_gate"] = .string(firmwareGateDiagnostic(payload: pay, nameEndIndex: i))
        }
    }
}

private func decodeWhoop5Event(_ frame: [UInt8], fb: FieldBuilder, schema: Schema, limit: Int) {
    guard let evVal = readDType(frame, 10, "u8", limit) else { return }
    guard schema.enums["EventNumber"]?[String(evVal)] == "BATTERY_LEVEL" else { return }
    if let raw = readDType(frame, 21, "u16", limit), raw <= 1100 {
        fb.add(21, 2, "battery_pct", "battery", value: .double(Double(raw) / 10), note: "%")
    }
    if let mv = readDType(frame, 25, "u16", limit), (3000...4300).contains(mv) {
        fb.add(25, 2, "battery_mV", "battery", value: .int(mv), note: "mV")
    }
    if let ch = readDType(frame, 30, "u8", limit), ch <= 1 {
        fb.add(30, 1, "battery_charging", "battery", value: .int(ch & 1))
    }
}

private func decodeWhoop5ConsoleLogs(_ frame: [UInt8], fb: FieldBuilder, payloadEnd: Int?,
                                     limit: Int) {
    if let sequence = readDType(frame, 9, "u8", limit) {
        fb.add(9, 1, "console_sequence", "meta", value: .int(sequence),
               note: "wrapping u8 console/event sequence; not a historical record index")
    }
    if let headerByte = readDType(frame, 10, "u8", limit) {
        fb.add(10, 1, "console_header_byte_10", "raw", value: .int(headerByte),
               note: "raw header byte; remains 2 across observed sequence wraps")
    }
    if let unix = readDType(frame, 12, "u32", limit) { fb.add(12, 4, "unix", "time", value: .int(unix)) }
    if let ss = readDType(frame, 16, "u16", limit) { fb.add(16, 2, "subsec", "time", value: .int(ss)) }
    guard let payloadEnd = payloadEnd, 21 < payloadEnd, payloadEnd <= frame.count else { return }
    var textBytes = Array(frame[21..<payloadEnd])
    while textBytes.last == 0 { textBytes.removeLast() }
    guard !textBytes.isEmpty else { return }
    let txt = String(decoding: textBytes, as: UTF8.self)
    fb.region(21, payloadEnd, "console log text", "text", note: String(txt.prefix(80)))

    fb.parsed["log"] = .string(String(txt.prefix(2048)))
}

@inline(__always)
private func hexFrameSlice(_ f: [UInt8], _ start: Int, _ end: Int) -> String {
    guard start >= 0, end <= f.count, start < end else { return "" }
    return f[start..<end].map { String(format: "%02x", $0) }.joined()
}

typealias PostHook = (FieldBuilder, [UInt8], Int?, Schema) -> Void
var postHooks: [String: PostHook] = [:]
