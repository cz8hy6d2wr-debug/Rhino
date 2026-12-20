#if DEBUG
import SwiftUI
import StrandDesign
import WhoopStore

enum NoopNutritionMock: String { case a, b, c, palette
    static var requested: NoopNutritionMock? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--noop-nutrition-mock"), i + 1 < args.count else { return nil }
        return NoopNutritionMock(rawValue: args[i + 1])
    }
}

struct NoopNutritionMockScreen: View {
    let option: NoopNutritionMock
    @State private var drawn = false
    @State private var segment = 0

    var body: some View {
        NoopScreen(topInset: 58) {
            VStack(alignment: .leading, spacing: NoopSpace.cardGap) {
                NoopMockDayHeader(option: option)
                switch option {
                case .a: optionA
                case .b: optionB
                case .c: optionC
                case .palette: NoopPaletteStudy(drawn: drawn)
                }
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(.smooth(duration: 0.7)) { drawn = true }
        }
    }

    private var hero: some View {
        NoopNutritionHeader(style: .plate, eaten: 1_816, goal: 2_900,
                            macros: [(.protein, 76, 164), (.carbs, 254, 370), (.fat, 55, 85)], drawn: drawn)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var optionA: some View {
        hero
        NoopMockGoalsCard(drawn: drawn)
        NoopMockMacroDots(drawn: drawn)
        NoopMockNetEnergy(net: -158, eaten: 2_179, burned: 2_338, drawn: drawn)
        NoopMockContributors(drawn: drawn)
        NoopMockMeals()
        NoopMockTrends()
    }

    @ViewBuilder private var optionB: some View {
        hero
        NoopTabs(options: [("Today", 0), ("Trends", 1)], selection: $segment)
        if segment == 0 {
            NoopMockGoalsCard(drawn: drawn)
            NoopMockMeals()
            NoopMockContributors(drawn: drawn)
        } else {
            NoopMockTrends(large: true)
            NoopMockNetEnergy(net: -158, eaten: 2_179, burned: 2_338, drawn: drawn)
        }
    }

    @ViewBuilder private var optionC: some View {
        NoopMockTodayCard(drawn: drawn)
        NoopMockMeals()
        NoopMockContributors(drawn: drawn)
        NoopMockTrends()
    }
}

private struct NoopMacroPalette {
    let name: String
    let rule: String
    let protein: Color
    let carbs: Color
    let fat: Color

    var quiet = false
    func tint(_ n: Nutrient) -> Color { n == .protein ? protein : n == .carbs ? carbs : fat }
}

private struct NoopPaletteStudy: View {
    let drawn: Bool
    private let palettes: [NoopMacroPalette] = [
        NoopMacroPalette(name: "A · Their own colours", rule: "Macros get hues no status uses: blue, lavender, orchid. Green, amber and red only ever mean how you are doing.",
                         protein: Color(hex: 0x3D95FF), carbs: Color(hex: 0xA99BFF), fat: Color(hex: 0xF08BD3)),
        NoopMacroPalette(name: "B · Protein is green", rule: "Protein, the one to eat more of, is green. Carbs sky, fat violet. Met shows as a tick, not a colour.",
                         protein: Color(hex: 0x2ECC80), carbs: Color(hex: 0x6CB8FF), fat: Color(hex: 0xB49CFF)),
        NoopMacroPalette(name: "C · Quiet until done", rule: "Bars fill in soft white; finishing one lights it green, going over lights it amber.",
                         protein: Color.white.opacity(0.9), carbs: Color.white.opacity(0.62), fat: Color.white.opacity(0.4), quiet: true),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.cardGap) {
            ForEach(palettes, id: \.name) { card($0) }
        }
    }

    private let day: [(Nutrient, Double, Double)] = [(.protein, 124, 120), (.carbs, 167, 263), (.fat, 81, 73)]

    private func card(_ p: NoopMacroPalette) -> some View {
        NoopMockCard(title: nil) {
            VStack(alignment: .leading, spacing: 3) {
                Text(p.name).font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text(p.rule).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: NoopSpace.m) {
                ForEach(day, id: \.0) { n, eaten, goal in ring(p, n, eaten, goal) }
            }
            VStack(spacing: 10) {
                ForEach(day, id: \.0) { n, eaten, goal in bar(p, n, eaten, goal) }
            }
            HStack(spacing: NoopSpace.m) {
                ForEach(day, id: \.0) { n, eaten, goal in
                    NoopDotGrid(fraction: drawn ? min(1, eaten / goal) : 0, tint: fill(p, n, eaten, goal))
                        .aspectRatio(10 / 7, contentMode: .fit)
                        .noopAnimation(.smooth(duration: 0.9), value: drawn)
                }
            }
            split(p)
        }
    }

    private func fill(_ p: NoopMacroPalette, _ n: Nutrient, _ eaten: Double, _ goal: Double) -> Color {
        guard p.quiet else { return p.tint(n) }
        if eaten > goal * 1.05 { return NoopHTMLColor.warm }
        if eaten >= goal * 0.95 { return NoopHTMLColor.green }
        return p.tint(n)
    }

    private func ring(_ p: NoopMacroPalette, _ n: Nutrient, _ eaten: Double, _ goal: Double) -> some View {
        let met = eaten >= goal * 0.95 && eaten <= goal * 1.05, over = eaten > goal * 1.05
        return VStack(spacing: 6) {
            ZStack {
                NoopProgressRing(fraction: drawn ? eaten / goal : 0, tint: fill(p, n, eaten, goal), width: 6)
                if met {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .heavy)).foregroundStyle(NoopHTMLColor.green)
                } else {
                    Text("\(Int(eaten))").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                }
            }
            .frame(width: 58, height: 58)
            Text(NoopMacroTone.name(n)).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            Text(met ? "on goal" : over ? "\(Int(eaten - goal)) g over" : "\(Int(goal - eaten)) g to go")
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(met ? NoopHTMLColor.green : over ? NoopHTMLColor.warm : NoopHTMLColor.copy)
        }
        .frame(maxWidth: .infinity)
    }

    private func bar(_ p: NoopMacroPalette, _ n: Nutrient, _ eaten: Double, _ goal: Double) -> some View {
        let over = eaten > goal * 1.05
        return HStack(spacing: 10) {
            Text(NoopMacroTone.name(n)).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                .frame(width: 56, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(p.tint(n).opacity(p.quiet ? 0.12 : 0.16))
                    Capsule().fill(fill(p, n, eaten, goal)).frame(width: geo.size.width * (drawn ? min(1, eaten / goal) : 0))
                        .noopAnimation(NoopMotion.driftLong, value: drawn)
                    if over {

                        Capsule().fill(NoopHTMLColor.warm)
                            .frame(width: geo.size.width * min(0.3, (eaten - goal) / goal))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
            .frame(height: 6)
            Text("\(Int(eaten))/\(Int(goal))").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                .frame(width: 60, alignment: .trailing)
        }
    }

    private func split(_ p: NoopMacroPalette) -> some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                Capsule().fill(p.tint(.protein)).frame(width: (geo.size.width - 4) * 0.30)
                Capsule().fill(p.tint(.carbs)).frame(width: (geo.size.width - 4) * 0.45)
                Capsule().fill(p.tint(.fat))
            }
        }
        .frame(height: 5)
    }
}

