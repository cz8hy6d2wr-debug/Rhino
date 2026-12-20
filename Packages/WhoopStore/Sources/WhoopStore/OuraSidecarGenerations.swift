import Foundation

public enum OuraSidecarGenerations {

    public static func entryName(kind: String) -> String { "oura-\(kind).jsonl" }

    public static func classify(filename: String, kinds: [String]) -> (kind: String, generation: Int)? {
        for kind in kinds where filename.hasPrefix("oura-\(kind)-") {
            guard let range = filename.range(of: ".jsonl") else { continue }
            let tail = filename[range.upperBound...]
            if tail.isEmpty { return (kind, 0) }
            guard tail.hasPrefix("."), tail.count > 1 else { continue }
            let digits = tail.dropFirst()
            guard digits.allSatisfy(\.isNumber), let n = Int(digits) else { continue }
            return (kind, n)
        }
        return nil
    }

    public struct Plan: Equatable {

        public let entryName: String

        public let files: [String]
        public init(entryName: String, files: [String]) {
            self.entryName = entryName
            self.files = files
        }
    }

    public static func mergePlan(files: [(name: String, bytes: Int)],
                                 kinds: [String],
                                 ceilingBytes: Int) -> [Plan] {
        var byKind: [String: [(generation: Int, name: String, bytes: Int)]] = [:]
        for file in files {
            guard let hit = classify(filename: file.name, kinds: kinds) else { continue }
            byKind[hit.kind, default: []].append((hit.generation, file.name, max(0, file.bytes)))
        }
        return kinds.compactMap { kind -> Plan? in
            guard let group = byKind[kind], !group.isEmpty else { return nil }

            let newestFirst = group.sorted {
                $0.generation != $1.generation ? $0.generation < $1.generation : $0.name < $1.name
            }
            var kept: [String] = []
            var accumulated = 0
            for file in newestFirst {
                kept.append(file.name)
                accumulated += file.bytes
                if accumulated >= ceilingBytes { break }
            }
            return Plan(entryName: entryName(kind: kind), files: kept.reversed())
        }
    }
}
