import Foundation
import os

@MainActor
final class DayResultStore<Value: Codable> {
    struct Entry: Codable {
        let token: String
        let value: Value?
    }

    private let folder: URL
    private var held: [String: Entry] = [:]
    private var absent: Set<String> = []
    private var generation = DayResults.generation
    private let writes = DispatchQueue(label: "aura.dayresults.write", qos: .utility)

    init(name: String, version: Int) {
        folder = DayResults.root.appendingPathComponent("\(name)-v\(version)", isDirectory: true)
    }

    func entry(_ key: String) -> Entry? {
        forgetIfCleared()
        if let entry = held[key] { return entry }
        if absent.contains(key) { return nil }
        guard let data = try? Data(contentsOf: file(key)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else {
            absent.insert(key)
            return nil
        }
        held[key] = entry
        return entry
    }

    func keep(_ key: String, token: String, value: Value?) {
        forgetIfCleared()
        let entry = Entry(token: token, value: value)
        held[key] = entry
        absent.remove(key)
        guard let data = try? JSONEncoder().encode(entry) else { return }
        let url = file(key), folder = folder
        writes.async {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    func removeAll() {
        held = [:]
        absent = []
        let folder = folder
        writes.sync { try? FileManager.default.removeItem(at: folder) }
    }

    private func forgetIfCleared() {
        guard generation != DayResults.generation else { return }
        generation = DayResults.generation
        held = [:]
        absent = []
    }

    private func file(_ key: String) -> URL {
        folder.appendingPathComponent(key.replacingOccurrences(of: "/", with: "-") + ".json")
    }
}

@MainActor
enum DayResults {
    static let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("DayResults", isDirectory: true)
    fileprivate(set) static var generation = 0

    static func clearAll() {
        try? FileManager.default.removeItem(at: root)
        generation += 1
    }
}

enum NoopPerf {
    private static let signposter = OSSignposter(subsystem: "aura.perf", category: .pointsOfInterest)

    @MainActor
    static func time<T>(_ name: StaticString, _ work: () async -> T) async -> T {
        let state = signposter.beginInterval(name)
        defer { signposter.endInterval(name, state) }
        return await work()
    }

    static func begin(_ name: StaticString) -> OSSignpostIntervalState { signposter.beginInterval(name) }
    static func end(_ name: StaticString, _ state: OSSignpostIntervalState) { signposter.endInterval(name, state) }
    static func event(_ name: StaticString) { signposter.emitEvent(name) }
}
