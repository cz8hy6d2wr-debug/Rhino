#if !os(watchOS)
import SwiftUI
#if canImport(Accessibility)
import Accessibility
#endif

public struct AudioGraphPoint: Equatable, Sendable {

    public let x: Double

    public let y: Double

    public let label: String

    public init(x: Double, y: Double, label: String) {
        self.x = x
        self.y = y
        self.label = label
    }
}

public struct AudioGraphPlan: Equatable, Sendable {
    public let title: String
    public let xLabel: String
    public let yLabel: String
    public let xRange: ClosedRange<Double>
    public let yRange: ClosedRange<Double>
    public let points: [AudioGraphPoint]

    public static func series(title: String,
                              xLabel: String,
                              yLabel: String,
                              points: [AudioGraphPoint]) -> AudioGraphPlan {
        let sorted = points.sorted { $0.x < $1.x }
        return AudioGraphPlan(
            title: title,
            xLabel: xLabel,
            yLabel: yLabel,
            xRange: Self.span(sorted.map(\.x)),
            yRange: Self.span(sorted.map(\.y)),
            points: sorted
        )
    }

    public init(title: String, xLabel: String, yLabel: String,
                xRange: ClosedRange<Double>, yRange: ClosedRange<Double>,
                points: [AudioGraphPoint]) {
        self.title = title
        self.xLabel = xLabel
        self.yLabel = yLabel
        self.xRange = xRange
        self.yRange = yRange
        self.points = points
    }

    static func span(_ values: [Double]) -> ClosedRange<Double> {
        guard let lo = values.min(), let hi = values.max() else { return 0...1 }
        guard hi <= lo else { return lo...hi }
        let pad = Swift.max(0.5, abs(lo) * 0.01)
        return (lo - pad)...(lo + pad)
    }
}

#if canImport(Accessibility)

final class PlanChartDescriptor: AXChartDescriptorRepresentable {
    private let plan: AudioGraphPlan

    init(_ plan: AudioGraphPlan) { self.plan = plan }

    func makeChartDescriptor() -> AXChartDescriptor {
        let xAxis = AXNumericDataAxisDescriptor(
            title: plan.xLabel,
            range: plan.xRange,
            gridlinePositions: [],
            valueDescriptionProvider: { [points = plan.points] value in

                Self.nearestLabel(to: value, in: points)
            }
        )
        let yAxis = AXNumericDataAxisDescriptor(
            title: plan.yLabel,
            range: plan.yRange,
            gridlinePositions: [],
            valueDescriptionProvider: { String(format: "%.1f", $0) }
        )
        let series = AXDataSeriesDescriptor(
            name: plan.title,
            isContinuous: true,
            dataPoints: plan.points.map { AXDataPoint(x: $0.x, y: $0.y, additionalValues: [], label: $0.label) }
        )
        return AXChartDescriptor(title: plan.title,
                                 summary: nil,
                                 xAxis: xAxis,
                                 yAxis: yAxis,
                                 additionalAxes: [],
                                 series: [series])
    }

    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {

    }

    private static func nearestLabel(to value: Double, in points: [AudioGraphPoint]) -> String {
        points.min(by: { abs($0.x - value) < abs($1.x - value) })?.label ?? ""
    }
}

extension View {

    func audioGraph(_ plan: AudioGraphPlan) -> some View {
        accessibilityChartDescriptor(PlanChartDescriptor(plan))
    }
}
#else
extension View {

    func audioGraph(_ plan: AudioGraphPlan) -> some View { self }
}
#endif
#endif
