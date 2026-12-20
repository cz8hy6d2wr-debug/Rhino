import Foundation
import SwiftUI
import StrandDesign

extension String {

    var noopClock: String {
        let parts = split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0..<24).contains(h), (0..<60).contains(m),
              let date = Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date()) else { return self }
        return AppClock.hourMinute(date)
    }
}

extension NoopRestRecord.EditTarget: Identifiable {
    var id: Int { detectedStartTs }
}

struct NoopSleepEditSheet: View {
    let edit: NoopRestRecord.EditTarget

    @Environment(Repository.self) private var repo
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var bed: Date
    @State private var wake: Date
    @State private var working = false
    @State private var confirmDelete = false

    init(edit: NoopRestRecord.EditTarget) {
        self.edit = edit
        _bed = State(initialValue: Date(timeIntervalSince1970: TimeInterval(edit.bedTs)))
        _wake = State(initialValue: Date(timeIntervalSince1970: TimeInterval(edit.wakeTs)))
    }

    private var valid: Bool {
        let span = wake.timeIntervalSince(bed)
        return span >= 20 * 60 && span <= 20 * 3600 && wake <= Date()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                window
                Text("Stages are worked out again from the strap for the window you save, and the day is re-scored.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                    .fixedSize(horizontal: false, vertical: true)
                NoopActionButton(title: working ? "Saving…" : "Save", enabled: valid && !working) {
                    Task { await save() }
                }
                .environment(\.noopAccent, NoopAccent.of(Self.asleep))

                VStack(alignment: .leading, spacing: NoopSpace.xs) {
                    NoopActionButton(title: "This wasn't sleep", systemImage: "sofa", variant: .secondary, enabled: !working) {
                        Task { await markNotSleep() }
                    }
                    Text("On the couch or lying awake? Aura counts this time as awake and learns from it. Bring it back any time in Settings › Sleep › Deleted sleep.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                NoopActionButton(title: "Delete this night", variant: .destructive, enabled: !working) {
                    confirmDelete = true
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .noopSheetHeader(top: 8) {
            NoopSheetHeader(title: "Edit sleep times", closeLabel: "Cancel") { dismiss() }
        }
        .confirmationDialog("Delete this night?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await delete() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It will not be detected again, and the day is re-scored without it.") }
    }

    private static let asleep = Color(hex: 0x6F7FE8)
    private static let awake = NoopHTMLColor.warm

    private var problem: String? {
        let span = wake.timeIntervalSince(bed)
        if wake > Date() { return String(localized: "Waking can't be in the future.") }
        if span < 20 * 60 { return String(localized: "A night needs at least 20 minutes.") }
        if span > 20 * 3600 { return String(localized: "That's longer than 20 hours.") }
        return nil
    }

    private var window: some View {
        VStack(alignment: .leading, spacing: 0) {
            timeRow("Fell asleep", symbol: "moon.stars.fill", color: Self.asleep, $bed)
            HStack(spacing: 14) {
                Capsule()
                    .fill(LinearGradient(colors: [Self.asleep, NoopHTMLColor.aqua, Self.awake], startPoint: .top, endPoint: .bottom))
                    .frame(width: 3, height: 54)
                    .padding(.leading, 19)
                VStack(alignment: .leading, spacing: 0) {
                    Text(wake > bed ? NoopRestRecord.duration(wake.timeIntervalSince(bed) / 60) : "—")
                        .font(NoopHTMLFont.outfit(NoopType.title2, weight: .light))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(problem ?? String(localized: "in bed"))
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: problem == nil ? .regular : .semibold))
                        .foregroundStyle(problem == nil ? NoopHTMLColor.copy : NoopHTMLColor.warm)
                }
                Spacer(minLength: 0)
            }
            timeRow("Woke up", symbol: "sun.horizon.fill", color: Self.awake, $wake)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Self.asleep.opacity(0.20), NoopHTMLColor.aqua.opacity(0.06), Self.awake.opacity(0.12)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Self.asleep.opacity(0.25), lineWidth: 0.5))
        .animation(.smooth(duration: 0.3), value: bed)
        .animation(.smooth(duration: 0.3), value: wake)
    }

    private func timeRow(_ label: String, symbol: String, color: Color, _ date: Binding<Date>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(color))
                .shadow(color: color.opacity(0.45), radius: 10, y: 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(label.noopLocalized.noopCaps)
                    .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                    .noopCapsTracking(1.3)
                    .foregroundStyle(color)
                DatePicker("", selection: date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .tint(color)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 64)
    }

    private func save() async {
        working = true
        await repo.editSleepTimes(detectedStartTs: edit.detectedStartTs, oldEndTs: edit.wakeTs,
                                  storedStagesJSON: edit.stagesJSON,
                                  newStartTs: Int(bed.timeIntervalSince1970), newEndTs: Int(wake.timeIntervalSince1970))
        await model.intelligence.analyzeRecent()
        await repo.refresh()
        dismiss()
    }

    private func markNotSleep() async {
        working = true
        NoopHaptics.play(.tick)
        await repo.markNotSleep(start: edit.detectedStartTs, end: edit.wakeTs, source: "sleep")
        await model.intelligence.analyzeRecent()
        await repo.refresh()
        NoopHaptics.play(.save)
        dismiss()
    }

    private func delete() async {
        working = true
        await repo.deleteSleepSession(detectedStartTs: edit.detectedStartTs, endTs: edit.wakeTs)
        await model.intelligence.analyzeRecent()
        await repo.refresh()
        dismiss()
    }
}
