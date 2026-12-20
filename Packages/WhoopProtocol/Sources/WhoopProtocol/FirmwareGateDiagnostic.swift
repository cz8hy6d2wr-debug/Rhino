import Foundation

public func firmwareGateDiagnostic(payload: [UInt8], nameEndIndex: Int) -> String {
    let at93 = payload.count > 93 ? String(payload[93]) : "n/a"
    let lo = min(88, payload.count)
    let hi = min(101, payload.count)
    let window = lo < hi
        ? payload[lo..<hi].map { String(format: "%02x", $0) }.joined()
        : ""
    return "fw gate: no version decoded — len=\(payload.count) at93=\(at93) expected=50"
        + " nameEnd=\(nameEndIndex) hex[\(lo)..<\(hi)]=\(window)"
}
