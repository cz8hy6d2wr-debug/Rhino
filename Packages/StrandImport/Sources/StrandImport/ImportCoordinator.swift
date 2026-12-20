import Foundation

public struct ImportCoordinator {

    private let appleHealth: AppleHealthImporter
    private let whoop: WhoopExportImporter
    private let xiaomi: XiaomiBandImporter
    private let wearable: WearableExportImporter

    public init(
        appleHealth: AppleHealthImporter = AppleHealthImporter(),
        whoop: WhoopExportImporter = WhoopExportImporter(),
        xiaomi: XiaomiBandImporter = XiaomiBandImporter(),
        wearable: WearableExportImporter = WearableExportImporter()
    ) {
        self.appleHealth = appleHealth
        self.whoop = whoop
        self.xiaomi = xiaomi
        self.wearable = wearable
    }

    public func importAppleHealth(
        from url: URL,
        retainRawSamples: Bool = true
    ) throws -> AppleHealthImportResult {

        if retainRawSamples == appleHealth.retainRawSamples {
            return try appleHealth.import(from: url)
        }
        return try AppleHealthImporter(retainRawSamples: retainRawSamples).import(from: url)
    }

    public func importWhoopExport(from url: URL) throws -> WhoopImportResult {
        try whoop.import(from: url)
    }

    public func importXiaomiBand(from url: URL) throws -> XiaomiImportResult {
        try xiaomi.import(from: url)
    }

    public func importWearableExport(from url: URL) throws -> WearableImportResult {
        try wearable.import(from: url)
    }

    public enum DetectedImport: Sendable, Equatable {
        case appleHealth(AppleHealthImportResult)
        case whoopExport(WhoopImportResult)
        case xiaomiBand(XiaomiImportResult)
        case wearable(WearableImportResult)

        public var kind: DataSourceKind {
            switch self {
            case .appleHealth: return .appleHealth
            case .whoopExport: return .whoopExport
            case .xiaomiBand: return .xiaomiBand
            case .wearable(let r): return r.brand.dataSourceKind
            }
        }

        public var summary: ImportSummary {
            switch self {
            case .appleHealth(let r): return r.summary
            case .whoopExport(let r): return r.summary
            case .xiaomiBand(let r): return r.summary
            case .wearable(let r): return r.summary
            }
        }
    }

    public func detectAndImport(from url: URL) throws -> DetectedImport {

        let kind: DataSourceKind
        do {
            kind = try detectKind(of: url)
        } catch ImportError.notAZipOrFolder {

            return .wearable(try wearable.import(from: url))
        }
        switch kind {
        case .appleHealth:
            return .appleHealth(try appleHealth.import(from: url))
        case .whoopExport:
            return .whoopExport(try whoop.import(from: url))
        case .xiaomiBand:
            return .xiaomiBand(try xiaomi.import(from: url))

        case .ouraImport, .fitbitImport, .garminImport, .googleHealthImport,
             .samsungImport, .withingsImport, .zeppImport, .polarImport, .stravaImport:
            return .wearable(try wearable.import(from: url))
        }
    }

    public func detectKind(of url: URL) throws -> DataSourceKind {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw ImportError.fileNotFound(url.path)
        }

        let ext = url.pathExtension.lowercased()
        if ext == "xml" { return .appleHealth }

        if ext == "db" { return .xiaomiBand }

        let names = try entryFilenames(of: url, isDirectory: isDir.boolValue)
        if GoogleHealthExportReader.recognises(names: names) { return .googleHealthImport }
        if names.contains("export.xml") { return .appleHealth }

        if isDir.boolValue {
            if let e = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                for case let u as URL in e where AppleHealthExportLocator.isMainExportEntry(u.path) {
                    return .appleHealth
                }
            }
        } else if let paths = try? ZipPeek.paths(in: url),
                  paths.contains(where: AppleHealthExportLocator.isMainExportEntry) {
            return .appleHealth
        }
        let whoopNames: Set<String> = [
            "physiological_cycles.csv", "sleeps.csv", "workouts.csv", "journal_entries.csv",
        ]
        if !names.isDisjoint(with: whoopNames) { return .whoopExport }

        if try containsMiFitnessDB(of: url, isDirectory: isDir.boolValue) { return .xiaomiBand }

        throw ImportError.notAZipOrFolder(url.path)
    }

    private func containsMiFitnessDB(of url: URL, isDirectory: Bool) throws -> Bool {
        func isHealthDBPath(_ p: String) -> Bool {
            let lower = p.lowercased()
            return lower.hasSuffix(".db") && lower.contains("/de/")
        }

        if isDirectory {
            let fm = FileManager.default
            guard let e = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                return false
            }
            for case let u as URL in e where isHealthDBPath(u.path) { return true }
            return false
        }

        guard let paths = try? ZipPeek.paths(in: url) else { return false }
        return paths.contains(where: isHealthDBPath)
    }

    private func entryFilenames(of url: URL, isDirectory: Bool) throws -> Set<String> {
        let fm = FileManager.default
        var names: Set<String> = []

        if isDirectory {
            if let e = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                for case let u as URL in e {
                    names.insert(u.lastPathComponent.lowercased())
                }
            }
            return names
        }

        if let zipNames = try? ZipPeek.filenames(in: url) {
            return zipNames
        }

        names.insert(url.lastPathComponent.lowercased())
        return names
    }
}

import ZIPFoundation

enum ZipPeek {
    static func filenames(in zipURL: URL) throws -> Set<String> {
        let archive = try Archive(url: zipURL, accessMode: .read)
        var names: Set<String> = []
        for entry in archive where entry.type == .file {
            names.insert((entry.path as NSString).lastPathComponent.lowercased())
        }
        return names
    }

    static func paths(in zipURL: URL) throws -> [String] {
        let archive = try Archive(url: zipURL, accessMode: .read)
        return archive.compactMap { $0.type == .file ? $0.path.lowercased() : nil }
    }
}