private struct NoopMockDayHeader: View {
    let option: NoopNutritionMock
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Nutrition").font(NoopHTMLFont.outfit(NoopType.title2, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text("Option \(option.rawValue.uppercased())").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
            }
            Spacer()

            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold)).frame(width: 30, height: 32)
                Text("Today").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).frame(width: 30, height: 32)
                    .opacity(0.3)
            }
            .foregroundStyle(NoopHTMLColor.inkSoft)
            .padding(.horizontal, 4)
            .background(Color.white.opacity(0.06), in: Capsule())
        }
    }
}

private struct NoopMockCard<Content: View>: View {
    var title: String?
    var trailing: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            if let title {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Spacer()
                    if let trailing {
                        Text(trailing).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                    }
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(NoopHTMLColor.faint)
                }
            }
            content
        }
        .padding(NoopSpace.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }
}

private struct NoopMockGoalsCard: View {
    let drawn: Bool
    private let week: [Double] = [0.4, 0.2, 1.05, 0.3, 0.7, 0.85, 0.62]
    var body: some View {
        NoopMockCard(title: "Goals") {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Calories").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.inkSoft)
                    Text("1,084 kcal left").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        .monospacedDigit()
                }
                Spacer()
                NoopMockWeekBars(values: week, drawn: drawn).frame(width: 150, height: 44)
            }
            HStack(spacing: NoopSpace.s) {
                macro("Protein", "88 g left", 76 / 164, .protein)
                macro("Carbs", "116 g left", 254 / 370, .carbs)
                macro("Fat", "30 g left", 55 / 85, .fat)
            }
        }
    }

    private func macro(_ name: String, _ left: String, _ f: Double, _ n: Nutrient) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text(left).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
            }
            Spacer(minLength: 2)
            NoopProgressRing(fraction: drawn ? f : 0, tint: NoopMacroTone.color(n), width: 3.5).frame(width: 18, height: 18)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct NoopMockWeekBars: View {
    let values: [Double]
    let drawn: Bool
    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            ZStack(alignment: .bottomLeading) {
                Path { p in p.move(to: CGPoint(x: 0, y: h * 0.12)); p.addLine(to: CGPoint(x: geo.size.width, y: h * 0.12)) }
                    .stroke(NoopHTMLColor.inkSoft.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(i == values.count - 1 ? NoopHTMLColor.green : Color.white.opacity(0.18))
                            .frame(height: max(3, h * 0.85 * (drawn ? min(1.1, v) : 0)))
                            .animation(.spring(duration: 0.6, bounce: 0.1).delay(Double(i) * 0.04), value: drawn)
                    }
                }
            }
        }
    }
}

private struct NoopMockMacroDots: View {
    let drawn: Bool
    @State private var percent = false
    var body: some View {
        NoopMockCard(title: "What you ate") {
            HStack(spacing: NoopSpace.m) {
                column(.fat, 55.3, 85)
                column(.carbs, 254.2, 370)
                column(.protein, 76.2, 164)
            }
        }
    }

    private func column(_ n: Nutrient, _ eaten: Double, _ goal: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NoopMockDotGrid(fraction: drawn ? eaten / goal : 0, tint: NoopMacroTone.color(n))
                .frame(height: 66)
            Text("\(eaten.formatted(.number.precision(.fractionLength(0...1)))) g")
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
            Text(NoopMacroTone.name(n)).font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopMacroTone.color(n))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NoopMockDotGrid: View {
    let fraction: Double
    let tint: Color
    var body: some View {
        Canvas { ctx, size in
            let cols = 12, rows = 8
            let gap = size.width / CGFloat(cols)
            let d = min(gap, size.height / CGFloat(rows)) * 0.62
            let lit = Int((min(1, fraction) * Double(cols * rows)).rounded())
            for r in 0..<rows {
                for c in 0..<cols {
                    let index = (rows - 1 - r) * cols + c
                    let x = gap * (CGFloat(c) + 0.5), y = size.height / CGFloat(rows) * (CGFloat(r) + 0.5)
                    let rect = CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)
                    ctx.fill(Path(ellipseIn: rect), with: .color(index < lit ? tint : tint.opacity(0.13)))
                }
            }
        }
        .animation(.smooth(duration: 0.8), value: fraction)
    }
}

private struct NoopMockNetEnergy: View {
    let net: Double
    let eaten: Double
    let burned: Double
    let drawn: Bool
    var body: some View {
        NoopMockCard(title: nil) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(net > 0 ? "+" : "")\(Int(net)) kcal").font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                    Text("Net energy · a small deficit").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
                Spacer()
                Label("\(Int(burned))", systemImage: "flame.fill").foregroundStyle(NoopHTMLColor.amber)
                Label("\(Int(eaten))", systemImage: "fork.knife").foregroundStyle(NoopHTMLColor.green)
            }
            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
            .monospacedDigit()
            GeometryReader { geo in
                let w = geo.size.width
                let x = w / 2 + w / 2 * CGFloat(max(-1, min(1, (drawn ? net : 0) / 500)))
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [NoopHTMLColor.amber, NoopHTMLColor.warm, Color.white.opacity(0.7),
                                                           NoopHTMLColor.blueLight, NoopHTMLColor.night],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(height: 8)
                    Circle().fill(.white).frame(width: 16, height: 16).shadow(color: .black.opacity(0.4), radius: 4)
                        .offset(x: x - 8)
                        .animation(.spring(duration: 0.8, bounce: 0.15), value: drawn)
                }
                .frame(height: 16)
            }
            .frame(height: 16)
            HStack {
                ForEach(["−500", "−250", "0", "+250", "+500"], id: \.self) { t in
                    Text(t).frame(maxWidth: .infinity)
                }
            }
            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted).monospacedDigit()
        }
    }
}

