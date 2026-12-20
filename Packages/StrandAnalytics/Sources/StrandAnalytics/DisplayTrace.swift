import Foundation

public struct DisplayMetrics: Sendable, Equatable {

    public let horizontalSizeClass: String?

    public let verticalSizeClass: String?

    public let widthPt: Double
    public let heightPt: Double

    public let scale: Double

    public let safeTop: Double
    public let safeBottom: Double
    public let safeLeading: Double
    public let safeTrailing: Double

    public let dynamicType: String?

    public let orientation: String

    public let theme: String

    public init(horizontalSizeClass: String?, verticalSizeClass: String?,
                widthPt: Double, heightPt: Double, scale: Double,
                safeTop: Double, safeBottom: Double, safeLeading: Double, safeTrailing: Double,
                dynamicType: String?, orientation: String, theme: String) {
        self.horizontalSizeClass = horizontalSizeClass
        self.verticalSizeClass = verticalSizeClass
        self.widthPt = widthPt; self.heightPt = heightPt; self.scale = scale
        self.safeTop = safeTop; self.safeBottom = safeBottom
        self.safeLeading = safeLeading; self.safeTrailing = safeTrailing
        self.dynamicType = dynamicType; self.orientation = orientation; self.theme = theme
    }
}

public struct DataVolume: Sendable, Equatable {

    public let dbRows: Int

    public let importedDays: Int

    public let workouts: Int

    public let lastRenderRows: Int?

    public init(dbRows: Int, importedDays: Int, workouts: Int, lastRenderRows: Int?) {
        self.dbRows = dbRows; self.importedDays = importedDays
        self.workouts = workouts; self.lastRenderRows = lastRenderRows
    }
}

public enum DisplayTrace {

    public static func dataVolumeLine(_ v: DataVolume) -> String {
        let last = v.lastRenderRows.map(String.init) ?? "n/a"
        return "dataVolume dbRows=\(v.dbRows) importedDays=\(v.importedDays) "
            + "workouts=\(v.workouts) lastRenderRows=\(last)"
    }

    public static func deviceMetricsLine(_ m: DisplayMetrics) -> String {
        let h = m.horizontalSizeClass ?? "n/a"
        let v = m.verticalSizeClass ?? "n/a"
        let dt = m.dynamicType ?? "n/a"
        return "deviceMetrics "
            + "size=\(pt(m.widthPt))x\(pt(m.heightPt))pt @\(scaleLabel(m.scale))x "
            + "sizeClass=\(h)/\(v) "
            + "safeArea=t\(pt(m.safeTop)) b\(pt(m.safeBottom)) l\(pt(m.safeLeading)) r\(pt(m.safeTrailing)) "
            + "dynamicType=\(dt) orientation=\(m.orientation) theme=\(m.theme)"
    }

    public static func frameSummaryLine(frames: Int, meanMs: Double, p95Ms: Double,
                                        hitches: Int, worstMs: Double, hitchThresholdMs: Double) -> String {
        "frameSummary frames=\(frames) mean=\(ms(meanMs))ms p95=\(ms(p95Ms))ms "
            + "hitches=\(hitches) worst=\(ms(worstMs))ms threshold=\(ms(hitchThresholdMs))ms"
    }

    public static func memoryHighWaterLine(peakMB: Double) -> String {
        "memoryHighWater peak=\(ms(peakMB))MB"
    }

    static func pt(_ v: Double) -> String { String(Int((max(0, v)).rounded())) }

    static func scaleLabel(_ v: Double) -> String { v > 0 ? String(format: "%.1f", v) : "?" }

    static func ms(_ v: Double) -> String { String(format: "%.1f", max(0, v)) }
}

public enum DisplayReadout {

    public static func deviceMetricsNow(taggedTail: [String]) -> String? {
        for line in taggedTail.reversed() {
            if let r = line.range(of: "deviceMetrics ") {
                let frag = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !frag.isEmpty { return frag }
            }
        }
        return nil
    }

    public static func frameSummaryNow(taggedTail: [String]) -> String? {
        for line in taggedTail.reversed() {
            if let r = line.range(of: "frameSummary ") {
                let frag = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !frag.isEmpty { return frag }
            }
        }
        return nil
    }
}
