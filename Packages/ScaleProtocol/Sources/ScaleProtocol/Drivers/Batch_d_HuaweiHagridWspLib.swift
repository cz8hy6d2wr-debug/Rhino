import CryptoKit
import Foundation

enum HuaweiHagridWspLib {
    static let frameWritePlain: UInt8 = 0xDB, frameWriteEncrypted: UInt8 = 0xDC
    static let frameNotifyPlain: UInt8 = 0xBD, frameNotifyEncrypted: UInt8 = 0xCD

    private static let maxSimplePayload = 240, simpleChunk = 15
    private static let managerHuidBytes = 30, managerDeviceIdBytes = 40
    private static let tokenSuffixToScale: [UInt8] = Array("1123".utf8), tokenSuffixFromScale: [UInt8] = Array("9856".utf8)

    private static let crcTable: [UInt16] = [
        0, 4129, 8258, 12387, 16516, 20645, 24774, 28903, 33032, 37161, 41290, 45419, 49548, 53677, 57806, 61935,
        4657, 528, 12915, 8786, 21173, 17044, 29431, 25302, 37689, 33560, 45947, 41818, 54205, 50076, 62463, 58334,
        9314, 13379, 1056, 5121, 25830, 29895, 17572, 21637, 42346, 46411, 34088, 38153, 58862, 62927, 50604, 54669,
        13907, 9842, 5649, 1584, 30423, 26358, 22165, 18100, 46939, 42874, 38681, 34616, 63455, 59390, 55197, 51132,
        18628, 22757, 26758, 30887, 2112, 6241, 10242, 14371, 51660, 55789, 59790, 63919, 35144, 39273, 43274, 47403,
        23285, 19156, 31415, 27286, 6769, 2640, 14899, 10770, 56317, 52188, 64447, 60318, 39801, 35672, 47931, 43802,
        27814, 31879, 19684, 23749, 11298, 15363, 3168, 7233, 60846, 64911, 52716, 56781, 44330, 48395, 36200, 40265,
        32407, 28342, 24277, 20212, 15891, 11826, 7761, 3696, 65439, 61374, 57309, 53244, 48923, 44858, 40793, 36728,
        37256, 33193, 45514, 41451, 53516, 49453, 61774, 57711, 4224, 97, 12482, 8419, 20484, 16421, 28742, 24679,
        33721, 37784, 41979, 46042, 49981, 54044, 58239, 62302, 689, 4752, 8947, 13010, 16949, 21012, 25207, 29270,
        46570, 42443, 38312, 34185, 62830, 58703, 54572, 50445, 13538, 9411, 5280, 1153, 29798, 25671, 21540, 17413,
        42971, 47098, 34713, 38840, 59231, 63358, 50973, 55100, 9939, 14066, 1681, 5808, 26199, 30326, 17941, 22068,
        55628, 51565, 63758, 59695, 39368, 35305, 47498, 43435, 22596, 18533, 30726, 26663, 6336, 2273, 14466, 10403,
        52093, 56156, 60223, 64286, 35833, 39896, 43963, 48026, 19061, 23124, 27191, 31254, 2801, 6864, 10931, 14994,
        64814, 60687, 56684, 52557, 48554, 44427, 40424, 36297, 31782, 27655, 23652, 19525, 15522, 11395, 7392, 3265,
        61215, 65342, 53085, 57212, 44955, 49082, 36825, 40952, 28183, 32310, 20053, 24180, 11923, 16050, 3793, 7920,
    ]

    struct Frame: Equatable { var encrypted: Bool, totalFrames: Int, frameIndex: Int, payload: [UInt8] }

    struct WeightMeasurement: Equatable {
        var rawLength: Int
        var weightKg: Double, fatPercent: Double
        var timestamp: Date?
        var lowFrequencyImpedance: [Int], highFrequencyImpedance: [Int]
        var heartRateBpm: Int?
        var historyCompleteFlag: Int?

