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
    var devicesScreen: some View {
        liveDevicesScreen
    }

    var liveDevices: [PairedDevice] { NoopStraps.paired(model.deviceRegistry?.devices ?? []) }

    var liveDevicesScreen: some View {
        let registry = model.deviceRegistry
        let relative = RelativeDateTimeFormatter()
        return NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: 13) {
                act5BackHeader("Your strap") { navigation.back(or: .strap) }
                pageCopy("Aura can hold several bands and remembers each one's nights. Only one is connected at a time.")
                    .padding(.bottom, 5)

                VStack(spacing: 10) {
                    ForEach(liveDevices, id: \.id) { device in
                        let isActive = device.id == registry?.activeDeviceId
                        let connectedHere = isActive && live.connected
                        let meta = connectedHere
                            ? [battery.map { "\($0)%" }, live.encryptedBond ? String(localized: "encrypted") : nil].compactMap { $0 }.joined(separator: " \u{00B7} ")
                            : String(localized: "last seen \(relative.localizedString(for: Date(timeIntervalSince1970: TimeInterval(device.lastSeenAt)), relativeTo: Date()))")
                        liveDeviceCard(device, meta: meta, active: connectedHere, isActive: isActive)
                    }
                }

                if let deviceNotice {
                    Text(deviceNotice.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(Color(hex: 0x8FE3B4))
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Self.green.opacity(0.09), in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous).stroke(Self.green.opacity(0.25), lineWidth: 0.5))
                }

                Button { navigation.push(.pair) } label: {
                    Label("Pair a new strap", systemImage: "plus")
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.blueInk)
                        .frame(maxWidth: .infinity).frame(minHeight: 54)
                        .background(NoopHTMLColor.blue, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(color: NoopHTMLColor.blue.opacity(0.26), radius: 12, y: 8)
                }
                .buttonStyle(NoopHTMLPressStyle())

                Button { model.ble.scanForWhoops() } label: {
                    Label("Re-scan for straps", systemImage: "arrow.triangle.2.circlepath")
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.inkSoft)
                        .frame(maxWidth: .infinity).frame(minHeight: 50)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous).stroke(Color.white.opacity(0.11), lineWidth: 0.5))
                }
                .buttonStyle(NoopHTMLPressStyle())

                Text("Forgetting a strap removes the pairing, not the nights. Its history stays in your record and stays in your export.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint).lineSpacing(4).padding(.horizontal, 2)
            }
        }
    }

    func liveDeviceCard(_ device: PairedDevice, meta: String, active: Bool, isActive: Bool) -> some View {
        let isWhoop4 = device.model.contains("4.0")
        return NoopHTMLCard(radius: 22, padding: 16, tint: active ? NoopHTMLColor.blue : nil) {
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 12) {
                    NoopCanonicalGlyph(name: .watch, size: 22, color: active ? NoopHTMLColor.blue : Color(hex: 0x7F8A85))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(device.displayName.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        if !meta.isEmpty {
                            Text(meta.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(Color(hex: 0x7F8A85))
                        }
                    }
                    Spacer()
                    NoopPill(text: active ? "Connected" : "Paired", color: active ? NoopHTMLColor.blueLight : NoopHTMLColor.copy)
                }
                HStack(spacing: 7) {
                    Button {
                        if active {
                            model.ble.disconnect()
                            deviceNotice = String(localized: "\(device.displayName.noopLocalized) is disconnected. Its pairing and history remain.")
                        } else {
                            model.deviceRegistry?.setActive(device.id)
                            model.ble.connectFromSystem()
                            deviceNotice = String(localized: "\(device.displayName.noopLocalized) is now the connected strap.")
                        }
                    } label: {
                        Text(active ? "Disconnect" : "Switch to this")
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(active ? NoopHTMLColor.inkSoft : NoopHTMLColor.blueLight)
                            .frame(maxWidth: .infinity).frame(minHeight: 44)
                            .background(active ? Color.white.opacity(0.05) : NoopHTMLColor.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(active ? Color.white.opacity(0.11) : NoopHTMLColor.blue.opacity(0.34), lineWidth: 0.5))
                    }
                    .buttonStyle(NoopHTMLPressStyle())

                    Button {

                        if isActive { model.ble.forgetDevice(device.peripheralId) }
                        model.deviceRegistry?.archive(device.id)
                        deviceNotice = "Pairing forgotten. Its history remains in your record and export."
                    } label: {
                        Text("Forget")
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(Color(hex: 0xF3A472))
                            .padding(.horizontal, 18).frame(minHeight: 44)
                            .background(NoopHTMLColor.amber.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(NoopHTMLColor.amber.opacity(0.26), lineWidth: 0.5))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                }
                if isWhoop4 && active {
                    HStack(spacing: 9) {
                        TextField("a name for this band", text: $renameDraft)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                            .padding(.horizontal, 13).frame(height: 40)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.1), lineWidth: 0.5))
                        Button("Rename") {
                            let value = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !value.isEmpty else { return }
                            model.ble.renameStrap(value)
                            model.deviceRegistry?.rename(device.id, to: value)
                            renameDraft = ""
                            deviceNotice = String(localized: "Renamed to \(value). The strap is rebooting to apply it.")
                        }
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.blueLight)
                        .padding(.horizontal, 15).frame(height: 40)
                        .background(NoopHTMLColor.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(NoopHTMLColor.blue.opacity(0.34), lineWidth: 0.5))
                    }
                    Text("A 4.0 can be renamed over Bluetooth — useful for a second-hand band still carrying its old owner's name. The strap reboots to apply it.")
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint).lineSpacing(3)
                }
            }
        }
    }

}
