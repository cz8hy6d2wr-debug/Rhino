import Foundation

public enum PersonalSegments {
    public struct Fix: Sendable, Equatable {

        public var t: Double
        public var lat: Double
        public var lon: Double
        public var alt: Double?
        public init(t: Double, lat: Double, lon: Double, alt: Double? = nil) {
            self.t = t
            self.lat = lat
            self.lon = lon
            self.alt = alt
        }
    }

    public struct Segment: Sendable, Equatable, Hashable, Codable, Identifiable {

        public let id: String
        public let points: [Point]
        public let meters: Double

        public let grade: Double?

        public var category: ElevationProfile.Hill.Category? {
            guard let grade, grade >= 0.03, meters >= 300 else { return nil }
            return ElevationProfile.category(score: meters * grade * 100)
        }

        public struct Point: Sendable, Equatable, Hashable, Codable {
            public let lat: Double
            public let lon: Double
            public init(lat: Double, lon: Double) {
                self.lat = lat
                self.lon = lon
            }
        }

        public init(id: String, points: [Point], meters: Double, grade: Double?) {
            self.id = id
            self.points = points
            self.meters = meters
            self.grade = grade
        }
    }

    public static let cellMeters = 40.0
    public static let minRuns = 3
    public static let minLength = 300.0
    public static let maxLength = 3_000.0
    public static let gateMeters = 40.0
    static let lengthTolerance = 0.15
    static let step = 20.0

    public static func find(_ tracks: [[Fix]]) -> [Segment] {
        let resampled = tracks.map(resample).filter { $0.count >= 2 }
        guard resampled.count >= minRuns, let first = resampled.first?.first else { return [] }
        let latCell = cellMeters / 111_195
        let lonCell = latCell / max(0.2, cos(first.lat * .pi / 180))
        func cell(_ f: Fix) -> (Int, Int) { (Int((f.lat / latCell).rounded(.down)), Int((f.lon / lonCell).rounded(.down))) }
        func key(_ i: Int, _ j: Int) -> Int64 { Int64(i) << 32 | Int64(UInt32(bitPattern: Int32(truncatingIfNeeded: j))) }

        var grid: [Int64: [(session: Int, fix: Fix)]] = [:]
        for (s, track) in resampled.enumerated() {
            for f in track { let (i, j) = cell(f); grid[key(i, j), default: []].append((s, f)) }
        }
        func sessions(near f: Fix) -> Int {
            let (ci, cj) = cell(f)
            var seen = Set<Int>()
            for di in -1...1 { for dj in -1...1 {
                for e in grid[key(ci + di, cj + dj)] ?? [] where !seen.contains(e.session) && meters(f, e.fix) <= cellMeters {
                    seen.insert(e.session)
                }
            } }
            return seen.count
        }

        var candidates: [[Fix]] = []
        for track in resampled {
            var run: [Fix] = []
            func close() {
                defer { run = [] }

                let trimmed = trim(run, by: cellMeters)
                let length = along(trimmed)
                guard length >= minLength else { return }
                candidates += split(trimmed, into: Int((length / maxLength).rounded(.up)))
            }
            for f in track {
                if sessions(near: f) >= minRuns { run.append(f) } else { close() }
            }
            close()
        }

        var kept: [Segment] = []
        for c in candidates {
            guard let a = c.first, let b = c.last else { continue }
            if kept.contains(where: { meters($0.points[0], a) < 2 * gateMeters && meters($0.points[$0.points.count - 1], b) < 2 * gateMeters }) { continue }
            let seg = segment(from: c)
            let timed = tracks.filter { time($0, on: seg) != nil }.count
            if timed >= minRuns { kept.append(seg) }
        }
        return kept
    }

    static func segment(from fixes: [Fix]) -> Segment {
        let pts = fixes.map { Segment.Point(lat: $0.lat, lon: $0.lon) }
        let length = along(fixes)
        let grade: Double? = {
            guard let a = fixes.first?.alt, let b = fixes.last?.alt, length > 0 else { return nil }
            return (b - a) / length
        }()
        func r(_ v: Double) -> String { String(format: "%.4f", v) }
        let id = "\(r(pts[0].lat)),\(r(pts[0].lon))>\(r(pts[pts.count - 1].lat)),\(r(pts[pts.count - 1].lon))"
        return Segment(id: id, points: pts, meters: length, grade: grade)
    }

