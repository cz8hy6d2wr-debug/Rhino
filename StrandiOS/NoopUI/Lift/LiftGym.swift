#if os(iOS)
import SwiftUI
import StrandTraining

enum NoopGymKit {
    static let metricPlatesKey = "lift.plates.metric"
    static let imperialPlatesKey = "lift.plates.imperial"
    static let ezBarKey = "lift.bar.ezKg"
    static let trapBarKey = "lift.bar.trapKg"

    static let metricPlates: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25, 0.5]
    static let imperialPlates: [Double] = [45, 35, 25, 10, 5, 2.5, 1.25]

    static let metricDefault: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]
    static let imperialDefault: [Double] = [45, 35, 25, 10, 5, 2.5]

    enum Bar { case barbell, ezBar, trapBar }

    static func bar(for exercise: String) -> Bar? {
        let ids = NoopFitnessExerciseChoice.lookup(exercise)?.definition?.equipmentIds
            .map(TrainingEquipmentCatalog.canonical) ?? []
        if ids.contains("trap-bar") { return .trapBar }
        if ids.contains("ez-bar") { return .ezBar }
        if ids.contains("barbell") { return .barbell }

        let name = exercise.lowercased()
        if name.contains("trap bar") || name.contains("hex bar") { return .trapBar }
        if name.contains("ez bar") || name.contains("ez-bar") { return .ezBar }
        if name.contains("barbell") { return .barbell }
        return nil
    }

    static func plates(metric: Bool) -> [Double] {
        let key = metric ? metricPlatesKey : imperialPlatesKey
        let stored = (UserDefaults.standard.array(forKey: key) as? [Double]) ?? (metric ? metricDefault : imperialDefault)
        return stored.sorted(by: >)
    }

    static func setPlates(_ plates: [Double], metric: Bool) {
        UserDefaults.standard.set(plates.sorted(by: >), forKey: metric ? metricPlatesKey : imperialPlatesKey)
    }

    static func barKg(_ bar: Bar) -> Double {
        let d = UserDefaults.standard
        switch bar {
        case .barbell: return d.object(forKey: LiftSessionController.barKgKey) as? Double ?? 20
        case .ezBar: return d.object(forKey: ezBarKey) as? Double ?? 10
        case .trapBar: return d.object(forKey: trapBarKey) as? Double ?? 25
        }
    }

    static func step(metric: Bool) -> Double {
        (plates(metric: metric).last ?? (metric ? 1.25 : 2.5)) * 2
    }
}

