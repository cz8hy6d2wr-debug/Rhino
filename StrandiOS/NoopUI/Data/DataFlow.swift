#if os(iOS)
import StrandAnalytics
import StrandImport
import StrandDesign
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import WhoopStore

@MainActor
final class NoopDataFlow: ObservableObject {
    static let shared = NoopDataFlow()

    struct Stored: Equatable {
        let days: Int
        let sleeps: Int
        let first: String?
        let last: String?
    }

    struct Reading: Equatable {
        let fileName: String
        let fileSize: Int?
        let startedAt: Date
    }

    struct Written: Equatable {
        let source: String
        let summary: ImportSummary

        var batchId: String? = nil
    }

    struct Refused: Equatable {
        let fileName: String
        let reason: String

        var shape: String? = nil
    }

    enum Phase: Equatable {
        case idle
        case reading(Reading)
        case imported(Written)
        case rejected(Refused)
    }

    @Published private(set) var stored: Stored?
    @Published private(set) var storedUnavailable = false
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var backupBusy = false

    @Published private(set) var backupRun: NoopBackupRun?
    @Published var notice: (title: String, message: String)?

    @Published var oversizeRestore: String?
    private var oversizeBackup: URL?

    @Published var confirmRestore: String?
    private var pendingRestore: URL?

    @Published private(set) var restoreMerges = false

    @Published private(set) var restoreAsks = false

    var isReading: Bool { if case .reading = phase { return true }; return false }

    struct BatchItem: Identifiable, Equatable {
        enum State: Equatable { case waiting, reading, done, refused }
        let id = UUID()
        var title: String
        var detail: String
        var state: State
        var file: URL? = nil
        var unlocked: URL? = nil

        var shape: String? = nil

        var gathered: URL? = nil
        var isDone: Bool { state == .done }
        var isRefused: Bool { state == .refused }
    }

    @Published private(set) var batch: [BatchItem] = []

    @Published private(set) var restoredNeedsReopen = false

