import Combine
import Foundation
import StrandAnalytics
import StrandDesign
import WhoopStore
import SwiftUI

struct NoopVerifiedEnergyScreen: View {
    var navigation: NoopNavigation
    @Environment(AppModel.self) private var model
    @Environment(Repository.self) private var repo
    @Environment(ProfileStore.self) private var profile

    @Environment(\.noopPageInSheet) private var inSheet

    @AppStorage("noop.energy.profileConfirmed") private var profileConfirmed = false
    @State private var showingProfileConfirmation = false

    private var summary: DailyEnergySummary {
        let now = Date()
        let person = UserProfile(weightKg: profile.weightKg, heightCm: profile.heightCm,
                                 age: Double(profile.age), sex: profile.sex,
                                 stepTicksPerStep: profile.stepTicksPerStep)

        return NoopCycleDay.energy(days: repo.days, key: NoopCycleDay.today(repo, now: now), profile: person, now: now,
                                    sources: repo.energySources)
    }

    private var reading: NoopEnergyReading? {
        NoopEnergyReading.make(summary, confirmed: profileConfirmed,
                               since: NoopCycleDay.date(NoopCycleDay.today(repo)))
    }

    private var energyFigure: some View {
        HStack(alignment: .lastTextBaseline, spacing: 9) {
            Text(reading?.hero ?? "\u{2014}")
                .font(NoopHTMLFont.outfit200(50)).tracking(-2)
                .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                .fixedSize()
            if reading != nil {
                Text("kcal").font(NoopHTMLFont.sans(NoopType.footnote))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize()
            }
        }
    }

    @ViewBuilder private var energyChip: some View {
        if let chip = reading?.chip {
            NoopEnergyChip(label: chip, calibrating: reading?.chipCalibrating ?? false)
                .fixedSize()
        }
    }

    var body: some View {
        NoopScreen(bottomInset: inSheet ? 32 : 116, topInset: 58) {
            VStack(alignment: .leading, spacing: 0) {
                if !inSheet {
                    Act2BackBar(label: "What today has cost") { navigation.back(or: .today) }
                        .padding(.bottom, 18)
                }
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 7) {

                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .lastTextBaseline, spacing: 9) {
                                energyFigure
                                Spacer(minLength: 0)
                                energyChip
                            }
                            .frame(height: 50, alignment: .bottom)
                            VStack(alignment: .leading, spacing: 8) {
                                energyChip
                                energyFigure.frame(height: 50, alignment: .bottom)
                            }
                        }
                        if let lead = reading?.lead {
                            Text(lead.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote))
                                .foregroundStyle(NoopHTMLColor.copy)
                                .lineSpacing(4.5).fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if !profileConfirmed {
                        Button { showingProfileConfirmation = true } label: {
                            Text("Confirm your body profile")
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                                .frame(maxWidth: .infinity).frame(minHeight: 52)
                                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                    }
                    if let reading, !reading.rows.isEmpty { readCard(reading.rows) }
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Spend only").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.ink)
                        Text("Noop estimates what the day cost because that changes a training decision. It will never set a number for you to eat against \u{2014} there is no target here, no deficit, and nothing remaining.")
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(Color(hex: 0xB7C3C9))
                            .lineSpacing(4.5).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, NoopSpace.cardPadding).padding(.vertical, 15)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(NoopHTMLColor.blue.opacity(0.07), in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
                        .strokeBorder(NoopHTMLColor.blue.opacity(0.18), lineWidth: 0.5))
                    Text("Counted only from the hours your strap was worn. Hours without it are left out, never guessed.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy.opacity(0.82))
                        .lineSpacing(4.5).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 2)
                }
            }
        }
        .sheet(isPresented: $showingProfileConfirmation) {
            NoopEnergyProfileConfirmation(profile: profile) {
                profileConfirmed = true
                showingProfileConfirmation = false
                Task { await WidgetSnapshot.publish(from: model) }
            }
            .noopSheet()
        }
    }

    private func readCard(_ rows: [(k: String, v: String, note: String)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            NoopSectionLabel("What it read").padding(.top, 13).padding(.bottom, 6)
            ForEach(rows.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(rows[index].k).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
                        if !rows[index].note.isEmpty {
                            Text(rows[index].note).font(NoopHTMLFont.sans(NoopType.eyebrow))
                                .foregroundStyle(NoopHTMLColor.copy.opacity(0.82))
                                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    Text(rows[index].v).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink).monospacedDigit().fixedSize()
                }
                .padding(.vertical, 12)
                .overlay(alignment: .top) {
                    if index > 0 { Rectangle().fill(Color.white.opacity(0.055)).frame(height: 0.5) }
                }
            }
        }
        .padding(.horizontal, NoopSpace.cardPadding).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }
}