private struct NoopMockContributors: View {
    let drawn: Bool
    private let rows: [(String, String, Double)] = [
        ("Fruit", "applelogo", 10), ("Omega-3 from fish", "fish.fill", 10), ("Vegetables", "leaf.fill", 4),
        ("Red meat", "fork.knife", -3.8), ("Salt", "drop.fill", 0), ("Added sugar", "cube.fill", 0),
    ]
    var body: some View {
        NoopMockCard(title: "Food quality", trailing: "70 · good") {
            VStack(spacing: 12) {
                ForEach(rows, id: \.0) { r in row(r.0, r.1, r.2) }
            }
        }
    }

    private func row(_ name: String, _ symbol: String, _ points: Double) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
                .frame(width: 28, height: 28).background(Color.white.opacity(0.06), in: Circle())
            Text(name).font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
            Spacer(minLength: 6)
            GeometryReader { geo in
                let half = geo.size.width / 2
                let len = half * CGFloat(min(10, abs(drawn ? points : 0)) / 10)
                ZStack {
                    Capsule().fill(Color.white.opacity(0.07))
                    Rectangle().fill(Color.white.opacity(0.25)).frame(width: 1.5, height: 10)
                    Capsule().fill(points >= 0 ? NoopHTMLColor.green : NoopHTMLColor.warm)
                        .frame(width: max(len, points == 0 ? 0 : 6), height: 6)
                        .offset(x: points >= 0 ? len / 2 : -len / 2)
                }
                .animation(.spring(duration: 0.7, bounce: 0.1), value: drawn)
            }
            .frame(width: 96, height: 10)
            Text(points == 0 ? "0" : String(format: "%+.1f", points).replacingOccurrences(of: ".0", with: ""))
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).monospacedDigit()
                .foregroundStyle(points > 0 ? NoopHTMLColor.green : points < 0 ? NoopHTMLColor.warm : NoopHTMLColor.muted)
                .frame(width: 34, alignment: .trailing)
        }
    }
}

private struct NoopMockMeals: View {
    private let meals: [(String, String, Int, [(String, String, Int)])] = [
        ("Breakfast", "7:40 AM", 494, [("Greek yogurt", "cup.and.saucer.fill", 180), ("Oat flakes", "leaf.fill", 278), ("Blueberries", "applelogo", 36)]),
        ("Lunch", "12:45 PM", 683, [("Chicken breast", "fork.knife", 312), ("White rice", "takeoutbag.and.cup.and.straw.fill", 293), ("Broccoli", "leaf.fill", 78)]),
        ("Dinner", "7:10 PM", 639, [("Chicken gyro", "fork.knife", 529), ("Fruit plate", "applelogo", 110)]),
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack {
                Text("Meals").font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    .frame(width: 32, height: 32).background(Color.white.opacity(0.07), in: Circle())
            }
            ForEach(meals, id: \.0) { m in
                NoopMockCard(title: nil) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(m.0).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        Text(m.1).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                        Spacer()
                        Text("\(m.2) kcal").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                        Image(systemName: "ellipsis").foregroundStyle(NoopHTMLColor.faint)
                    }
                    VStack(spacing: 10) {
                        ForEach(m.3, id: \.0) { f in
                            HStack(spacing: 10) {
                                Image(systemName: f.1).font(.system(size: 12, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
                                    .frame(width: 28, height: 28).background(Color.white.opacity(0.06), in: Circle())
                                Text(f.0).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
                                Spacer()
                                Text("\(f.2)").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.inkSoft).monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct NoopMockTrends: View {
    var large = false
    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            if !large { Text("Trends").font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink) }
            card("Food quality", "70", "good, steady this month") {
                NoopSparkline(values: [62, 70, 58, 74, 66, 71, 60, 68, 73, 65, 70], color: NoopHTMLColor.green)
            }
            card("Macros", "481 g", "a day this month") {
                NoopMockStackedBars()
            }
            card("Net energy", "−158 kcal", "a day this month, deficit") {
                NoopMockNetBars()
            }
        }
    }

    private func card<C: View>(_ title: String, _ value: String, _ note: String, @ViewBuilder chart: () -> C) -> some View {
        NoopMockCard(title: nil) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
                    Text(value).font(NoopHTMLFont.outfit(large ? NoopType.title1 : NoopType.title2, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                    Text(note).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                }
                Spacer()
                chart().frame(width: large ? 180 : 140, height: large ? 70 : 52)
            }
        }
    }
}

private struct NoopMockStackedBars: View {
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<20) { i in
                let h = 0.5 + 0.5 * abs(sin(Double(i) * 1.7))
                VStack(spacing: 1) {
                    Rectangle().fill(NoopMacroTone.color(.protein)).frame(height: 10 * h)
                    Rectangle().fill(NoopMacroTone.color(.carbs)).frame(height: 26 * h)
                    Rectangle().fill(NoopMacroTone.color(.fat)).frame(height: 8 * h)
                }
                .clipShape(RoundedRectangle(cornerRadius: 1.5))
            }
        }
    }
}

private struct NoopMockNetBars: View {
    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(0..<14) { i in
                let v = sin(Double(i) * 2.1) * 0.9
                VStack(spacing: 0) {
                    Rectangle().fill(v > 0 ? NoopHTMLColor.blueLight : .clear).frame(height: max(0, 22 * v))
                    Rectangle().fill(v < 0 ? NoopHTMLColor.amber : .clear).frame(height: max(0, -22 * v))
                }
                .frame(height: 50, alignment: .center)
            }
        }
    }
}

