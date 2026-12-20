import SwiftUI
import WhoopStore

struct NoopFoodDayContext {
    var eaten: Nutrients
    var targets: NutritionTargets
    var foods: [FoodLogRow]
}

struct NoopFoodImpactRing: View {
    let before: Double
    let add: Double
    let goal: Double

    var poured = false

    var body: some View {
        let start = goal > 0 ? min(1, before / goal) : 0
        let end = goal > 0 ? min(1, (before + add) / goal) : 0
        let over = before + add > goal * 1.05
        let tone: Color = over ? NoopHTMLColor.warm : NoopHTMLColor.aqua
        ZStack {
            Circle().stroke(Color.white.opacity(0.07), lineWidth: 12)
            NoopArc(fraction: start)
                .stroke(Color.white.opacity(0.32), style: StrokeStyle(lineWidth: 12, lineCap: .round))
            Circle()
                .trim(from: start, to: max(start, end))
                .stroke(tone.opacity(poured ? 1 : 0.85), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: tone.opacity(poured ? 0.9 : 0.5), radius: poured ? 12 : 6)
            VStack(spacing: 0) {
                Text("+\(Int(add.rounded()).formatted())")
                    .font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: add))
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text("kcal")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.copy)
            }
            .padding(.horizontal, 18)
        }
        .noopAnimation(NoopMotion.glide, value: end)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Adds \(Int(add.rounded())) kilocalories to today's \(Int(before.rounded())) of \(Int(goal))")
    }
}

struct NoopFoodMacroUse: View {
    let nutrient: Nutrient
    let add: Double
    let eaten: Double
    let goal: Double

    private var left: Double { goal - eaten }

    var body: some View {
        let share = left > 0 ? add / left : 0
        let over = nutrient != .protein && add > max(0, left) + 0.5
        let line: String = {
            if goal <= 0 { return "\(Self.grams(add)) g" }
            if left <= 0.5 { return nutrient == .protein ? String(localized: "goal already met") : String(localized: "\(Self.grams(add)) g past the goal") }
            if over { return String(localized: "\(Self.grams(add - left)) g past the goal") }
            return String(localized: "\(Int((share * 100).rounded()))% of what's left")
        }()
        HStack(spacing: 10) {
            Text(NoopMacroTone.name(nutrient).noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
                .frame(width: 54, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(NoopMacroTone.color(nutrient).opacity(0.14))
                    Capsule().fill(over ? NoopHTMLColor.warm : NoopMacroTone.color(nutrient))
                        .frame(width: add > 0 ? max(5, geo.size.width * min(1, left > 0 ? share : 1)) : 0)
                }
            }
            .frame(height: 6)
            .noopAnimation(NoopMotion.glide, value: share)
            Text(line.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(over ? NoopHTMLColor.warm : NoopHTMLColor.copy)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 128, alignment: .trailing)
                .contentTransition(.numericText(value: share))
        }
        .accessibilityElement(children: .combine)
    }

    static func grams(_ v: Double) -> String {
        v < 10 ? v.formatted(.number.precision(.fractionLength(0...1))) : Int(v.rounded()).formatted()
    }
}

enum NoopFoodQualityImpact {

    static func changes(food: FoodLogRow, context: NoopFoodDayContext) -> [(group: FoodGroup, points: Double)] {
        let before = FoodQuality.score(foods: context.foods, targets: context.targets).contributions
        let after = FoodQuality.score(foods: context.foods + [food], targets: context.targets).contributions
        let was = Dictionary(before.map { ($0.group, $0.points) }, uniquingKeysWith: { a, _ in a })
        return after.compactMap { c in
            let d = c.points - (was[c.group] ?? 0)
            return abs(d) >= 0.5 ? (c.group, d) : nil
        }
        .sorted { abs($0.points) > abs($1.points) }
    }
}

struct NoopFoodQualityRow: View {
    let changes: [(group: FoodGroup, points: Double)]

