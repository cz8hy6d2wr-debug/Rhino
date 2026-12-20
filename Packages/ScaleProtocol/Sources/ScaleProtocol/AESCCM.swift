import Foundation

enum AESCCM {

    static func open(ciphertext: [UInt8], tag: [UInt8], nonce: [UInt8], aad: [UInt8], key: [UInt8]) -> [UInt8]? {
        guard key.count == 16, nonce.count == 12, tag.count >= 4, tag.count <= 16, tag.count % 2 == 0,
              aad.count < 0xFF00 else { return nil }
        let schedule = expandKey(key)

        func counterBlock(_ i: Int) -> [UInt8] {
            [2] + nonce + [UInt8((i >> 16) & 0xFF), UInt8((i >> 8) & 0xFF), UInt8(i & 0xFF)]
        }

        var plain = [UInt8]()
        plain.reserveCapacity(ciphertext.count)
        var index = 0
        while index < ciphertext.count {
            let stream = encrypt(counterBlock(index / 16 + 1), schedule)
            for j in 0..<min(16, ciphertext.count - index) { plain.append(ciphertext[index + j] ^ stream[j]) }
            index += 16
        }

        let flags = UInt8((aad.isEmpty ? 0 : 0x40) | (((tag.count - 2) / 2) << 3) | 2)
        let length = plain.count
        var mac = encrypt([flags] + nonce + [UInt8((length >> 16) & 0xFF), UInt8((length >> 8) & 0xFF), UInt8(length & 0xFF)], schedule)
        func absorb(_ bytes: [UInt8]) {
            var offset = 0
            while offset < bytes.count {
                var block = mac
                for j in 0..<min(16, bytes.count - offset) { block[j] ^= bytes[offset + j] }
                mac = encrypt(block, schedule)
                offset += 16
            }
        }
        if !aad.isEmpty { absorb([UInt8(aad.count >> 8), UInt8(aad.count & 0xFF)] + aad) }
        absorb(plain)

        let first = encrypt(counterBlock(0), schedule)
        var difference: UInt8 = 0
        for j in 0..<tag.count { difference |= (mac[j] ^ first[j]) ^ tag[j] }
        return difference == 0 ? plain : nil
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