        static func ohm(_ raw: Int) -> Double? {
            switch raw {
            case 1...3999: return Double(raw)
            case 4000...39999: return Double(raw) / 10
            default: return nil
            }
        }
        var representativeLowOhm: Double? { lowFrequencyImpedance.lazy.compactMap(Self.ohm).first }
        var representativeHighOhm: Double? { highFrequencyImpedance.lazy.compactMap(Self.ohm).first }
        var isHistoryComplete: Bool? { historyCompleteFlag.map { $0 == 0 } }
        var historyDedupeKey: String? {
            guard let t = timestamp else { return nil }
            return [String(t.timeIntervalSince1970), String((weightKg * 100).rounded()), String((fatPercent * 10).rounded()),
                    heartRateBpm.map(String.init) ?? "", lowFrequencyImpedance.map(String.init).joined(separator: ","),
                    highFrequencyImpedance.map(String.init).joined(separator: ",")].joined(separator: "|")
        }
    }

    enum Family: Sendable { case scale2Pro, scale3Pro, scale3, honorScale2, dobby, unknown
        var isGeneric: Bool { self == .dobby || self == .unknown }
    }

    struct ProductProfile: Equatable, Sendable { var family: Family, displayName: String }

    struct StandardMeasurement: Equatable {
        var weightKg: Double?, fatPercent: Double?, musclePercent: Double?, impedanceOhm: Double?
        var timestamp: Date?
    }

    struct UserInfo: Equatable {
        var huid: String, uid: String, gender: Int, ageYears: Int, heightCm: Int, weightKg: Float, userType = 0
    }

    struct Secrets: Equatable, Sendable { var cak: [UInt8], c1: [UInt8], c2: [UInt8] }

    struct Session: Equatable, Sendable { var rootKey: [UInt8], workKey: [UInt8] }

    struct FrameAccumulator: Sendable {
        private var expected = 0
        private var encrypted = false
        private var chunks: [Int: [UInt8]] = [:]
        private(set) var lastCompletedEncrypted = false

        mutating func ingest(_ raw: [UInt8]) -> [UInt8]? {
            guard let frame = parseNotificationFrame(raw) else { return nil }
            if frame.totalFrames <= 1 {
                lastCompletedEncrypted = frame.encrypted
                reset()
                return frame.payload
            }
            if frame.frameIndex == 0 {
                reset()
                expected = frame.totalFrames
                encrypted = frame.encrypted
            } else {
                if expected == 0 { return nil }
                if expected != frame.totalFrames || encrypted != frame.encrypted { reset(); return nil }
            }
            chunks[frame.frameIndex] = frame.payload
            guard chunks.count >= expected else { return nil }
            var out = [UInt8]()
            for i in 0..<expected {
                guard let chunk = chunks[i] else { reset(); return nil }
                out += chunk
            }
            lastCompletedEncrypted = encrypted
            reset()
            return out
        }

        private mutating func reset() { expected = 0; encrypted = false; chunks = [:] }
    }

    static func buildWriteFrames(_ payload: [UInt8], encrypted: Bool = false) -> [[UInt8]] {
        guard payload.count <= maxSimplePayload else { return [] }
        let total = max(1, (payload.count + simpleChunk - 1) / simpleChunk)
        return (0..<total).map { index in
            let start = index * simpleChunk, end = min(start + simpleChunk, payload.count)
            let chunk = start < end ? Array(payload[start..<end]) : []
            var frame: [UInt8] = [encrypted ? frameWriteEncrypted : frameWritePlain, UInt8(chunk.count + 3),
                                  UInt8(((total - 1) & 0x0F) << 4 | (index & 0x0F))]
            frame += chunk
            let crc = crc16(frame + [0, 0])
            return frame + [UInt8(crc & 0xFF), UInt8(crc >> 8)]
        }
    }

    static func parseNotificationFrame(_ frame: [UInt8]) -> Frame? {
        guard frame.count >= 5, hasNotificationPrefix(frame), hasValidNotificationCrc(frame) else { return nil }
        let payloadLen = Int(frame[1]) - 3
        guard payloadLen >= 0, frame.count >= payloadLen + 5 else { return nil }
        let total = Int(frame[2] >> 4) + 1, index = Int(frame[2] & 0x0F)
        guard index < total else { return nil }
        return Frame(encrypted: frame[0] == frameNotifyEncrypted, totalFrames: total, frameIndex: index,
                     payload: Array(frame[3..<(3 + payloadLen)]))
    }

