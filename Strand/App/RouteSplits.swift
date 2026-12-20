import Foundation

enum RouteSplits {
    struct Split: Equatable {

        let index: Int

        let meters: Double
        let seconds: Double

        var pace: Double { meters > 0 ? seconds / (meters / 1000) : 0 }
    }

    static let pauseGapSec = 20.0
    static let pauseGapMeters = 20.0

    static func splits(_ points: [WorkoutRoutePoint], every unit: Double = 1000) -> [Split] {
        guard points.count >= 2, unit > 0 else { return [] }
        var out: [Split] = []
        var covered = 0.0
        var elapsed = 0.0
        for i in 1..<points.count {
            let a = points[i - 1], b = points[i]
            var leg = RouteMath.haversineMeters(.init(a.lat, a.lon), .init(b.lat, b.lon))
            var dt = Double(b.tMs - a.tMs) / 1000
            guard dt > 0, leg.isFinite else { continue }
            if dt > pauseGapSec && leg < pauseGapMeters { continue }

            while covered + leg >= unit {
                let need = unit - covered
                let share = dt * need / leg
                out.append(Split(index: out.count + 1, meters: unit, seconds: elapsed + share))
                leg -= need; dt -= share
                covered = 0; elapsed = 0
            }
            covered += leg
            elapsed += dt
        }

        if covered >= 100 {
            out.append(Split(index: out.count + 1, meters: covered, seconds: elapsed))
        }
        return out
    }
}
