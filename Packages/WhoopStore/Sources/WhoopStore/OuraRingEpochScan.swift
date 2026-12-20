import Foundation

public enum OuraRingEpochScan {

    public struct Cluster: Equatable, Sendable {

        public let epochUnix: Int
        public let rows: Int

        public let firstStoredUtc: Int
        public let lastStoredUtc: Int

        public init(epochUnix: Int, rows: Int, firstStoredUtc: Int, lastStoredUtc: Int) {
            self.epochUnix = epochUnix
            self.rows = rows
            self.firstStoredUtc = firstStoredUtc
            self.lastStoredUtc = lastStoredUtc
        }
    }

    public static let defaultToleranceSeconds = 21_600

    public static func summaryLine(_ clusters: [Cluster]) -> String? {
        guard clusters.count > 1, let newest = clusters.first else { return nil }
        var line = "ouraRingEpoch clusters=\(clusters.count) newest=\(isoDay(newest.epochUnix)) rows=\(newest.rows)"
        for older in clusters.dropFirst() {
            let gapDays = Double(newest.epochUnix - older.epochUnix) / 86_400
            line += " | epoch=\(isoDay(older.epochUnix)) rows=\(older.rows)"
                + " gapDays=\(String(format: "%.1f", gapDays))"
                + " stored=\(isoDay(older.firstStoredUtc))..\(isoDay(older.lastStoredUtc))"
        }
        return line
    }

    static func isoDay(_ unix: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(unix)))
    }

    public static func cluster(_ rows: [(ringTs: UInt32, utc: Int)],
                               toleranceSeconds: Int = defaultToleranceSeconds) -> [Cluster] {
        let points = rows
            .filter { $0.ringTs > 0 }
            .map { (epoch: $0.utc - Int($0.ringTs) / 10, utc: $0.utc) }
            .sorted { $0.epoch < $1.epoch }
        guard !points.isEmpty else { return [] }

        var runs: [[(epoch: Int, utc: Int)]] = []
        var run: [(epoch: Int, utc: Int)] = [points[0]]

        for point in points.dropFirst() {

            if point.epoch - run[run.count - 1].epoch <= toleranceSeconds {
                run.append(point)
            } else {
                runs.append(run)
                run = [point]
            }
        }
        runs.append(run)

        let clusters = runs.map { r -> Cluster in
            let epochs = r.map(\.epoch).sorted()
            let utcs = r.map(\.utc)
            return Cluster(epochUnix: epochs[epochs.count / 2],
                           rows: r.count,
                           firstStoredUtc: utcs.min() ?? 0,
                           lastStoredUtc: utcs.max() ?? 0)
        }

        return clusters.sorted {
            if $0.epochUnix != $1.epochUnix { return $0.epochUnix > $1.epochUnix }
            if $0.rows != $1.rows { return $0.rows > $1.rows }
            return $0.firstStoredUtc > $1.firstStoredUtc
        }
    }
}
