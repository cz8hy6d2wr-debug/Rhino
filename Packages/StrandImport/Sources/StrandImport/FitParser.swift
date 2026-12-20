import Foundation

enum FitParser {

    static let fitEpochOffset: Double = 631_065_600

    static func date(fitSeconds v: UInt64, now: Date = Date()) -> Date? {

        if v == 0xFFFF_FFFF { return nil }

        if v < 0x1000_0000 { return nil }
        let unix = Double(v) + FitParser.fitEpochOffset

        guard unix < now.timeIntervalSince1970 + 2 * 86_400 else { return nil }
        return Date(timeIntervalSince1970: unix)
    }

    static let semicircleToDegrees = 180.0 / 2_147_483_648.0

    static let maxRecords = 2_000_000
    static let maxFieldsPerDef = 255

    static func parse(data: Data) -> ActivityFileImportResult {

        let bytes = [UInt8](BOM.stripUTF8(data))
        guard bytes.count >= 12 else {
            return ActivityFileImportResult(activity: nil, kind: .fit, skipped: 0)
        }

        let headerSize = Int(bytes[0])

        guard headerSize >= 12, headerSize <= bytes.count,
              bytes[8] == UInt8(ascii: "."), bytes[9] == UInt8(ascii: "F"),
              bytes[10] == UInt8(ascii: "I"), bytes[11] == UInt8(ascii: "T") else {
            return ActivityFileImportResult(activity: nil, kind: .fit, skipped: 0)
        }

        let declaredDataSize = Int(readU32LE(bytes, 4))

        let dataStart = headerSize
        let maxAvailable = bytes.count - dataStart
        let dataSize = min(declaredDataSize, max(0, maxAvailable))
        let dataEnd = dataStart + dataSize
        guard dataEnd <= bytes.count, dataStart < dataEnd else {
            return ActivityFileImportResult(activity: nil, kind: .fit, skipped: 0)
        }

        var decoder = FitDecoder(bytes: bytes, end: dataEnd)
        decoder.run(from: dataStart)

        return decoder.buildResult()
    }

    static func readU16LE(_ b: [UInt8], _ i: Int) -> UInt16 {
        UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }
    static func readU32LE(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
    }
    static func readU16BE(_ b: [UInt8], _ i: Int) -> UInt16 {
        (UInt16(b[i]) << 8) | UInt16(b[i + 1])
    }
    static func readU32BE(_ b: [UInt8], _ i: Int) -> UInt32 {
        (UInt32(b[i]) << 24) | (UInt32(b[i + 1]) << 16) | (UInt32(b[i + 2]) << 8) | UInt32(b[i + 3])
    }
}

private struct FitDecoder {
    let bytes: [UInt8]
    let end: Int

    struct FieldDef { let num: Int; let size: Int; let baseType: UInt8 }

    struct Definition { let globalNum: Int; let fields: [FieldDef]; let bigEndian: Bool; let totalSize: Int }

    private var defs: [Int: Definition] = [:]

    private var samples: [ActivityFileImporter.TrackSample] = []
    private var hrSampleCount = 0
    private var gpsPointCount = 0

    private var sessionSport: String?
    private var sessionSubSport: UInt64?
    private var sessionStart: Date?
    private var sessionElapsed: Double?
    private var sessionDistance: Double?
    private var sessionCalories: Double?
    private var sessionSteps: Int?
    private var sessionAscent: Double?
    private var sessionAvgHr: Int?
    private var sessionMaxHr: Int?

    private var lapDistanceSum = 0.0
    private var lapCalorieSum = 0.0
    private var lapStepSum = 0
    private var lapAscentSum = 0.0
    private var lapMaxHr: Int?

    private var skipped = 0
    private var recordCount = 0

    init(bytes: [UInt8], end: Int) {
        self.bytes = bytes
        self.end = end
    }

    mutating func run(from start: Int) {
        var i = start
        while i < end {
            if recordCount >= FitParser.maxRecords { break }
            recordCount += 1

            let header = bytes[i]
            i += 1

            if header & 0x80 != 0 {

                let localType = Int((header >> 5) & 0x03)
                guard let def = defs[localType] else { skipped += 1; i = skipBytesUnknown(i); break }
                guard i + def.totalSize <= end else { break }
                consumeData(def, at: i)
                i += def.totalSize
            } else if header & 0x40 != 0 {

                let localType = Int(header & 0x0F)
                let hasDevFields = (header & 0x20) != 0
                guard let (def, next) = readDefinition(at: i, hasDevFields: hasDevFields) else { break }
                defs[localType] = def
                i = next
            } else {

                let localType = Int(header & 0x0F)
                guard let def = defs[localType] else {

                    skipped += 1
                    break
                }
                guard i + def.totalSize <= end else { break }
                consumeData(def, at: i)
                i += def.totalSize
            }
        }
    }

    private func skipBytesUnknown(_ i: Int) -> Int { end }

