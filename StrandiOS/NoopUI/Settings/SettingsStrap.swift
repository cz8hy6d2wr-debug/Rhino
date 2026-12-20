import Foundation
import SwiftUI
import UIKit
import UserNotifications
import PhotosUI
import AVFoundation
import StrandAnalytics
import StrandDesign
import WhoopStore

extension NoopAct5Screens {
    @ViewBuilder
    var strapScreen: some View {
        liveStrapScreen
    }

    var liveStrapScreen: some View {
        let connected = live.connected
        let status = StrapStatus(live)
        return NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: 12) {
                act5BackHeader("Settings") { navigation.back(or: .settings) }
                pageCopy(liveStrapDetail ?? "No strap paired")

                NoopHTMLCard(radius: NoopRadius.card, padding: NoopSpace.cardPadding) {
                    VStack(spacing: 16) {
                        HStack(spacing: 18) {
                            NoopStrapBatteryRing(percent: battery, connected: connected,
                                                 daysLeft: live.batteryEstimate.map { BatteryEstimator.label(hours: $0.remainingHours) })
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(strapDotColor(status))
                                        .frame(width: 8, height: 8)
                                        .shadow(color: status == .ready || status == .syncing ? Self.green.opacity(0.7) : .clear, radius: 5)
                                    Text(status == .offline && liveDevices.isEmpty ? String(localized: "No strap paired") : status.title)
                                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                        .contentTransition(.opacity)
                                }
                                strapFact("Secure link", connected && live.encryptedBond ? "Encrypted" : "\u{2014}")

                                TimelineView(.everyMinute) { context in
                                    strapFact("On wrist", connected ? onWristValue(at: context.date) : "\u{2014}")
                                }

                                strapFact("Firmware", connected ? (live.strapFirmware ?? "Checking") : "\u{2014}")
                            }
                        }
                        if case .needsYou(let problem) = status {
                            Text(problem.detail)
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(NoopHTMLColor.warm)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .transition(.opacity)
                        }
                        NoopStrapSyncButton(connected: connected,
                                            paired: connected || !liveDevices.isEmpty,
                                            sync: { model.ble.syncNow() },
                                            reconnect: { model.ble.connectFromSystem() },
                                            pair: { navigation.push(.pair) })
                    }

                    .noopAnimation(NoopMotion.swap, value: status)
                }

                .task(id: live.worn) {
                    while !Task.isCancelled {
                        wear = await model.repo.wearStreak()
                        guard (try? await Task.sleep(for: .seconds(300))) != nil else { return }
                    }
                }

                if showsWhoopAppWarning(connected: connected, status: status) {
                    Label("Keep the WHOOP app away from this strap. Its firmware updates can lock the strap's stored history, and Aura can't unlock it.".noopLocalized,
                          systemImage: "exclamationmark.shield")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, NoopSpace.cardPadding)
                }

                NoopActionButton(title: pinged ? String(localized: "Buzzing now, follow the sound") : String(localized: "Buzz the strap to find it"),
                                 systemImage: pinged ? "wave.3.right" : "bell",
                                 variant: .secondary, size: .medium, enabled: connected) {
                    NoopHaptics.play(.tick)
                    model.ble.buzzStrapOnce()
                    pinged = true
                    pingCount += 1
                }
                .noopAnimation(NoopMotion.swap, value: pinged)

                .task(id: pingCount) {
                    guard pingCount > 0, (try? await Task.sleep(for: .seconds(3))) != nil else { return }
                    pinged = false
                }

                if connected {
                    NoopActionButton(title: "Disconnect this strap", systemImage: "xmark.circle",
                                     variant: .secondary, size: .medium) {
                        model.ble.disconnect()
                    }
                }
            }
        }
    }

    func showsWhoopAppWarning(connected: Bool, status: StrapStatus) -> Bool {
        #if DEBUG
        if CommandLine.arguments.contains("--noop-strap-warning") { return true }
        #endif
        return connected && status != .needsYou(.historyHeld)
    }

    func strapDotColor(_ status: StrapStatus) -> Color {
        switch status {
        case .ready, .syncing, .liveHeartRateOnly: Self.green
        case .needsYou: NoopHTMLColor.warm
        case .offline, .connecting: NoopHTMLColor.faint
        }
    }

    func onWristValue(at date: Date) -> String {
        guard live.worn else { return "No" }
        let now = Int(date.timeIntervalSince1970)
        switch wear {
        case .wornSince(let ts)?: return WearStreak.label(seconds: now - ts)
        case .noTakeOffSince(let ts)?: return "\(max(1, (now - ts) / 86_400))d+"
        case .offNow?, nil: return "Yes"
        }
    }

    func strapFact(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
            Spacer()
            Text(value.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.inkSoft).multilineTextAlignment(.trailing)
                .lineLimit(1).minimumScaleFactor(0.8).contentTransition(.opacity)
        }
    }
}

struct NoopStrapBatteryRing: View {
    let percent: Int?
    var connected = true
    var daysLeft: String? = "~6.2 days"

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.08), lineWidth: 9)
            Circle()
                .trim(from: 0, to: Double(percent ?? 0) / 100)
                .stroke(NoopHTMLColor.blue, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .noopAnimation(NoopMotion.drift, value: percent)
            VStack(spacing: 1) {
                if let percent {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(percent)").font(NoopHTMLFont.outfit(38, weight: .ultraLight)).tracking(-1.5).foregroundStyle(NoopHTMLColor.blue)
                            .monospacedDigit().contentTransition(.numericText(value: Double(percent)))
                        Text("%").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                    }
                } else {

                    Text(connected ? "Checking" : "\u{2014}")
                        .font(connected ? NoopHTMLFont.sans(NoopType.footnote, weight: .medium) : NoopHTMLFont.outfit(38, weight: .ultraLight))
                        .foregroundStyle(NoopHTMLColor.faint)
                }
                if percent != nil, let daysLeft {
                    Text(daysLeft.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                }
            }
            .noopAnimation(NoopMotion.swap, value: percent)
        }
        .frame(width: 118, height: 118)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(percent.map { String(localized: "Battery \($0) percent") + (daysLeft.map { String(localized: ", \($0) left") } ?? "") }
                            ?? (connected ? String(localized: "Checking the battery") : String(localized: "Battery not known")))
    }
}

