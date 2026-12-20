import Foundation

enum NoopScratch {

    static var folderName: String { (Bundle.main.bundleIdentifier ?? "com.noopapp.noop") + ".scratch" }

    static func root(in temporaryDirectory: URL = FileManager.default.temporaryDirectory) -> URL {
        temporaryDirectory.appendingPathComponent(folderName, isDirectory: true)
    }

    @discardableResult
    static func directory(in temporaryDirectory: URL = FileManager.default.temporaryDirectory) -> URL {
        let url = root(in: temporaryDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func file(_ name: String,
                     in temporaryDirectory: URL = FileManager.default.temporaryDirectory) -> URL {
        directory(in: temporaryDirectory).appendingPathComponent(name)
    }

    static func subdirectory(_ name: String,
                             in temporaryDirectory: URL = FileManager.default.temporaryDirectory) -> URL {
        directory(in: temporaryDirectory).appendingPathComponent(name, isDirectory: true)
    }

    static let legacyFlatPrefixes = [
        "noop-settings-", "noop-manifest-", "noop-import-", "noop-health-", "noop-xiaomi-",
        "noop-export-", "noop-recap-", "noop-5mg-raw-", "noop-strap-log-", "noop-raw-sensors-",
        "noop-route-",
    ]

    static let legacyFlatNames = ["noop-rhythm.csv"]

    static func isLegacyFlatScratch(_ name: String) -> Bool {
        legacyFlatNames.contains(name) || legacyFlatPrefixes.contains { name.hasPrefix($0) }
    }

    static func sizeBytes(in temporaryDirectory: URL = FileManager.default.temporaryDirectory,
                          measure: (URL) -> Int64) -> Int64 {
        var total = measure(root(in: temporaryDirectory))
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: temporaryDirectory,
                                                   includingPropertiesForKeys: nil, options: []) {
            for item in items where isLegacyFlatScratch(item.lastPathComponent) {
                total += measure(item)
            }
        }
        return total
    }

    static func purge(in temporaryDirectory: URL = FileManager.default.temporaryDirectory,
                      now: Date = Date()) {
        let fm = FileManager.default
        let cutoff = now.addingTimeInterval(-60)

        func removeIfSettled(_ item: URL) {
            let modified = (try? item.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate
            if let modified, modified > cutoff { return }
            try? fm.removeItem(at: item)
        }

        if let mine = try? fm.contentsOfDirectory(at: root(in: temporaryDirectory),
                                                  includingPropertiesForKeys: [.contentModificationDateKey],
                                                  options: []) {
            mine.forEach(removeIfSettled)
        }

        if let siblings = try? fm.contentsOfDirectory(at: temporaryDirectory,
                                                      includingPropertiesForKeys: [.contentModificationDateKey],
                                                      options: []) {
            siblings.filter { isLegacyFlatScratch($0.lastPathComponent) }.forEach(removeIfSettled)
        }
    }

}
