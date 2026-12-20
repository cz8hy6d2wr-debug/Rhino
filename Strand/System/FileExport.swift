import Foundation
import ZIPFoundation

import UIKit
import UniformTypeIdentifiers

enum FileExport {

    static func timestamp(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyMMdd-HHmm"
        return f.string(from: date)
    }

    static func timestampedName(_ prefix: String, ext: String) -> String {
        "\(prefix)-\(timestamp()).\(ext)"
    }

    static func bundleName(profile: String, platform: String, version: String, date: Date = Date()) -> String {
        "noop-\(profile)-\(platform)-v\(version)-\(timestamp(date)).zip"
    }

    @MainActor
    static func exportText(_ text: String, suggestedName: String) {

        let url = NoopScratch.file(suggestedName)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            return
        }
        present(activityItems: [url], cleanup: [url])
    }

    @MainActor
    static func exportFile(at src: URL, suggestedName: String? = nil) {
        guard FileManager.default.fileExists(atPath: src.path) else { return }
        present(activityItems: [src], cleanup: [])
    }

    @MainActor
    static func exportPair(file src: URL, fileSuggestedName: String,
                           text: String, textSuggestedName: String) async {
        let zipName = timestampedName("noop-export", ext: "zip")
        let entries = await Task.detached(priority: .userInitiated) { () -> [BundleEntry] in
            var entries: [BundleEntry] = [BundleEntry(name: textSuggestedName, data: Data(text.utf8))]
            if FileManager.default.fileExists(atPath: src.path), let fileData = try? Data(contentsOf: src) {
                entries.insert(BundleEntry(name: fileSuggestedName, data: fileData), at: 0)
            }
            return entries
        }.value
        await exportBundle(entries: entries, suggestedName: zipName)
    }

    #if os(iOS)

    @MainActor
    private static func present(activityItems: [Any], cleanup: [URL], completion: (() -> Void)? = nil) {
        guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared
                .connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
                ?? scene.windows.first?.rootViewController else { completion?(); return }

        var presenter = root
        while let next = presenter.presentedViewController, !next.isBeingDismissed { presenter = next }
        let vc = UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
        if !cleanup.isEmpty || completion != nil {

            vc.completionWithItemsHandler = { _, _, _, _ in
                let fm = FileManager.default
                for url in cleanup where fm.fileExists(atPath: url.path) {
                    try? fm.removeItem(at: url)
                }
                completion?()
            }
        }

        if let pop = vc.popoverPresentationController {
            pop.sourceView = presenter.view
            pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        presenter.present(vc, animated: true)
    }
    #endif

    struct BundleEntry: Equatable { let name: String; let data: Data }

    static func zipData(entries: [BundleEntry], baseName: String) -> URL? {
        guard !entries.isEmpty else { return nil }
        let url = NoopScratch.file("\(baseName).zip")
        try? FileManager.default.removeItem(at: url)
        guard let archive = try? Archive(url: url, accessMode: .create) else { return nil }
        for entry in entries {

            try? archive.addEntry(with: entry.name, type: .file, uncompressedSize: Int64(entry.data.count),
                                  compressionMethod: .deflate) { position, size in
                let start = Int(position)
                let end = min(start + size, entry.data.count)
                return entry.data.subdata(in: start..<end)
            }
        }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    @MainActor @discardableResult
    static func exportBundle(entries: [BundleEntry], suggestedName: String,
                             completion: (() -> Void)? = nil) async -> URL? {
        let base = suggestedName.hasSuffix(".zip") ? String(suggestedName.dropLast(4)) : suggestedName
        let stagingTask = Task.detached(priority: .userInitiated) {
            zipData(entries: entries, baseName: base)
        }
        guard let staged = await stagingTask.value else { completion?(); return nil }
        present(activityItems: [staged], cleanup: [staged], completion: completion)
        return staged
    }
}