    static func trim(_ run: [Fix], by m: Double) -> [Fix] {
        guard run.count >= 2 else { return [] }
        var lo = 0, acc = 0.0
        while lo + 1 < run.count, acc < m { acc += meters(run[lo], run[lo + 1]); lo += 1 }
        var hi = run.count - 1
        acc = 0
        while hi - 1 > lo, acc < m { acc += meters(run[hi - 1], run[hi]); hi -= 1 }
        return hi > lo ? Array(run[lo...hi]) : []
    }

    static func split(_ run: [Fix], into pieces: Int) -> [[Fix]] {
        guard pieces > 1 else { return [run] }
        let total = along(run), each = total / Double(pieces)
        var out: [[Fix]] = [], current: [Fix] = [run[0]], acc = 0.0
        for i in 1..<run.count {
            acc += meters(run[i - 1], run[i])
            current.append(run[i])
            if acc >= each * Double(out.count + 1), out.count < pieces - 1 {
                out.append(current)
                current = [run[i]]
            }
        }
        out.append(current)
        return out.filter { along($0) >= minLength }
    }

    public static func time(_ track: [Fix], on segment: Segment) -> Double? {
        guard track.count >= 2, segment.points.count >= 2 else { return nil }
        let start = segment.points[0], end = segment.points[segment.points.count - 1]
        let shape = segment.points.map { RouteMatch.Point(lat: $0.lat, lon: $0.lon) }
        var best: Double?
        var i = 0
        while i < track.count {
            guard meters(start, track[i]) <= gateMeters else { i += 1; continue }

            var s = i
            while s + 1 < track.count, meters(start, track[s + 1]) <= meters(start, track[s]) { s += 1 }

            var walked = 0.0, j = s, e: Int?
            while j + 1 < track.count, walked <= segment.meters * (1 + lengthTolerance) {
                walked += meters(track[j], track[j + 1])
                j += 1
                if meters(end, track[j]) <= gateMeters {
                    var k = j
                    while k + 1 < track.count, meters(end, track[k + 1]) < meters(end, track[k]) { k += 1 }
                    e = k
                    break
                }
            }
            if let e {
                let pass = Array(track[s...e])
                let length = along(pass)
                if abs(length - segment.meters) <= segment.meters * lengthTolerance {
                    let p = resample(pass).map { RouteMatch.Point(lat: $0.lat, lon: $0.lon) }
                    if RouteMatch.share(p, near: shape) >= RouteMatch.overlapShare,
                       RouteMatch.share(shape, near: p) >= RouteMatch.overlapShare {
                        let secs = track[e].t - track[s].t
                        if secs > 0 { best = min(best ?? secs, secs) }
                    }
                }
                i = e + 1
            } else {
                i = s + 1
            }
        }
        return best
    }

    static func resample(_ track: [Fix]) -> [Fix] {
        guard track.count >= 2 else { return track }
        var out = [track[0]], carry = 0.0
        for k in 1..<track.count {
            let a = track[k - 1], b = track[k], d = meters(a, b)
            guard d > 0 else { continue }
            var t = step - carry
            while t <= d {
                let f = t / d
                out.append(Fix(t: a.t + (b.t - a.t) * f, lat: a.lat + (b.lat - a.lat) * f, lon: a.lon + (b.lon - a.lon) * f,
                               alt: a.alt.flatMap { x in b.alt.map { x + ($0 - x) * f } }))
                t += step
            }
            carry = d - (t - step)
        }
        if out.last != track.last { out.append(track[track.count - 1]) }
        return out
    }

    static func along(_ fixes: [Fix]) -> Double { zip(fixes, fixes.dropFirst()).reduce(0) { $0 + meters($1.0, $1.1) } }

    static func meters(_ a: Fix, _ b: Fix) -> Double {
        RouteMatch.meters(.init(lat: a.lat, lon: a.lon), .init(lat: b.lat, lon: b.lon))
    }
    static func meters(_ a: Segment.Point, _ b: Fix) -> Double {
        RouteMatch.meters(.init(lat: a.lat, lon: a.lon), .init(lat: b.lat, lon: b.lon))
    }
}