    var body: some View {
        HStack(spacing: NoopSpace.s) {
            ForEach(changes.prefix(3), id: \.group) { c in
                HStack(spacing: 6) {
                    Image("food-\(c.group.rawValue)").resizable().interpolation(.high).frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(c.group.name.noopLocalized)
                            .font(NoopHTMLFont.sans(11, weight: .medium))
                            .foregroundStyle(NoopHTMLColor.copy)
                            .lineLimit(1)
                        Text(c.points > 0 ? "+\(Int(c.points.rounded()))" : "−\(Int((-c.points).rounded()))")
                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                            .foregroundStyle(c.points > 0 ? NoopHTMLColor.green : NoopHTMLColor.warm)
                            .monospacedDigit()
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
        }
    }
}

enum NoopFoodNote {

    static func line(add: Nutrients, context: NoopFoodDayContext, servings: Double) -> String? {
        let goal = context.targets.calories
        let before = context.eaten[.energy] ?? context.eaten.energyFromMacros
        let kcal = add[.energy] ?? add.energyFromMacros
        if goal > 0, before + kcal > goal * 1.05 {
            let room = goal - before
            if room > 0, kcal / 2 <= room, servings > 0.3 {
                return String(localized: "Half of this keeps you under today's calories.")
            }
            return room > 0 ? String(localized: "This takes you past today's calories.") : String(localized: "You're already at today's calories.")
        }
        for n in [Nutrient.fat, .carbs] {
            if let target = context.targets.target(n), target > 0 {
                let was = context.eaten[n] ?? 0, more = add[n] ?? 0
                if was <= target, was + more > target * 1.1 {
                    return was + more / 2 <= target
                        ? String(localized: "Half a serving keeps you under your \(NoopMacroTone.name(n).lowercased()) goal.")
                        : String(localized: "This puts you past your \(NoopMacroTone.name(n).lowercased()) goal.")
                }
            }
        }
        if let target = context.targets.target(.protein), target > 0 {
            let left = target - (context.eaten[.protein] ?? 0), more = add[.protein] ?? 0
            if left > 5, more >= max(15, left * 0.3) {
                return String(localized: "A good protein hit: \(Int((min(1, more / left) * 100).rounded()))% of what's left.")
            }
        }
        if let p = context.targets.progress(.addedSugar, eaten: context.eaten), p.goal > 0 {
            let more = add[.addedSugar] ?? 0
            if p.eaten <= p.goal, p.eaten + more > p.goal { return String(localized: "This goes past today's added sugar limit.") }
        }
        return nil
    }
}

struct NoopAmountDial: View {
    @Binding var servings: Double

    let step: Double

    let marks: [(value: Double, label: String)]
    let maximum: Double

    @State private var startValue: Double?
    private let spacing: CGFloat = 9

    var body: some View {
        GeometryReader { geo in
            let mid = geo.size.width / 2
            let count = Int((maximum / step).rounded())
            let current = servings / step
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    let first = max(0, Int(current) - Int(mid / spacing) - 2)
                    let last = min(count, Int(current) + Int(mid / spacing) + 2)
                    guard first <= last else { return }
                    for i in first...last {
                        let x = mid + (CGFloat(i) - CGFloat(current)) * spacing
                        let major = i % 5 == 0
                        let h: CGFloat = major ? 22 : 12
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: 8))
                        p.addLine(to: CGPoint(x: x, y: 8 + h))
                        let fade = 1 - min(1, abs(x - mid) / mid)
                        ctx.stroke(p, with: .color(Color.white.opacity((major ? 0.55 : 0.28) * Double(fade) + 0.05)),
                                   style: StrokeStyle(lineWidth: major ? 2 : 1.5, lineCap: .round))
                    }
                    for mark in marks {
                        let x = mid + (CGFloat(mark.value / step) - CGFloat(current)) * spacing
                        guard x > -40, x < size.width + 40 else { continue }
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 3, y: 36, width: 6, height: 6)), with: .color(NoopHTMLColor.aqua))
                        ctx.draw(Text(mark.label).font(NoopHTMLFont.sans(11, weight: .medium)).foregroundStyle(NoopHTMLColor.copy),
                                 at: CGPoint(x: min(max(x, 40), size.width - 40), y: 52))
                    }
                }

                Capsule().fill(NoopHTMLColor.aqua)
                    .frame(width: 4, height: 36)
                    .shadow(color: NoopHTMLColor.aqua.opacity(0.7), radius: 6)
                    .position(x: mid, y: 22)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        if startValue == nil { startValue = servings }
                        let moved = -Double(value.translation.width / spacing) * step
                        let raw = (startValue ?? servings) + moved
                        let snapped = max(step, min(maximum, (raw / step).rounded() * step))
                        if abs(snapped - servings) > step / 2 { servings = snapped }
                    }
                    .onEnded { _ in startValue = nil }
            )
        }
        .frame(height: 62)
        .sensoryFeedback(.selection, trigger: servings)
        .accessibilityElement()
        .accessibilityLabel("Amount")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: servings = min(maximum, servings + step)
            case .decrement: servings = max(step, servings - step)
            @unknown default: break
            }
        }
    }
}

struct NoopPackPicture: View {
    let url: URL?

    var localID: String? = nil
    let fallbackSymbol: String

    var name: String? = nil

    var side: CGFloat = 72
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {

                Color.white
                Image(uiImage: image).resizable().scaledToFit()
                    .padding(NoopSpace.xxs + 2)
                    .transition(.opacity)
            } else {
                symbol
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
        .task(id: url) {
            if image == nil, let localID, let kept = NoopFoodPhotos.image(for: localID) {
                image = kept
                return
            }
            guard let url, image == nil,
                  let (data, _) = try? await URLSession.shared.data(from: url), let loaded = UIImage(data: data) else { return }
            noopWithAnimation(NoopMotion.reveal) { image = loaded }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var symbol: some View {

        if let name {
            NoopFoodGroupTile(name: name, size: side)
        } else {
            plainSymbol
        }
    }

    private var plainSymbol: some View {
        ZStack {
            NoopHTMLColor.cardRaised
            Image(systemName: fallbackSymbol)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.aqua)
        }
    }
}
