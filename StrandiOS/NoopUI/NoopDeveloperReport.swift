import SwiftUI
import CryptoKit
import CommonCrypto
import WhoopStore
import ZIPFoundation

enum DeveloperReport {
    static let ranges: [(label: String, days: Int?)] = [("7 days", 7), ("14 days", 14), ("30 days", 30),
                                                         ("60 days", 60), ("90 days", 90), ("All", nil)]
    static let iterations: UInt32 = 210_000
    static let chunkSize = 4 << 20
    static let magic = Data("AURARPT1".utf8)

    struct Made { let file: URL; let password: String }

    @MainActor
    static func make(days: Int?, repo: Repository, live: LiveState) async throws -> Made {
        guard let store = await repo.storeHandle() else { throw ReportError.noStore }
        let now = Int(Date().timeIntervalSince1970)
        let since = days.map { now - $0 * 86_400 } ?? 0
        let work = NoopScratch.file("aura-report-work")
        let fm = FileManager.default
        try? fm.removeItem(at: work)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        try await store.exportResearchCopy(to: work.appendingPathComponent("aura-data.sqlite"), since: since)
        let nights = work.appendingPathComponent("night-model", isDirectory: true)
        try fm.createDirectory(at: nights, withIntermediateDirectories: true)

        if fm.fileExists(atPath: NotSleepMarks.url.path) {
            try? fm.copyItem(at: NotSleepMarks.url, to: nights.appendingPathComponent("not-sleep.json"))
        }

        if fm.fileExists(atPath: MorningCheckIns.url.path) {
            try? fm.copyItem(at: MorningCheckIns.url, to: nights.appendingPathComponent("morning-checkin.json"))
        }

        if let reports = NoopMetricReports.folder, fm.fileExists(atPath: reports.path) {
            try? fm.copyItem(at: reports, to: work.appendingPathComponent("metrickit", isDirectory: true))
        }
        let phone = PhoneUse.events().filter { $0.t >= since }
            .map { "{\"t\":\($0.t),\"e\":\"\($0.unlock ? "unlock" : "lock")\"}\n" }.joined()
        try Data(phone.utf8).write(to: work.appendingPathComponent("phone-use.jsonl"))
        let extra = await DebugDataDiagnostics.dynamicLines(repo: repo)
        try Data(live.exportableLogText(extraHeaderLines: extra).utf8).write(to: work.appendingPathComponent("strap-log.txt"))
        let info: [String: Any] = [
            "app_version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
            "build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "",
            "ios": UIDevice.current.systemVersion, "device_id": repo.deviceId,
            "since": since, "made": now, "days": days ?? -1,
            "utc_offset_s": TimeZone.current.secondsFromGMT(), "time_zone": TimeZone.current.identifier,
        ]
        try JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
            .write(to: work.appendingPathComponent("info.json"))

        let password = makePassword()
        let out = NoopScratch.file("export.zip")
        try await Task.detached(priority: .userInitiated) {
            let inner = work.appendingPathComponent("report.zip")
            let zip = try Archive(url: inner, accessMode: .create)

            let files = fm.enumerator(atPath: work.path)?.compactMap { $0 as? String } ?? []
            for name in files where name != "report.zip" {
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: work.appendingPathComponent(name).path, isDirectory: &isDir), !isDir.boolValue else { continue }
                try zip.addEntry(with: name, relativeTo: work, compressionMethod: .deflate)
            }
            let sealed = work.appendingPathComponent("report.aura")
            try seal(inner, to: sealed, password: password)
            try fm.removeItem(at: inner)
            try Data(readme.utf8).write(to: work.appendingPathComponent("README.txt"))
            try? fm.removeItem(at: out)
            let outer = try Archive(url: out, accessMode: .create)
            try outer.addEntry(with: "README.txt", relativeTo: work, compressionMethod: .deflate)
            try outer.addEntry(with: "report.aura", relativeTo: work, compressionMethod: .none)
        }.value
        return Made(file: out, password: password)
    }

    enum ReportError: LocalizedError {
        case noStore, crypto
        var errorDescription: String? {
            switch self {
            case .noStore: "The local store could not be opened."
            case .crypto: "The report could not be sealed."
            }
        }
    }

    static let readme = """
    Rhino sleep report

    report.aura is your strap's data for the days you chose, sealed with a password. It opens only with that
    password, which Rhino showed you once. Send this zip to the developer, and the password in a separate
    message. Nothing else on your phone is in it: no chats, journal, photos or workouts. It also holds iOS's own
    reports of how Aura ran on your phone (speed, freezes, battery), to make it faster and cooler.
    """

    static func makePassword() -> String {
        let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
        var rng = SystemRandomNumberGenerator()
        let chars = (0..<20).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &rng)] }
        return stride(from: 0, to: 20, by: 5).map { String(chars[$0..<$0 + 5]) }.joined(separator: "-")
    }

    static func key(_ password: String, salt: Data, iterations: UInt32) throws -> SymmetricKey {
        var derived = [UInt8](repeating: 0, count: 32)
        let pw = Array(password.utf8)
        let status = salt.withUnsafeBytes { s in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, pw.count,
                                 s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations, &derived, derived.count)
        }
        guard status == kCCSuccess else { throw ReportError.crypto }
        return SymmetricKey(data: derived)
    }

    static func seal(_ src: URL, to dst: URL, password: String) throws {
        var salt = Data(count: 16)
        guard salt.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }) == errSecSuccess
        else { throw ReportError.crypto }
        let key = try key(password, salt: salt, iterations: iterations)
        FileManager.default.createFile(atPath: dst.path, contents: nil)
        let input = try FileHandle(forReadingFrom: src), output = try FileHandle(forWritingTo: dst)
        defer { try? input.close(); try? output.close() }
        func be(_ v: UInt32) -> Data { withUnsafeBytes(of: v.bigEndian) { Data($0) } }
        try output.write(contentsOf: magic + salt + be(iterations) + be(UInt32(chunkSize)))
        let total = (try FileManager.default.attributesOfItem(atPath: src.path)[.size] as? NSNumber)?.intValue ?? 0
        var index: UInt64 = 0, done = 0
        repeat {
            let chunk = try input.read(upToCount: chunkSize) ?? Data()
            done += chunk.count
            let last = done >= total
            let aad = withUnsafeBytes(of: index.bigEndian) { Data($0) } + Data([last ? 1 : 0])
            guard let box = try AES.GCM.seal(chunk, using: key, authenticating: aad).combined else { throw ReportError.crypto }
            try output.write(contentsOf: be(UInt32(box.count)) + box)
            index += 1
            if last { break }
        } while true
    }
}