private struct NoopMockTodayCard: View {
    let drawn: Bool
    var body: some View {
        NoopMockCard(title: nil) {
            HStack(alignment: .center, spacing: NoopSpace.l) {
                NoopNutritionHeader(style: .ring, eaten: 1_816, goal: 2_900,
                                    macros: [(.protein, 76, 164), (.carbs, 254, 370), (.fat, 55, 85)], drawn: drawn)
                    .scaleEffect(0.62).frame(width: 140, height: 140)
                VStack(alignment: .leading, spacing: 10) {
                    bar("Protein", 76, 164, .protein)
                    bar("Carbs", 254, 370, .carbs)
                    bar("Fat", 55, 85, .fat)
                    bar("Water", 1.2, 2.5, .water, unit: "L")
                }
            }
            NoopMockNetEnergy(net: -158, eaten: 2_179, burned: 2_338, drawn: drawn)
                .padding(-NoopSpace.cardPadding)
        }
    }

    private func bar(_ name: String, _ v: Double, _ goal: Double, _ n: Nutrient, unit: String = "g") -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Text("\(v.formatted(.number.precision(.fractionLength(0...1)))) / \(Int(goal)) \(unit)")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule().fill(n == .water ? NoopHTMLColor.blue : NoopMacroTone.color(n))
                        .frame(width: geo.size.width * (drawn ? min(1, v / goal) : 0))
                        .animation(.spring(duration: 0.7, bounce: 0.1), value: drawn)
                }
            }
            .frame(height: 5)
        }
    }
}

struct NoopConceptMeal: Identifiable {
    let name: String
    let minute: Int
    let foods: [(name: String, kcal: Int)]
    let p: Int, c: Int, f: Int
    var id: String { name }
    var kcal: Int { foods.reduce(0) { $0 + $1.kcal } }
    var time: String { NoopConceptData.clock(minute) }
}

enum NoopConceptData {
    static let goal = 2188, burned = 1620
    static let goals = (p: 120, c: 263, f: 73)
    static let water = (ml: 1500, goal: 2500)
    static let now = 17 * 60 + 30
    static let meals: [NoopConceptMeal] = [
        NoopConceptMeal(name: "Breakfast", minute: 8 * 60 + 10,
                        foods: [("Greek yogurt", 180), ("Oats", 150), ("Blueberries", 40)], p: 24, c: 52, f: 8),
        NoopConceptMeal(name: "Lunch", minute: 13 * 60 + 5,
                        foods: [("Salmon rice bowl", 610)], p: 38, c: 62, f: 21),
        NoopConceptMeal(name: "Snack", minute: 16 * 60 + 20,
                        foods: [("Apple", 95), ("Almonds", 170)], p: 6, c: 28, f: 15),
    ]
    static var eaten: Int { meals.reduce(0) { $0 + $1.kcal } }
    static var p: Int { meals.reduce(0) { $0 + $1.p } }
    static var c: Int { meals.reduce(0) { $0 + $1.c } }
    static var f: Int { meals.reduce(0) { $0 + $1.f } }
    static var left: Int { goal - eaten }

    static func clock(_ minute: Int) -> String {
        var d = DateComponents(); d.hour = minute / 60; d.minute = minute % 60
        let date = Calendar.current.date(from: d) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

struct NoopNutritionConceptScreen: View {
    @State var option: String
    @State private var drawn = false

    var body: some View {
        ZStack(alignment: .top) {
            Group {
                switch option {
                case "a": NoopConceptTimeline(drawn: drawn)
                case "b": NoopConceptOrb(drawn: drawn)
                case "c": NoopConceptEditorial(drawn: drawn)
                default: NoopConceptIntake(drawn: drawn)
                }
            }
            .id(option)
            .transition(.opacity)
            NoopTabs(options: [("A", "a"), ("B", "b"), ("C", "c"), ("D · Intake", "d")], selection: $option)
                .padding(.horizontal, NoopSpace.gutter)
                .padding(.top, 58)
                .padding(.bottom, 6)
                .background(NoopHTMLColor.canvas.opacity(0.94))
                .ignoresSafeArea(edges: .top)
        }
        .noopAnimation(NoopMotion.swap, value: option)
        .onChange(of: option) { _, _ in drawn = false; redraw() }
        .task { redraw() }
    }

    private func redraw() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(.smooth(duration: 0.9)) { drawn = true }
        }
    }
}

