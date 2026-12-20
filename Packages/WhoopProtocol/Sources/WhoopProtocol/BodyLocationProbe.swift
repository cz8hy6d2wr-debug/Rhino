import Foundation

public enum BodyLocationProbe {

    public static func format(frame: [UInt8], cmdOff: Int, isWhoop5: Bool, prevPayloadHex: String?) -> (text: String, payloadHex: String?) {
        let fam = isWhoop5 ? "WHOOP 5/MG" : "WHOOP 4.0"
        let payStart = cmdOff + 1
        let payEnd = frame.count - 4
        let hasPayload = payEnd > payStart
        let pay: [UInt8] = hasPayload ? Array(frame[payStart..<payEnd]) : []

        let resultCode: Int? = (isWhoop5 && frame.count > 12) ? Int(frame[12]) : nil
        let resultLabel: String?
        switch resultCode {
        case 0: resultLabel = "FAILURE"
        case 1: resultLabel = "SUCCESS"
        case 2: resultLabel = "PENDING"
        case 3: resultLabel = "UNSUPPORTED"
        case nil: resultLabel = nil
        default: resultLabel = "result\(resultCode!)"
        }
        let verdict: String
        if resultCode == 3 {
            verdict = "opcode 84 REJECTED by firmware (UNSUPPORTED)"
        } else if hasPayload {
            verdict = "opcode 84 ACCEPTED — \(pay.count)-byte payload"
        } else {
            verdict = "opcode 84 answered with a bare stub — ambiguous"
        }

        var sb = ""
        sb += "#690 BODY-LOCATION PROBE — \(fam)\n"
        sb += "Verdict: \(verdict)\n"
        if let resultLabel { sb += "Result code @12: \(resultLabel)(\(resultCode!))\n" }

        sb += "\nRaw frame (\(frame.count) B):\n"
        sb += frame.map { String(format: "%02x", $0) }.joined() + "\n"

        var payloadHex: String?
        if hasPayload {
            payloadHex = pay.map { String(format: "%02x", $0) }.joined()
            sb += "\nPayload (\(pay.count) B, CRC excluded):\n"
            sb += hexGrid(pay)

            if !isWhoop5, pay.count >= 4 {
                let revision = Int(pay[0])
                let location = Int(pay[1])
                let confidence = Int(pay[2])
                let status = Int(pay[3])
                sb += "\nDecoded:\n"
                sb += "  revision:   \(revision)\n"
                sb += "  location:   \(location)  (\(locationLabel(location)))\n"
                sb += "  confidence: \(confidence)  (raw)\n"
                sb += "  status:     \(status)  (raw)\n"
            } else if !isWhoop5 {
                sb += "\nPayload shorter than the 4-byte body-location record — fields kept raw only\n"
            } else {
                sb += "\n5/MG: the record's offset inside the puffin envelope is unconfirmed — NOT decoded (the raw grid above stands); a real capture is needed to map the fields\n"
            }

            sb += "\n"
            if let prevPayloadHex, prevPayloadHex.count == payloadHex!.count {
                let prev = hexToBytes(prevPayloadHex)
                var deltas = ""
                for i in pay.indices where prev[i] != Int(pay[i]) {
                    deltas += String(format: " @%02d:%02x→%02x", i, prev[i], Int(pay[i]))
                }
                if deltas.isEmpty {
                    sb += "Δ vs previous capture: identical — re-probe after moving/re-seating the strap to expose the fields"
                } else {
                    sb += "Δ vs previous capture:\(deltas)"
                }
            } else {
                sb += "Δ vs previous capture: first capture — probe again in another position to diff"
            }
        } else {
            sb += "\nNo payload beyond the command byte (bare stub) — this reply carried no body-location data, which is not the same as the firmware having none (see the Verdict above)"
        }
        return (sb, payloadHex)
    }

    private static func locationLabel(_ v: Int) -> String {
        switch v {
        case 0: return "UNKNOWN"
        case 1: return "WRIST"
        case 2: return "BICEP"
        case 3: return "CALF"
        case 4: return "SIDE_TORSO"
        case 5: return "GLUTE"
        case 7: return "ANKLE"
        case 128: return "NOT_CONCLUSIVE"
        case 160: return "UNKNOWN_GARMENT"
        default: return "raw\(v)"
        }
    }

    private static func hexGrid(_ bytes: [UInt8]) -> String {
        var sb = ""
        var i = 0
        while i < bytes.count {
            sb += String(format: "  @%02d ", i)
            var j = i
            while j < min(i + 8, bytes.count) {
                sb += String(format: " %02x", bytes[j])
                j += 1
            }
            sb += "\n"
            i += 8
        }
        return sb
    }

    private static func hexToBytes(_ hex: String) -> [Int] {
        let chars = Array(hex)
        var out: [Int] = []
        out.reserveCapacity(chars.count / 2)
        var i = 0
        while i + 1 < chars.count {
            out.append((Int(String(chars[i]), radix: 16) ?? 0) << 4 | (Int(String(chars[i + 1]), radix: 16) ?? 0))
            i += 2
        }
        return out
    }
}