struct NoopStrapSyncButton: View {
    let connected: Bool
    var paired: Bool = true
    let sync: () -> Void
    let reconnect: () -> Void
    var pair: () -> Void = {}

    @EnvironmentObject private var live: LiveState
    @State private var requestedAt: Date?
    @State private var sawSyncing = false
    @State private var outcome: Outcome?

    enum Outcome: Equatable { case synced, upToDate, failed(String) }
    private enum Phase { case idle, starting, syncing, done(Outcome) }

    private static let green = Color(hex: 0x8FE3B4)

    private var phase: Phase {
        if live.backfilling { return .syncing }
        if requestedAt != nil { return .starting }
        if let outcome { return .done(outcome) }
        return .idle
    }

    var body: some View {
        VStack(spacing: 8) {
            Button {
                guard paired else { pair(); return }
                guard connected else { reconnect(); return }
                guard !live.backfilling, requestedAt == nil else { return }
                outcome = nil
                sawSyncing = false
                requestedAt = Date()
                sync()
            } label: {
                HStack(spacing: 9) {
                    icon
                    Text(title.noopLocalized).contentTransition(.opacity)
                }
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity)
                .frame(minHeight: NoopControlSize.large.height)
                .background(fill, in: Capsule())
                .overlay(Capsule().stroke(stroke, lineWidth: 0.5))
            }
            .buttonStyle(NoopHTMLPressStyle())
            .noopAnimation(NoopMotion.swap, value: title)

            TimelineView(.periodic(from: .now, by: 30)) { _ in
                Text(caption.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(captionColor)
                    .frame(maxWidth: .infinity)
            }
        }
        .onChange(of: live.backfilling) { _, now in
            if now {
                sawSyncing = true
                requestedAt = nil
            } else if sawSyncing {
                sawSyncing = false
                finish(live.lastSyncError.map(Outcome.failed) ?? .synced)
            }
        }
        .task(id: requestedAt) {

            guard requestedAt != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            guard requestedAt != nil, !live.backfilling else { return }
            requestedAt = nil
            finish(.upToDate)
        }
        .task(id: outcome) {
            guard outcome != nil else { return }
            try? await Task.sleep(for: .seconds(8))
            outcome = nil
        }
    }

    private func finish(_ o: Outcome) {
        outcome = o
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred({
            if case .failed = o { return .error } else { return .success }
        }())
        #endif
    }

    private var title: String {
        guard paired else { return "Pair a strap" }
        guard connected else { return "Reconnect" }
        switch phase {
        case .idle: return "Sync now"
        case .starting: return "Starting sync…"
        case .syncing: return "Syncing…"
        case .done(.synced): return "Synced"
        case .done(.upToDate): return "Already up to date"
        case .done(.failed): return "Sync didn't finish"
        }
    }

    @ViewBuilder private var icon: some View {
        switch connected ? phase : .idle {
        case .starting, .syncing:
            ProgressView().controlSize(.small).tint(NoopHTMLColor.blueLight)
        case .done(.failed):
            Image(systemName: "exclamationmark.triangle.fill")
        case .done:
            Image(systemName: "checkmark")
        case .idle:
            Image(systemName: paired ? "arrow.triangle.2.circlepath" : "plus")
        }
    }

    private var tone: Int {
        guard connected else { return 0 }
        switch phase {
        case .idle: return 0
        case .starting, .syncing: return 1
        case .done(.failed): return 3
        case .done: return 2
        }
    }

    private var ink: Color {
        [NoopHTMLColor.blueInk, NoopHTMLColor.blueLight, Self.green, Color(hex: 0xFF9A8A)][tone]
    }
    private var fill: Color {
        [NoopHTMLColor.blue, NoopHTMLColor.blue.opacity(0.16), Self.green.opacity(0.12), Color(hex: 0xFF6B57).opacity(0.12)][tone]
    }
    private var stroke: Color {
        [.clear, NoopHTMLColor.blue.opacity(0.4), Self.green.opacity(0.36), Color(hex: 0xFF6B57).opacity(0.4)][tone]
    }

    private var caption: String {
        if case .done(.failed(let why)) = phase, connected { return why }
        if live.backfilling {
            if StrapStatus(live) == .needsYou(.historyHeld) { return "Asking the strap for its history" }
            return "Pulling stored history from the strap. Keep it close."
        }
        guard paired else { return "Hold the strap close and keep it charged" }
        guard let ts = live.lastSyncedAt else { return connected ? "Not synced yet" : "Strap not connected" }
        let when = Date(timeIntervalSince1970: ts)
        if Date().timeIntervalSince(when) < 60 { return "Last synced just now" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return "Last synced \(f.localizedString(for: when, relativeTo: Date()))"
    }

    private var captionColor: Color {
        if case .done(.failed) = phase, connected { return Color(hex: 0xFF9A8A) }
        return NoopHTMLColor.faint
    }
}
