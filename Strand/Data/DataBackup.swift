import Foundation
import os
import UIKit
import SQLite3
import UniformTypeIdentifiers
import WhoopStore
import ZIPFoundation

enum BackupStep: Equatable, Sendable {
    case opening, checking, savingCopy, adding, replacing, settings
}

typealias BackupProgress = @Sendable (BackupStep) -> Void

private protocol PlainBackupError: LocalizedError {}

enum DataBackup {

    static let maxBackupSQLiteBytes: Int64 = 2_147_483_648
    private static let maxBackupSettingsBytes: Int64 = 1_048_576
    private static let maxBackupSveaBytes: Int64 = 128 * 1_048_576

    enum BackupResult {

        case exported(URL)

        case exportedOversize(URL, bytes: Int64, limit: Int64)

        case imported(sidecar: URL)

        case cancelled

        case restoreTooLarge(name: String, limit: Int64)

        case failure(String)
    }

    @MainActor
    static func runExport(checkpoint: @escaping () async -> Bool) async -> BackupResult {
        let dbPath: String
        do { dbPath = try StorePaths.defaultDatabasePath() }
        catch { return failed(String(localized: "Aura couldn't open its record. Nothing was changed."), error) }

        let dbURL = URL(fileURLWithPath: dbPath)
        guard FileManager.default.fileExists(atPath: dbPath) else {
            return .failure(String(localized: "There's no Aura data to export yet. Import or record some first."))
        }

        guard await checkpoint() else {
            return .failure(String(localized: "Recent changes are still being saved. Try the export again in a moment."))
        }

        let fm = FileManager.default

        let staged = fm.temporaryDirectory.appendingPathComponent(defaultBackupName())
        do {
            if fm.fileExists(atPath: staged.path) { try fm.removeItem(at: staged) }

            try await Task.detached(priority: .utility) {
                try writeVerifiedBackupZip(dbURL: dbURL, to: staged, settingsJSON: currentSettingsJSON())
            }.value
        } catch {
            return failed(plain(error) ?? String(localized: "The export didn't finish. Check free space and try again."), error)
        }
        guard let dest = await DocumentPicker.export(staged) else { return .cancelled }
        return exportOutcome(dest, dbURL: dbURL)
    }

    static let lastFailureKey = "backup.lastFailure"

    private static func failed(_ message: String, _ detail: Any) -> BackupResult {
        note((detail as? ExportIntegrityFailure)?.complaint ?? "\(detail)")
        return .failure(message)
    }

    private static func note(_ detail: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(detail.prefix(400))"
        UserDefaults.standard.set(line, forKey: lastFailureKey)
    }

    private static func plain(_ error: Error) -> String? { (error as? PlainBackupError)?.errorDescription }

    private struct ExportIntegrityFailure: PlainBackupError {
        let complaint: String
        var errorDescription: String? {
            String(localized: "Aura's record is damaged, so a backup would not restore. Export your data as CSV instead.")
        }
    }

    private struct BackupWriteIncomplete: PlainBackupError {
        var errorDescription: String? {
            String(localized: "The backup was cut off while saving. Free up space and try again.")
        }
    }

    private struct BackupWriteUnverified: PlainBackupError {
        var errorDescription: String? {
            String(localized: "The backup was saved but couldn't be checked. Export it again somewhere else.")
        }
    }