    static func hasNotificationPrefix(_ frame: [UInt8]) -> Bool {
        frame.first == frameNotifyPlain || frame.first == frameNotifyEncrypted
    }

    static func hasValidNotificationCrc(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 5, let expected = ScaleBytes.u16le(frame, frame.count - 2) else { return false }
        return Int(crc16Modbus(Array(frame.dropLast(2)))) == expected
    }

    static func crc16(_ data: [UInt8]) -> UInt16 {
        data.reduce(UInt16(0)) { crc, byte in (crc << 8) ^ crcTable[Int((UInt16(byte) ^ (crc >> 8)) & 0xFF)] }
    }

    static func crc16Modbus(_ data: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in data {
            crc ^= UInt16(byte)
            for _ in 0..<8 { crc = crc & 1 != 0 ? (crc >> 1) ^ 0xA001 : crc >> 1 }
        }
        return crc
    }

    static func parseRealtimeMeasurement(_ p: [UInt8]) -> WeightMeasurement? {
        parseWeight(p, allowed: [26, 38], timestampRequired: false)
    }

    static func parseHistoryMeasurement(_ p: [UInt8]) -> WeightMeasurement? {
        parseWeight(p, allowed: [27, 28, 39, 40], timestampRequired: true)
    }

    private static func parseWeight(_ p: [UInt8], allowed: Set<Int>, timestampRequired: Bool) -> WeightMeasurement? {
        guard allowed.contains(p.count), let weight = ScaleBytes.u16le(p, 0), let fat = ScaleBytes.u16le(p, 2),
              let heart = ScaleBytes.u16le(p, 24) else { return nil }
        let hasHigh = p.count >= 38, base = hasHigh ? 38 : 26
        let time = readTimestamp(p, 4)
        if time == nil && timestampRequired { return nil }
        return WeightMeasurement(
            rawLength: p.count, weightKg: Double(weight) / 100, fatPercent: Double(fat) / 10, timestamp: time,
            lowFrequencyImpedance: (0..<6).compactMap { ScaleBytes.u16le(p, 12 + $0 * 2) },
            highFrequencyImpedance: hasHigh ? (0..<6).compactMap { ScaleBytes.u16le(p, 26 + $0 * 2) } : [],
            heartRateBpm: (1...240).contains(heart) ? heart : nil,
            historyCompleteFlag: p.count > base + 1 ? Int(p[base + 1]) : nil)
    }

    static func parseProductId(_ payload: [UInt8]) -> String? {
        let text = decodeFixedText(payload)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !text.hasPrefix("hex:") else { return nil }
        return String(text.prefix(4))
    }

    static func productProfile(marker: String?) -> ProductProfile {
        switch (marker ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "007B", "HAG-B19", "HAGRID-B19", "HUAWEI SCALE 2 PRO":
            return ProductProfile(family: .scale2Pro, displayName: "HUAWEI Scale 2 Pro")
        case "M00F", "HAGRID-B29", "HAGRID2021-B19", "HUAWEI SCALE 3 PRO":
            return ProductProfile(family: .scale3Pro, displayName: "HUAWEI Scale 3 Pro")
        case "M00D", "HEM-B19", "HERM-B19", "HUAWEI SCALE 3":
            return ProductProfile(family: .scale3, displayName: "HUAWEI Scale 3")
        case "N001", "LUP-B19", "LUPIN-B19HN":
            return ProductProfile(family: .honorScale2, displayName: "HONOR Scale 2")
        case "M0CJ", "DOBBY-B19":
            return ProductProfile(family: .dobby, displayName: "Huawei/Honor WSP Scale")
        default:
            return ProductProfile(family: .unknown, displayName: "Huawei/Honor WSP Scale")
        }
    }

    static func buildAuthTokenPayload(randA: [UInt8], randB: [UInt8], cak: [UInt8]) -> [UInt8] {
        randB + authToken(randA, randB, cak, tokenSuffixToScale)
    }

