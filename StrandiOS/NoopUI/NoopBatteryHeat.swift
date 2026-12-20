#if os(iOS)
import SwiftUI
import UIKit

struct NoopBatteryHeatScreen: View {
    var navigation: NoopNavigation
    @AppStorage(PhoneActivity.easeOffKey) private var easeOff = true
    @State private var thermal = ProcessInfo.processInfo.thermalState
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var report = NoopIOSDayReport.latest()
    @State private var work = NoopWorkToday.load()

    var body: some View {
        NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: NoopSpace.cardGap) {
                NoopBackHeader(label: "Settings") { navigation.back(or: .settings) }
                    .padding(.horizontal, -2)
                rightNow
                NoopLabeledSection(title: "Aura's last day, measured by iOS") { iosDay }
                NoopLabeledSection(title: "Aura's work today, estimated") { workToday }
                NoopLabeledSection(title: "When the phone is warm") { warmCard }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
            thermal = ProcessInfo.processInfo.thermalState
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task {
            report = NoopIOSDayReport.latest()
            work = NoopWorkToday.load()
        }
    }

    private var rightNow: some View {
        HStack(spacing: NoopSpace.xs) {
            statTile(symbol: "thermometer.medium", tint: thermalTint, value: thermalWord, label: "Phone")
            statTile(symbol: lowPower ? "battery.25percent" : "bolt.fill",
                     tint: lowPower ? NoopHTMLColor.warm : NoopHTMLColor.copy,
                     value: lowPower ? "On" : "Off", label: "Low Power")
            statTile(symbol: batterySymbol, tint: NoopHTMLColor.green, value: batteryText, label: "Battery")
        }
        .padding(.top, NoopSpace.xs)
    }

    private func statTile(symbol: String, tint: Color, value: String, label: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(tint)
                .frame(height: 26)
            Text(value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(label.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, NoopSpace.cardPadding)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var thermalWord: String {
        switch thermal {
        case .nominal: "Cool"
        case .fair: "Warm"
        case .serious: "Hot"
        case .critical: "Very hot"
        @unknown default: "—"
        }
    }

    private var thermalTint: Color {
        switch thermal {
        case .nominal: NoopHTMLColor.blueLight
        case .fair: NoopHTMLColor.warm
        case .serious, .critical: NoopHTMLColor.red
        @unknown default: NoopHTMLColor.copy
        }
    }

    private var batteryLevel: Float { UIDevice.current.batteryLevel }
    private var batteryText: String { batteryLevel < 0 ? "—" : "\(Int((batteryLevel * 100).rounded()))%" }
    private var batterySymbol: String {
        UIDevice.current.batteryState == .charging ? "battery.100percent.bolt" : "battery.75percent"
    }

    @ViewBuilder private var iosDay: some View {
        if let report {
            VStack(alignment: .leading, spacing: 0) {
                row("On screen", NoopIOSDayReport.duration(report.foreground), symbol: "iphone")
                divider
                row("In the background", report.background >= 86_000 ? "All day" : NoopIOSDayReport.duration(report.background),
                    symbol: "moon.zzz")
                divider
                row("Processor time", NoopIOSDayReport.duration(report.cpu), symbol: "cpu")
                divider
                row("Graphics time", NoopIOSDayReport.duration(report.gpu), symbol: "sparkles.rectangle.stack")
                divider
                row("Data used", NoopIOSDayReport.megabytes(report.dataKB), symbol: "arrow.up.arrow.down")
            }
            .padding(.horizontal, NoopSpace.cardPadding)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            note(String(localized: "iOS's report for \(report.day.formatted(.dateTime.weekday(.wide).day().month())). In the background is mostly the strap link staying open. iOS shows Aura's share of the battery in Settings › Battery."))
        } else {
            emptyCard("iOS sends its first report about a day after Aura is installed or updated. It will show here.")
        }
    }

    @ViewBuilder private var workToday: some View {
        let jobs = work.jobs
        let total = max(jobs.map(\.cpu).reduce(0, +), 0.001)
        if jobs.allSatisfy({ $0.cpu == 0 && $0.count == 0 }) {
            emptyCard("Nothing yet today. Aura times its own work as it happens.")
        } else {
            VStack(alignment: .leading, spacing: NoopSpace.rowGap) {
                ForEach(jobs) { job in jobRow(job, share: job.cpu / total) }
            }
            .padding(NoopSpace.cardPadding)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            note("Timed by Aura from the processor time each job used, so it is an estimate: iOS doesn't share how much battery each part of an app uses, and the Bluetooth radio isn't counted.")
        }
    }

    private func jobRow(_ job: NoopWorkToday.Job, share: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: job.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(job.tint)
                    .frame(width: 20)
                Text(job.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Text(job.detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule().fill(job.tint.opacity(0.85)).frame(width: max(job.cpu > 0 ? 4 : 0, g.size.width * share))
                }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .combine)
    }

    private var warmCard: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {

            HStack(spacing: 13) {
                NoopSettingsTile(symbol: "thermometer.sun.fill", tint: NoopHTMLColor.warm)
                HStack(spacing: 2) {
                    NoopRowTitle(text: "Ease off when warm")
                    NoopRowInfo(title: "Ease off when warm",
                                text: "When the phone is hot or in Low Power Mode, syncing spaces out and scoring waits until it cools. Nothing is skipped, only delayed.")
                }
                Spacer(minLength: 8)
                NoopSwitch(isOn: easeOff, label: "Ease off when warm") { easeOff.toggle() }
            }
            if easeOff, PhoneActivity.hot {
                Label("Easing off now", systemImage: "leaf.fill")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.green)
            }
        }
        .padding(NoopSpace.cardPadding)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    private var divider: some View { Divider().overlay(NoopHTMLColor.border) }

    private func row(_ title: String, _ value: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(NoopHTMLColor.copy).frame(width: 20)
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.ink)
            Spacer()
            Text(value.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(NoopHTMLColor.inkSoft).monospacedDigit()
        }
        .frame(minHeight: 46)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2)
    }

    private func emptyCard(_ text: String) -> some View {
        Text(text.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(NoopSpace.cardPadding)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }
}