    func readAll(_ picked: [URL], model: AppModel) async {
        guard !picked.isEmpty else { return }

        var items: [BatchItem] = []
        let (files, miFolder) = Self.gatheringMiFitnessFiles(picked)
        if let miFolder {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: miFolder.path)) ?? []
            if names.contains(where: { $0.lowercased().hasSuffix("hlth_center_fitness_data.csv") }) {
                items.append(BatchItem(title: "Mi Fitness", detail: "Waiting", state: .waiting, file: miFolder,
                                       gathered: miFolder.deletingLastPathComponent()))
            } else {
                try? FileManager.default.removeItem(at: miFolder.deletingLastPathComponent())
                items.append(BatchItem(title: "Mi Fitness", detail: "Xiaomi sends three files. Choose all three together, including the one ending in fitness_data, or the zip they came in.", state: .refused))
            }
        }
        for url in files {
            var item = BatchItem(title: url.lastPathComponent, detail: "Waiting", state: .waiting, file: url)
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if LockedZip.isLocked(url) {
                do {
                    if let folder = try await Self.unlocked(url, name: url.lastPathComponent, ask: { [weak self] name, wasWrong in
                        await self?.askPassword(fileName: name, wasWrong: wasWrong)
                    }) {
                        item.unlocked = folder
                    } else {
                        item.detail = "Skipped. This file needs the password that came with it."
                        item.state = .refused
                        item.file = nil
                    }
                } catch {
                    item.detail = "This file was cut short, so Aura could not read it. Download it again and choose it again."
                    item.state = .refused
                    item.file = nil
                }
            }
            items.append(item)
        }
        batch += items

        guard !batchRunning else { return }
        batchRunning = true
        let keepAlive = UIApplication.shared.beginBackgroundTask(withName: "noop.import") { }
        defer {
            batchRunning = false
            UIApplication.shared.endBackgroundTask(keepAlive)
        }
        while let index = batch.firstIndex(where: { $0.state == .waiting }), let url = batch[index].file {
            batch[index].state = .reading
            batch[index].detail = "Reading. This stays on your iPhone."
            switch await read(url, model: model, unlocked: batch[index].unlocked) {
            case .imported(let written):
                batch[index].title = written.source
                batch[index].detail = String(localized: "\(Self.span(written.summary)) · \(written.summary.recordCount.formatted()) records")
                batch[index].state = .done
            case .rejected(let refused):
                batch[index].detail = refused.reason
                batch[index].shape = refused.shape
                batch[index].state = .refused
            case .idle, .reading:
                break
            }
            if let folder = batch[index].unlocked {
                try? FileManager.default.removeItem(at: folder)
                batch[index].unlocked = nil
            }
            if let folder = batch[index].gathered {
                try? FileManager.default.removeItem(at: folder)
                batch[index].gathered = nil
            }
        }
        guard batch.contains(where: \.isDone) else { return }

        await model.intelligence.analyzeRecent()
        await model.repo.refresh()
        await loadStored(repo: model.repo)
        announceSettled()
    }

    var hubIsShowing = false

    private func announceSettled() {
        guard !hubIsShowing || UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = "Your history is ready"
        if let stored {
            content.body = String(localized: "\(stored.days.formatted()) days and \(stored.sleeps.formatted()) nights are in. Open Aura to see them.")
        } else {
            content.body = "Open Aura to see it."
        }
        content.sound = .default
        Task {

            let center = UNUserNotificationCenter.current()
            for _ in 0..<120 where await center.notificationSettings().authorizationStatus == .notDetermined {
                try? await Task.sleep(for: .seconds(5))
            }
            try? await center.add(UNNotificationRequest(identifier: "noop.import.settled", content: content, trigger: nil))
        }
    }

    private var batchRunning = false

    private static func span(_ summary: ImportSummary) -> String {
        guard let first = summary.earliest, let last = summary.latest else { return "Read" }
        let style = Date.FormatStyle().month(.abbreviated).year()
        let from = first.formatted(style), to = last.formatted(style)
        return from == to ? from : String(localized: "\(from) to \(to)")
    }

    struct PasswordRequest: Equatable {
        let fileName: String
        let wasWrong: Bool
    }

    @Published private(set) var passwordRequest: PasswordRequest?
    private var passwordReply: CheckedContinuation<String?, Never>?

    fileprivate func askPassword(fileName: String, wasWrong: Bool) async -> String? {
        await withCheckedContinuation { reply in
            passwordReply = reply
            passwordRequest = PasswordRequest(fileName: fileName, wasWrong: wasWrong)
        }
    }

    func answerPassword(_ password: String?) {
        passwordRequest = nil
        passwordReply?.resume(returning: password)
        passwordReply = nil
    }

    private static func unlocked(_ zip: URL, name: String,
                                 ask: @MainActor (String, Bool) async -> String?) async throws -> URL? {
        var wasWrong = false
        while let password = await ask(name, wasWrong) {
            let folder = NoopScratch.file("unlocked-\(UUID().uuidString)")
            do {
                try await Task.detached(priority: .userInitiated) {
                    try LockedZip.unlock(zip, password: password, into: folder)
                }.value
                return folder
            } catch LockedZip.Failure.wrongPassword {
                try? FileManager.default.removeItem(at: folder)
                wasWrong = true
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
        }
        return nil
    }

    func closeToLoadRestore() {
        UserDefaults.standard.set(true, forKey: "noop.onboarded")
        exit(0)
    }

    func loadStored(repo: Repository) async {
        guard let store = await repo.storeHandle() else {
            stored = nil
            storedUnavailable = true
            return
        }

        let ids = (
            repo.importedReadIds
                + repo.computedReadIds
                + [Repository.appleHealthSource, Repository.xiaomiBandSource]
                + Repository.wearableImportSources
        ).reduce(into: [String]()) { result, id in
            if !result.contains(id) { result.append(id) }
        }

        do {
            var days = Set<String>()

            var sleeps = Set<String>()
            let sleepRowLimit = 100_001

            for id in ids {
                for metric in try await store.dailyMetrics(
                    deviceId: id,
                    from: "0000-01-01",
                    to: "9999-12-31"
                ) {
                    days.insert(metric.day)
                    if metric.totalSleepMin != nil { sleeps.insert(metric.day) }
                }

                let sessions = try await store.sleepSessions(
                    deviceId: id,
                    from: 0,
                    to: 4_102_444_800,
                    limit: sleepRowLimit
                )

                guard sessions.count < sleepRowLimit else {
                    stored = nil
                    storedUnavailable = true
                    return
                }
                for session in sessions {
                    sleeps.insert(Repository.localDayKey(
                        Date(timeIntervalSince1970: TimeInterval(session.endTs))
                    ))
                }
            }

            let sorted = days.sorted()
            stored = Stored(days: days.count, sleeps: sleeps.count, first: sorted.first, last: sorted.last)
            storedUnavailable = false
        } catch {

            stored = nil
            storedUnavailable = true
        }
    }

    func chooseAndImport(model: AppModel, navigation: NoopNavigation) {
        guard !isReading else { navigation.replace(with: .reading); return }
        Task {
            guard let picked = await DocumentPicker.importFile(Self.importTypes) else { return }
            await importFile(picked, model: model, navigation: navigation)
        }
    }

    static let importTypes: [UTType] = [.zip, .folder, .xml, .json, .commaSeparatedText, .plainText, .data, .item]

    func importFile(_ picked: URL, model: AppModel, navigation: NoopNavigation) async {
        guard !isReading else { return }
        navigation.replace(with: .reading)
        let outcome = await read(picked, model: model)

        if navigation.route == .reading {
            switch outcome {
            case .imported: navigation.replace(with: .imported)
            case .rejected: navigation.replace(with: .rejected)
            case .idle, .reading: break
            }
        }
    }

    @discardableResult
    func read(_ picked: URL, model: AppModel, unlocked: URL? = nil) async -> Phase {
        guard !isReading else { return phase }
        let size = (try? picked.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        phase = .reading(Reading(fileName: picked.lastPathComponent, fileSize: size, startedAt: Date()))
        let outcome = await Self.run(picked, model: model, unlocked: unlocked) { [weak self] name, wasWrong in
            await self?.askPassword(fileName: name, wasWrong: wasWrong)
        }
        phase = outcome
        await loadStored(repo: model.repo)
        return outcome
    }

    #if DEBUG
    private var debugImportConsumed = false

    func runDebugImportIfRequested(model: AppModel, navigation: NoopNavigation) async {
        guard !debugImportConsumed,
              let flag = CommandLine.arguments.firstIndex(of: "--act5-import"),
              CommandLine.arguments.indices.contains(flag + 1) else { return }
        debugImportConsumed = true
        await importFile(URL(fileURLWithPath: CommandLine.arguments[flag + 1]), model: model, navigation: navigation)
    }
    #endif

    func finishFlow() {
        if !isReading { phase = .idle }
    }

    @Published private(set) var pendingShortcut: ShortcutHealthImport.PendingImport?

    func stageShortcut(_ url: URL) -> Phase? {
        switch ShortcutHealthImport.prepare(url: url) {
        case .success(let pending):
            pendingShortcut = pending
            return nil
        case .failure(let outcome):
            return Self.shortcutPhase(outcome)
        }
    }

    func cancelShortcut() { pendingShortcut = nil }

    func confirmShortcut(model: AppModel) async -> Phase {
        guard let pending = pendingShortcut else { return phase }
        pendingShortcut = nil
        guard !isReading else {
            return .rejected(Refused(fileName: Self.shortcutName,
                                     reason: String(localized: "Another import is running. Run the Shortcut again when it finishes.")))
        }
        phase = .reading(Reading(fileName: Self.shortcutName, fileSize: nil, startedAt: Date()))
        let outcome: Phase
        if let store = await model.repo.storeHandle() {
            let result = await ShortcutHealthImport.ingest(prepared: pending, into: store)
            if case .imported = result {
                await model.repo.refresh()

                model.repo.appleHealthCache = nil
                model.repo.appleHealthLoadedSeq = -1
            }
            outcome = Self.shortcutPhase(result)
        } else {
            outcome = .rejected(Refused(fileName: Self.shortcutName,
                                        reason: String(localized: "Couldn't open the local store.")))
        }
        phase = outcome
        await loadStored(repo: model.repo)
        return outcome
    }

    private static var shortcutName: String { String(localized: "Health Shortcut") }

    private static func shortcutPhase(_ outcome: ShortcutHealthImport.Outcome) -> Phase {
        switch outcome {
        case .imported(let days, let workouts):
            return .imported(Written(source: "Apple Health", summary: ImportSummary(
                sourceKind: .appleHealth, recordCount: days + workouts, earliest: nil, latest: nil,
                countsByCategory: ["days": days, "workouts": workouts])))
        case .nothingToImport:
            return .imported(Written(source: "Apple Health", summary: ImportSummary(
                sourceKind: .appleHealth, recordCount: 0, earliest: nil, latest: nil, countsByCategory: [:])))
        case .rejected(let reason):
            return .rejected(Refused(fileName: shortcutName, reason: reason))
        }
    }

    private static func run(_ picked: URL, model: AppModel, unlocked: URL? = nil,
                            askPassword: @MainActor (String, Bool) async -> String?) async -> Phase {
        let name = picked.lastPathComponent
        if picked.pathExtension.lowercased() == "noopbak" {
            return .rejected(Refused(fileName: name, reason: "This is a Noop backup. Tap Coming from Noop to restore it."))
        }
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
        guard let store = await model.repo.storeHandle() else {
            return .rejected(Refused(fileName: name, reason: "The record on this phone could not be opened, so nothing was read. Try again after reopening Aura."))
        }

        var shape: String?
        do {
            let local = try await AppModel.materializeForImport(picked)
            defer { local.cleanup() }
            var source = unlocked ?? local.url
            var unlockedFolder: URL?
            defer { if let unlockedFolder { try? FileManager.default.removeItem(at: unlockedFolder) } }
            if unlocked == nil, LockedZip.isLocked(local.url) {
                guard let folder = try await Self.unlocked(local.url, name: name, ask: askPassword) else {
                    return .rejected(Refused(fileName: name, reason: "Skipped. This file needs the password that came with it."))
                }
                unlockedFolder = folder
                source = folder
            }
            do {
            let kind: DataSourceKind?
            do {
                kind = try ImportCoordinator().detectKind(of: source)
            } catch ImportError.notAZipOrFolder {
                kind = nil
            }

            let before = (try? await store.importWatermarks()) ?? [:]
            var written: Written

            let wroteUnder: [String]
            var onlyTables: Set<String>?
            switch kind {
            case .whoopExport:
                let summary = try await WhoopImporter.importExport(url: source, into: store, deviceId: model.deviceId)
                written = Written(source: "WHOOP export", summary: summary)
                wroteUnder = [model.deviceId]
                onlyTables = ImportLog.summaryTables
            case .appleHealth:
                let summary = try await AppleHealthImport.importExport(url: source, into: store, deviceId: model.appleDeviceId)
                model.repo.appleHealthCache = nil
                model.repo.appleHealthLoadedSeq = -1
                written = Written(source: "Apple Health", summary: summary)
                wroteUnder = [model.appleDeviceId]
            case .xiaomiBand:
                let summary = try await XiaomiImporter.importExport(url: source, into: store)
                written = Written(source: "Mi Band", summary: summary)
                wroteUnder = [XiaomiImporter.deviceId]
            case .ouraImport, .fitbitImport, .garminImport, .googleHealthImport,
                 .samsungImport, .withingsImport, .zeppImport, .polarImport, .stravaImport, nil:
                let profile = model.profile
                let maxHR = profile.effortHRmax
                let result = try await WearableImporter.importExport(url: source, into: store, maxHR: maxHR, sex: profile.sex)
                written = Written(source: result.brand.displayName, summary: result.summary)
                wroteUnder = [result.brand.sourceId]
            }
            let span = written.summary.earliest.flatMap { from in written.summary.latest.map { from...max(from, $0) } }
            written.batchId = try? await store.recordImport(kind: .file, source: written.source, fileName: name,
                                                            before: before, deviceIds: wroteUnder,
                                                            onlyTables: onlyTables, fileSpan: span).id
            try? await store.checkpointWAL()
            await model.repo.refresh()
            return .imported(written)
            } catch {
                let file = source
                shape = await Task.detached(priority: .utility) { ExportShape.describe(file, name: name) }.value
                throw error
            }
        } catch let error as ImportError {
            return .rejected(Refused(fileName: name, reason: Self.reason(for: error), shape: shape))
        } catch LockedZip.Failure.nothingReadable {
            return .rejected(Refused(fileName: name, reason: "This file was cut short, so Aura could not read it. Download it again and choose it again."))
        } catch {

            return .rejected(Refused(
                fileName: name,
                reason: "Aura could not finish reading this file, so nothing from it was written. Check that the export finished downloading, then choose it again.",
                shape: shape
            ))
        }
    }

    private static func gatheringMiFitnessFiles(_ picked: [URL]) -> (others: [URL], folder: URL?) {
        let mi = picked.filter {
            $0.pathExtension.lowercased() == "csv" && $0.lastPathComponent.lowercased().contains("hlth_center_")
        }
        guard !mi.isEmpty else { return (picked, nil) }
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("Mi Fitness")
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for url in mi {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                try fm.copyItem(at: url, to: folder.appendingPathComponent(url.lastPathComponent))
            }
        } catch {
            try? fm.removeItem(at: folder.deletingLastPathComponent())
            return (picked, nil)
        }
        return (picked.filter { !mi.contains($0) }, folder)
    }

    private static func reason(for error: ImportError) -> String {
        switch error {
        case .fileNotFound:
            return "The file was gone by the time Aura went to read it. Nothing was written."

        case .notAZipOrFolder:
            return "Aura could not recognise this as an export it reads. It is not one of the files in the list below, so nothing in it could be attached to a date."
        case .missingEntry(let entry):
            return String(localized: "This looks like an export, but it is missing \((entry as NSString).lastPathComponent), which Aura needs to read the rest.")
        case .xmlParseFailed:
            return "The file looks like an Apple Health export, but it could not be parsed. It may have been cut short while it was copied."
        case .emptyExport:
            return "Aura recognised the file, but it carried nothing that could be written."
        }
    }

    func exportBackup(repo: Repository) {
        guard !backupBusy else { return }
        backupBusy = true
        Task {
            let result = await DataBackup.runExport(checkpoint: { await repo.checkpointForBackup() })
            backupBusy = false
            switch result {
            case .cancelled: return
            case .exported(let url):
                notice = ("Backup saved", String(localized: "\(url.lastPathComponent) is ready to copy to your other phone."))
            case .imported:
                return

            case .exportedOversize(let url, _, _):
                notice = ("Backup saved, and it is a large one",
                          String(localized: "\(url.lastPathComponent) is ready. Your record is big enough that restoring it will ask you to confirm once."))

            case .restoreTooLarge:
                return
            case .failure(let message):
                notice = ("The backup was not written", message)
            }
        }
    }

    func exportCSV(repo: Repository) {
        guard !backupBusy else { return }
        backupBusy = true
        Task {
            let result = await CsvExport.run(repo: repo)
            backupBusy = false
            switch result {
            case .cancelled: return
            case .exported(let url):
                notice = ("CSV saved", String(localized: "\(url.lastPathComponent) reads back into Aura."))
            case .failure(let message):
                notice = ("The CSV was not written", message)
            }
        }
    }

    func restoreBackupAsking(hasData: Bool) {
        guard !backupBusy, !isReading else { return }
        restoreAsks = hasData
        restoreBackup(merge: false)
    }

    func restoreChosen(merge: Bool) {
        restoreMerges = merge
        restoreAsks = false
        restoreConfirmed()
    }

    func restoreBackup(merge: Bool = false) {
        guard !backupBusy, !isReading else { return }
        restoreMerges = merge
        backupBusy = true
        Task {
            guard let picked = await DocumentPicker.importFile(DataBackup.backupContentTypes()) else {
                backupBusy = false
                return
            }
            await offerBackup(picked, merge: merge)
        }
    }

    private func offerBackup(_ picked: URL, merge: Bool) async {

        let torn = await Task.detached(priority: .utility) {
            DataBackup.isZipFile(at: picked) && DataBackup.verifyWrittenBackup(at: picked) == .torn
        }.value
        if torn {
            backupBusy = false
            notice = ("This backup is incomplete", "The file was cut off while it was saved or copied, so nothing was changed. Make a new backup in your old Noop app and choose that one.")
            return
        }

        let about = await Task.detached(priority: .utility) { DataBackup.describe(picked) }.value
        backupBusy = false
        pendingRestore = picked
        if restoreAsks {
            confirmRestore = about.map { String(localized: "This backup was \($0). Add brings in its history, goals and streak and keeps what is here. Replace makes this phone match the backup; what is here now is kept aside as a snapshot.") }
                ?? String(localized: "This file does not say which build wrote it. Add brings in its history, goals and streak and keeps what is here. Replace makes this phone match the backup; what is here now is kept aside as a snapshot.")
        } else if merge {
            confirmRestore = about.map { String(localized: "This backup was \($0). Its history, goals and streak are added. Changes you made here stay.") }
                ?? String(localized: "This file does not say which build wrote it. Its history, goals and streak are added. Changes you made here stay.")
        } else {
            confirmRestore = about.map { String(localized: "This backup was \($0). It replaces everything on this phone; the current record is kept aside as a snapshot.") }
                ?? String(localized: "This file does not say which build wrote it. Restoring replaces everything on this phone; the current record is kept aside as a snapshot.")
        }
    }

    func openShared(_ url: URL, model: AppModel) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let copy = NoopScratch.subdirectory("shared-\(UUID().uuidString)").appendingPathComponent(url.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            notice = (String(localized: "Aura could not open this file"),
                      String(localized: "It may still be downloading. Open it again once it has finished."))
            return
        }

        if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
        if copy.pathExtension.lowercased() == "noopbak" {
            guard !backupBusy, !isReading else { return }
            restoreMerges = true
            backupBusy = true
            Task { await offerBackup(copy, merge: true) }
        } else {
            Task { await readAll([copy], model: model) }
        }
    }

    func restoreConfirmed() {
        guard let file = pendingRestore, !backupBusy else { return }
        pendingRestore = nil
        confirmRestore = nil
        backupBusy = true
        Task { await restore(file, allowOversize: false) }
    }

    func dropPendingRestore() {
        if let file = pendingRestore { Self.removePickedCopy(file) }
        pendingRestore = nil
        confirmRestore = nil
        restoreAsks = false
    }

    func restoreOversizeBackup() {
        guard let file = oversizeBackup, !backupBusy else { return }
        oversizeBackup = nil
        oversizeRestore = nil
        backupBusy = true
        Task { await restore(file, allowOversize: true) }
    }

    func dropOversizeBackup() {
        if let file = oversizeBackup { Self.removePickedCopy(file) }
        oversizeBackup = nil
        oversizeRestore = nil
    }

    private func restore(_ file: URL, allowOversize: Bool) async {

        let merge = restoreMerges
        backupRun = NoopBackupRun(merge: merge)

        let idleWasDisabled = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true

        let progress: BackupProgress = { step in
            DispatchQueue.main.async { MainActor.assumeIsolated { NoopDataFlow.shared.reached(step) } }
            #if DEBUG

            if CommandLine.arguments.contains("--noop-slow-restore") { Thread.sleep(forTimeInterval: 2) }
            #endif
        }
        let result = await Task.detached(priority: .utility) {
            merge ? DataBackup.merge(from: file, allowOversize: allowOversize, progress: progress)
                  : DataBackup.restore(from: file, allowOversize: allowOversize, progress: progress)
        }.value
        UIApplication.shared.isIdleTimerDisabled = idleWasDisabled
        backupBusy = false
        switch result {
        case .cancelled, .exported, .exportedOversize: backupRun = nil
        case .imported:
            if allowOversize { Self.removePickedCopy(file) }
            restoredNeedsReopen = true
            backupRun?.done = true

        case .restoreTooLarge(let name, let limit):
            let cap = ByteCountFormatter.string(fromByteCount: limit, countStyle: .file)
            backupRun = nil

            try? await Task.sleep(for: .seconds(0.6))
            oversizeBackup = file
            oversizeRestore = String(localized: "\(name.noopLocalized) is larger than the \(cap) Aura restores without asking. That limit is there to stop a damaged or hostile file from filling this phone; a backup you made yourself is not that. Restoring needs free space for the whole record. Nothing on this phone has changed yet.")
        case .failure(let message):
            if allowOversize { Self.removePickedCopy(file) }
            backupRun?.failure = message
        }
    }

    private func reached(_ step: BackupStep) {

        if step == .replacing { backupRun?.merge = false }
        backupRun?.step = step
    }

    func dismissBackupRun() {
        backupRun = nil
    }

    private static func removePickedCopy(_ file: URL) {
        let tmp = FileManager.default.temporaryDirectory.standardizedFileURL.path
        guard file.standardizedFileURL.path.hasPrefix(tmp) else { return }
        try? FileManager.default.removeItem(at: file)
    }
}
#endif
