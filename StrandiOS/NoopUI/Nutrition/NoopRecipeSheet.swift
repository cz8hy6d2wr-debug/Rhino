import SwiftUI
import WhoopStore

struct NoopRecipeSheet: View {

    var existing: FoodItemRow? = nil
    var onSaved: (FoodItemRow) -> Void

    @Environment(Repository.self) private var repo
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""

    @State private var picture: String?
    @State private var choosingPicture = false
    @State private var ingredients: [RecipeIngredient] = []
    @State private var makes = 1

    @State private var weightText = ""
    @FocusState private var weighing: Bool?
    @State private var route: Route?
    @State private var scanningBarcode = false
    @State private var saving = false

    @State private var editingIngredient: RecipeIngredient?
    @FocusState private var naming: Bool

    enum Route: Identifiable {
        case search, barcode(String), label([String]), describe
        var id: String {
            switch self {
            case .search: "search"
            case .barcode(let code): "barcode-\(code)"
            case .label: "label"
            case .describe: "describe"
            }
        }
    }

    private var today: String { NoopCycleDay.day() }
    private var whole: Nutrients { Recipe.total(ingredients) }
    private var serving: Nutrients { whole.scaled(by: 1 / Double(max(1, makes))) }
    private var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !ingredients.isEmpty && !saving }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.l) {
                hero.noopSheetEntrance(0)
                nameField.noopSheetEntrance(1)
                ingredientList.noopSheetEntrance(2)
                addRow.noopSheetEntrance(2)
                makesRow.noopSheetEntrance(3)
                if !ingredients.isEmpty { weightRow.noopSheetEntrance(3) }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, NoopSpace.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneToolbar($weighing)
        .noopSheetHeader {
            NoopSheetHeader(title: existing == nil ? String(localized: "New recipe") : String(localized: "Edit recipe"),
                            subtitle: String(localized: "Saved to My foods"), closeLabel: "Cancel") { dismiss() } trailing: {
                NoopSheetAction(title: "Save", enabled: canSave) { save() }
            }
        }
        .background(NoopCanvasFill())
        .preferredColorScheme(.dark)
        .sheet(item: $route) { r in picker(r) }
        .sheet(item: $editingIngredient) { item in
            NoopRecipeIngredientSheet(ingredient: item) { changed in
                withAnimation(NoopMotion.reveal) {
                    if let changed, let i = ingredients.firstIndex(where: { $0.id == item.id }) { ingredients[i] = changed }
                    else if changed == nil { ingredients.removeAll { $0.id == item.id } }
                }
            }
            .noopSheet()
        }
        .sheet(isPresented: $scanningBarcode) {
            NoopBarcodeScanSheet { code in
                scanningBarcode = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(450))
                    route = .barcode(code)
                }
            }
            .noopSheet([.large])
        }
        .onAppear(perform: load)
    }

    private var hero: some View {
        let kcal = serving[.energy] ?? serving.energyFromMacros
        return VStack(spacing: NoopSpace.s) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(kcal.rounded().formatted(.number.precision(.fractionLength(0))))
                    .font(NoopHTMLFont.outfit200(NoopType.title1 * 1.5)).tracking(-1.5).monospacedDigit()
                    .contentTransition(.numericText(value: kcal))
                    .foregroundStyle(ingredients.isEmpty ? NoopHTMLColor.faint : NoopHTMLColor.ink)
                Text("kcal").font(NoopHTMLFont.outfit(NoopType.body, weight: .light)).foregroundStyle(NoopHTMLColor.copy)
            }
            .animation(NoopMotion.quick, value: kcal)
            NoopMacroBar(nutrients: serving).frame(height: 10)
            HStack(spacing: NoopSpace.m) {
                ForEach([Nutrient.protein, .carbs, .fat], id: \.self) { n in
                    HStack(spacing: 5) {
                        Circle().fill(NoopMacroTone.color(n)).frame(width: 7, height: 7)
                        Text("\(Int((serving[n] ?? 0).rounded())) g \(NoopMacroTone.name(n))")
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                    }
                }
            }
            if makes > 1, !ingredients.isEmpty {
                Text("Per serving · whole recipe \(Int((whole[.energy] ?? whole.energyFromMacros).rounded())) kcal")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(NoopSpace.cardPadding)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    private var nameField: some View {
        HStack(spacing: NoopSpace.s) {

            Button { naming = false; choosingPicture = true } label: {
                ZStack(alignment: .bottomTrailing) {
                    if let shown = picture ?? NoopFoodPictures.chosen(id: existing?.id, name: name) ?? NoopFoodEmoji.icon(name) {
                        Image(shown).resizable().interpolation(.high).scaledToFit().padding(4)
                    } else {
                        Image(NoopFoodEmoji.generic(name)).resizable().interpolation(.high).scaledToFit().padding(4)
                    }
                    Image(systemName: "pencil.circle.fill")
                        .font(.system(size: 16))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(NoopHTMLColor.ink, Color.black.opacity(0.6))
                }
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
            }
            .buttonStyle(NoopHTMLPressStyle())
            .accessibilityLabel("Choose a picture")
            TextField("", text: $name, prompt: Text("Name it, like Protein shake").foregroundStyle(NoopHTMLColor.muted))
                .focused($naming)
                .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
                .submitLabel(.done)
                .accessibilityLabel("Recipe name")
        }
        .padding(.leading, NoopSpace.s)
        .padding(.trailing, NoopSpace.cardPadding)
        .frame(minHeight: 60)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .sheet(isPresented: $choosingPicture) {
            NoopFoodPicturePicker(current: picture ?? NoopFoodPictures.chosen(id: existing?.id, name: name)) { picked in
                picture = picked
            }
            .noopSheet()
        }
    }

    @ViewBuilder private var ingredientList: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            Text(ingredients.isEmpty ? "WHAT GOES IN" : "WHAT GOES IN · \(ingredients.count)")
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(1.2)
                .foregroundStyle(NoopHTMLColor.faint)
            if ingredients.isEmpty {
                Text("Scan a barcode or a label, search, or describe it all at once and Svea lists each ingredient.")
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(NoopSpace.cardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(ingredients.enumerated()), id: \.element.id) { i, item in
                        if i > 0 { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1).padding(.leading, NoopSpace.cardPadding) }
                        ingredientRow(item)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            }
        }
        .animation(NoopMotion.reveal, value: ingredients.map(\.id))
    }

    private func ingredientRow(_ item: RecipeIngredient) -> some View {
        let kcal = item.nutrients[.energy] ?? item.nutrients.energyFromMacros
        return HStack(spacing: NoopSpace.s) {
            Button { naming = false; editingIngredient = item } label: {
                HStack(spacing: NoopSpace.s) {
                    NoopFoodIcon(id: nil, name: item.name, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                            .lineLimit(2)
                        Text([item.brand, item.amount].compactMap { $0 }.joined(separator: " · "))
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).lineLimit(1)
                    }
                    Spacer(minLength: NoopSpace.xs)
                    Text("\(Int(kcal.rounded())) kcal").font(NoopHTMLFont.sans(NoopType.footnote)).monospacedDigit()
                        .foregroundStyle(NoopHTMLColor.copy)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopPlainHitStyle())
            .accessibilityHint("Change its amount or numbers")
            Button {
                NoopHaptics.play(.remove)
                ingredients.removeAll { $0.id == item.id }
            } label: {
                Image(systemName: "minus.circle.fill").font(.system(size: 20)).foregroundStyle(NoopHTMLColor.faint)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(item.name)")
        }
        .padding(.leading, NoopSpace.cardPadding)
        .padding(.trailing, NoopSpace.xxs)
        .frame(minHeight: 60)
    }

    private var addRow: some View {
        HStack(spacing: NoopSpace.xs) {
            addTile("Search", symbol: "magnifyingglass") { route = .search }
            addTile("Barcode", symbol: "barcode.viewfinder") { naming = false; scanningBarcode = true }
            NoopLabelScanButton(tile: true) { rows in route = .label(rows) }
            if CoachBriefScheduler.coachMasterEnabled {
                addTile("Describe", symbol: "sparkles") { route = .describe }
            }
        }
    }

    private func addTile(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            NoopRecipeAddTile(title: title, symbol: symbol)
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private var setWeight: Double? {
        Double(weightText.replacingOccurrences(of: ",", with: ".")).flatMap { $0 > 0 ? $0 : nil }
    }

    private var weightRow: some View {
        let summed = Recipe.summedGrams(ingredients)
        let whole = setWeight ?? (summed.grams > 0 ? summed.grams : nil)
        let perServing = whole.map { $0 / Double(max(1, makes)) }
        return VStack(alignment: .leading, spacing: NoopSpace.xs) {
            HStack(spacing: NoopSpace.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Total weight").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Text(setWeight != nil ? String(localized: "As you weighed it")
                         : summed.complete ? String(localized: "Its ingredients added up")
                         : String(localized: "Some ingredients have no weight"))
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
                Spacer()
                TextField("", text: $weightText,
                          prompt: Text(summed.grams > 0 ? "\(Int(summed.grams.rounded()))" : "–").foregroundStyle(NoopHTMLColor.inkSoft))
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($weighing, equals: true)
                    .font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).monospacedDigit().foregroundStyle(NoopHTMLColor.ink)
                    .frame(width: 90)
                    .accessibilityLabel("Total weight in grams")
                Text("g").font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.copy)
            }
            .padding(.horizontal, NoopSpace.cardPadding)
            .frame(minHeight: 64)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            HStack {
                if let perServing {
                    Text(makes == 1 ? String(localized: "The whole recipe is \(Int(perServing.rounded())) g")
                         : String(localized: "Each serving is \(Int(perServing.rounded())) g"))
                }
                Spacer()
                if setWeight != nil {
                    Button("Use the ingredients' weight") { weightText = ""; weighing = nil }
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.blueLight)
                        .frame(minHeight: 44)
                }
            }
            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            .padding(.horizontal, NoopSpace.xxs)
        }
    }

    private var makesRow: some View {
        HStack(spacing: NoopSpace.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Makes").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text(makes == 1 ? String(localized: "1 serving: you have it all") : String(localized: "\(makes) servings: each one is logged"))
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            }
            Spacer()
            NoopIconButton(systemImage: "minus", size: .small, label: "Fewer servings") { makes = max(1, makes - 1) }
                .disabled(makes == 1).opacity(makes == 1 ? 0.4 : 1)
            Text("\(makes)").font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).monospacedDigit()
                .frame(minWidth: 28).contentTransition(.numericText(value: Double(makes)))
            NoopIconButton(systemImage: "plus", size: .small, label: "More servings") { makes = min(20, makes + 1) }
        }
        .animation(NoopMotion.quick, value: makes)
        .sensoryFeedback(.selection, trigger: makes)
        .padding(.horizontal, NoopSpace.cardPadding)
        .frame(minHeight: 64)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    @ViewBuilder private func picker(_ r: Route) -> some View {
        switch r {
        case .search:
            NoopRecipeSearchSheet { foods in
                withAnimation(NoopMotion.reveal) { ingredients += foods.map(Recipe.ingredient) }
            }
            .environment(repo).noopSheet()
        case .barcode(let code):
            NoopFoodSheet(day: today, startingScan: .barcode(code), pickIngredient: add).environment(repo).noopSheet()
        case .label(let rows):
            NoopFoodSheet(day: today, startingScan: .label(rows), pickIngredient: add).environment(repo).noopSheet()
        case .describe:
            NoopFoodAISheet(day: today, pickItems: { items in
                withAnimation(NoopMotion.reveal) { ingredients += items.map(Recipe.ingredient) }
            })
            .environment(repo).noopSheet()
        }
    }

    private func add(_ draft: FoodDraft) {
        withAnimation(NoopMotion.reveal) { ingredients.append(Recipe.ingredient(draft)) }
    }

    private func load() {
        #if DEBUG

        if CommandLine.arguments.contains("--noop-recipe-sample"), ingredients.isEmpty {
            name = "Protein shake"
            ingredients = [
                RecipeIngredient(name: "Banana", amount: "2 × 1 medium", grams: 236, nutrients: Nutrients([.energy: 210, .protein: 2.6, .carbs: 54, .fat: 0.8]), source: "usda", serving: "1 medium", count: 2),
                RecipeIngredient(name: "Walnuts", amount: "4 walnuts", grams: 16, nutrients: Nutrients([.energy: 105, .protein: 2.4, .carbs: 2.2, .fat: 10.4]), source: "svea"),
                RecipeIngredient(name: "Oats", amount: "40 g", grams: 40, nutrients: Nutrients([.energy: 150, .protein: 5, .carbs: 27, .fat: 2.6]), source: "usda"),
                RecipeIngredient(name: "Almond milk", brand: "Alpro", amount: "250 ml", grams: 250, nutrients: Nutrients([.energy: 33, .protein: 1, .carbs: 0, .fat: 2.8]), source: "off"),
                RecipeIngredient(name: "Mountain honey", amount: "1 tbsp", grams: 21, nutrients: Nutrients([.energy: 64, .carbs: 17]), source: "svea"),
            ]

            if CommandLine.arguments.contains("--noop-recipe-batch") { makes = 2; weightText = "500" }
        }
        #endif
        #if DEBUG
        if CommandLine.arguments.contains("--noop-recipe-search") {
            Task { @MainActor in try? await Task.sleep(for: .milliseconds(600)); route = .search }
        }
        if CommandLine.arguments.contains("--noop-recipe-ingredient"), let first = ingredients.first {
            Task { @MainActor in try? await Task.sleep(for: .milliseconds(600)); editingIngredient = first }
        }
        #endif
        guard let existing, ingredients.isEmpty else { return }
        name = existing.name
        ingredients = existing.ingredients ?? []
        makes = Recipe.makes(existing)
        weightText = Recipe.setWeight(existing).map { String(Int($0.rounded())) } ?? ""
    }

    private func save() {
        guard canSave else { return }
        saving = true
        var item = Recipe.item(id: existing?.id ?? "food-recipe-" + UUID().uuidString, name: name, ingredients: ingredients,
                               makes: makes, createdAt: existing?.createdAt ?? Int(Date().timeIntervalSince1970),
                               totalGrams: setWeight)
        if let existing {
            item.favorite = existing.favorite
            item.lastUsed = existing.lastUsed
            item.useCount = existing.useCount
        }
        if let picture { NoopFoodPictures.set(picture, id: item.id, name: item.name) }
        Task {
            await repo.saveFoodItem(item)
            NoopHaptics.play(.save)
            onSaved(item)
            dismiss()
        }
    }
}

struct NoopRecipeAddTile: View {
    let title: String
    let symbol: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
        }
        .foregroundStyle(NoopHTMLColor.ink)
        .frame(maxWidth: .infinity, minHeight: 72)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }
}