struct NoopEnergyProfileConfirmation: View {
    var profile: ProfileStore
    let didConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var birthDay = ""
    @State private var birthMonth = ""
    @State private var birthYear = ""
    @State private var sex = ""
    @State private var weight = ""
    @State private var height = ""

    private var parsedWeight: Double? { Double(weight.replacingOccurrences(of: ",", with: ".")) }
    private var parsedHeight: Double? { Double(height.replacingOccurrences(of: ",", with: ".")) }
    private var parsedDateOfBirth: Date? {
        guard let day = Int(birthDay), let month = Int(birthMonth), let year = Int(birthYear),
              birthYear.count == 4, (1...31).contains(day), (1...12).contains(month) else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              calendar.dateComponents([.year, .month, .day], from: date)
                == DateComponents(year: year, month: month, day: day),
              (13...100).contains(ProfileStore.years(from: date, to: Date())) else { return nil }
        return date
    }
    private var canConfirm: Bool {
        parsedDateOfBirth != nil && ["male", "female", "nonbinary"].contains(sex)
            && parsedWeight.map { (30...250).contains($0) && $0.isFinite } == true
            && parsedHeight.map { (120...230).contains($0) && $0.isFinite } == true
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                Text("Enter your own values. The starting values in Noop are examples and will not be used for Energy until you save this form.")
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 16) {
                    Text("Date of birth")
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    HStack(spacing: 10) {
                        TextField("Day", text: $birthDay)
                        TextField("Month", text: $birthMonth)
                        TextField("Year", text: $birthYear)
                    }
                    .keyboardType(.numberPad)
                    .textFieldStyle(.plain)
                    .padding(11)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    HStack {
                        Text("Sex used for the estimate")
                            .foregroundStyle(sex.isEmpty ? NoopHTMLColor.copy : NoopHTMLColor.ink)
                        Spacer(minLength: 8)
                        Picker("Sex used for the estimate", selection: $sex) {
                            Text("Choose").tag("")
                            Text("Female").tag("female")
                            Text("Male").tag("male")
                            Text("Other").tag("nonbinary")
                        }
                        .labelsHidden()
                    }
                    .padding(.leading, 11)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    TextField("Weight in kg", text: $weight)
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.plain)
                        .overlay(alignment: .trailing) {

                            if !weight.isEmpty { Text("kg").foregroundStyle(NoopHTMLColor.copy) }
                        }
                        .padding(11)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    TextField("Height in cm", text: $height)
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.plain)
                        .overlay(alignment: .trailing) {

                            if !height.isEmpty { Text("cm").foregroundStyle(NoopHTMLColor.copy) }
                        }
                        .padding(11)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .font(NoopHTMLFont.sans(NoopType.subhead))
                .tint(NoopHTMLColor.blue)
                .padding(18)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))

                Text("Energy is an estimate, not a diagnosis or a food target. You can change your profile later in Settings.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    guard canConfirm, let parsedDateOfBirth, let parsedWeight, let parsedHeight else { return }
                    profile.dateOfBirth = parsedDateOfBirth
                    profile.sex = sex
                    profile.weightKg = parsedWeight
                    profile.heightCm = parsedHeight
                    didConfirm()
                } label: {
                    Text("Save profile and show Energy")
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .frame(maxWidth: .infinity).frame(minHeight: 52)
                }
                .buttonStyle(NoopPlainHitStyle())
                .foregroundStyle(canConfirm ? NoopHTMLColor.canvas : NoopHTMLColor.copy)
                .background(canConfirm ? NoopHTMLColor.blue : NoopHTMLColor.card,
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .disabled(!canConfirm)
            }
            .padding(.horizontal, 20).padding(.top, 9).padding(.bottom, 30)
        }
        .noopSheetHeader(top: 30) {
            NoopSheetHeader(title: "Your body profile", closeLabel: "Cancel") { dismiss() }
        }

        .scrollDismissesKeyboard(.interactively)
        .background(NoopCanvasFill())
        .preferredColorScheme(.dark)
    }
}