private struct NoopConceptTitle: View {
    var body: some View {
        HStack {
            Text("Nutrition").font(NoopHTMLFont.outfit(NoopType.title1, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
            Spacer()
            HStack(spacing: 10) {
                Image(systemName: "chevron.left")
                Text("Today").fontWeight(.semibold)
                Image(systemName: "chevron.right").opacity(0.3)
            }
            .font(NoopHTMLFont.sans(NoopType.caption))
            .foregroundStyle(NoopHTMLColor.inkSoft)
            .padding(.horizontal, 14).frame(height: 40)
            .background(NoopHTMLColor.border, in: Capsule())
        }
    }
}

struct NoopConceptTimeline: View {
    let drawn: Bool
    private let rail: CGFloat = 64

    var body: some View {
        NoopScreen(topInset: 112) {
            VStack(alignment: .leading, spacing: 0) {
                NoopConceptTitle().padding(.bottom, NoopSpace.m)
                summary.padding(.bottom, NoopSpace.l)
                event(minute: 6 * 60 + 48, symbol: "moon.zzz.fill", tint: NoopHTMLColor.night,
                      title: "Woke up", detail: "7h 12m asleep · recovery 68 %")
                event(minute: 7 * 60, symbol: "figure.run", tint: NoopHTMLColor.amber,
                      title: "Run · 40 min", detail: "412 kcal burned")
                window
                ForEach(NoopConceptData.meals) { meal in mealNode(meal) }
                nowNode
                event(minute: 20 * 60 + 15, symbol: "fork.knife.circle", tint: NoopHTMLColor.muted,
                      title: "Kitchen closes", detail: "Your nights run 6 HRV higher when you stop eating by now", future: true)
                event(minute: 23 * 60 + 15, symbol: "bed.double.fill", tint: NoopHTMLColor.night,
                      title: "Bedtime", detail: "For 7h 45m of sleep", future: true, last: true)
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(NoopConceptData.left.formatted())
                    .font(NoopHTMLFont.outfit200(64)).tracking(-2.5).foregroundStyle(NoopHTMLColor.ink)
                Text("kcal left").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.copy)
            }
            HStack(spacing: NoopSpace.s) {
                macroBar("Protein", NoopConceptData.p, NoopConceptData.goals.p, .protein)
                macroBar("Carbs", NoopConceptData.c, NoopConceptData.goals.c, .carbs)
                macroBar("Fat", NoopConceptData.f, NoopConceptData.goals.f, .fat)
            }
        }
    }

    private func macroBar(_ name: String, _ v: Int, _ goal: Int, _ n: Nutrient) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule().fill(NoopMacroTone.color(n))
                        .frame(width: geo.size.width * (drawn ? min(1, Double(v) / Double(goal)) : 0))
                }
            }
            .frame(height: 6)
            HStack(spacing: 4) {
                Text(name).foregroundStyle(NoopHTMLColor.ink)
                Text("\(goal - v) g left").foregroundStyle(NoopHTMLColor.muted)
            }
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func row<Content: View>(minute: Int?, dot: Color, future: Bool = false, last: Bool = false, ring: Bool = false,
                                    @ViewBuilder _ content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ZStack(alignment: .topLeading) {

                Rectangle()
                    .fill(future ? AnyShapeStyle(Color.white.opacity(0.10)) : AnyShapeStyle(NoopHTMLColor.aqua.opacity(0.45)))
                    .frame(width: 2)
                    .frame(maxHeight: last ? 16 : .infinity, alignment: .top)
                    .padding(.leading, rail - 12)
                Circle().fill(ring ? NoopHTMLColor.canvas : dot)
                    .overlay(Circle().strokeBorder(dot, lineWidth: 2))
                    .frame(width: 12, height: 12)
                    .padding(.leading, rail - 17).padding(.top, 10)
                if let minute {
                    Text(NoopConceptData.clock(minute))
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium))
                        .foregroundStyle(future ? NoopHTMLColor.muted : NoopHTMLColor.copy)
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: rail - 26, alignment: .trailing)
                        .padding(.top, 8)
                }
            }
            .frame(width: rail, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            content()
                .padding(.leading, NoopSpace.s)
                .padding(.bottom, NoopSpace.m)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func event(minute: Int, symbol: String, tint: Color, title: String, detail: String,
                       future: Bool = false, last: Bool = false) -> some View {
        row(minute: minute, dot: tint, future: future, last: last, ring: future) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: symbol)
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(future ? NoopHTMLColor.inkSoft : NoopHTMLColor.ink)
                    Text(detail).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .opacity(future ? 0.8 : 1)
        }
    }

    private var window: some View {
        row(minute: nil, dot: NoopMacroTone.color(.protein)) {
            HStack(spacing: 10) {
                Image(systemName: "bolt.heart.fill")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(NoopMacroTone.color(.protein))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recovery window · until 9:40 AM").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                    HStack(spacing: 6) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.08))
                                Capsule().fill(NoopMacroTone.color(.protein)).frame(width: geo.size.width * (drawn ? 0.8 : 0))
                            }
                        }
                        .frame(height: 5)
                        Text("24 of 30 g protein").font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.copy)
                            .fixedSize()
                    }
                }
            }
            .padding(10)
            .background(NoopMacroTone.color(.protein).opacity(0.08), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous)
                .strokeBorder(NoopMacroTone.color(.protein).opacity(0.25), lineWidth: 0.5))
        }
    }

    private func mealNode(_ meal: NoopConceptMeal) -> some View {
        row(minute: meal.minute, dot: NoopHTMLColor.aqua) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(meal.name).font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                    Spacer()
                    Text("\(meal.kcal) kcal").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.inkSoft).monospacedDigit()
                }
                HStack(spacing: -8) {
                    ForEach(meal.foods, id: \.name) { food in
                        NoopFoodGroupTile(name: food.name, size: 38)
                            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous).strokeBorder(NoopHTMLColor.card, lineWidth: 2))
                    }
                    Text(meal.foods.map(\.name).joined(separator: ", "))
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        .lineLimit(1).padding(.leading, 18)
                }
                NoopConceptSplit(p: meal.p, c: meal.c, f: meal.f, drawn: drawn).frame(height: 4)
            }
            .padding(NoopSpace.s)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
        }
    }

    private var nowNode: some View {
        row(minute: NoopConceptData.now, dot: NoopHTMLColor.aqua) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Now").font(NoopHTMLFont.sans(NoopType.caption, weight: .bold)).foregroundStyle(NoopHTMLColor.aqua)
                HStack {
                    Image(systemName: "plus")
                    Text("Log dinner")
                    Spacer()
                    Text("943 kcal to spend").foregroundStyle(NoopHTMLColor.muted)
                }
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.aqua)
                .padding(.horizontal, NoopSpace.s).frame(height: 48)
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous)
                    .strokeBorder(NoopHTMLColor.aqua.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            }
        }
    }
}

