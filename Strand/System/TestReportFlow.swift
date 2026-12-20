import Foundation
import StrandAnalytics

enum TestReportFlow {

    enum Plan {

        static func bundleName(profile: TestDomain, platform: String, version: String,
                               date: Date = Date()) -> String {
            FileExport.bundleName(profile: profile.id, platform: platform, version: version, date: date)
        }

        static func attachToast(savedName: String) -> String {
            "Saved as \(savedName). Attach it to your bug report."
        }

        static func offersCopyFallback(platform: String) -> Bool {
            platform.lowercased() == "ios"
        }
    }

    static func shouldProceed(gate: ReportReviewGate) -> Bool { gate.isCleared }

    @MainActor
    static func run(profile: TestDomain, title: String,
                    version: String, platform: String, osVersion: String,
                    gate: ReportReviewGate,
                    entries: [FileExport.BundleEntry],
                    showToast: @escaping (String) -> Void,
                    copyToPasteboard: @escaping (String) -> Void) async {

        guard shouldProceed(gate: gate) else { return }
        let name = Plan.bundleName(profile: profile, platform: platform, version: version)

        _ = await FileExport.exportBundle(entries: entries, suggestedName: name)
        showToast(Plan.attachToast(savedName: name))
        if Plan.offersCopyFallback(platform: platform),
           let report = entries.first(where: { $0.name == "report.txt" }),
           let text = String(data: report.data, encoding: .utf8) {

            copyToPasteboard(text)
        }
    }
}