struct NoopGymKitSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(LiftSessionController.barKgKey) private var barKg = 20.0
    @AppStorage(NoopGymKit.ezBarKey) private var ezKg = 10.0
    @AppStorage(NoopGymKit.trapBarKey) private var trapKg = 25.0
    @State private var owned: Set<Double> = []
    @State private var feedback = 0

    private var metric: Bool { unitSystemRaw != UnitSystem.imperial.rawValue }
    private var unit: String { metric ? "kg" : "lb" }
    private var all: [Double] { metric ? NoopGymKit.metricPlates : NoopGymKit.imperialPlates }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.l) {
                Text("The live workout loads the bar from what you have here, and the + and − step by your lightest pair.")
                    .font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
                preview
                NoopFitnessPanel(label: "Plates you have") {
                    NoopFlowLayout(spacing: 8) {
                        ForEach(all, id: \.self) { plate in
                            NoopChip(title: "\(LiftFormat.trim(plate)) \(unit)", dot: NoopGymKitSheet.color(plate, metric: metric),
                                     isOn: owned.contains(plate)) { toggle(plate) }
                        }
                    }
                    Text("Every size is a pair, one for each side.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                }
                NoopFitnessPanel(label: "Bars") {
                    barRow("Barbell", symbol: "figure.strengthtraining.traditional", value: $barKg,
                           options: [20, 15, 10], imperial: [20: "45 lb", 15: "35 lb", 10: "25 lb"])
                    Divider().overlay(NoopHTMLColor.border)
                    barRow("EZ bar", symbol: "scribble.variable", value: $ezKg,
                           options: [12, 10, 8, 7], imperial: [12: "25 lb", 10: "22 lb", 8: "18 lb", 7: "15 lb"])
                    Divider().overlay(NoopHTMLColor.border)
                    barRow("Trap bar", symbol: "hexagon", value: $trapKg,
                           options: [30, 25, 20, 15], imperial: [30: "65 lb", 25: "55 lb", 20: "45 lb", 15: "35 lb"])
                }
            }
            .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 28)
        }
        .noopSheetHeader(top: 18) { NoopSheetHeader(title: "Plates and bars") { dismiss() } }
        .background(NoopCanvasFill())
        .environment(\.noopAccent, NoopAccent(fill: NoopHTMLColor.volt))
        .sensoryFeedback(.selection, trigger: feedback)
        .onAppear { owned = Set(NoopGymKit.plates(metric: metric)) }
        .onChange(of: unitSystemRaw) { _, _ in owned = Set(NoopGymKit.plates(metric: metric)) }
    }

    private var preview: some View {
        let mine = all.filter(owned.contains)
        let bar = metric ? barKg : (barKg >= 19 ? 45 : barKg >= 14 ? 35 : 25)
        let perSide = Array(mine.prefix(3))
        return VStack(alignment: .leading, spacing: 6) {
            if perSide.isEmpty {
                Text("Pick at least one plate size.").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.warm)
            } else {
                NoopPlateBar(load: .init(bar: bar, perSide: perSide, leftover: 0, metric: metric))
                Text("Smallest step: \(LiftFormat.trim((mine.last ?? 0) * 2)) \(unit)")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.volt)
                    .contentTransition(.numericText()).monospacedDigit()
            }
        }
        .noopAnimation(NoopMotion.swap, value: owned)
    }

    private func barRow(_ title: String, symbol: String, value: Binding<Double>, options: [Double], imperial: [Double: String]) -> some View {
        HStack(spacing: NoopSpace.s) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(NoopHTMLColor.volt)
                .frame(width: 32, height: 32)
                .background(NoopHTMLColor.volt.opacity(0.12), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
            Spacer()
            Picker(title, selection: value) {
                ForEach(options, id: \.self) { kg in
                    Text(metric ? "\(LiftFormat.trim(kg)) kg" : (imperial[kg] ?? "\(LiftFormat.trim(kg)) kg")).tag(kg)
                }
            }
            .pickerStyle(.menu).tint(NoopHTMLColor.inkSoft)
        }
        .frame(minHeight: 44)
    }

    private func toggle(_ plate: Double) {
        if owned.contains(plate) {
            guard owned.count > 1 else { return }
            owned.remove(plate)
        } else { owned.insert(plate) }
        NoopGymKit.setPlates(Array(owned), metric: metric)
        feedback += 1
    }

    static func color(_ plate: Double, metric: Bool) -> Color {
        let order = metric ? NoopGymKit.metricPlates : NoopGymKit.imperialPlates
        let rank = order.firstIndex(of: plate) ?? 6
        let metricColors = [Color(hex: 0xE5484D), Color(hex: 0x3E7BFA), Color(hex: 0xF2C94C), Color(hex: 0x3FB37F),
                            Color(hex: 0xE8ECEB), Color(hex: 0x2B2F2E), Color(hex: 0xB8C0BE), Color(hex: 0xB8C0BE)]
        let imperialColors = [Color(hex: 0x3E7BFA), Color(hex: 0xF2C94C), Color(hex: 0x3FB37F), Color(hex: 0xE8ECEB),
                              Color(hex: 0xE5484D), Color(hex: 0xB8C0BE), Color(hex: 0xB8C0BE)]
        let palette = metric ? metricColors : imperialColors
        return palette[min(rank, palette.count - 1)]
    }
}
#endif
