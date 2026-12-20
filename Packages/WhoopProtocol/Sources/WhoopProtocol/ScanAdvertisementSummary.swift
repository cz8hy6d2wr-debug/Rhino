import Foundation

public enum ScanAdvertisementSummary {

    public static func line(flags: Int?,
                            serviceUuids: [String],
                            serviceDataLengths: [String: Int],
                            manufacturerDataLengths: [Int: Int],
                            txPower: Int?,
                            localNameLength: Int?,
                            connectable: Bool) -> String {
        var parts: [String] = []
        parts.append("flags=" + (flags.map { String(format: "0x%02x", $0) } ?? "none"))
        parts.append("connectable=\(connectable)")
        let svc = serviceUuids.map(canonicalUuid).sorted()
        parts.append("svc=" + (svc.isEmpty ? "none" : svc.joined(separator: ",")))

        let svcData = serviceDataLengths.map { (canonicalUuid($0.key), $0.value) }.sorted { $0.0 < $1.0 }
        parts.append("svcData=" + (svcData.isEmpty ? "none"
            : svcData.map { "\($0.0):\($0.1)B" }.joined(separator: ",")))
        parts.append("mfg=" + (manufacturerDataLengths.isEmpty ? "none"
            : manufacturerDataLengths.sorted { $0.key < $1.key }
                .map { String(format: "0x%04x:%dB", $0.key, $0.value) }.joined(separator: ",")))
        parts.append("tx=" + (txPower.map(String.init) ?? "none"))
        parts.append("nameLen=" + (localNameLength.map(String.init) ?? "none"))
        return "[adv] " + parts.joined(separator: " ")
    }

    static func canonicalUuid(_ s: String) -> String {
        switch s.count {
        case 4: return "0000\(s)-0000-1000-8000-00805f9b34fb"
        case 8: return "\(s)-0000-1000-8000-00805f9b34fb"
        default: return s
        }
    }

    public static func localNameLength(_ name: String?) -> Int? {
        name.map { $0.utf8.count }
    }

}
