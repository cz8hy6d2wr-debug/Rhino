import Foundation

enum EufyP2Crypto {
    static func md5(_ message: [UInt8]) -> [UInt8] {
        let s: [UInt32] = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21]
        let k: [UInt32] = (0..<64).map { UInt32(truncatingIfNeeded: Int64(abs(sin(Double($0 + 1))) * 4294967296.0)) }
        var h: [UInt32] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476]
        var m = message + [0x80]
        while m.count % 64 != 56 { m.append(0) }
        let bits = UInt64(message.count) &* 8
        m += (0..<8).map { UInt8(truncatingIfNeeded: bits >> (8 * UInt64($0))) }
        for chunk in stride(from: 0, to: m.count, by: 64) {
            let w = (0..<16).map { UInt32(ScaleBytes.u32le(m, chunk + $0 * 4)!) }
            var (a, b, c, d) = (h[0], h[1], h[2], h[3])
            for i in 0..<64 {
                let f: UInt32, g: Int
                switch i / 16 {
                case 0: f = (b & c) | (~b & d); g = i
                case 1: f = (d & b) | (~d & c); g = (5 * i + 1) % 16
                case 2: f = b ^ c ^ d; g = (3 * i + 5) % 16
                default: f = c ^ (b | ~d); g = (7 * i) % 16
                }
                let x = a &+ f &+ k[i] &+ w[g], r = s[i / 16 * 4 + i % 4]
                (a, d, c, b) = (d, c, b, b &+ (x << r | x >> (32 - r)))
            }
            h[0] &+= a; h[1] &+= b; h[2] &+= c; h[3] &+= d
        }
        return h.flatMap { BatchCAd.le32(Int($0)) }
    }

    private static let sbox: [UInt8] = {
        func rotl(_ x: UInt8, _ n: UInt8) -> UInt8 { x << n | x >> (8 - n) }
        var t = [UInt8](repeating: 0, count: 256)
        var p: UInt8 = 1, q: UInt8 = 1
        repeat {
            p = p ^ (p << 1) ^ (p & 0x80 != 0 ? 0x1B : 0)
            q ^= q << 1; q ^= q << 2; q ^= q << 4
            if q & 0x80 != 0 { q ^= 0x09 }
            t[Int(p)] = q ^ rotl(q, 1) ^ rotl(q, 2) ^ rotl(q, 3) ^ rotl(q, 4) ^ 0x63
        } while p != 1
        t[0] = 0x63
        return t
    }()

    private static let inverseSbox: [UInt8] = {
        var t = [UInt8](repeating: 0, count: 256)
        for (i, v) in sbox.enumerated() { t[Int(v)] = UInt8(i) }
        return t
    }()

    private static func mul(_ a: UInt8, _ b: UInt8) -> UInt8 {
        var a = a, b = b, r: UInt8 = 0
        while b != 0 {
            if b & 1 != 0 { r ^= a }
            a = a << 1 ^ (a & 0x80 != 0 ? 0x1B : 0)
            b >>= 1
        }
        return r
    }

    private static func expand(_ key: [UInt8]) -> [UInt8] {
        var w = key, rcon: UInt8 = 1
        for i in stride(from: 16, to: 176, by: 4) {
            var t = Array(w[(i - 4)..<i])
            if i % 16 == 0 {
                t = [sbox[Int(t[1])] ^ rcon, sbox[Int(t[2])], sbox[Int(t[3])], sbox[Int(t[0])]]
                rcon = mul(rcon, 2)
            }
            for j in 0..<4 { w.append(w[i - 16 + j] ^ t[j]) }
        }
        return w
    }

    static func encryptBlock(_ block: [UInt8], _ w: [UInt8]) -> [UInt8] {
        var s = zip(block, w[0..<16]).map(^)
        for round in 1...10 {
            s = (0..<16).map { sbox[Int(s[($0 + 4 * ($0 % 4)) % 16])] }
            if round < 10 {
                var n = s
                for c in 0..<4 {
                    let a = Array(s[(c * 4)..<(c * 4 + 4)])
                    for r in 0..<4 { n[c * 4 + r] = mul(a[r], 2) ^ mul(a[(r + 1) % 4], 3) ^ a[(r + 2) % 4] ^ a[(r + 3) % 4] }
                }
                s = n
            }
            for i in 0..<16 { s[i] ^= w[round * 16 + i] }
        }
        return s
    }

    static func decryptBlock(_ block: [UInt8], _ w: [UInt8]) -> [UInt8] {
        var s = zip(block, w[160..<176]).map(^)
        for round in stride(from: 9, through: 0, by: -1) {
            s = (0..<16).map { inverseSbox[Int(s[($0 + 16 - 4 * ($0 % 4)) % 16])] }
            for i in 0..<16 { s[i] ^= w[round * 16 + i] }
            if round > 0 {
                var n = s
                for c in 0..<4 {
                    let a = Array(s[(c * 4)..<(c * 4 + 4)])
                    for r in 0..<4 {
                        n[c * 4 + r] = mul(a[r], 14) ^ mul(a[(r + 1) % 4], 11) ^ mul(a[(r + 2) % 4], 13) ^ mul(a[(r + 3) % 4], 9)
                    }
                }
                s = n
            }
        }
        return s
    }

    static func keySchedule(_ key: [UInt8]) -> [UInt8] { expand(key) }

    static func cbcEncrypt(_ plain: [UInt8], key: [UInt8], iv: [UInt8]) -> [UInt8] {
        let w = expand(key), pad = 16 - plain.count % 16
        let p = plain + [UInt8](repeating: UInt8(pad), count: pad)
        var out = [UInt8](), prev = iv
        for i in stride(from: 0, to: p.count, by: 16) {
            prev = encryptBlock(zip(p[i..<(i + 16)], prev).map(^), w)
            out += prev
        }
        return out
    }

    static func cbcDecrypt(_ cipher: [UInt8], key: [UInt8], iv: [UInt8]) -> [UInt8]? {
        guard !cipher.isEmpty, cipher.count % 16 == 0 else { return nil }
        let w = expand(key)
        var out = [UInt8](), prev = iv
        for i in stride(from: 0, to: cipher.count, by: 16) {
            let block = Array(cipher[i..<(i + 16)])
            out += zip(decryptBlock(block, w), prev).map(^)
            prev = block
        }
        guard let pad = out.last, (1...16).contains(pad), out.suffix(Int(pad)).allSatisfy({ $0 == pad }) else { return nil }
        return Array(out.dropLast(Int(pad)))
    }
}

