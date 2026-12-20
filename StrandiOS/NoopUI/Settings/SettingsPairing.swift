import Foundation
import SwiftUI
import UIKit
import UserNotifications
import PhotosUI
import AVFoundation
import StrandAnalytics
import StrandDesign
import WhoopStore

struct NoopA5PairPulse: View {
    let paired: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animationStart = Date()

    var body: some View {
        NoopAnimatedTimeline(minimumInterval: reduceMotion ? 1 : 1.0 / 30.0, paused: reduceMotion || paired) { timeline in
            ZStack {
                if !paired {
                    pulseRing(at: timeline.date.timeIntervalSinceReferenceDate, delay: 0)
                    pulseRing(at: timeline.date.timeIntervalSinceReferenceDate, delay: 1.2)
                }
                Circle()
                    .fill(paired ? NoopHTMLColor.blue.opacity(0.18) : Color.white.opacity(0.06))
                    .frame(width: 92, height: 92)
                    .overlay(Circle().stroke(paired ? NoopHTMLColor.blue.opacity(0.5) : Color.white.opacity(0.12), lineWidth: 0.5))
                NoopCanonicalGlyph(name: .watch, size: 38, color: paired ? NoopHTMLColor.blue : NoopHTMLColor.copy)
            }
        }
        .frame(width: 150, height: 150)
    }

    private func pulseRing(at time: TimeInterval, delay: TimeInterval) -> some View {
        let duration = 2.4
        let elapsed = time - animationStart.timeIntervalSinceReferenceDate
        let delayed = elapsed - delay
        let phase = delayed < 0 ? 0 : delayed.truncatingRemainder(dividingBy: duration) / duration
        let travel = min(1, phase / 0.7)
        let eased = cssEaseOut(travel)
        let waiting = delayed < 0
        let scale = CGFloat(reduceMotion ? 1 : waiting ? 1 : 0.7 + 0.8 * eased)
        let opacity = reduceMotion ? 0.28 : waiting ? 1 : phase < 0.7 ? 0.55 * (1 - eased) : 0

        return Circle()
            .stroke(NoopHTMLColor.blue.opacity(0.45), lineWidth: 1)
            .frame(width: 150, height: 150)
            .scaleEffect(scale)
            .opacity(opacity)
    }

    private func cssEaseOut(_ x: Double) -> Double {
        var lower = 0.0
        var upper = 1.0
        for _ in 0..<14 {
            let t = (lower + upper) / 2
            let oneMinusT = 1 - t
            let curveX = 3 * oneMinusT * t * t * 0.58 + t * t * t
            if curveX < x { lower = t } else { upper = t }
        }
        let t = (lower + upper) / 2
        return 3 * (1 - t) * t * t + t * t * t
    }
}

struct NoopA5CompactStepStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .foregroundStyle(Color(hex: 0xC6CEC9))
            .background(Color.white.opacity(configuration.isPressed ? 0.12 : 0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.11), lineWidth: 0.5))
    }
}

struct NoopLivePairScreen: View {
    var navigation: NoopNavigation
    @Environment(AppModel.self) private var model
    @EnvironmentObject private var glance: NoopLiveGlance
    @State private var family: WhoopModel = .whoop5mg
    @State private var picked: (uuid: String, name: String, rssi: Int)?
    @State private var registered = false
    @State private var found: [(uuid: String, name: String, rssi: Int)] = []

    @State private var radioBlocked: String?