    private func readDefinition(at start: Int, hasDevFields: Bool) -> (Definition, Int)? {

        guard start + 5 <= end else { return nil }
        var i = start
        i += 1
        let architecture = bytes[i]; i += 1
        let bigEndian = architecture == 1
        let globalNum: Int = bigEndian ? Int(FitParser.readU16BE(bytes, i)) : Int(FitParser.readU16LE(bytes, i))
        i += 2
        let numFields = Int(bytes[i]); i += 1
        guard numFields <= FitParser.maxFieldsPerDef else { return nil }
        guard i + numFields * 3 <= end else { return nil }

        var fields: [FieldDef] = []
        fields.reserveCapacity(numFields)
        var total = 0
        for _ in 0..<numFields {
            let num = Int(bytes[i]); let size = Int(bytes[i + 1]); let baseType = bytes[i + 2]
            i += 3

            guard size > 0, size <= 255 else { return nil }
            fields.append(FieldDef(num: num, size: size, baseType: baseType))
            total += size
        }

        if hasDevFields {

            guard i < end else { return nil }
            let numDev = Int(bytes[i]); i += 1
            guard i + numDev * 3 <= end else { return nil }
            for _ in 0..<numDev {
                let size = Int(bytes[i + 1])
                i += 3
                guard size > 0, size <= 255 else { return nil }
                total += size
            }
        }

        return (Definition(globalNum: globalNum, fields: fields, bigEndian: bigEndian, totalSize: total), i)
    }

    private mutating func consumeData(_ def: Definition, at start: Int) {
        switch def.globalNum {

        case 20: consumeRecord(def, at: start)
        case 19: consumeLap(def, at: start)
        case 18: consumeSession(def, at: start)
        default: break
        }
    }