    static func expectedAuthResponse(randA: [UInt8], randB: [UInt8], cak: [UInt8]) -> [UInt8] {
        authToken(randA, randB, cak, tokenSuffixFromScale)
    }

    static func isValidAuthResponse(_ response: [UInt8], randA: [UInt8], randB: [UInt8], cak: [UInt8]) -> Bool {
        let expected = expectedAuthResponse(randA: randA, randB: randB, cak: cak)
        return response.count >= expected.count && Array(response.prefix(expected.count)) == expected
    }

    static func c3(fromAddress address: String) -> [UInt8]? {
        let compact = address.filter { $0 != ":" && $0 != "-" }.uppercased()
        return compact.count == 12 ? Array((compact + "0000").utf8) : nil
    }

    static func deriveRootKey(c1: [UInt8], c2: [UInt8], c3: [UInt8]) -> [UInt8]? {
        guard c1.count == c2.count, !c1.isEmpty, c3.count == c1.count, c1.count <= 16 else { return nil }
        let mixed = zip(c1, c2).map { ($0 << 4) ^ $1 }
        let folded = zip(sha256First16(mixed), c3).map { ($0 >> 6) ^ $1 }
        return sha256First16(folded)
    }

    static func encryptedPayloadWithIv(_ plain: [UInt8], key: [UInt8], iv: [UInt8]) -> [UInt8]? {
        guard iv.count == 16, let cipher = HuaweiAESCTR.apply(plain, key: key, iv: iv) else { return nil }
        return iv + cipher
    }

    static func decryptPayload(_ withIv: [UInt8], key: [UInt8]) -> [UInt8]? {
        guard withIv.count >= 16 else { return nil }
        return HuaweiAESCTR.apply(Array(withIv[16...]), key: key, iv: Array(withIv[..<16]))
    }

    static func buildEncryptedWriteFrames(_ plain: [UInt8], key: [UInt8], iv: [UInt8]) -> [[UInt8]] {
        encryptedPayloadWithIv(plain, key: key, iv: iv).map { buildWriteFrames($0, encrypted: true) } ?? []
    }

