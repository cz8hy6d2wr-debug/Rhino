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

    var profileSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                profileBody
            }
            .frame(width: max(0, UIScreen.main.bounds.width - 40), alignment: .topLeading)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 20).padding(.top, 8)
        }
        .noopSheetHeader {
            NoopSheetHeader(title: "Profile") { navigation.profileSheetPresented = false }
        }
        .background(NoopCanvasFill())
        .sheet(isPresented: $confirmingProfile) {
            NoopEnergyProfileConfirmation(profile: profile) {
                profileConfirmed = true
                confirmingProfile = false
                Task { await WidgetSnapshot.publish(from: model) }
            }
            .noopSheet()
        }
        .onChangeCompat(of: photoItem) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { profile.setAvatar(data) }
                photoItem = nil
            }
        }
    }

    @ViewBuilder
    var profileBody: some View {
        NoopHTMLCard(radius: 22, padding: 16) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 14) {
                    Group {
                        if let photo = profile.avatarImage {
                            photo.resizable().scaledToFill()
                        } else if let initials = NoopYouRecord.initials(profile.displayName) {
                            Text(initials.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title1, weight: .light)).foregroundStyle(Self.blushLight)
                        } else {
                            BrandMark(size: 30)
                        }
                    }
                    .frame(width: 68, height: 68)
                    .clipShape(Circle())
                    .background(Color(hex: 0x1B1D1C), in: Circle())
                    .overlay(Circle().stroke(Self.blush.opacity(0.4), lineWidth: 0.5))

                    VStack(spacing: 7) {
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            Text(profile.hasAvatar ? "Change photo" : "Choose photo")
                                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                .foregroundStyle(Self.blushLight)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 40)
                                .background(Self.blush.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Self.blush.opacity(0.3), lineWidth: 0.5))
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        if profile.hasAvatar {
                            Button("Remove photo") { profile.clearAvatar() }
                                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(Color(hex: 0x7F8A85)).frame(height: 32)
                        }
                    }
                }
                Divider().overlay(NoopHTMLColor.border)
                HStack(spacing: 12) {
                    Text("Name").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
                    TextField("What Today greets you by", text: Bindable(profile).name)
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.inkSoft)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                }
                .frame(minHeight: 36)
                Text("Optional, like the photo. Both stay on this phone and are never uploaded — Aura has no account to upload them to.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint).lineSpacing(3)
            }
            .padding(.vertical, 3.5)
        }

        dividedCard {
            VStack(spacing: 0) {
                liveDateOfBirthRow
                Divider().overlay(NoopHTMLColor.border)
                HStack(spacing: 13) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sex").font(NoopHTMLFont.sans(NoopType.footnote))
                        Text("used in the calorie and VO₂max models")
                            .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(Color(hex: 0x7F8A85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    liveSexControl
                }
                .frame(minHeight: 66)
                .padding(.vertical, 13)
            }
        }
    }

    func editProfile(_ change: () -> Void) {
        guard profileConfirmed else { confirmingProfile = true; return }
        change()
    }

    var liveDateOfBirthRow: some View {
        let calendar = Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.day, .month, .year], from: profile.dateOfBirth)
        let day = parts.day ?? 1, month = parts.month ?? 1, year = parts.year ?? 1990
        let monthLabel = DateFormatter().monthSymbols[max(0, min(11, month - 1))]
        func set(_ d: Int, _ m: Int, _ y: Int) {
            editProfile {
                var c = DateComponents(); c.year = y; c.month = m
                let days = calendar.range(of: .day, in: .month, for: calendar.date(from: c) ?? Date())?.count ?? 28
                c.day = min(d, days)
                if let date = calendar.date(from: c) { profile.dateOfBirth = date }
            }
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Date of birth").font(NoopHTMLFont.sans(NoopType.footnote))
                Spacer()
                Text(profileConfirmed ? String(localized: "\(day) \(monthLabel) \(String(year)) \u{00B7} \(profile.age) years") : "\u{2014}")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(Self.blushLight)
            }
            HStack(spacing: 5) {
                compactStepper(value: profileConfirmed ? "\(day)" : "\u{2014}", label: "day",
                               minus: { set(day == 1 ? 31 : day - 1, month, year) }, plus: { set(day == 31 ? 1 : day + 1, month, year) })
                compactStepper(value: profileConfirmed ? String(monthLabel.prefix(3)) : "\u{2014}", label: "month",
                               minus: { set(day, month == 1 ? 12 : month - 1, year) }, plus: { set(day, month == 12 ? 1 : month + 1, year) })
                compactStepper(value: profileConfirmed ? "\(year)" : "\u{2014}", label: "year",
                               minus: { set(day, month, max(1930, year - 1)) }, plus: { set(day, month, min(2012, year + 1)) })
            }
            Text("Your age is derived from this, so it advances on its own. Nothing else in the app asks for it.")
                .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint).lineSpacing(2)
        }
        .padding(.vertical, 11.5)
    }

    var liveSexControl: some View {
        HStack(spacing: 3) {
            ForEach([(String(localized: "Male"), "male"), (String(localized: "Female"), "female"), (String(localized: "Other"), "nonbinary")], id: \.0) { label, value in
                let selected = profileConfirmed && profile.sex == value
                Button { editProfile { profile.sex = value } } label: {
                    Text(label.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: selected ? .semibold : .regular))
                        .lineLimit(1).minimumScaleFactor(0.85).fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(selected ? Self.blushLight : NoopHTMLColor.copy)
                        .padding(.horizontal, 9).frame(minHeight: 36)
                        .background(selected ? Self.blush.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous).stroke(selected ? Self.blush.opacity(0.42) : .clear, lineWidth: 0.5))
                }
                .buttonStyle(NoopPlainHitStyle())
            }
        }
        .padding(3)
        .fixedSize()
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.control + 3, style: .continuous))
    }

    func compactStepper(value: String, label: String, minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack(spacing: 2) {
            Button(action: minus) { Image(systemName: "minus").font(.system(size: 9, weight: .semibold)).frame(width: 26, height: 32).noopHitTarget() }
                .buttonStyle(NoopA5CompactStepStyle())
            VStack(spacing: 1) {

                Text(value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.body)).monospacedDigit().lineLimit(1).fixedSize()
                Text(label.noopLocalized.noopCaps).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(0.7).foregroundStyle(Color(hex: 0x7F8A85))
                    .lineLimit(1).fixedSize()
            }
            .frame(maxWidth: .infinity)
            Button(action: plus) { Image(systemName: "plus").font(.system(size: 9, weight: .semibold)).frame(width: 26, height: 32).noopHitTarget() }
                .buttonStyle(NoopA5CompactStepStyle())
        }
        .foregroundStyle(NoopHTMLColor.inkSoft)
        .padding(.horizontal, 4)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(NoopHTMLColor.borderStrong, lineWidth: 0.5))
    }

    func stepperRow(_ title: String, detail: String, value: String, symbol: String? = nil, tint: Color = .clear,
                    minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            if let symbol {

                NoopSettingsTile(symbol: symbol, tint: tint).padding(.trailing, 3)
                HStack(spacing: 2) {
                    NoopRowTitle(text: title)
                    if !detail.isEmpty { NoopRowInfo(title: title, text: detail) }
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote))
                    Text(detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(Color(hex: 0x7F8A85)).lineSpacing(2)
                }
            }
            Spacer(minLength: 4)
            Text(value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.body)).monospacedDigit().multilineTextAlignment(.trailing)
            HStack(spacing: 4) {
                Button(action: minus) { Image(systemName: "minus") }
                Button(action: plus) { Image(systemName: "plus") }
            }
            .font(.system(size: 10, weight: .semibold))
            .buttonStyle(NoopA5StepButtonStyle())
        }
        .frame(minHeight: symbol == nil ? 66 : NoopSettingsRow.minHeight)
        .padding(.vertical, symbol == nil ? 13 : NoopSettingsRow.verticalPadding)
    }
}

struct NoopA5StepButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .foregroundStyle(NoopHTMLColor.inkSoft)
            .frame(width: 32, height: 32).noopHitTarget()
            .background(Color.white.opacity(configuration.isPressed ? 0.12 : 0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.11), lineWidth: 0.5))
    }
}
