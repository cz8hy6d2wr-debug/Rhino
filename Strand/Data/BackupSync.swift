import Foundation
import UIKit
import UniformTypeIdentifiers

enum BackupSync {

    enum Destination { case folder  }

    static let prefix = "noop-backup-"
    static let suffix = ".noopbak"

    static let staleThresholdMs = 3 * 24 * 60 * 60 * 1000

    static func isBackupStale(lastBackupMs: Int, nowMs: Int, thresholdMs: Int = staleThresholdMs) -> Bool {
        nowMs - lastBackupMs >= thresholdMs
    }

    private static func stampFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss"
        f.isLenient = false
        return f
    }

    static func snapshotName(_ epochMs: Int) -> String {
        prefix + stampFormatter().string(from: Date(timeIntervalSince1970: Double(epochMs) / 1000.0)) + suffix
    }

    static func snapshotTimeMs(_ name: String) -> Int? {
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return nil }
        let stamp = String(name.dropFirst(prefix.count).dropLast(suffix.count))
        guard let d = stampFormatter().date(from: stamp) else { return nil }
        return Int((d.timeIntervalSince1970 * 1000.0).rounded())
    }

    static func isSnapshot(_ name: String) -> Bool { snapshotTimeMs(name) != nil }

    static func isBackupFile(_ name: String) -> Bool {
        name.lowercased().hasSuffix(suffix)
    }

    static func iCloudPlaceholderRealName(_ name: String) -> String? {
        let iCloudSuffix = ".icloud"
        guard name.hasPrefix("."), name.hasSuffix(iCloudSuffix),
              name.count > 1 + iCloudSuffix.count else { return nil }
        return String(name.dropFirst().dropLast(iCloudSuffix.count))
    }

    static func latestSnapshot(_ names: [String]) -> String? {
        names.filter(isSnapshot).max { (snapshotTimeMs($0) ?? 0) < (snapshotTimeMs($1) ?? 0) }
    }

    static func snapshotsNewestFirst(_ names: [String]) -> [String] {
        names.filter(isSnapshot).sorted { (snapshotTimeMs($0) ?? 0) > (snapshotTimeMs($1) ?? 0) }
    }

    static func snapshotsToPrune(_ names: [String], keep: Int) -> [String] {
        let snaps = snapshotsNewestFirst(names)
        return snaps.count <= keep ? [] : Array(snaps.dropFirst(keep))
    }

    struct Restorable: Equatable {
        let name: String

        let timeMs: Int
    }

    static func restorablesNewestFirst(_ names: [String],
                                       fileDateMs: (String) -> Int) -> [Restorable] {
        names.filter(isBackupFile)
            .map { Restorable(name: $0, timeMs: snapshotTimeMs($0) ?? fileDateMs($0)) }

            .sorted { $0.timeMs != $1.timeMs ? $0.timeMs > $1.timeMs : $0.name < $1.name }
    }
}

enum FolderBackup {
    private static let bookmarkKey = "backupSync.folderBookmark"
    private static let autoKey = "backupSync.auto"
    private static let lastKey = "backupSync.lastMs"
    private static let keepKey = "backupSync.keepCount"
    private static let internalKey = "backupSync.useInternalFolder"

    static let defaultKeep = 4

    static let keepOptions = [1, 3, 4, 5, 7, 10, 14]

    static let earlierDefaultKeep = 7
    static let defaultChangedMs = 1_795_737_600_000

    static var keepCount: Int {
        get {
            let d = UserDefaults.standard
            let v = d.integer(forKey: keepKey)
            if v == 0, case let last = d.integer(forKey: lastKey), last > 0, last < defaultChangedMs {
                d.set(earlierDefaultKeep, forKey: keepKey)
                return earlierDefaultKeep
            }
            return v == 0 ? defaultKeep : min(max(v, 1), 100)
        }
        set { UserDefaults.standard.set(min(max(newValue, 1), 100), forKey: keepKey) }
    }
    private static let dayMs = 24 * 60 * 60 * 1000