    var body: some View {
        NoopScreen(bottomInset: 40, topInset: 56) {
            VStack(spacing: 22) {
                HStack {
                    NoopBackButton { leave() }
                    Spacer()
                    Text(registered ? "PAIRED" : radioBlocked != nil ? "BLUETOOTH" : "LOOKING")
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(1.5)
                        .foregroundStyle(Color(hex: 0x7F8A85))
                    Spacer()
                    Color.clear.frame(width: NoopCloseButton.side, height: NoopCloseButton.side)
                }

                HStack(spacing: 6) {
                    ForEach(WhoopModel.allCases) { option in
                        Button {
                            guard option != family else { return }
                            family = option
                            picked = nil
                            model.presentWhoopScan(model: option)
                        } label: {
                            Text(option.displayName.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                .foregroundStyle(option == family ? NoopHTMLColor.blueInk : NoopHTMLColor.inkSoft)
                                .frame(maxWidth: .infinity).frame(minHeight: 40)
                                .background(option == family ? NoopHTMLColor.blue : Color.white.opacity(0.05),
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        .disabled(registered)
                    }
                }

                NoopA5PairPulse(paired: registered)
                    .onChange(of: registered) { _, paired in if paired { NoopHaptics.play(.paired) } }

                VStack(spacing: 9) {
                    Text(registered ? "That is everything." : radioBlocked != nil ? "Bluetooth is not available." : "Hold the button until it blinks.")
                        .font(NoopHTMLFont.outfit(NoopType.title2, weight: .light)).tracking(-0.8).multilineTextAlignment(.center)
                    Text(registered
                         ? String(localized: "Aura is connecting and will import what the strap has buffered. It watches for a week before it tells you anything.")
                         : radioBlocked ?? (found.isEmpty
                            ? String(localized: "Looking for a \(family.displayName.noopLocalized) nearby. Nothing is connected until you tap Connect, and pairing does not send anything anywhere.")
                            : String(localized: "Aura found \(found.count) straps nearby. Nothing is connected until you tap Connect, and pairing does not send anything anywhere.")))
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                        .multilineTextAlignment(.center).lineSpacing(4).frame(maxWidth: 300)
                }

                VStack(spacing: 8) {
                    ForEach(found, id: \.uuid) { strap in
                        let selected = picked?.uuid == strap.uuid
                        Button { picked = strap } label: {
                            HStack(spacing: 13) {
                                NoopCanonicalGlyph(name: .watch, size: 20, color: NoopHTMLColor.blue)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text((strap.name.isEmpty ? family.displayName : strap.name).noopLocalized)
                                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                    Text(Self.signal(strap.rssi))
                                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(Color(hex: 0x7F8A85))
                                }
                                Spacer()
                                NoopPill(text: registered && selected ? "Connected" : selected ? "Chosen" : "Found",
                                         color: selected ? NoopHTMLColor.blueLight : NoopHTMLColor.copy)
                            }
                            .padding(.horizontal, NoopSpace.cardPadding).padding(.vertical, 15)
                            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
                                .stroke(selected ? NoopHTMLColor.blue.opacity(0.5) : NoopHTMLColor.border, lineWidth: 0.5))
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        .disabled(registered)
                    }
                }

                VStack(spacing: 8) {
                    Button { registered ? leave() : connect() } label: {
                        Text(registered ? "Back to your straps" : "Connect")
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                            .foregroundStyle(canConnect || registered ? NoopHTMLColor.blueInk : NoopHTMLColor.muted)
                            .frame(maxWidth: .infinity).frame(minHeight: 58)
                            .background(canConnect || registered ? NoopHTMLColor.blue : Color.white.opacity(0.07),
                                        in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .disabled(!canConnect && !registered)
                    Text(registered
                         ? "You can wear it loosely. Aura would rather have an imperfect night than none."
                         : radioBlocked != nil
                            ? "Aura starts looking again as soon as Bluetooth is back."
                            : "If nothing appears, the strap is asleep — put it on the charger for a moment.")
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                        .multilineTextAlignment(.center).lineSpacing(3)
                }
            }
        }
        .onAppear { model.presentWhoopScan(model: family) }
        .onDisappear { if !registered { model.stopWhoopScan() } }

        .onReceive(model.ble.$discoveredWhoops) { found = $0.sorted { $0.rssi > $1.rssi } }
        .onReceive(model.ble.$radioStateErrorShown) { blocked in
            let was = radioBlocked != nil
            radioBlocked = blocked ? (model.ble.state.lastSyncError ?? "Turn Bluetooth on to look for your strap.") : nil

            if was && !blocked && !registered { model.presentWhoopScan(model: family) }
        }
    }

    private var canConnect: Bool { picked != nil }

    private static func signal(_ rssi: Int) -> String {
        rssi >= -60 ? "signal strong" : rssi >= -75 ? "signal fair" : "signal weak — bring it closer"
    }

    private func connect() {
        guard let picked else { return }
        model.stopWhoopScan()
        let modelLabel = family == .whoop4 ? "4.0" : "5.0 MG"
        let now = Int(Date().timeIntervalSince1970)
        model.registerDevice(PairedDevice(
            id: "whoop-\(picked.uuid)", brand: "WHOOP", model: modelLabel,
            nickname: picked.name.isEmpty ? nil : picked.name,
            peripheralId: picked.uuid, sourceKind: .liveBLE,
            capabilities: WhoopLiveCapabilities.metrics(forModel: modelLabel),
            status: .paired, addedAt: now, lastSeenAt: now), makeActive: true)
        registered = true
    }

    private func leave() {
        if !registered { model.stopWhoopScan() }
        navigation.back(or: .devices)
    }
}
