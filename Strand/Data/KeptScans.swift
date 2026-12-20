import Foundation

enum KeptScans {
    struct File<Scan: Codable>: Codable {
        struct Day: Codable {
            let key: String
            let scan: Scan
        }
        var stamp: String
        var config: String
        var days: [String: Day]
    }

    static let buildStamp: String = {
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? ""
        let build = (info?["CFBundleVersion"] as? String) ?? ""
        let attributes = Bundle.main.executableURL.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path) }
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let date = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(version)|\(build)|\(size)|\(Int(date))"
    }()

    static func url(_ name: String, in folder: URL? = nil) -> URL {
        (folder ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DayResults", isDirectory: true)
            .appendingPathComponent("rescore-v1", isDirectory: true))
            .appendingPathComponent("\(name).plist")
    }

    static func load<Scan: Codable>(_ name: String, as: Scan.Type, stamp: String = buildStamp,
                                    in folder: URL? = nil) -> File<Scan>? {
        guard let data = try? Data(contentsOf: url(name, in: folder)),
              let file = try? PropertyListDecoder().decode(File<Scan>.self, from: data),
              file.stamp == stamp else { return nil }
        return file
    }

    static func save<Scan: Codable>(_ file: File<Scan>, name: String, in folder: URL? = nil) {
        let target = url(name, in: folder)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(file) else { return }
        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: target, options: .atomic)
    }
}