struct NoopWorkToday {
    struct Job: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let tint: Color
        let cpu: Double
        let count: Int
        let detail: String
    }

    let jobs: [Job]

    @MainActor static func load() -> NoopWorkToday {
        let ledger = PhoneActivity.todayLedger
        func cpu(_ key: String) -> Double { ledger[key] as? Double ?? 0 }
        func count(_ key: String) -> Int { ledger[key] as? Int ?? 0 }
        func seconds(_ s: Double) -> String { s < 60 ? String(localized: "\(Int(s.rounded())) s") : String(localized: "\(Int((s / 60).rounded())) min") }
        func times(_ n: Int, _ kind: String) -> String {
            switch kind {
            case "run": n == 1 ? String(localized: "1 run") : String(localized: "\(n) runs")
            case "update": n == 1 ? String(localized: "1 update") : String(localized: "\(n) updates")
            case "question": n == 1 ? String(localized: "1 question") : String(localized: "\(n) questions")
            default: n == 1 ? String(localized: "1 sync") : String(localized: "\(n) syncs")
            }
        }
        let rescores = count("rescores"), syncs = count("syncs")
        return NoopWorkToday(jobs: [
            Job(id: "scoring", title: "Sleep and scores", symbol: "moon.stars.fill", tint: NoopHTMLColor.night,
                cpu: cpu("cpu"), count: rescores, detail: "\(seconds(cpu("cpu"))) · \(times(rescores, "run"))"),
            Job(id: "widgets", title: "Widgets", symbol: "square.grid.2x2.fill", tint: NoopHTMLColor.blue,
                cpu: cpu("widgets.cpu"), count: count("widgets.count"),
                detail: "\(seconds(cpu("widgets.cpu"))) · \(times(count("widgets.count"), "update"))"),
            Job(id: "svea", title: "Svea and AI", symbol: "sparkles", tint: Color(hex: 0xBF5AF2),
                cpu: cpu("svea.cpu"), count: count("svea.count"),
                detail: "\(seconds(cpu("svea.cpu"))) · \(times(count("svea.count"), "question"))"),
            Job(id: "sync", title: "Strap syncs", symbol: "dot.radiowaves.left.and.right", tint: NoopHTMLColor.green,
                cpu: 0, count: syncs, detail: String(localized: "\(times(syncs, "sync")) · radio not counted")),
        ])
    }
}

struct NoopIOSDayReport {
    let day: Date
    let foreground: Double
    let background: Double
    let cpu: Double
    let gpu: Double
    let dataKB: Double

    static func latest() -> NoopIOSDayReport? {
        guard let folder = NoopMetricReports.folder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return nil }

        let json = files.filter { $0.lastPathComponent.hasPrefix("metrics-") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .lazy
            .compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
            .first { $0["applicationTimeMetrics"] != nil }
        guard let json else { return nil }
        func section(_ key: String) -> [String: Any] { json[key] as? [String: Any] ?? [:] }
        let time = section("applicationTimeMetrics")
        let net = section("networkTransferMetrics")
        let begin = (json["timeStampBegin"] as? String).flatMap(parseDate) ?? Date().addingTimeInterval(-86_400)
        return NoopIOSDayReport(
            day: begin,
            foreground: number(time["cumulativeForegroundTime"]),
            background: number(time["cumulativeBackgroundTime"]),
            cpu: number(section("cpuMetrics")["cumulativeCPUTime"]),
            gpu: number(section("gpuMetrics")["cumulativeGPUTime"]),
            dataKB: ["cumulativeWifiDownload", "cumulativeWifiUpload", "cumulativeCellularDownload", "cumulativeCellularUpload"]
                .map { number(net[$0]) }.reduce(0, +))
    }

    private static func number(_ value: Any?) -> Double {
        guard let text = value as? String else { return 0 }
        return Double(text.split(separator: " ").first.map { $0.replacingOccurrences(of: ",", with: "") } ?? "") ?? 0
    }

    private static func parseDate(_ text: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.date(from: text)
    }

    static func duration(_ seconds: Double) -> String {
        if seconds < 60 { return "\(Int(seconds.rounded())) s" }
        let minutes = Int((seconds / 60).rounded())
        return minutes < 60 ? String(localized: "\(minutes) min") : String(localized: "\(minutes / 60) h \(minutes % 60) min")
    }

    static func megabytes(_ kb: Double) -> String {
        kb < 1024 ? String(localized: "\(Int(kb.rounded())) kB") : String(format: "%.0f MB".noopLocalized, locale: AppLanguage.activeLocale, kb / 1024)
    }
}
#endif
