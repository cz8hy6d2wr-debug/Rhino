#if os(iOS)
import UIKit
import UniformTypeIdentifiers

enum DocumentPicker {

    @MainActor
    static func export(_ url: URL) async -> URL? {
        await present { coordinator in
            let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
            picker.delegate = coordinator
            return picker
        }
    }

    @MainActor
    static func importFile(_ types: [UTType]) async -> URL? {
        await present { coordinator in
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
            picker.delegate = coordinator
            picker.allowsMultipleSelection = false
            return picker
        }
    }

    @MainActor
    static func importFiles(_ types: [UTType]) async -> [URL] {
        guard let root = topViewController() else { return [] }
        return await withCheckedContinuation { (continuation: CheckedContinuation<[URL], Never>) in
            let delegate = MultiCoordinator(continuation: continuation)
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
            picker.delegate = delegate
            picker.allowsMultipleSelection = true
            objc_setAssociatedObject(picker, &MultiCoordinator.assocKey, delegate, .OBJC_ASSOCIATION_RETAIN)
            root.present(picker, animated: true) {
                if picker.view.window == nil && picker.presentingViewController == nil { delegate.finish([]) }
            }
        }
    }

    private final class MultiCoordinator: NSObject, UIDocumentPickerDelegate {
        static var assocKey = 0
        private let continuation: CheckedContinuation<[URL], Never>
        private var resumed = false

        init(continuation: CheckedContinuation<[URL], Never>) { self.continuation = continuation }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { finish(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish([]) }

        func finish(_ urls: [URL]) {
            guard !resumed else { return }
            resumed = true
            continuation.resume(returning: urls)
        }
    }

    @MainActor
    static func pickFolder(startingAt root: URL? = nil) async -> URL? {

        let fm = FileManager.default
        let stage = fm.temporaryDirectory.appendingPathComponent("backup-folder-\(UUID().uuidString)", isDirectory: true)

        let stamp = Date().formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits)",
                                               timeZone: .current, calendar: .current))
        let folder = stage.appendingPathComponent("Noop Aura Backups \(stamp)", isDirectory: true)
        do { try fm.createDirectory(at: folder, withIntermediateDirectories: true) } catch {
            recordEvent("could not make the folder", url: nil)
            return nil
        }
        defer { try? fm.removeItem(at: stage) }
        return await present { coordinator in
            let picker = UIDocumentPickerViewController(forExporting: [folder], asCopy: false)
            picker.delegate = coordinator

            if let root { picker.directoryURL = root }
            return picker
        }
    }

    @MainActor
    private static func present(_ make: (Coordinator) -> UIDocumentPickerViewController) async -> URL? {
        guard let root = topViewController() else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<URL?, Never>) in
            let coordinator = Coordinator(continuation: continuation)
            let picker = make(coordinator)

            objc_setAssociatedObject(picker, &Coordinator.assocKey, coordinator, .OBJC_ASSOCIATION_RETAIN)

            root.present(picker, animated: true) {
                if picker.view.window == nil && picker.presentingViewController == nil {
                    recordEvent("not-presented", url: nil)
                    coordinator.finish(nil)
                }
            }
        }
    }

    @MainActor
    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
            ?? scene?.windows.first?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    private final class Coordinator: NSObject, UIDocumentPickerDelegate {
        static var assocKey = 0
        private let continuation: CheckedContinuation<URL?, Never>
        private var resumed = false

        private let presentedAt = Date()

        init(continuation: CheckedContinuation<URL?, Never>) {
            self.continuation = continuation
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            DocumentPicker.recordEvent(urls.isEmpty ? "picked-empty" : "picked", url: urls.first,
                                       openSeconds: Date().timeIntervalSince(presentedAt),
                                       startedIn: BackupPickerStart.category(controller.directoryURL))
            finish(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            DocumentPicker.recordEvent("closed without a folder", url: nil,
                                       openSeconds: Date().timeIntervalSince(presentedAt),
                                       startedIn: BackupPickerStart.category(controller.directoryURL))
            finish(nil)
        }

        func finish(_ url: URL?) {
            guard !resumed else { return }
            resumed = true
            continuation.resume(returning: url)
        }
    }

    static func recordEvent(_ kind: String, url: URL?, openSeconds: Double? = nil, startedIn: String? = nil) {
        let d = UserDefaults.standard
        d.set(kind, forKey: "backupPicker.lastEvent")
        d.set(Date().timeIntervalSince1970, forKey: "backupPicker.lastEventAt")
        d.set(url?.lastPathComponent ?? "", forKey: "backupPicker.lastName")

        d.set(openSeconds ?? 0, forKey: "backupPicker.lastOpenSeconds")
        d.set(startedIn ?? "", forKey: "backupPicker.lastStart")
    }
}

#endif

import Foundation

enum BackupPickerStart {
    static func category(_ directory: URL?) -> String {
        guard let directory else { return "the picker default" }
        let ourDocuments = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        return directory.standardizedFileURL == ourDocuments?.standardizedFileURL
            ? "NOOP's own folder" : "a folder you chose"
    }
}
