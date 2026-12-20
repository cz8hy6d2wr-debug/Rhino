import Foundation
import StrandAnalytics

struct GhostRace: Equatable {
    struct Mark: Equatable {

        let t: Double

        let m: Double
    }

    let marks: [Mark]

    static let minimumCover = 0.9

    static func make(line: [RouteFollowing.Point], points: [(lat: Double, lon: Double, tMs: Int64)]) -> GhostRace? {
        guard line.count >= 2, points.count >= 2, let start = points.first?.tMs else { return nil }
        var follow = RouteFollowing(line: line)
        var marks: [Mark] = []
        var best = 0.0
        for p in points {
            _ = follow.update(.init(lat: p.lat, lon: p.lon), at: Double(p.tMs) / 1000)
            best = max(best, follow.doneM)
            marks.append(Mark(t: Double(p.tMs - start) / 1000, m: best))
        }
        guard follow.totalM > 0, best >= minimumCover * follow.totalM else { return nil }

        let race = GhostRace(marks: marks)
        guard let half = race.seconds(toReach: best / 2), let end = marks.last?.t, end > 0,
              (0.25...0.75).contains(half / end) else { return nil }
        return race
    }

    func metres(at elapsed: Double) -> Double {
        guard let first = marks.first, let last = marks.last else { return 0 }
        if elapsed <= first.t { return first.m }
        if elapsed >= last.t { return last.m }
        let i = marks.firstIndex { $0.t >= elapsed } ?? marks.count - 1
        let a = marks[i - 1], b = marks[i]
        return b.t == a.t ? b.m : a.m + (b.m - a.m) * (elapsed - a.t) / (b.t - a.t)
    }

    func seconds(toReach m: Double) -> Double? {
        guard let i = marks.firstIndex(where: { $0.m >= m }) else { return nil }
        guard i > 0 else { return marks[0].t }
        let a = marks[i - 1], b = marks[i]
        return b.m == a.m ? b.t : a.t + (b.t - a.t) * (m - a.m) / (b.m - a.m)
    }

    func lead(doneM: Double, elapsed: Double) -> Double? {
        if let t = seconds(toReach: doneM) { return t - elapsed }
        guard let last = marks.last else { return nil }
        return last.t - elapsed
    }

    struct Lead: Equatable {
        static let margin = 3.0

        static let settleM = 100.0
        private(set) var ahead: Bool?

        mutating func update(lead: Double, doneM: Double) -> Bool? {
            guard abs(lead) >= Self.margin else { return nil }
            let now = lead > 0
            defer { ahead = now }
            guard let was = ahead, doneM >= Self.settleM, was != now else { return nil }
            return now
        }
    }
}