    static func buildUserInfoPayload(_ info: UserInfo) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: 69)
        copyFixed(info.huid, &p, 0, 30)
        copyFixed(info.uid, &p, 30, 32)
        p[62] = UInt8(min(max(info.gender, 0), 255))
        p[63] = UInt8(min(max(info.ageYears, 0), 255))
        let height = min(max(info.heightCm, 0), 0xFFFF)
        p[64] = UInt8(height & 0xFF); p[65] = UInt8(height >> 8)
        let weight = info.weightKg.isFinite && info.weightKg > 0 ? Int(min((info.weightKg * 100).rounded(), 65535)) : 0
        p[66] = UInt8(weight & 0xFF); p[67] = UInt8(weight >> 8)
        p[68] = UInt8(min(max(info.userType, 0), 255))
        return p
    }

    static func parseManagerHuid(_ payload: [UInt8]) -> String? {
        if payload.isEmpty { return "" }
        guard payload.count > managerHuidBytes else { return nil }
        return decodeFixedText(Array(payload[..<managerHuidBytes]))
    }

    static func parseStandardWeight(_ p: [UInt8]) -> StandardMeasurement? {
        guard p.count >= 3 else { return nil }
        var offset = 0
        let flags = p[offset]; offset += 1
        let imperial = flags & 0x01 != 0, hasTime = flags & 0x02 != 0, hasUser = flags & 0x04 != 0, hasBmi = flags & 0x08 != 0
        guard let raw = ScaleBytes.u16le(p, offset) else { return nil }
        offset += 2
        var time: Date?
        if hasTime {
            guard let t = readTimestamp(p, offset) else { return nil }
            time = t; offset += 7
        }
        if hasUser {
            guard offset < p.count else { return nil }
            offset += 1
        }
        if hasBmi {
            guard ScaleBytes.u16le(p, offset) != nil, ScaleBytes.u16le(p, offset + 2) != nil else { return nil }
        }
        return StandardMeasurement(weightKg: massKg(raw, imperial), timestamp: time)
    }

    static func parseStandardBodyComposition(_ p: [UInt8]) -> StandardMeasurement? {
        guard p.count >= 4, let flags = ScaleBytes.u16le(p, 0), let fatRaw = ScaleBytes.u16le(p, 2) else { return nil }
        var offset = 4
        let imperial = flags & 0x0001 != 0
        func next() -> Int? {
            guard let v = ScaleBytes.u16le(p, offset) else { return nil }
            offset += 2
            return v
        }
        var result = StandardMeasurement(fatPercent: Double(fatRaw) * 0.1)
        if flags & 0x0002 != 0 {
            guard let t = readTimestamp(p, offset) else { return nil }
            result.timestamp = t; offset += 7
        }
        if flags & 0x0004 != 0 {
            guard offset < p.count else { return nil }
            offset += 1
        }
        if flags & 0x0008 != 0, next() == nil { return nil }
        if flags & 0x0010 != 0 {
            guard let raw = next() else { return nil }
            result.musclePercent = Double(raw) * 0.1
        }
        for mask in [0x0020, 0x0040, 0x0080, 0x0100] where flags & mask != 0 {
            if next() == nil { return nil }
        }
        if flags & 0x0200 != 0 {
            guard let raw = next() else { return nil }
            result.impedanceOhm = Double(raw) * 0.1
        }
        if flags & 0x0400 != 0 {
            guard let raw = next() else { return nil }
            result.weightKg = massKg(raw, imperial)
        }
        if flags & 0x0800 != 0, next() == nil { return nil }
        return result
    }

    private static func massKg(_ raw: Int, _ imperial: Bool) -> Double {
        imperial ? Double(raw) * 0.01 * 0.45359237 : Double(raw) * 0.005
    }

    private static func authToken(_ randA: [UInt8], _ randB: [UInt8], _ cak: [UInt8], _ suffix: [UInt8]) -> [UInt8] {
        let rand = randA + randB
        return hmac(rand, key: hmac(rand, key: cak + suffix))
    }

    private static func hmac(_ message: [UInt8], key: [UInt8]) -> [UInt8] {
        Array(HMAC<SHA256>.authenticationCode(for: Data(message), using: SymmetricKey(data: Data(key))))
    }

    private static func sha256First16(_ data: [UInt8]) -> [UInt8] { Array(SHA256.hash(data: Data(data)).prefix(16)) }

    private static func copyFixed(_ value: String, _ target: inout [UInt8], _ offset: Int, _ length: Int) {
        for (i, byte) in value.utf8.prefix(length).enumerated() { target[offset + i] = byte }
    }

    private static func decodeFixedText(_ bytes: [UInt8]) -> String {
        var meaningful = Array(bytes.prefix { $0 != 0 })
        while meaningful.last == 0x20 { meaningful.removeLast() }
        if meaningful.isEmpty { return "" }
        if meaningful.allSatisfy({ (0x20...0x7E).contains($0) }) { return String(decoding: meaningful, as: UTF8.self) }
        return "hex:" + meaningful.map { String(format: "%02X", $0) }.joined()
    }

    private static func readTimestamp(_ d: [UInt8], _ offset: Int) -> Date? {
        guard offset + 6 < d.count, let year = ScaleBytes.u16le(d, offset) else { return nil }
        let month = Int(d[offset + 2]), day = Int(d[offset + 3]), hour = Int(d[offset + 4])
        let minute = Int(d[offset + 5]), second = Int(d[offset + 6])
        guard year >= 2000, (1...12).contains(month), (1...31).contains(day), hour <= 23, minute <= 59, second <= 59 else { return nil }
        var c = DateComponents()
        c.year = year; c.month = month; c.day = day; c.hour = hour; c.minute = minute; c.second = second
        return Calendar(identifier: .gregorian).date(from: c)
    }
}

enum HuaweiScale3BodyComposition {
    struct Result: Equatable {
        var impedanceOhm: Double, bodyFatPercent: Double, waterPercent: Double, skeletalMuscleKg: Double
        var skeletalMusclePercent: Double, boneMineralKg: Double, leanBodyMassKg: Double, proteinPercent: Double
        var bmrKcal: Double, visceralFatLevel: Double
    }