struct NoopConceptSplit: View {
    let p: Int, c: Int, f: Int
    let drawn: Bool
    var body: some View {
        GeometryReader { geo in
            let parts: [(Nutrient, Double)] = [(.protein, Double(p * 4)), (.carbs, Double(c * 4)), (.fat, Double(f * 9))]
            let sum = max(1, parts.reduce(0) { $0 + $1.1 })
            HStack(spacing: 2) {
                ForEach(parts, id: \.0) { n, v in
                    Capsule().fill(NoopMacroTone.color(n)).frame(width: max(3, (geo.size.width - 4) * v / sum * (drawn ? 1 : 0.02)))
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct NoopConceptOrb: View {
    let drawn: Bool

    var body: some View {
        NoopScreen(topInset: 112) {
            VStack(spacing: NoopSpace.m) {
                NoopConceptTitle()
                NoopFuelOrb(fraction: drawn ? Double(NoopConceptData.eaten) / Double(NoopConceptData.goal) : 0)
                    .frame(height: 330)
                HStack(spacing: NoopSpace.l) {
                    stat("Eaten", NoopConceptData.eaten, NoopHTMLColor.aqua)
                    Rectangle().fill(NoopHTMLColor.border).frame(width: 1, height: 28)
                    stat("Burned", NoopConceptData.burned, NoopHTMLColor.inkSoft)
                    Rectangle().fill(NoopHTMLColor.border).frame(width: 1, height: 28)
                    stat("Net", NoopConceptData.eaten - NoopConceptData.burned, NoopHTMLColor.warm)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    pill("bolt.fill", .protein, "Protein", NoopConceptData.p, NoopConceptData.goals.p)
                    pill("leaf.fill", .carbs, "Carbs", NoopConceptData.c, NoopConceptData.goals.c)
                    pill("drop.fill", .fat, "Fat", NoopConceptData.f, NoopConceptData.goals.f)
                    NoopSlotPill(symbol: "waterbottle.fill", tint: (NoopHTMLColor.blue, NoopHTMLColor.blueLight),
                                 title: "1.5 L", subtitle: "Water · of 2.5", accessory: .progress(0.6)) {}
                }
                meals
                insight
            }
        }
    }

    private func stat(_ label: String, _ v: Int, _ tint: Color) -> some View {
        VStack(spacing: 2) {
            Text((v < 0 ? "−" : "") + abs(v).formatted())
                .font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).foregroundStyle(tint).monospacedDigit()
            Text(label).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium)).foregroundStyle(NoopHTMLColor.muted)
        }
    }

    private func pill(_ symbol: String, _ n: Nutrient, _ name: String, _ v: Int, _ goal: Int) -> some View {
        let tone = NoopMacroTone.color(n)
        return NoopSlotPill(symbol: symbol, tint: (tone, tone.opacity(0.7)), title: "\(goal - v) g left",
                            subtitle: name, accessory: .progress(Double(v) / Double(goal))) {}
    }

    private var meals: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(NoopConceptData.meals.enumerated()), id: \.element.id) { i, meal in
                if i > 0 { Rectangle().fill(NoopHTMLColor.border).frame(height: 1).padding(.leading, 64) }
                HStack(spacing: NoopSpace.s) {
                    NoopFoodGroupTile(name: meal.foods.first?.name ?? "", size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(meal.name).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        Text("\(meal.time) · \(meal.foods.map(\.name).joined(separator: ", "))")
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text("\(meal.kcal)").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.inkSoft).monospacedDigit()
                }
                .padding(.horizontal, NoopSpace.cardPadding).padding(.vertical, 10)
            }
            Rectangle().fill(NoopHTMLColor.border).frame(height: 1)
            HStack {
                Image(systemName: "plus")
                Text("Dinner")
                Spacer()
                Text("943 kcal left").foregroundStyle(NoopHTMLColor.muted)
            }
            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
            .foregroundStyle(NoopHTMLColor.aqua)
            .padding(.horizontal, NoopSpace.cardPadding).frame(height: 50)
        }
        .background(LinearGradient(colors: [Color.white.opacity(0.06), Color.white.opacity(0.035)], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.borderStrong, lineWidth: 0.5))
    }

    private var insight: some View {
        HStack(alignment: .top, spacing: NoopSpace.s) {
            Image(systemName: "moon.stars.fill").foregroundStyle(NoopHTMLColor.night)
                .frame(width: 32, height: 32).background(NoopHTMLColor.night.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("Eat by 8:15 PM").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text("Your HRV runs 6 ms higher on nights after an early dinner.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(NoopSpace.cardPadding)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }
}

struct NoopFuelOrb: View {
    let fraction: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height) - 70
            ZStack {

                ForEach(0..<72, id: \.self) { i in
                    let lit = Double(i) / 72 < fraction
                    Capsule()
                        .fill(lit ? NoopHTMLColor.aqua.opacity(0.9) : Color.white.opacity(i % 6 == 0 ? 0.28 : 0.12))
                        .frame(width: 2, height: i % 6 == 0 ? 12 : 7)
                        .offset(y: -(d / 2 + 22))
                        .rotationEffect(.degrees(Double(i) * 5))
                }
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: 0x0F2624), Color(hex: 0x081211)], center: .center, startRadius: 0, endRadius: d / 2))
                    .frame(width: d, height: d)
                NoopAnimatedTimeline(minimumInterval: 1 / 30) { t in
                    let phase = t.date.timeIntervalSinceReferenceDate
                    ZStack {
                        NoopWave(level: fraction, phase: phase * 1.1, amplitude: 7)
                            .fill(LinearGradient(colors: [Color(hex: 0x2FB8AE).opacity(0.55), Color(hex: 0x1A6E68).opacity(0.55)],
                                                 startPoint: .top, endPoint: .bottom))
                        NoopWave(level: fraction, phase: phase * 0.8 + 1.7, amplitude: 9)
                            .fill(LinearGradient(colors: [NoopHTMLColor.aqua, Color(hex: 0x167A72)], startPoint: .top, endPoint: .bottom))
                    }
                    .frame(width: d, height: d)
                    .clipShape(Circle())
                }
                .animation(.smooth(duration: 1.2), value: fraction)

                Ellipse()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: d * 0.5, height: d * 0.14)
                    .blur(radius: 8)
                    .offset(y: -d * 0.36)
                Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1).frame(width: d, height: d)
                Circle().fill(NoopHTMLColor.aqua.opacity(0.22)).frame(width: d, height: d).blur(radius: 40).offset(y: d * 0.25)
                    .allowsHitTesting(false).zIndex(-1)
                VStack(spacing: 0) {
                    Text(NoopConceptData.left.formatted())
                        .font(NoopHTMLFont.outfit200(58)).tracking(-2).foregroundStyle(NoopHTMLColor.ink)
                        .shadow(color: .black.opacity(0.35), radius: 8)
                    Text("kcal left").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink.opacity(0.85))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