struct NoopDeveloperReportSheet: View {
    let repo: Repository
    let live: LiveState
    let close: () -> Void
    @State private var days: Int? = 14
    @State private var working = false
    @State private var made: DeveloperReport.Made?
    @State private var failure: String?
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let made { result(made) } else { setup }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.bottom, NoopSpace.xxl)
        }
        .noopSheetHeader(top: 18) { NoopSheetHeader(title: "Sleep report", close: close) }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Helps make sleep detection better, and Aura faster and cooler. It holds your strap's data for the days you choose, the nights Aura read, your answers to \u{201C}which is closer?\u{201D} and \u{201C}how did you sleep?\u{201D}, and iOS's reports of how Aura ran. No chats, journal, photos or workouts.")
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
            NoopSectionLabel("How many days").padding(.horizontal, 2)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                ForEach(DeveloperReport.ranges, id: \.label) { range in
                    NoopChip(title: range.label, isOn: days == range.days) { days = range.days }
                }
            }
            Text("Two weeks is the most useful. More days make a larger file.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
            if let failure {
                Text(failure.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.warm)
            }
            NoopActionButton(title: working ? "Making the report…" : "Make the report", systemImage: "lock.fill",
                             variant: .primary, enabled: !working) { make() }
        }
    }

    private func result(_ made: DeveloperReport.Made) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your password").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                .noopCapsTracking(0.9).textCase(.uppercase).foregroundStyle(NoopHTMLColor.faint)
            Text(made.password.noopLocalized)
                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                .foregroundStyle(NoopHTMLColor.ink)
                .textSelection(.enabled)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            NoopActionButton(title: copied ? String(localized: "Copied") : String(localized: "Copy the password"), systemImage: copied ? "checkmark" : "doc.on.doc",
                             variant: .secondary, size: .medium) {
                UIPasteboard.general.string = made.password
                NoopHaptics.play(.tick)
                copied = true
            }
            VStack(alignment: .leading, spacing: 8) {
                step(1, "Share export.zip with the developer on Discord.")
                step(2, "Send the password in a separate message.")
                step(3, "Only that password opens the file. Aura shows it this once and does not keep it.")
            }
            NoopActionButton(title: "Share export.zip", systemImage: "square.and.arrow.up", variant: .primary) {
                FileExport.exportFile(at: made.file, suggestedName: "export.zip")
            }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.night)
            Text(text.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func make() {
        working = true
        failure = nil
        Task {
            defer { working = false }
            do { made = try await DeveloperReport.make(days: days, repo: repo, live: live) } catch {
                failure = String(localized: "The report was not made: \(error.localizedDescription)")
            }
        }
    }
}