    private static func exportOutcome(_ dest: URL, dbURL: URL) -> BackupResult {

        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastExportKey)
        let attrs = try? FileManager.default.attributesOfItem(atPath: dbURL.path)
        guard let bytes = (attrs?[.size] as? NSNumber)?.int64Value,
              bytes > maxBackupSQLiteBytes else { return .exported(dest) }
        return .exportedOversize(dest, bytes: bytes, limit: maxBackupSQLiteBytes)
    }

    static let lastExportKey = "backup.lastExportAt"

    static let minimumBackupEntryBytes: UInt32 = 100

    enum BackupWriteVerdict: Equatable { case intact, torn, unverifiable }

    static func verifyWrittenBackup(at url: URL) -> BackupWriteVerdict {
        guard FileManager.default.isReadableFile(atPath: url.path) else { return .unverifiable }
        guard let written = try? Archive(url: url, accessMode: .read),
              let dbEntry = written.first(where: { ($0.path as NSString).lastPathComponent == backupEntryName }),
              dbEntry.uncompressedSize >= minimumBackupEntryBytes else { return .torn }
        return .intact
    }

    static func writtenBackupIsIntact(at url: URL) -> Bool {
        verifyWrittenBackup(at: url) == .intact
    }

    static func writeVerifiedBackupZip(dbURL: URL, to dest: URL, settingsJSON: Data?) throws {

        let copy = NoopScratch.file("backup-copy-\(UUID().uuidString).sqlite")
        defer { for s in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: copy.path + s) } }
        try snapshotDatabase(at: dbURL.path, to: copy.path)
        if let complaint = DatabaseIntegrity.quickCheckFailure(atPath: copy.path) {
            throw ExportIntegrityFailure(complaint: complaint)
        }
        try writeBackupZip(dbURL: copy, to: dest, settingsJSON: settingsJSON, manifestJSON: currentManifestJSON())
        switch verifyWrittenBackup(at: dest) {
        case .intact:
            break
        case .torn:

            try? FileManager.default.removeItem(at: dest)
            throw BackupWriteIncomplete()
        case .unverifiable:

            throw BackupWriteUnverified()
        }
    }

    private static func currentManifestJSON() -> Data {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let json = BackupManifest.json(appVersion: version, appBuild: build, platform: "apple",
                                       schemaVersion: WhoopStoreInfo.schemaVersion,
                                       exportedAtMs: Int64(Date().timeIntervalSince1970 * 1000))
        return Data(json.utf8)
    }

    private static func writeBackupZip(dbURL: URL, to dest: URL, settingsJSON: Data?, manifestJSON: Data) throws {
        let archive = try Archive(url: dest, accessMode: .create)
        try archive.addEntry(with: backupEntryName, fileURL: dbURL, compressionMethod: .deflate)
        let fm = FileManager.default

        if let settingsJSON {
            let tmpJSON = NoopScratch.file("settings-\(UUID().uuidString).json")
            try settingsJSON.write(to: tmpJSON)
            defer { try? fm.removeItem(at: tmpJSON) }
            try archive.addEntry(with: BackupSettings.entryName, fileURL: tmpJSON, compressionMethod: .deflate)
        }

        if UserDefaults.standard.bool(forKey: SveaBackupBundle.optInKey),
           let svea = SveaBackupBundle.encode(directory: sveaDirectory, defaults: .standard) {
            let tmpSvea = NoopScratch.file("svea-\(UUID().uuidString).plist")
            try svea.write(to: tmpSvea)
            defer { try? fm.removeItem(at: tmpSvea) }
            try archive.addEntry(with: SveaBackupBundle.entryName, fileURL: tmpSvea, compressionMethod: .deflate)
        }

        if BackupScaleKeys.included, let keys = BackupScaleKeys.encode() {
            let tmpKeys = NoopScratch.file("scale-keys-\(UUID().uuidString).plist")
            try keys.write(to: tmpKeys)
            defer { try? fm.removeItem(at: tmpKeys) }
            try archive.addEntry(with: BackupScaleKeys.entryName, fileURL: tmpKeys, compressionMethod: .deflate)
        }

        if let routes = BackupRoutes.encode() {
            let tmpRoutes = NoopScratch.file("routes-\(UUID().uuidString).plist")
            try routes.write(to: tmpRoutes)
            defer { try? fm.removeItem(at: tmpRoutes) }
            try archive.addEntry(with: BackupRoutes.entryName, fileURL: tmpRoutes, compressionMethod: .deflate)
        }

        if UserDefaults.standard.bool(forKey: BackupProgressPhotos.optInKey) {
            for name in (try? fm.contentsOfDirectory(atPath: progressPhotosDirectory.path)) ?? [] {
                let entry = "\(BackupProgressPhotos.entryFolder)/\(name)"
                let file = progressPhotosDirectory.appendingPathComponent(name)

                guard BackupProgressPhotos.photoName(forEntry: entry) != nil,
                      let handle = try? FileHandle(forReadingFrom: file) else { continue }
                try? handle.close()
                try archive.addEntry(with: entry, fileURL: file, compressionMethod: .none)
            }
        }

        let labDays = BackupLabReports.isIncluded()
            ? ((try? fm.contentsOfDirectory(atPath: labReportsDirectory.path)) ?? []) : []
        for day in labDays {
            let folder = labReportsDirectory.appendingPathComponent(day, isDirectory: true)
            for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] {
                let entry = "\(BackupLabReports.entryFolder)/\(day)/\(name)"
                let file = folder.appendingPathComponent(name)
                guard BackupLabReports.page(forEntry: entry) != nil,
                      let handle = try? FileHandle(forReadingFrom: file) else { continue }
                try? handle.close()
                try archive.addEntry(with: entry, fileURL: file, compressionMethod: .none)
            }
        }

        let tmpManifest = NoopScratch.file("manifest-\(UUID().uuidString).json")
        try manifestJSON.write(to: tmpManifest)
        defer { try? fm.removeItem(at: tmpManifest) }
        try archive.addEntry(with: BackupManifest.entryName, fileURL: tmpManifest, compressionMethod: .deflate)
    }

    nonisolated(unsafe) static var restoredThisRun = false

    private static var sveaDirectory: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("com.noopapp.noop", isDirectory: true)
    }

    private static var labReportsDirectory: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("LabReports", isDirectory: true)
    }

    private static var progressPhotosDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return docs.appendingPathComponent("ProgressPhotos", isDirectory: true)
    }

    private static func currentSettingsJSON() -> Data? {
        var values = BackupSettings.snapshot(from: .standard)

        if let blob = UserDefaults.standard.data(forKey: JournalCatalogBackupKeys.items),
           let items = try? JSONDecoder().decode([JournalCatalogItem].self, from: blob) {
            let customs = items.filter(\.custom).map(\.canonical)
            if !customs.isEmpty { values["journal.customBehaviors"] = customs.joined(separator: "\n") }
        }
        if let aura = BackupAuraState.encode(from: .standard) { values[BackupAuraState.canonicalKey] = aura }
        return BackupSettings.encode(values)
    }

    static func writeBackup(checkpoint: @escaping () async -> Bool, to dest: URL) async -> BackupResult {
        let dbPath: String
        do { dbPath = try StorePaths.defaultDatabasePath() }
        catch { return failed(String(localized: "Aura couldn't open its record. Nothing was changed."), error) }

        let dbURL = URL(fileURLWithPath: dbPath)
        guard FileManager.default.fileExists(atPath: dbPath) else {
            return .failure(String(localized: "There's no Aura data to export yet."))
        }

        guard await checkpoint() else {
            return .failure(String(localized: "Recent changes are still being saved. Try the backup again in a moment."))
        }

        if let available = availableBytes(near: dbPath),
           let missing = BackupSpace.shortfall(required: BackupSpace.requiredForBackup(recordBytes: fileSize(dbPath)),
                                               available: available) {
            let need = ByteCountFormatter.string(fromByteCount: missing, countStyle: .file)
            note("backup refused: \(available) bytes free, \(missing) short")
            return .failure(String(localized: "This phone needs about \(need) more free space for a backup. Settings › Storage shows what can go."))
        }
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try writeVerifiedBackupZip(dbURL: dbURL, to: dest, settingsJSON: currentSettingsJSON())
            return exportOutcome(dest, dbURL: dbURL)
        } catch {
            return failed(plain(error) ?? String(localized: "The backup didn't finish. Check free space and try again."), error)
        }
    }

    static func writeBackupForTesting(databaseAt dbURL: URL, to dest: URL,
                                      settings: [String: Any]? = nil) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try writeBackupZip(dbURL: dbURL, to: dest,
                           settingsJSON: settings.flatMap { BackupSettings.encode($0) },
                           manifestJSON: currentManifestJSON())
    }

    @MainActor
    static func runImport(allowOversize: Bool = false) async -> BackupResult {
        let dbPath: String
        do { dbPath = try StorePaths.defaultDatabasePath() }
        catch { return failed(String(localized: "Aura couldn't open its record. Nothing was changed."), error) }

        guard let pickedSource = await DocumentPicker.importFile(backupContentTypes()) else { return .cancelled }

        return await Task.detached(priority: .utility) {
            restore(from: pickedSource, toDatabaseAt: dbPath, allowOversize: allowOversize)
        }.value
    }

    static func restore(from pickedSource: URL, allowOversize: Bool = false,
                        progress: BackupProgress? = nil) -> BackupResult {
        let dbPath: String
        do { dbPath = try StorePaths.defaultDatabasePath() }
        catch { return failed(String(localized: "Aura couldn't open its record. Nothing was changed."), error) }
        return restore(from: pickedSource, toDatabaseAt: dbPath, allowOversize: allowOversize, progress: progress)
    }

    static func restore(from pickedSource: URL, toDatabaseAt dbPath: String,
                        settingsDefaults: UserDefaults = .standard,
                        allowOversize: Bool = false,
                        progress: BackupProgress? = nil) -> BackupResult {
        if let refusal = spaceRefusal(for: pickedSource, dbPath: dbPath, merging: false) { return refusal }
        let fm = FileManager.default
        let source: URL
        let extractedDir: URL?
        switch stage(pickedSource, allowOversize: allowOversize, progress: progress) {
        case .stop(let result): return result
        case .ready(let staged):
            source = staged.source
            extractedDir = staged.extractedDir
        }
        defer { if let d = extractedDir { try? fm.removeItem(at: d) } }

        let dbURL = URL(fileURLWithPath: dbPath)

        let imported = dbURL.deletingLastPathComponent().appendingPathComponent("whoop-importing-\(UUID().uuidString).sqlite")
        defer { for s in ["", "-wal", "-shm", "-journal"] { removeIfPresent(URL(fileURLWithPath: imported.path + s)) } }
        let foreign = !((try? BackupMerge.foreignMigrations(at: source.path)) ?? []).isEmpty
        if foreign {
            let need = BackupSpace.required(backupBytes: fileSize(source.path), recordBytes: 0, merging: false)
            if let available = availableBytes(near: dbPath),
               let missing = BackupSpace.shortfall(required: need, available: available) {
                let more = ByteCountFormatter.string(fromByteCount: missing, countStyle: .file)
                return .failure(String(localized: "This phone needs about \(more) more free space. Nothing was changed."))
            }
            do {
                _ = try BackupMerge.importIntoFreshStore(from: source.path, to: imported.path,
                                                         source: backupSource(foreign: true),
                                                         fileName: pickedSource.lastPathComponent)
            } catch {
                return failed(String(localized: "This backup is from another app and couldn't be read. Nothing was changed."), error)
            }
        }
        let landing = foreign ? imported : source

        do {
            progress?(.savingCopy)

            var sidecar = dbURL.deletingLastPathComponent()
                .appendingPathComponent("whoop-replaced-\(timestamp()).sqlite")
            if fm.fileExists(atPath: dbURL.path) {
                if fm.fileExists(atPath: sidecar.path) { try fm.removeItem(at: sidecar) }
                do {
                    try snapshotDatabase(at: dbURL.path, to: sidecar.path)
                } catch {

                    try fm.copyItem(at: dbURL, to: sidecar)
                }
            } else {

                sidecar = dbURL
            }

            progress?(.replacing)

            if LiveStoreReplacement.isLiveStore(dbPath) { LiveStoreReplacement.markReplaced() }
            if let failure = swapIn(landing, at: dbURL, rollback: sidecar) { return failure }
            if LiveStoreReplacement.isLiveStore(dbPath) { LiveStoreReplacement.markLanded() }

            if extractedDir == nil, !foreign {
                restoreSidecar(from: source, toMainPath: dbPath, suffix: "-wal")
                restoreSidecar(from: source, toMainPath: dbPath, suffix: "-shm")
            }

            progress?(.settings)

            if let extractedDir {

                if settingsDefaults === UserDefaults.standard,
                   let svea = try? Data(contentsOf: extractedDir.appendingPathComponent(SveaBackupBundle.entryName)) {
                    SveaBackupBundle.apply(svea, directory: sveaDirectory, defaults: settingsDefaults)
                    restoredThisRun = true
                }
                if settingsDefaults === UserDefaults.standard,
                   let keys = try? Data(contentsOf: extractedDir.appendingPathComponent(BackupScaleKeys.entryName)) {
                    BackupScaleKeys.apply(keys)
                }
                if settingsDefaults === UserDefaults.standard {
                    restoreProgressPhotos(from: extractedDir)
                    restoreLabReports(from: extractedDir)
                    if let routes = try? Data(contentsOf: extractedDir.appendingPathComponent(BackupRoutes.entryName)) {
                        BackupRoutes.apply(routes)
                    }
                    Repository.clearSavedCaches()
                }
                let settingsURL = extractedDir.appendingPathComponent(BackupSettings.entryName)
                if let data = try? Data(contentsOf: settingsURL) {
                    let decoded = BackupSettings.decode(data)
                    BackupSettings.apply(decoded, to: settingsDefaults)
                    if let aura = decoded[BackupAuraState.canonicalKey] as? String {
                        BackupAuraState.apply(aura, to: settingsDefaults)
                        #if os(iOS)
                        AppIconRecord.restored(in: settingsDefaults)
                        #endif
                    }

                    if let joined = decoded["journal.customBehaviors"] as? String {
                        let names = joined.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
                        settingsDefaults.set(names, forKey: JournalCatalogBackupKeys.legacyCustom)
                        settingsDefaults.set([String](), forKey: JournalCatalogBackupKeys.legacyHidden)
                        settingsDefaults.removeObject(forKey: JournalCatalogBackupKeys.items)
                    }
                }
            }

            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "backup.lastRestoreAt")
            return .imported(sidecar: sidecar)
        } catch {
            return failed(String(localized: "The restore didn't finish. Nothing was changed."), error)
        }
    }

    static func merge(from pickedSource: URL, allowOversize: Bool = false,
                      progress: BackupProgress? = nil) -> BackupResult {
        let dbPath: String
        do { dbPath = try StorePaths.defaultDatabasePath() }
        catch { return failed(String(localized: "Aura couldn't open its record. Nothing was changed."), error) }
        return merge(from: pickedSource, toDatabaseAt: dbPath, allowOversize: allowOversize, progress: progress)
    }

    static func merge(from pickedSource: URL, toDatabaseAt dbPath: String,
                      settingsDefaults: UserDefaults = .standard,
                      allowOversize: Bool = false,
                      progress: BackupProgress? = nil) -> BackupResult {
        guard recordHoldsData(at: dbPath) else {
            return restore(from: pickedSource, toDatabaseAt: dbPath, settingsDefaults: settingsDefaults,
                           allowOversize: allowOversize, progress: progress)
        }
        if let refusal = spaceRefusal(for: pickedSource, dbPath: dbPath, merging: true) { return refusal }
        let fm = FileManager.default
        let staged: StagedBackup
        switch stage(pickedSource, allowOversize: allowOversize, progress: progress) {
        case .stop(let result): return result
        case .ready(let s): staged = s
        }
        defer { if let d = staged.extractedDir { try? fm.removeItem(at: d) } }

        let dbURL = URL(fileURLWithPath: dbPath)
        let dir = dbURL.deletingLastPathComponent()
        let sidecar = dir.appendingPathComponent("whoop-replaced-\(timestamp()).sqlite")
        let work = dir.appendingPathComponent("whoop-merging-\(UUID().uuidString).sqlite")
        defer { for s in ["", "-wal", "-shm", "-journal"] { removeIfPresent(URL(fileURLWithPath: work.path + s)) } }

        let isLive = LiveStoreReplacement.isLiveStore(dbPath)

        if isLive { LiveStoreReplacement.markReplaced() }
        do {
            progress?(.savingCopy)
            if fm.fileExists(atPath: sidecar.path) { try fm.removeItem(at: sidecar) }
            try snapshotDatabase(at: dbPath, to: sidecar.path)
            try fm.copyItem(at: sidecar, to: work)
            progress?(.adding)
            let foreign = !((try? BackupMerge.foreignMigrations(at: staged.source.path)) ?? []).isEmpty
            _ = try BackupMerge.merge(into: work.path, from: staged.source.path,
                                      source: backupSource(foreign: foreign), fileName: pickedSource.lastPathComponent)
        } catch {

            removeIfPresent(sidecar)
            return failed(String(localized: "This backup couldn't be added. Nothing was changed."), error)
        }
        if let complaint = DatabaseIntegrity.quickCheckFailure(atPath: work.path) {
            removeIfPresent(sidecar)
            return failed(String(localized: "This backup couldn't be added. Nothing was changed."), complaint)
        }
        if let failure = swapIn(work, at: dbURL, rollback: sidecar) { return failure }
        if isLive { LiveStoreReplacement.markLanded() }

        progress?(.settings)

        if let extractedDir = staged.extractedDir,
           let data = try? Data(contentsOf: extractedDir.appendingPathComponent(BackupSettings.entryName)) {
            #if os(iOS)
            BackupMergeSettings.apply(data, to: settingsDefaults)
            #endif
        }

        if isLive, let extractedDir = staged.extractedDir {
            restoreProgressPhotos(from: extractedDir)
            restoreLabReports(from: extractedDir)
            if let routes = try? Data(contentsOf: extractedDir.appendingPathComponent(BackupRoutes.entryName)) {
                BackupRoutes.apply(routes)
            }
            Repository.clearSavedCaches()
        }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "backup.lastRestoreAt")
        return .imported(sidecar: sidecar)
    }

    private static func spaceRefusal(for pickedSource: URL, dbPath: String, merging: Bool) -> BackupResult? {
        let backupBytes: Int64
        if isZipFile(at: pickedSource), let archive = try? Archive(url: pickedSource, accessMode: .read) {
            backupBytes = archive.reduce(Int64(0)) { $0 + ($1.type == .file ? Int64($1.uncompressedSize) : 0) }
        } else {
            backupBytes = fileSize(pickedSource.path)
        }
        let recordBytes = fileSize(dbPath) + fileSize(dbPath + "-wal")
        guard let available = availableBytes(near: dbPath) else { return nil }
        let required = BackupSpace.required(backupBytes: backupBytes, recordBytes: recordBytes, merging: merging)
        guard let missing = BackupSpace.shortfall(required: required, available: available) else { return nil }
        let need = ByteCountFormatter.string(fromByteCount: missing, countStyle: .file)
        return .failure(String(localized: "This phone needs about \(need) more free space. Nothing was changed."))
    }

    private static func backupSource(foreign: Bool) -> String {
        foreign ? String(localized: "Backup from another Noop app") : String(localized: "Noop backup")
    }

    private static func fileSize(_ path: String) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private static func availableBytes(near dbPath: String) -> Int64? {
        try? URL(fileURLWithPath: dbPath).deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    private static func recordHoldsData(at dbPath: String) -> Bool {
        guard FileManager.default.fileExists(atPath: dbPath) else { return false }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return false }
        for table in ["hrSample", "dailyMetric", "sleepSession", "workout"] {
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, "SELECT 1 FROM \(table) LIMIT 1", -1, &stmt, nil) == SQLITE_OK,
               sqlite3_step(stmt) == SQLITE_ROW { return true }
        }
        return false
    }

    private struct StagedBackup {
        let source: URL
        let extractedDir: URL?
    }

    private enum Staging {
        case ready(StagedBackup)
        case stop(BackupResult)
    }

    private static func stage(_ pickedSource: URL, allowOversize: Bool, progress: BackupProgress?) -> Staging {
        progress?(.opening)

        let fm = FileManager.default
        let source: URL
        let extractedDir: URL?

        if isZipFile(at: pickedSource) {
            let tmpExtract = NoopScratch.subdirectory("import-\(UUID().uuidString)")
            do {
                if fm.fileExists(atPath: tmpExtract.path) { try fm.removeItem(at: tmpExtract) }
                try fm.createDirectory(at: tmpExtract, withIntermediateDirectories: true)
                try extractBackupZip(at: pickedSource, into: tmpExtract, allowOversize: allowOversize)
            } catch let err as BackupArchiveError {
                try? fm.removeItem(at: tmpExtract)

                switch err {
                case .entryTooLarge(let name):
                    return .stop(.restoreTooLarge(name: name, limit: maxBackupSQLiteBytes))
                }
            } catch {
                try? fm.removeItem(at: tmpExtract)
                return .stop(failed(String(localized: "This backup file couldn't be opened. Nothing was changed."), error))
            }
            guard let sqliteEntry = (try? fm.contentsOfDirectory(
                at: tmpExtract, includingPropertiesForKeys: nil))?
                .first(where: { $0.pathExtension == "sqlite" }) else {
                try? fm.removeItem(at: tmpExtract)
                return .stop(.failure(String(localized: "This backup file has no data in it. Nothing was changed.")))
            }
            source = sqliteEntry
            extractedDir = tmpExtract
        } else {
            source = pickedSource
            extractedDir = nil
        }
        progress?(.checking)
        func refuse(_ message: String) -> Staging {
            if let d = extractedDir { try? fm.removeItem(at: d) }
            return .stop(.failure(message))
        }

        guard isSQLiteFile(at: source) else {
            return refuse(String(localized: "This file isn't an Aura backup. Nothing was changed."))
        }

        let backupTables = sqliteTableNames(at: source)
        let origin = backupOrigin(of: backupTables)
        let holdsData = backupTables.contains("device") || backupTables.contains("hrSample")
        if origin == .android || (origin == .unknown && holdsData) {
            return refuse(String(localized: "This backup isn't from Aura, so nothing was changed. Import a CSV export from that app instead."))
        }

        let legacySidecarsPresent = extractedDir == nil
            && (fm.fileExists(atPath: source.path + "-wal") || fm.fileExists(atPath: source.path + "-shm"))
        if !legacySidecarsPresent,
           let complaint = DatabaseIntegrity.quickCheckFailure(atPath: source.path) {
            note(complaint)
            return refuse(String(localized: "This backup file is damaged. Nothing was changed. Try an earlier backup."))
        }
        return .ready(StagedBackup(source: source, extractedDir: extractedDir))
    }

    private static func swapIn(_ source: URL, at dbURL: URL, rollback sidecar: URL) -> BackupResult? {
        let fm = FileManager.default

        removeIfPresent(dbURL)
        removeIfPresent(URL(fileURLWithPath: dbURL.path + "-wal"))
        removeIfPresent(URL(fileURLWithPath: dbURL.path + "-shm"))

        do {
            try fm.copyItem(at: source, to: dbURL)
        } catch {

            if sidecar != dbURL, fm.fileExists(atPath: sidecar.path) {
                removeIfPresent(dbURL)
                try? fm.copyItem(at: sidecar, to: dbURL)
            }
            return failed(String(localized: "The backup couldn't be put in place. Your data is unchanged."), error)
        }

        if let complaint = DatabaseIntegrity.quickCheckFailure(atPath: dbURL.path) {
            removeIfPresent(dbURL)
            if sidecar != dbURL, fm.fileExists(atPath: sidecar.path) {
                try? fm.copyItem(at: sidecar, to: dbURL)
                return failed(String(localized: "The restored data failed its check. Your previous data is back."), complaint)
            }

            return failed(String(localized: "The restored data failed its check and was removed. There was no earlier data."), complaint)
        }
        return nil
    }

    private static let backupEntryName = "noop-backup.sqlite"

    private enum BackupArchiveError: LocalizedError {
        case entryTooLarge(String)

        var errorDescription: String? {
            switch self {
            case .entryTooLarge(let name):
                return "\(name) is too large to restore safely."
            }
        }
    }

    static func describe(_ file: URL) -> String? {
        guard isZipFile(at: file),
              let archive = try? Archive(url: file, accessMode: .read),
              let entry = archive[BackupManifest.entryName], entry.uncompressedSize < 64 * 1024 else { return nil }
        var data = Data()
        guard (try? archive.extract(entry, consumer: { data.append($0) })) != nil,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var parts: [String] = []
        if let version = obj["appVersion"] as? String, !version.isEmpty {
            let build = (obj["appBuild"] as? String).map { " (\($0))" } ?? ""
            let platform = (obj["platform"] as? String) == "android" ? "NOOP on Android" : "Aura"
            parts.append("written by \(platform) \(version)\(build)")
        }
        if let ms = (obj["exportedAt"] as? NSNumber)?.doubleValue, ms > 0 {
            let date = Date(timeIntervalSince1970: ms / 1000)
            parts.append("on \(date.formatted(date: .abbreviated, time: .shortened))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private static func defaultBackupName() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return "Noop-Aura-backup-\(f.string(from: Date())).noopbak"
    }

    private static func timestamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f.string(from: Date())
    }

    static func backupContentTypes() -> [UTType] {
        var types: [UTType] = []
        if let noopbak = UTType(filenameExtension: "noopbak") { types.append(noopbak) }
        types.append(.zip)
        if let sqlite = UTType(filenameExtension: "sqlite") { types.append(sqlite) }
        types.append(.database)
        types.append(.data)
        return types
    }

    enum BackupOrigin: Equatable { case mac, android, unknown }

    static func backupOrigin(of tableNames: Set<String>) -> BackupOrigin {

        if tableNames.contains("grdb_migrations") { return .mac }
        if tableNames.contains("room_master_table") { return .android }

        if tableNames.contains("android_metadata") && tableNames.contains("sqlite_sequence") {
            return .android
        }
        return .unknown
    }

    private static func sqliteTableNames(at url: URL) -> Set<String> {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return []
        }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        let sql = "SELECT name FROM sqlite_master WHERE type = 'table'"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var names: Set<String> = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let c = sqlite3_column_text(stmt, 0) {
                names.insert(String(cString: c))
            }
        }
        return names
    }

    private static func restoreProgressPhotos(from extractedDir: URL) {
        let fm = FileManager.default
        let source = extractedDir.appendingPathComponent(BackupProgressPhotos.entryFolder, isDirectory: true)
        guard let names = try? fm.contentsOfDirectory(atPath: source.path), !names.isEmpty else { return }
        try? fm.createDirectory(at: progressPhotosDirectory, withIntermediateDirectories: true)
        for name in names {
            let dest = progressPhotosDirectory.appendingPathComponent(name)
            try? fm.removeItem(at: dest)
            if (try? fm.moveItem(at: source.appendingPathComponent(name), to: dest)) != nil {
                try? fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: dest.path)
            }
        }
    }

    private static func restoreLabReports(from extractedDir: URL) {
        let fm = FileManager.default
        let source = extractedDir.appendingPathComponent(BackupLabReports.entryFolder, isDirectory: true)
        for day in (try? fm.contentsOfDirectory(atPath: source.path)) ?? [] {
            let from = source.appendingPathComponent(day, isDirectory: true)
            let to = labReportsDirectory.appendingPathComponent(day, isDirectory: true)
            try? fm.createDirectory(at: to, withIntermediateDirectories: true)
            for name in (try? fm.contentsOfDirectory(atPath: from.path)) ?? [] {
                let dest = to.appendingPathComponent(name)
                try? fm.removeItem(at: dest)
                if (try? fm.moveItem(at: from.appendingPathComponent(name), to: dest)) != nil {
                    try? fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: dest.path)
                }
            }
        }
    }

    static func isZipFile(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4), head.count >= 4 else { return false }
        return head[0] == 0x50 && head[1] == 0x4B && head[2] == 0x03 && head[3] == 0x04
    }

    private static func extractBackupZip(at zipURL: URL, into destDir: URL,
                                         allowOversize: Bool = false) throws {
        let archive = try Archive(url: zipURL, accessMode: .read)
        for entry in archive where entry.type == .file {
            var name = (entry.path as NSString).lastPathComponent
            let limit: Int64
            if let photo = BackupProgressPhotos.photoName(forEntry: entry.path) {
                let folder = destDir.appendingPathComponent(BackupProgressPhotos.entryFolder, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                name = "\(BackupProgressPhotos.entryFolder)/\(photo)"
                limit = BackupProgressPhotos.maxPhotoBytes
            } else if let page = BackupLabReports.page(forEntry: entry.path) {
                let folder = destDir.appendingPathComponent(BackupLabReports.entryFolder, isDirectory: true)
                    .appendingPathComponent(page.day, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                name = "\(BackupLabReports.entryFolder)/\(page.day)/\(page.name)"
                limit = BackupLabReports.maxPageBytes
            } else {
            switch name {
            case backupEntryName:
                limit = allowOversize ? Int64.max : maxBackupSQLiteBytes
            case BackupSettings.entryName:
                limit = maxBackupSettingsBytes
            case SveaBackupBundle.entryName:
                limit = maxBackupSveaBytes
            case BackupScaleKeys.entryName:
                limit = BackupScaleKeys.maxBytes
            case BackupRoutes.entryName:
                limit = BackupRoutes.maxBytes
            default:
                continue
            }
            }
            let out = destDir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: out.path) { try FileManager.default.removeItem(at: out) }
            FileManager.default.createFile(atPath: out.path, contents: nil)
            let handle = try FileHandle(forWritingTo: out)
            defer { try? handle.close() }
            var written: Int64 = 0
            _ = try archive.extract(entry) { data in
                let next = written + Int64(data.count)
                guard next <= limit else {
                    try? handle.close()
                    try? FileManager.default.removeItem(at: out)
                    throw BackupArchiveError.entryTooLarge(name)
                }
                try handle.write(contentsOf: data)
                written = next
            }
        }
    }

    private struct SnapshotError: LocalizedError {
        let errorDescription: String?
    }

    private static func snapshotDatabase(at path: String, to dest: String) throws {
        var src: OpaquePointer?, dst: OpaquePointer?
        defer { sqlite3_close(src); sqlite3_close(dst) }
        guard sqlite3_open_v2(path, &src, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              sqlite3_open_v2(dest, &dst, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK,
              let backup = sqlite3_backup_init(dst, "main", src, "main") else {
            throw SnapshotError(errorDescription: "couldn't snapshot the current database: "
                + String(cString: sqlite3_errmsg(dst ?? src)))
        }
        let step = sqlite3_backup_step(backup, -1)
        sqlite3_backup_finish(backup)
        guard step == SQLITE_DONE else {
            try? FileManager.default.removeItem(atPath: dest)
            throw SnapshotError(errorDescription: "couldn't snapshot the current database (SQLite \(step))")
        }
    }

    private static func isSQLiteFile(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 16), head.count >= 16 else { return false }

        let magic: [UInt8] = Array("SQLite format 3".utf8) + [0x00]
        return Array(head) == magic
    }

    private static func removeIfPresent(_ url: URL) {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) { try? fm.removeItem(at: url) }
    }

    private static func restoreSidecar(from source: URL, toMainPath dbPath: String, suffix: String) {
        let fm = FileManager.default
        let src = URL(fileURLWithPath: source.path + suffix)
        guard fm.fileExists(atPath: src.path) else { return }
        let dst = URL(fileURLWithPath: dbPath + suffix)
        if fm.fileExists(atPath: dst.path) { try? fm.removeItem(at: dst) }
        try? fm.copyItem(at: src, to: dst)
    }
}

enum LiveStoreReplacement {
    private static let lock = OSAllocatedUnfairLock(initialState: false)

    static var happened: Bool { lock.withLock { $0 } }

    static func markReplaced() {
        lock.withLock { $0 = true }
    }

    private static let landedLock = OSAllocatedUnfairLock(initialState: false)

    static var landed: Bool { landedLock.withLock { $0 } }

    static func markLanded() {
        landedLock.withLock { $0 = true }
    }

    static func isLiveStore(_ dbPath: String) -> Bool {
        guard let live = try? StorePaths.defaultDatabasePath() else { return false }
        return URL(fileURLWithPath: live).standardizedFileURL.path
            == URL(fileURLWithPath: dbPath).standardizedFileURL.path
    }
}