    private struct Coefficients {
        var water, fatFreeMass, muscleMass, boneMineral, bmr, visceralFat: [Double]
    }

    private static let female = Coefficients(
        water: [0.445999704, 0.0139999486, 0.167000103, -0.102999643, -0.00186499864, 0.172699790, 2.47318013],
        fatFreeMass: [-0.0000000591396, -0.0150000073, 0.198000056, 0.313999865, -0.00148397395, 0.124597440, -16.3761132],
        muscleMass: [-0.0000000596289, -0.0130000008, 0.180999914, 0.286000079, -0.00136797854, 0.115597450, -14.1328394],
        boneMineral: [-0.00400158350, -0.00200033477, 0.0160000363, 0.0260015858, -0.000119001796, 0.00930013136, -1.67940940],
        bmr: [1.75784170, -0.181837584, 9.65817197, 5.89515491, 0.00782921597, -2.89574283, -203.303636],
        visceralFat: [-0.00158317035, 0.00544003197, 0.314994178, -0.103662636, 0.000967108734, 0.00527136893, -1.33727631])

    private static let male = Coefficients(
        water: [0.446000315, 0.0140000556, 0.166999963, -0.103000253, -0.00104299708, 0.0356998392, 9.22059951],
        fatFreeMass: [0.114000146, -0.0149999678, 0.322000075, 0.272999903, -0.000979001428, 0.0170001265, -13.0029150],
        muscleMass: [0.107999947, -0.0140000275, 0.305999991, 0.258999945, -0.000929995268, 0.0160995340, -12.5056628],
        boneMineral: [-0.00400070678, -0.00200017483, 0.0160001373, 0.0260008239, -0.0000579943116, 0.00269952368, -1.50661300],
        bmr: [6.43629949, -0.0002299374, 10.9972143, 4.74191847, 0.0238549107, -6.20381101, -233.995162],
        visceralFat: [-0.168283428, -0.0119657591, 0.377569276, -0.138136532, 0.000252403405, 0.134562343, 17.0432610])

    static func calculate(heightCm: Double, weightKg: Double, ageYears: Int, male isMale: Bool, impedanceOhm z: Double) -> Result? {

        let h = Double(Float(heightCm)), w = Double(Float(weightKg)), age = Double(ageYears)
        guard h > 0, w > 0, z > 0, ageYears >= 18, (120...230).contains(h), (20...250).contains(w), (100...1000).contains(z) else { return nil }

        let x = [h * h / z, z, w, h, age * age, age, 1]
        let c = isMale ? male : female
        func evaluate(_ k: [Double]) -> Double { zip(k, x).reduce(0) { $0 + $1.0 * $1.1 } }

        let water = evaluate(c.water), ffm = evaluate(c.fatFreeMass), bone = evaluate(c.boneMineral)
        let skeletal = 0.605 * evaluate(c.muscleMass) - 1.833
        let fatPercent = (1 - ffm / w) * 100, waterPercent = water / w * 100
        let protein = (ffm - water - bone) / w * 100
        let bmrValue = evaluate(c.bmr), visceralValue = evaluate(c.visceralFat)
        guard bmrValue.isFinite, visceralValue.isFinite, abs(bmrValue) < 1e9, abs(visceralValue) < 1e9 else { return nil }
        let bmr = Int(bmrValue), visceral = max(1, Int(visceralValue))

        guard (0...75).contains(fatPercent), (10...85).contains(waterPercent), (0...w).contains(skeletal),
              (0...10).contains(bone), (0...40).contains(protein), (500...5000).contains(bmr), (1...60).contains(visceral) else { return nil }

        return Result(impedanceOhm: z, bodyFatPercent: fatPercent, waterPercent: waterPercent, skeletalMuscleKg: skeletal,
                      skeletalMusclePercent: skeletal / w * 100, boneMineralKg: bone, leanBodyMassKg: ffm,
                      proteinPercent: protein, bmrKcal: Double(bmr), visceralFatLevel: Double(visceral))
    }
}