public struct EufyReading: Equatable, Sendable {
    public let weightKg: Double, impedanceOhm: Int
}

public enum EufyP2Error: Error, Equatable { case invalidMAC, noDeviceUUID }

public enum EufyP2Lib {
    static let iv = [UInt8](repeating: 0x30, count: 16)
    public static let companyID: UInt16 = 0xFF48

    public static func keyFromMAC(_ mac: String) throws -> [UInt8] {
        let clean = mac.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "").uppercased()
        guard clean.utf8.count == 12, clean.utf8.allSatisfy({ (0x30...0x39).contains($0) || (0x41...0x46).contains($0) }) else {
            throw EufyP2Error.invalidMAC
        }
        return EufyP2Crypto.md5(Array(clean.utf8))
    }

    public static func toHex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    public static func hexToBytes(_ hex: String) -> [UInt8] { ScaleBytes.hex(hex) }

    public static func encryptToHex(_ plaintext: String, key: [UInt8]) -> String {
        let enc = EufyP2Crypto.cbcEncrypt(Array(plaintext.utf8), key: key, iv: iv)
        return toHex(Array(Data(enc).base64EncodedString().utf8))
    }

    public static func decrypt(_ encrypted: [UInt8], key: [UInt8]) -> String? {
        EufyP2Crypto.cbcDecrypt(encrypted, key: key, iv: iv).map { String(decoding: $0, as: UTF8.self) }
    }

    public static func xorChecksum(_ bytes: [UInt8]) -> UInt8 { bytes.reduce(0, ^) }

    public static func buildSubContract(_ dataHex: String, prefix: UInt8) -> [[UInt8]] {
        let chars = Array(dataHex), length = chars.count
        let segments = max(1, (length + 29) / 30)
        return (0..<segments).map { i in
            let slice = String(chars[(i * 30)..<min((i + 1) * 30, length)])
            let body = [prefix, UInt8(truncatingIfNeeded: segments), UInt8(truncatingIfNeeded: i), UInt8(truncatingIfNeeded: length / 2)] + hexToBytes(slice)
            return body + [xorChecksum(body)]
        }
    }

    public struct SegmentReassembler: Sendable {
        private let prefix: UInt8
        private var buffer: [UInt8] = [], expected = 0, next = 0

        public init(prefix: UInt8) { self.prefix = prefix }

        public mutating func feed(_ f: [UInt8]) -> [UInt8]? {
            guard f.count >= 5, f[0] == prefix, xorChecksum(Array(f.dropLast())) == f[f.count - 1] else { return nil }
            let segments = Int(f[1]), index = Int(f[2])
            if index == 0 { buffer = []; expected = Int(f[3]); next = 0 }
            guard index == next else { return nil }
            buffer += f[4..<(f.count - 1)]
            next += 1
            guard index == segments - 1 else { return nil }
            let out = buffer, want = expected
            buffer = []; expected = 0; next = 0
            return out.count == want ? out : nil
        }
    }

    public static func parseWeightNotification(_ d: [UInt8]) -> EufyReading? {
        guard d.count == 16, d[0] == 0xCF, d[2] == 0x00 else { return nil }
        let kg = Double(ScaleBytes.u16le(d, 6)!) / 100
        guard kg >= 2, kg <= 200, d[12] == 0x00 else { return nil }
        return EufyReading(weightKg: kg, impedanceOhm: Int(d[10]) << 16 | Int(d[9]) << 8 | Int(d[8]))
    }

    public static func parseAdvertisement(_ v: [UInt8]) -> EufyReading? {
        guard v.count >= 19, v[6] == 0xCF, v[15] == 0x00 else { return nil }
        let kg = Double(ScaleBytes.u16le(v, 9)!) / 100
        guard kg >= 2, kg <= 200 else { return nil }
        return EufyReading(weightKg: kg, impedanceOhm: 0)
    }

    public static func macFromAdvertisement(_ ad: ScaleAdvertisement) -> String? {
        guard let v = ad.manufacturerData[companyID], v.count >= 19, v[6] == 0xCF, v[0..<6].contains(where: { $0 != 0 }) else { return nil }
        return toHex(Array(v[0..<6])).uppercased()
    }
}