struct NoopWave: Shape {
    var level: Double
    var phase: Double
    var amplitude: CGFloat
    var animatableData: Double { get { level } set { level = newValue } }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let y0 = rect.maxY - rect.height * CGFloat(min(1, max(0, level)))
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        var x = rect.minX
        while x <= rect.maxX {
            let y = y0 + sin(Double(x / rect.width) * .pi * 2 + phase) * Double(amplitude)
            p.addLine(to: CGPoint(x: x, y: y))
            x += 4
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct NoopConceptEditorial: View {
    let drawn: Bool

    var body: some View {
        NoopScreen(topInset: 112) {
            VStack(alignment: .leading, spacing: NoopSpace.xl) {
                HStack {
                    Text("WEDNESDAY 11 NOVEMBER").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).tracking(1.6)
                        .foregroundStyle(NoopHTMLColor.muted)
                    Spacer()
                    HStack(spacing: 5) {
                        ForEach(0..<5) { i in Capsule().fill(i == 4 ? NoopHTMLColor.ink : Color.white.opacity(0.2)).frame(width: i == 4 ? 16 : 5, height: 5) }
                    }
                }
                headline
                Text("You ate 1,245 and your strap measured 1,620 burned so far. Swipe for yesterday.")
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                label
                diary
            }
        }
    }

    private var headline: some View {
        (Text("You have ")
         + Text("943 kcal").foregroundColor(NoopHTMLColor.aqua)
         + Text(" left, and ")
         + Text("52 g of protein").foregroundColor(NoopMacroTone.color(.protein))
         + Text(" still to find."))
            .font(NoopHTMLFont.outfit200(44))
            .tracking(-1.2)
            .lineSpacing(2)
            .foregroundStyle(NoopHTMLColor.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Today's label").font(NoopHTMLFont.outfit(NoopType.title2, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                .padding(.bottom, 6)
            Rectangle().fill(NoopHTMLColor.ink).frame(height: 6)
            labelRow("Calories", "1,245", "of 2,188", heavy: true)
            Rectangle().fill(NoopHTMLColor.ink).frame(height: 3)
            cells("Protein", NoopConceptData.p, NoopConceptData.goals.p, .protein)
            cells("Carbs", NoopConceptData.c, NoopConceptData.goals.c, .carbs)
            cells("Fat", NoopConceptData.f, NoopConceptData.goals.f, .fat)
            Rectangle().fill(NoopHTMLColor.ink).frame(height: 3)
            labelRow("Fibre", "14 g", "of 30")
            labelRow("Added sugar", "11 g", "limit 50")
            labelRow("Sodium", "1,210 mg", "limit 2,300")
            labelRow("Water", "1.5 L", "of 2.5")
        }
    }

    private func labelRow(_ name: String, _ v: String, _ of: String, heavy: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(NoopHTMLFont.sans(heavy ? NoopType.body : NoopType.footnote, weight: heavy ? .bold : .medium))
                Spacer()
                Text(v).font(NoopHTMLFont.outfit(heavy ? NoopType.title1 : NoopType.subhead, weight: heavy ? .semibold : .medium)).monospacedDigit()
                Text(of).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted).frame(width: 74, alignment: .trailing)
            }
            .foregroundStyle(NoopHTMLColor.ink)
            .padding(.vertical, heavy ? 8 : 10)
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1)
        }
    }

    private func cells(_ name: String, _ v: Int, _ goal: Int, _ n: Nutrient) -> some View {
        let total = Int((Double(goal) / 10).rounded(.up)), filled = v / 10
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                Spacer()
                Text("\(v) g").font(NoopHTMLFont.outfit(NoopType.subhead, weight: .medium)).monospacedDigit()
                Text("of \(goal)").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted).frame(width: 74, alignment: .trailing)
            }
            .foregroundStyle(NoopHTMLColor.ink)

            HStack(spacing: 3) {
                ForEach(0..<total, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(i < filled && drawn ? NoopMacroTone.color(n) : Color.white.opacity(0.08))
                        .frame(width: 9, height: 14)
                        .animation(.smooth(duration: 0.4).delay(Double(i) * 0.012), value: drawn)
                }
            }
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1).padding(.top, 4)
        }
        .padding(.top, 10)
    }

    private var diary: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            Text("The day so far").font(NoopHTMLFont.outfit(NoopType.title2, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            ForEach(NoopConceptData.meals) { meal in
                HStack(alignment: .firstTextBaseline, spacing: NoopSpace.s) {
                    Text(meal.time).font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopHTMLColor.muted)
                        .monospacedDigit().frame(width: 64, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(meal.name).font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                        Text(meal.foods.map(\.name).joined(separator: ", "))
                            .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    }
                    Spacer()
                    Text("\(meal.kcal)").font(NoopHTMLFont.outfit(NoopType.title3, weight: .light)).foregroundStyle(NoopHTMLColor.inkSoft).monospacedDigit()
                }
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            }
        }
    }
}

struct NoopConceptIntake: View {
    let drawn: Bool

    private let foodTone = Color(hex: 0x3CD7C9)
    private let caffeine = Color(hex: 0xF0B45E)
    private let water = Color(hex: 0x4BA6FF)
    private let alcoholTone = Color(hex: 0xF27BA5)
    private let supplement = Color(hex: 0x5FE3A6)
    private let nights = Color(hex: 0x8E9BFF)

    var body: some View {
        NoopScreen(topInset: 112) {
            VStack(alignment: .leading, spacing: NoopSpace.m) {
                NoopConceptTitle()
                rings.padding(.horizontal, -NoopSpace.gutter)
                food
                HStack(alignment: .top, spacing: 10) {
                    hydration.frame(maxHeight: .infinity, alignment: .top)
                    alcohol.frame(maxHeight: .infinity, alignment: .top)
                }
                .fixedSize(horizontal: false, vertical: true)
                caffeineCard
                supplements
                effects
            }
        }
        .background(NoopPremiumBackdrop(tint: foodTone).ignoresSafeArea())
    }

