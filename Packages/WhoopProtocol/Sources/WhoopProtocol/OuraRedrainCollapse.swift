import Foundation

public enum OuraRedrainCollapse {

    public static func withoutRedrainedRuns(_ beats: [RRInterval],
                                            withinSeconds: Int = 2,
                                            minimumRun: Int = 3) -> [RRInterval] {
        guard minimumRun > 1, withinSeconds > 0, beats.count > minimumRun else { return beats }

        var lastKept: [String: Int] = [:]
        var dropped = Set<Int>()

        var index = 0
        while index < beats.count {
            let ts = beats[index].ts
            var end = index
            while end < beats.count, beats[end].ts == ts { end += 1 }

            var byChannel: [Int: [Int]] = [:]
            for i in index..<end {
                guard let channel = beats[i].srcChannel, channel.isOura else { continue }
                byChannel[channel.rawValue, default: []].append(i)
            }

            for (channel, indices) in byChannel where indices.count >= minimumRun {
                let signature = "\(channel):" + indices.map { String(beats[$0].rrMs) }.joined(separator: ",")
                if let previous = lastKept[signature], ts - previous > 0, ts - previous <= withinSeconds {
                    dropped.formUnion(indices)
                } else {
                    lastKept[signature] = ts
                }
            }
            index = end
        }

        guard !dropped.isEmpty else { return beats }
        return beats.enumerated().filter { !dropped.contains($0.offset) }.map(\.element)
    }
}