public struct EufyP2Auth: Sendable {
    public let key: [UInt8]
    public let clientUUID: String
    public private(set) var deviceUUID: String?
    public private(set) var isAuthenticated = false
    private var c1 = EufyP2Lib.SegmentReassembler(prefix: 0xC1)

    public init(mac: String, clientUUID: String? = nil) throws {
        key = try EufyP2Lib.keyFromMAC(mac)
        self.clientUUID = clientUUID ?? String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(15))
    }

    public func buildC0() -> [[UInt8]] { EufyP2Lib.buildSubContract(EufyP2Lib.encryptToHex(clientUUID, key: key), prefix: 0xC0) }

    public mutating func handleC1(_ frame: [UInt8]) -> Bool {
        guard let payload = c1.feed(frame), let encrypted = Data(base64Encoded: String(decoding: payload, as: UTF8.self)),
              let uuid = EufyP2Lib.decrypt(Array(encrypted), key: key) else { return false }
        deviceUUID = uuid
        return true
    }

    public func buildC2() throws -> [[UInt8]] {
        guard let deviceUUID else { throw EufyP2Error.noDeviceUUID }
        return EufyP2Lib.buildSubContract(EufyP2Lib.encryptToHex("\(clientUUID)_\(deviceUUID)", key: key), prefix: 0xC2)
    }

    public mutating func handleC3(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 5, frame[0] == 0xC3 else { return false }
        isAuthenticated = frame[4] == 0
        return true
    }
}

public struct EufyP2Driver: ScaleGattDriver {
    public let id = "eufy-p2", displayName = "Eufy Smart Scale P2/P2 Pro"
    static let macKey = "eufy-p2/mac"
    private static let service = "FFF0", write = "FFF1", data = "FFF2", authChar = "FFF4"

    private let fixedClientUUID: String?
    private var mac: String?
    private var auth: EufyP2Auth?
    private var c3Seen = false
    private var last: EufyReading?

    public init(clientUUID: String? = nil) { fixedClientUUID = clientUUID }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        let name = ad.name.lowercased()
        return name.hasPrefix("eufy t9148") || name.hasPrefix("eufy t9149")
    }

    public mutating func prepare(advertisement ad: ScaleAdvertisement) {
        if let found = EufyP2Lib.macFromAdvertisement(ad) { mac = found }
    }

    private func frames(_ list: [[UInt8]]) -> [ScaleGattCommand] {
        list.map { .write(service: Self.service, characteristic: Self.write, bytes: $0, withResponse: true) }
    }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        auth = nil; c3Seen = false; last = nil
        guard let address = mac ?? context.saved[Self.macKey],
              let handler = try? EufyP2Auth(mac: address, clientUUID: fixedClientUUID) else {
            return ScaleGattOutput(finished: true)
        }
        auth = handler
        return ScaleGattOutput(commands: [.subscribe(service: Self.service, characteristic: Self.data),
                                          .subscribe(service: Self.service, characteristic: Self.authChar)] + frames(handler.buildC0()),
                               save: mac.map { [Self.macKey: $0] } ?? [:])
    }

    public mutating func received(characteristic: String, bytes d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        if characteristic == Self.data {
            guard auth?.isAuthenticated == true, let r = EufyP2Lib.parseWeightNotification(d), r != last else { return ScaleGattOutput() }
            last = r
            var m = ScaleMeasurement(weightKg: r.weightKg)
            if r.impedanceOhm > 0 { m.resistanceOhm = Double(r.impedanceOhm) }
            return ScaleGattOutput(measurements: [m])
        }
        guard characteristic == Self.authChar, auth != nil, let op = d.first else { return ScaleGattOutput() }
        switch op {
        case 0xC1:
            guard auth!.handleC1(d), let c2 = try? auth!.buildC2() else { return ScaleGattOutput() }
            return ScaleGattOutput(commands: frames(c2))
        case 0xC3:
            if c3Seen { return ScaleGattOutput() }
            guard auth!.handleC3(d) else { return ScaleGattOutput() }
            c3Seen = true
            return ScaleGattOutput(finished: !auth!.isAuthenticated)
        default:
            return ScaleGattOutput()
        }
    }
}
