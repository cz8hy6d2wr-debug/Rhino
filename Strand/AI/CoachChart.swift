import SwiftUI
import StrandDesign

struct CoachChartArtifact {
    enum Kind: String { case charge, effort, hrv, rhr, sleep, weight, other }

    let title: String
    let points: [TrendPoint]
    let valueRange: ClosedRange<Double>
    let kind: Kind

    var valueFormat: (Double) -> String {
        switch kind {
        case .charge: return { "\(Int($0.rounded()))" }
        case .effort: return { String(format: "%.1f", $0) }
        case .hrv:    return { "\(Int($0.rounded())) ms" }
        case .rhr:    return { "\(Int($0.rounded())) bpm" }
        case .sleep:  return { String(format: "%.1f h", $0) }
        case .weight: return { String(format: "%.1f kg", $0) }
        case .other:  return { String(format: "%.1f", $0) }
        }
    }
}

struct CoachChartSnapshot: Codable, Equatable {
    struct Point: Codable, Equatable { let date: Date; let value: Double }

    let title: String
    let kind: String
    let points: [Point]
    let lo: Double
    let hi: Double

    init(_ art: CoachChartArtifact) {
        title = art.title
        kind = art.kind.rawValue
        points = art.points.map { Point(date: $0.date, value: $0.value) }
        lo = art.valueRange.lowerBound
        hi = art.valueRange.upperBound
    }

    var artifact: CoachChartArtifact {
        CoachChartArtifact(
            title: title,
            points: points.map { TrendPoint(date: $0.date, value: $0.value) },
            valueRange: lo <= hi ? lo...hi : hi...lo,
            kind: CoachChartArtifact.Kind(rawValue: kind) ?? .charge
        )
    }
}