    private mutating func consumeRecord(_ def: Definition, at start: Int) {
        var offset = start
        var lat: Double?
        var lon: Double?
        var ele: Double?
        var hr: Int?
        var time: Date?

        for f in def.fields {
            switch f.num {
            case 253:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian) {
                    time = fitDate(v)
                }
            case 0:
                if let v = intField(at: offset, size: f.size, bigEndian: def.bigEndian) {
                    lat = semicircles(v)
                }
            case 1:
                if let v = intField(at: offset, size: f.size, bigEndian: def.bigEndian) {
                    lon = semicircles(v)
                }
            case 2:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian), v != 0xFFFF {
                    ele = Double(v) / 5.0 - 500.0
                }
            case 3:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian) {
                    hr = ActivityFileImporter.validHr(Double(v))
                }
            default:
                break
            }
            offset += f.size
        }

        let point = ActivityFileImporter.validCoordinate(lat: lat, lon: lon)
        if point == nil && time == nil && hr == nil {
            skipped += 1
            return
        }
        if samples.count >= ActivityFileImporter.maxPoints { return }
        if point != nil { gpsPointCount += 1 }
        if hr != nil { hrSampleCount += 1 }
        samples.append(.init(time: time, point: point, elevationM: ele, hr: hr))
    }

    private mutating func consumeLap(_ def: Definition, at start: Int) {
        var offset = start
        for f in def.fields {
            switch f.num {
            case 9:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian), v != 0xFFFFFFFF {
                    lapDistanceSum += Double(v) / 100.0
                }
            case 11:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian), v != 0xFFFF {
                    lapCalorieSum += Double(v)
                }
            case 10:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian),
                   let steps = Self.validSteps(v, size: f.size) {
                    lapStepSum += steps
                }
            case 21:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian), v != 0xFFFF {
                    lapAscentSum += Double(v)
                }
            case 16:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian),
                   let hr = ActivityFileImporter.validHr(Double(v)) {
                    lapMaxHr = max(lapMaxHr ?? 0, hr)
                }
            default:
                break
            }
            offset += f.size
        }
    }

    private mutating func consumeSession(_ def: Definition, at start: Int) {
        var offset = start
        for f in def.fields {
            switch f.num {
            case 2:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian) { sessionStart = fitDate(v) }
            case 5:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian) { sessionSport = Self.sportName(v) }
            case 6:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian) { sessionSubSport = v }
            case 7:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian), v != 0xFFFFFFFF {
                    sessionElapsed = Double(v) / 1000.0
                }
            case 9:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian), v != 0xFFFFFFFF {
                    sessionDistance = Double(v) / 100.0
                }
            case 11:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian), v != 0xFFFF {
                    sessionCalories = Double(v)
                }
            case 10:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian) {
                    sessionSteps = Self.validSteps(v, size: f.size)
                }
            case 22:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian), v != 0xFFFF {
                    sessionAscent = Double(v)
                }
            case 16:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian) {
                    sessionAvgHr = ActivityFileImporter.validHr(Double(v))
                }
            case 17:
                if let v = uintField(at: offset, size: f.size, bigEndian: def.bigEndian) {
                    sessionMaxHr = ActivityFileImporter.validHr(Double(v))
                }
            default:
                break
            }
            offset += f.size
        }
    }

    private func uintField(at offset: Int, size: Int, bigEndian: Bool) -> UInt64? {
        guard offset >= 0, offset + size <= end, size >= 1, size <= 8 else { return nil }
        var v: UInt64 = 0
        if bigEndian {
            for k in 0..<size { v = (v << 8) | UInt64(bytes[offset + k]) }
        } else {
            for k in 0..<size { v |= UInt64(bytes[offset + k]) << (8 * k) }
        }
        return v
    }

    private func intField(at offset: Int, size: Int, bigEndian: Bool) -> Int64? {
        guard let u = uintField(at: offset, size: size, bigEndian: bigEndian) else { return nil }
        let bits = size * 8
        if bits >= 64 { return Int64(bitPattern: u) }
        let signBit: UInt64 = 1 << (bits - 1)
        if u & signBit != 0 {

            let mask: UInt64 = (1 << bits) - 1
            return Int64(bitPattern: u | ~mask)
        }
        return Int64(u)
    }

    private func semicircles(_ v: Int64) -> Double? {

        if v == 0x7FFF_FFFF { return nil }
        let deg = Double(v) * FitParser.semicircleToDegrees
        return deg.isFinite ? deg : nil
    }

    private func fitDate(_ v: UInt64) -> Date? { FitParser.date(fitSeconds: v) }

    static func sportName(_ v: UInt64) -> String? {
        switch v {
        case 0: return "Generic"
        case 1: return "Running"
        case 2: return "Cycling"
        case 5: return "Swimming"
        case 11: return "Walking"
        case 13: return "Alpine Skiing"
        case 14: return "Snowboarding"
        case 15: return "Rowing"
        case 17: return "Hiking"
        case 4: return "Fitness Equipment"
        case 10: return "Training"
        default: return nil
        }
    }

    static func trainingName(_ subSport: UInt64) -> String? {
        switch subSport {
        case 19: return "Stretching"
        case 20: return "Strength Training"
        case 26: return "Cardio"
        case 43: return "Yoga"
        case 44: return "Pilates"
        default: return nil
        }
    }

    static func validSteps(_ v: UInt64, size: Int) -> Int? {
        let invalid = size >= 8 ? UInt64.max : ((UInt64(1) << UInt64(size * 8)) - 1)
        guard v != invalid, v > 0, v <= 1_000_000 else { return nil }
        return Int(v)
    }

    static func isFootSport(_ sport: String?) -> Bool {
        switch sport?.lowercased() {
        case "running", "walking", "hiking": return true
        default: return false
        }
    }

    func buildResult() -> ActivityFileImportResult {
        guard !samples.isEmpty || sessionStart != nil else {
            return ActivityFileImportResult(activity: nil, kind: .fit, skipped: skipped)
        }

        let route = samples.compactMap { $0.point }
        let times = samples.compactMap { $0.time }

        let distance = sessionDistance
            ?? (lapDistanceSum > 0 ? lapDistanceSum : (route.count >= 2 ? ActivityFileImporter.routeDistanceM(route) : nil))
        let calories = sessionCalories ?? (lapCalorieSum > 0 ? lapCalorieSum : nil)

        let steps = Self.isFootSport(sessionSport)
            ? (sessionSteps ?? (lapStepSum > 0 ? lapStepSum : nil)).map { $0 * 2 }
            : nil
        let ascent = sessionAscent
            ?? (lapAscentSum > 0 ? lapAscentSum : ActivityFileImporter.ascentM(from: samples))

        let sampledHrs = samples.compactMap { $0.hr }
        let avgHr = sessionAvgHr
            ?? (sampledHrs.isEmpty ? nil : Int((Double(sampledHrs.reduce(0, +)) / Double(sampledHrs.count)).rounded()))
        let maxHr = sessionMaxHr ?? lapMaxHr ?? sampledHrs.max()

        let start = times.min() ?? sessionStart ?? Date(timeIntervalSince1970: 0)
        let computedEnd = times.max() ?? start
        let end: Date
        if let s = sessionStart, let el = sessionElapsed, el > 0 {
            end = max(s.addingTimeInterval(el), computedEnd)
        } else {
            end = computedEnd
        }

        let activity = ActivityFile(
            kind: .fit,
            start: min(start, sessionStart ?? start),
            end: max(end, start),
            sport: sessionSport == "Training" ? (sessionSubSport.flatMap(Self.trainingName) ?? sessionSport) : sessionSport,
            distanceM: distance,
            energyKcal: calories,
            steps: steps,
            avgHr: avgHr,
            maxHr: maxHr,
            ascentM: ascent,
            gpsPointCount: gpsPointCount,
            hrSampleCount: hrSampleCount,
            route: ActivityFileImporter.cappedRoute(route),

            hrSamples: ActivityFileImporter.hrSamples(from: samples)
        )
        return ActivityFileImportResult(activity: activity, kind: .fit, skipped: skipped)
    }
}