    static var autoEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: autoKey) }
        set { UserDefaults.standard.set(newValue, forKey: autoKey) }
    }

    static var lastBackupMs: Int { UserDefaults.standard.integer(forKey: lastKey) }
    static var hasFolder: Bool { useInternalFolder || UserDefaults.standard.data(forKey: bookmarkKey) != nil }

    static var useInternalFolder: Bool {
        get { UserDefaults.standard.bool(forKey: internalKey) }
        set { UserDefaults.standard.set(newValue, forKey: internalKey) }
    }

    @discardableResult
    static func useNoopFolder() -> URL? {
        useInternalFolder = true
        return internalFolderURL()
    }

    private static func internalFolderURL() -> URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let dir = docs.appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func isICloudPath(_ path: String) -> Bool { path.contains("Mobile Documents") }

    static func folderTrail(path: String, maxComponents: Int = 2) -> String {
        var parts = path.split(separator: "/").map(String.init).filter { !$0.isEmpty }

        if let i = parts.lastIndex(where: {
            $0 == "com~apple~CloudDocs" || $0.hasPrefix("iCloud~") || $0 == "Mobile Documents"
        }) { parts = Array(parts[(i + 1)...]) }
        return parts.suffix(max(1, maxComponents)).joined(separator: " › ")
    }

    static func folderLabel() -> String? {
        if useInternalFolder { return String(localized: "Noop Aura (on this phone)") }
        guard let path = resolveFolder()?.path else { return nil }
        let trail = folderTrail(path: path)
        if isICloudPath(path) {

            return trail.isEmpty ? String(localized: "iCloud Drive")
                                 : String(localized: "iCloud Drive › \(trail)")
        }
        return trail.isEmpty ? (path.split(separator: "/").last.map(String.init) ?? path) : trail
    }

    private static func bookmarkCreationOptions() -> URL.BookmarkCreationOptions {
        return []
    }

    private static func resolveFolder() -> URL? {
        if useInternalFolder { return internalFolderURL() }
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        let opts: URL.BookmarkResolutionOptions = []
        let url = try? URL(resolvingBookmarkData: data, options: opts, relativeTo: nil, bookmarkDataIsStale: &stale)

        if stale, let url { saveFolder(url) }
        return url
    }

    static func saveFolder(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try? url.bookmarkData(options: bookmarkCreationOptions(),
                                         includingResourceValuesForKeys: nil, relativeTo: nil)
        if let data {

            if useInternalFolder, let inside = internalFolderURL() { moveBackups(from: inside, to: url) }
            UserDefaults.standard.set(data, forKey: bookmarkKey)
            pickerFailed = false
            useInternalFolder = false
        }

        let d = UserDefaults.standard
        d.set(scoped, forKey: "backupPicker.lastScopedOpen")
        d.set(data != nil, forKey: "backupPicker.lastBookmarkOk")
    }

    static var isPhoneOnly: Bool { useInternalFolder }

    private static let pickerFailedKey = "backupSync.pickerFailed"

    static var pickerFailed: Bool {
        get { UserDefaults.standard.bool(forKey: pickerFailedKey) }
        set { UserDefaults.standard.set(newValue, forKey: pickerFailedKey) }
    }

    static var lastCopy: Date? {
        let t = UserDefaults.standard.double(forKey: DataBackup.lastExportKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    @discardableResult
    static func copyBackups(from source: URL, to dest: URL) -> Int {
        let fm = FileManager.default
        guard source.standardizedFileURL != dest.standardizedFileURL else { return 0 }
        let names = (try? fm.contentsOfDirectory(atPath: source.path)) ?? []
        let present = Set((try? fm.contentsOfDirectory(atPath: dest.path)) ?? [])
        var copied = 0
        for name in names where BackupSync.isBackupFile(name) && !present.contains(name) {
            if (try? fm.copyItem(at: source.appendingPathComponent(name), to: dest.appendingPathComponent(name))) != nil {
                copied += 1
            }
        }
        return copied
    }

    @discardableResult
    static func moveBackups(from source: URL, to dest: URL) -> Int {
        let fm = FileManager.default
        guard source.standardizedFileURL != dest.standardizedFileURL else { return 0 }
        copyBackups(from: source, to: dest)
        let names = (try? fm.contentsOfDirectory(atPath: source.path)) ?? []
        var removed = 0
        for name in names where BackupSync.isBackupFile(name) {
            let from = source.appendingPathComponent(name), to = dest.appendingPathComponent(name)
            guard let a = fileSize(from), let b = fileSize(to), a == b else { continue }
            if (try? fm.removeItem(at: from)) != nil { removed += 1 }
        }
        return removed
    }

    private static func fileSize(_ url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 }.map(Int64.init)
    }

    static func phoneBackups(documents: URL? = FileManager.default.urls(for: .documentDirectory,
                                                                         in: .userDomainMask).first)
        -> [(url: URL, bytes: Int64, date: Date)] {
        guard let documents else { return [] }
        let fm = FileManager.default
        var out: [(url: URL, bytes: Int64, date: Date)] = []
        for dir in [documents, documents.appendingPathComponent("Backups", isDirectory: true)] {
            for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where BackupSync.isBackupFile(name) {
                let url = dir.appendingPathComponent(name)
                let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                let date = BackupSync.snapshotTimeMs(name).map { Date(timeIntervalSince1970: Double($0) / 1000) }
                    ?? vals?.contentModificationDate ?? .distantPast
                out.append((url, Int64(vals?.fileSize ?? 0), date))
            }
        }
        return out.sorted { $0.date > $1.date }
    }

    @discardableResult
    static func deleteOlderPhoneBackups(documents: URL? = FileManager.default.urls(for: .documentDirectory,
                                                                                in: .userDomainMask).first) -> Int64 {
        var freed: Int64 = 0
        for old in phoneBackups(documents: documents).dropFirst()
        where (try? FileManager.default.removeItem(at: old.url)) != nil {
            freed += old.bytes
        }
        return freed
    }

    @discardableResult
    static func backupNow(checkpoint: @escaping () async -> Bool) async -> Bool {
        guard let folder = resolveFolder() else { return false }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

        let nowMs = Int(Date().timeIntervalSince1970 * 1000.0)
        let dest = folder.appendingPathComponent(BackupSync.snapshotName(nowMs))

        switch await DataBackup.writeBackup(checkpoint: checkpoint, to: dest) {
        case .exported, .exportedOversize: break
        default:

            try? FileManager.default.removeItem(at: dest)
            return false
        }

        UserDefaults.standard.set(nowMs, forKey: lastKey)
        prune(in: folder)
        return true
    }

    private static func prune(in folder: URL) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let toDelete = Set(BackupSync.snapshotsToPrune(names, keep: keepCount))
        for name in names where toDelete.contains(name) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    static func catchUpIfDue(checkpoint: @escaping () async -> Bool) async {
        guard autoEnabled, hasFolder else { return }
        let nowMs = Int(Date().timeIntervalSince1970 * 1000.0)
        guard nowMs - lastBackupMs >= dayMs else { return }
        await backupNow(checkpoint: checkpoint)
    }

    static func restoreListHealth() -> (isICloud: Bool, rawEntries: Int, snapshots: Int)? {
        guard let folder = resolveFolder() else { return nil }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let raw = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.count ?? 0

        let isICloud = isICloudPath(folder.path)
        return (isICloud, raw, listSnapshots().count)
    }

    struct Snapshot: Identifiable, Hashable {
        let name: String
        let timeMs: Int
        var id: String { name }
    }

    static func listSnapshots() -> [Snapshot] {
        guard let folder = resolveFolder() else { return [] }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let rawNames = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []

        let names = rawNames.map { BackupSync.iCloudPlaceholderRealName($0) ?? $0 }
        let fileDateMs: (String) -> Int = { name in
            let onDisk = rawNames.contains(name) ? name : ("." + name + ".icloud")
            let url = folder.appendingPathComponent(onDisk)
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            guard let modified else { return 0 }
            return Int((modified.timeIntervalSince1970 * 1000.0).rounded())
        }
        return BackupSync.restorablesNewestFirst(names, fileDateMs: fileDateMs)
            .map { Snapshot(name: $0.name, timeMs: $0.timeMs) }
    }

    static func restore(snapshotNamed name: String) -> DataBackup.BackupResult {
        guard let folder = resolveFolder() else {
            return .failure("Couldn't open your backup folder - re-pick it and try again.")
        }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let source = folder.appendingPathComponent(name)
        var wasPlaceholder = false
        if !FileManager.default.fileExists(atPath: source.path) {

            let placeholder = folder.appendingPathComponent("." + name + ".icloud")
            if FileManager.default.fileExists(atPath: placeholder.path) {
                wasPlaceholder = true
                try? FileManager.default.startDownloadingUbiquitousItem(at: placeholder)
                let deadline = Date().addingTimeInterval(15)
                while !FileManager.default.fileExists(atPath: source.path), Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.5)
                }
            }
        }
        guard FileManager.default.fileExists(atPath: source.path) else {
            return .failure(wasPlaceholder
                ? "That backup is still downloading from iCloud - wait a moment and try again."
                : "That backup is no longer in your folder.")
        }
        return DataBackup.restore(from: source)
    }

    @MainActor
    static func pickFolder() async -> URL? {
        let url = await DocumentPicker.pickFolder(startingAt: useInternalFolder ? nil : resolveFolder())
        if let url { saveFolder(url) } else if useInternalFolder { pickerFailed = true }
        return url
    }
}
