import Foundation
import SwiftUI
import StrandAnalytics

@MainActor
final class TestCentreReport: ObservableObject {

    struct Pending: Identifiable {
        let id = UUID()
        let profile: TestDomain
        let title: String
        var gate: ReportReviewGate

        var modeInactive: Bool = false
    }

    @Published var pending: Pending?

    @Published var lastStatus: String?

    @Published var copyableReport: String?

    func start(mode: TestMode, live: LiveState, repo: Repository? = nil) {
        Task { @MainActor [weak self] in
            let storage = await TestCentreReport.storageProbe(repo: repo, live: live)

            let model = UserDefaults.standard.string(forKey: "selectedWhoopModel")
            let entries = TestBundleAssembler.assemble(profile: mode.domain, live: live,
                                                       storage: storage, strapModel: model)
            self?.pending = Pending(profile: mode.domain, title: mode.title,
                                    gate: ReportReviewGate(entries: entries),
                                    modeInactive: mode.domain != .master && !TestCentre.active(mode.domain))
        }
    }

    static func storageProbe(repo: Repository?, live: LiveState) async -> TestBundleMeta.Storage? {
        let fm = FileManager.default
        var dbBytes = 0
        if let path = try? StorePaths.defaultDatabasePath() {
            for suffix in ["", "-wal", "-shm"] {
                dbBytes += (try? fm.attributesOfItem(atPath: path + suffix))?[.size] as? Int ?? 0
            }
        }
        var rows: [String: Int] = [:]
        var rowBytes: [String: Int] = [:]
        var rawBytes = 0
        if let store = await repo?.storeHandle() {

            if let counts = try? await store.storageRowCounts() { rows = counts }

            if let bytes = try? await store.storageByteEstimates(rowCounts: rows) { rowBytes = bytes }

            rawBytes = (try? await store.rawOutboxStats().bytes) ?? 0
        }
        if let url = live.puffinCaptureURL {
            rawBytes += (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int ?? 0
        }
        guard dbBytes > 0 || !rows.isEmpty || rawBytes > 0 else { return nil }
        return TestBundleMeta.Storage(dbBytes: dbBytes, rows: rows, rawCaptureBytes: rawBytes,
                                      rowBytes: rowBytes)
    }

    func confirm() {
        guard var p = pending else { return }
        p.gate.confirm()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let platform = "iOS"
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString

        Task {
            await TestReportFlow.run(
                profile: p.profile, title: p.title,
                version: version, platform: platform, osVersion: osVersion,
                gate: p.gate,
                entries: p.gate.entries,
                showToast: { [weak self] msg in self?.lastStatus = msg },

                copyToPasteboard: { [weak self] text in PlatformPasteboard.copy(text); self?.copyableReport = text })
        }
        pending = nil
    }

    func cancel() { pending = nil }
}
