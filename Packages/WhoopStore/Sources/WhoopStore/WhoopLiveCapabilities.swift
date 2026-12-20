import Foundation

public enum WhoopLiveCapabilities {

    public static let base: Set<Metric> = [.hr, .hrv, .skinTemp, .sleep, .strainLoad]

    public static func isFiveOrMG(model: String) -> Bool {
        let m = model.lowercased()
        return m.contains("5") || m.contains("mg")
    }

    public static func metrics(forModel model: String) -> Set<Metric> {
        var caps = base
        if isFiveOrMG(model: model) { caps.insert(.steps) }
        return caps
    }

    public static func encoded(forModel model: String) -> String {
        metrics(forModel: model).map(\.rawValue).sorted().joined(separator: ",")
    }

    public static func withoutCalibratedSpo2(_ caps: Set<Metric>) -> Set<Metric> {
        caps.subtracting([.spo2])
    }

    public static func stripSpo2Token(fromEncoded encoded: String) -> String {
        encoded
            .split(separator: ",", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != Metric.spo2.rawValue }
            .joined(separator: ",")
    }
}