    private var rings: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                NoopIntakeRing(value: "84", word: "optimal", label: "Food score", fraction: 0.84, tint: supplement, drawn: drawn)
                NoopIntakeRing(value: "943", word: "left", label: "Calories", fraction: 0.57, tint: foodTone, drawn: drawn)
                NoopIntakeRing(value: "52g", word: "left", label: "Protein", fraction: 0.57, tint: NoopMacroTone.color(.protein), drawn: drawn)
                NoopIntakeRing(value: "1.5L", word: "of 2.5", label: "Water", fraction: 0.6, tint: water, drawn: drawn)
                NoopIntakeRing(value: "180", word: "mg", label: "Caffeine", fraction: 0.45, tint: caffeine, drawn: drawn)
                NoopIntakeRing(value: "3/4", word: "taken", label: "Supplements", fraction: 0.75, tint: supplement, drawn: drawn)
            }
            .padding(.horizontal, NoopSpace.gutter)
            .padding(.vertical, 6)
        }
    }

    private func header(_ symbol: String, _ tint: Color, _ title: String, _ trailing: String? = nil) -> some View {
        HStack(spacing: 10) {
            NoopGlossDisc(symbol: symbol, tint: tint, size: 30)
            Text(title).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing).font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopHTMLColor.muted)
            }
            Image(systemName: "chevron.right").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold)).foregroundStyle(NoopHTMLColor.chevronDim)
        }
    }

    private func card<C: View>(_ tint: Color, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) { content() }
            .padding(NoopSpace.cardPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(NoopPremiumSurface(tint: tint))
    }

    private var food: some View {
        card(foodTone) {
            header("fork.knife", foodTone, "Food", "3 meals")
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("943").font(NoopHTMLFont.outfit200(52)).tracking(-1.8)
                    .foregroundStyle(LinearGradient(colors: [.white, Color.white.opacity(0.72)], startPoint: .top, endPoint: .bottom))
                Text("kcal left of 2,188").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
            }
            HStack(spacing: NoopSpace.s) {
                macro("Protein", NoopConceptData.p, NoopConceptData.goals.p, .protein)
                macro("Carbs", NoopConceptData.c, NoopConceptData.goals.c, .carbs)
                macro("Fat", NoopConceptData.f, NoopConceptData.goals.f, .fat)
            }
            Rectangle().fill(NoopHTMLColor.border).frame(height: 1)
            HStack(spacing: 8) {
                HStack(spacing: -6) {
                    ForEach(["Oats", "Salmon rice bowl", "Apple", "Almonds"], id: \.self) { n in
                        NoopFoodGroupTile(name: n, size: 26)
                            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                    }
                }
                Text("Last at 4:20 PM").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                Spacer()
                Text("See on Timeline").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(foodTone)
            }
        }
    }

    private func macro(_ name: String, _ v: Int, _ goal: Int, _ n: Nutrient) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(v)").font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                Text("/\(goal) g").font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
            }
            .monospacedDigit()
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule().fill(NoopMacroTone.color(n)).frame(width: geo.size.width * (drawn ? Double(v) / Double(goal) : 0))
                }
            }
            .frame(height: 5)
            Text(name).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
        }
    }

    private var hydration: some View {
        card(water) {
            header("drop.fill", water, "Water")
            HStack(alignment: .bottom, spacing: NoopSpace.s) {

                ZStack(alignment: .bottom) {
                    NoopTumblerShape().fill(Color.white.opacity(0.06))
                    NoopTumblerShape().fill(LinearGradient(colors: [NoopHTMLColor.blueLight, water], startPoint: .top, endPoint: .bottom))
                        .mask(alignment: .bottom) { Rectangle().frame(height: drawn ? 58 * 0.6 : 0) }
                    NoopTumblerShape().stroke(Color.white.opacity(0.25), lineWidth: 1)
                }
                .frame(width: 44, height: 58)
                VStack(alignment: .leading, spacing: 2) {
                    Text("1.5 L").font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                    Text("of 2.5 L").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                }
            }
            HStack(spacing: 6) {
                ForEach(["+250", "+500"], id: \.self) { a in
                    Text(a).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.blueLight)
                        .frame(maxWidth: .infinity).frame(height: 32)
                        .background(water.opacity(0.14), in: Capsule())
                }
            }
        }
    }

    private var alcohol: some View {
        card(alcoholTone) {
            header("wineglass.fill", alcoholTone, "Alcohol")
            Text("0").font(NoopHTMLFont.outfit(NoopType.title1, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
            + Text("  drinks").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
            Text("Dry for 4 days. Your HRV is up 9 ms on those nights.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private var caffeineCard: some View {
        card(caffeine) {
            header("cup.and.saucer.fill", caffeine, "Caffeine", "2 coffees")
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("180").font(NoopHTMLFont.outfit(NoopType.title1, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                Text("mg today").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                Spacer()
                Label("Last coffee by 3:15 PM", systemImage: "clock")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(caffeine)
            }
            NoopCaffeineCurve(doses: [(8.0, 95), (13.5, 85)], now: 17.5, cutoff: 15.25, bedtime: 23.25, tint: caffeine, drawn: drawn)
                .frame(height: 96)
            HStack {
                Text("7 AM"); Spacer(); Text("Noon"); Spacer(); Text("6 PM"); Spacer(); Text("Bed 11:15")
            }
            .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
            Text("About 45 mg will still be in you at bedtime. Under 50 mg is fine for your deep sleep.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var supplements: some View {
        card(supplement) {
            header("pills.fill", supplement, "Supplements", "Morning stack")
            ForEach([("Creatine", "5 g", "8:10 AM", true), ("Omega-3", "2 caps", "8:10 AM", true),
                     ("Vitamin D", "2,000 IU", "8:10 AM", true), ("Magnesium", "400 mg", "Before bed", false)], id: \.0) { item in
                HStack(spacing: NoopSpace.s) {
                    Image(systemName: item.3 ? "checkmark.circle.fill" : "circle")
                        .font(NoopHTMLFont.sans(NoopType.body, weight: .medium))
                        .foregroundStyle(item.3 ? supplement : NoopHTMLColor.chevronDim)
                    Text(item.0).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(item.3 ? NoopHTMLColor.ink : NoopHTMLColor.inkSoft)
                    Text(item.1).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                    Spacer()
                    Text(item.2).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(item.3 ? NoopHTMLColor.muted : supplement)
                }
                .frame(minHeight: 34)
            }
        }
    }

    private var effects: some View {
        card(nights) {
            header("moon.stars.fill", nights, "What moves your nights")
            ForEach([("Dinner after 9 PM", "−6 ms HRV", caffeine),
                     ("Coffee after 2 PM", "−14 min deep sleep", caffeine),
                     ("2.5 L of water", "+4 % recovery", supplement),
                     ("2+ drinks", "−11 ms HRV", alcoholTone)], id: \.0) { row in
                HStack {
                    Text(row.0).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
                    Spacer()
                    Text(row.1).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(row.2).monospacedDigit()
                }
                .frame(minHeight: 30)
            }
        }
    }
}

#endif
