import Foundation

public enum RoutePlanning {
    public typealias Point = RouteMatch.Point

    public static let streetFactor = 1.25

    public static func loopStops(from start: Point, meters: Double, heading: Double) -> [Point] {
        let side = meters / 3 / streetFactor
        return [offset(start, side, heading - 30), offset(start, side, heading + 30)]
    }

    public static func turnaround(from start: Point, meters: Double, heading: Double) -> Point {
        offset(start, meters / 2 / streetFactor, heading)
    }

    public static func rescale(_ stops: [Point], from start: Point, got: Double, want: Double) -> [Point] {
        guard got > 0 else { return stops }
        let k = max(0.5, min(2, want / got))
        return stops.map { Point(lat: start.lat + ($0.lat - start.lat) * k, lon: start.lon + ($0.lon - start.lon) * k) }
    }

    public static func trimSpurs(_ line: [Point], maxSpur: Double = 1_000) -> [Point] {
        guard line.count >= 4 else { return line }
        var out = line
        var i = 0
        while i < out.count - 2 {
            var cut: Int?
            var walked = 0.0
            var j = i + 1
            while j < out.count {
                walked += RouteMatch.meters(out[j - 1], out[j])
                if walked > maxSpur { break }
                if walked > 40, RouteMatch.meters(out[i], out[j]) < 30, isThereAndBack(Array(out[i...j])) { cut = j }
                j += 1
            }
            if let cut {
                out.removeSubrange((i + 1)...cut)
            } else {
                i += 1
            }
        }
        return out
    }

    static func isThereAndBack(_ s: [Point]) -> Bool {
        let half = s.count / 2
        guard half >= 1 else { return false }
        let way = Array(s[0...half]), back = Array(s[half...])
        return way.allSatisfy { p in back.contains { RouteMatch.meters(p, $0) < 30 } }
    }

    public static func meters(_ line: [Point]) -> Double {
        zip(line, line.dropFirst()).reduce(0) { $0 + RouteMatch.meters($1.0, $1.1) }
    }

    static func offset(_ p: Point, _ m: Double, _ degrees: Double) -> Point {
        let r = degrees * .pi / 180
        return Point(lat: p.lat + m * cos(r) / 111_195,
                     lon: p.lon + m * sin(r) / (111_195 * cos(p.lat * .pi / 180)))
    }
}
