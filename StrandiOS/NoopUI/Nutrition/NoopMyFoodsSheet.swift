import SwiftUI
import WhoopStore

struct NoopMyFoodsSheet: View {
    let day: String
    @Environment(Repository.self) private var repo
    @Environment(\.dismiss) private var dismiss

    enum List: Int, CaseIterable { case favourites, meals, custom, memory
        var title: String {
            switch self { case .favourites: String(localized: "Favourites"); case .meals: String(localized: "Meals"); case .custom: String(localized: "Yours"); case .memory: String(localized: "Biscuit") }
        }
    }

    @State private var list: List = .favourites
    @State private var items: [FoodItemRow] = []
    @State private var loaded = false
    @State private var justLogged: String?

    @State private var recipe: RecipeEdit?

    @State private var logging: FoodItemRow?

    @State private var choosingPicture: FoodItemRow?
    @State private var pictureVersion = 0

    @State private var page: FoodItemRow?
    @State private var query = ""

    @State private var makingFood = false

    #if DEBUG
    @MainActor private static var debugRecipeOpened = false
    #endif

    struct RecipeEdit: Identifiable {
        var item: FoodItemRow?
        var id: String { item?.id ?? "new" }
    }

    private var shown: [FoodItemRow] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.isEmpty else {

            return items.filter { $0.name.localizedCaseInsensitiveContains(q) || ($0.brand ?? "").localizedCaseInsensitiveContains(q) }
                .sorted { ($0.lastUsed ?? $0.createdAt) > ($1.lastUsed ?? $1.createdAt) }
        }
        return listed
    }

    private var listed: [FoodItemRow] {
        switch list {
        case .favourites: items.filter(\.favorite).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .meals: items.filter { $0.source == "recipe" }.sorted { ($0.lastUsed ?? $0.createdAt) > ($1.lastUsed ?? $1.createdAt) }
        case .custom: items.filter { ["custom", "label"].contains($0.source) }.sorted { $0.createdAt > $1.createdAt }
        case .memory: items.filter { $0.source == FoodLog.memorySource }.sorted { ($0.lastUsed ?? 0) > ($1.lastUsed ?? 0) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.m) {
                Text(counts).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .padding(.top, -NoopSpace.xs)
                HStack(spacing: NoopSpace.xs) {
                    Image(systemName: "magnifyingglass").foregroundStyle(NoopHTMLColor.muted)
                    TextField("", text: $query, prompt: Text("Search my foods").foregroundStyle(NoopHTMLColor.muted))
                        .autocorrectionDisabled()
                        .font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.ink)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(NoopHTMLColor.muted).frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain).accessibilityLabel("Clear search")
                    }
                }
                .padding(.leading, NoopSpace.cardPadding)
                .frame(minHeight: 48)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                if query.isEmpty {
                    NoopTabs(options: List.allCases.map { ($0.title, $0) }, selection: $list)
                }
                if query.isEmpty, list == .meals {
                    Button { recipe = RecipeEdit(item: nil) } label: {
                        NoopRecipeAddTile(title: "New recipe", symbol: "plus")
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .transition(.opacity)
                }
                if query.isEmpty, list == .custom {
                    Button { makingFood = true } label: {
                        NoopRecipeAddTile(title: "New custom food", symbol: "plus")
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .transition(.opacity)
                }
                if loaded && shown.isEmpty {
                    empty
                        .transition(.opacity)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { i, item in
                            if i > 0 { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1).padding(.leading, NoopSpace.cardPadding) }
                            row(item)
                        }
                    }
                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                    .id(list)
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, NoopSpace.xxl)
            .noopAnimation(NoopMotion.swap, value: list)
        }
        .noopSheetHeader { NoopSheetHeader(title: "My foods") { dismiss() } }
        .background(NoopCanvasFill())
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: list)
        .task {
            await reload()
            #if DEBUG

            if CommandLine.arguments.contains("--noop-custom-food"), !Self.debugRecipeOpened {
                Self.debugRecipeOpened = true
                list = .custom; makingFood = true
            }
            if CommandLine.arguments.contains("--noop-recipe-page"), !Self.debugRecipeOpened,
               let first = items.first(where: { $0.source == Recipe.source && $0.ingredients?.isEmpty == false }) {
                Self.debugRecipeOpened = true
                list = .meals; page = first
            }
            if CommandLine.arguments.contains("--noop-recipe"), !Self.debugRecipeOpened {
                Self.debugRecipeOpened = true
                list = .meals; recipe = RecipeEdit(item: nil)
            }
            #endif
        }
        .sheet(item: $recipe) { edit in
            NoopRecipeSheet(existing: edit.item) { _ in Task { await reload() } }
                .environment(repo).noopSheet()
        }
        .sheet(isPresented: $makingFood) {
            NoopFoodSheet(day: day, onDone: { _ in Task { await reload() } }, customOnly: true)
                .environment(repo).noopSheet()
        }
        .sheet(item: $page) { item in
            NoopRecipePage(recipe: item,
                           onEdit: { then { recipe = RecipeEdit(item: item) } },
                           onLog: { then { logging = item } })
                .noopSheet()
        }
        .sheet(item: $choosingPicture) { item in
            NoopFoodPicturePicker(current: NoopFoodPictures.chosen(id: item.id, name: item.name)) { picked in
                NoopFoodPictures.set(picked, id: item.id, name: item.name)
                pictureVersion += 1
            }
            .noopSheet()
        }
        .sheet(item: $logging) { item in

            NoopFoodAISheet(day: day, initialItems: [FoodAI.Item(candidate: FoodCandidate(item))],
                            onDone: { Task { await reload() } })
                .environment(repo).noopSheet()
        }
    }

    private var counts: String {
        let fav = items.filter(\.favorite).count
        let recipes = items.filter { $0.source == Recipe.source }.count
        let foods = items.count - recipes
        return [fav == 1 ? String(localized: "1 favourite") : String(localized: "\(fav) favourites"),
                recipes == 1 ? String(localized: "1 recipe") : String(localized: "\(recipes) recipes"),
                foods == 1 ? String(localized: "1 food") : String(localized: "\(foods) foods")].joined(separator: " · ")
    }

    private var empty: some View {
        let byList: String = switch list {
        case .favourites: String(localized: "Tap the star on any food to keep it here.")
        case .meals: String(localized: "Make your shake or dish from its ingredients, or log two or more foods and Save as a meal.")
        case .custom: String(localized: "Make a food with every number on its label, or scan one: it's kept here.")
        case .memory: String(localized: "When Biscuit's AI works out a food for you, Biscuit remembers it here. Next time it's logged straight away, with no AI.")
        }
        let line = query.trimmingCharacters(in: .whitespaces).isEmpty ? byList : String(localized: "Nothing kept matches that.")

        return VStack(spacing: NoopSpace.s) {
            Image(systemName: list == .favourites ? "star" : list == .meals ? "square.stack" : list == .custom ? "square.and.pencil" : "sparkles")
                .font(NoopHTMLFont.sans(NoopType.title2, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.aqua)
                .frame(width: 64, height: 64)
                .background(NoopHTMLColor.aqua.opacity(0.12), in: Circle())
            Text(line.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.subhead))
                .foregroundStyle(NoopHTMLColor.copy)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, NoopSpace.xxl * 3)
        .padding(.horizontal, NoopSpace.xl)
    }

    private func row(_ item: FoodItemRow) -> some View {
        let kcal = item.nutrients[.energy] ?? item.nutrients.energyFromMacros
        let logged = justLogged == item.id
        return HStack(spacing: NoopSpace.s) {

            Button {
                if item.source == Recipe.source, item.ingredients?.isEmpty == false { page = item } else { log(item) }
            } label: {
                HStack(spacing: NoopSpace.s) {

                    NoopFoodIcon(id: item.id, name: item.name, size: 44)
                        .id("\(item.id)-\(pictureVersion)")
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "pencil.circle.fill")
                                .font(.system(size: 15))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(NoopHTMLColor.ink, Color.black.opacity(0.65))
                                .offset(x: 3, y: 3)
                        }
                        .contentShape(Rectangle())
                        .highPriorityGesture(TapGesture().onEnded { choosingPicture = item })
                        .accessibilityAction(named: "Choose picture") { choosingPicture = item }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name)
                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.ink)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text("\(Int(kcal.rounded()).formatted()) kcal")
                                .monospacedDigit()
                            if let serving = item.servings.first?.label {
                                Text("·")
                                Text(serving).lineLimit(1)
                            }
                        }
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                        NoopMacroBar(nutrients: item.nutrients).frame(width: 120, height: 3)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: logged ? "checkmark.circle.fill" : "plus.circle")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(logged ? NoopHTMLColor.green : NoopHTMLColor.blueLight)
                        .contentTransition(.symbolEffect(.replace))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopPlainHitStyle())
            .accessibilityLabel("Log \(item.name), \(Int(kcal.rounded())) kilocalories")
            Button { toggleFavourite(item) } label: {
                Image(systemName: item.favorite ? "star.fill" : "star")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(item.favorite ? NoopHTMLColor.warm : NoopHTMLColor.faint)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(NoopPlainHitStyle())
            .accessibilityLabel(item.favorite ? "Remove from favourites" : "Add to favourites")
        }
        .padding(.leading, NoopSpace.cardPadding)
        .padding(.trailing, NoopSpace.xs)
        .padding(.vertical, 8)
        .contextMenu {
            Button { toggleFavourite(item) } label: {
                Label(item.favorite ? String(localized: "Remove from favourites") : String(localized: "Add to favourites"), systemImage: item.favorite ? "star.slash" : "star")
            }
            if item.source == Recipe.source, item.ingredients?.isEmpty == false {
                Button { recipe = RecipeEdit(item: item) } label: { Label("Edit recipe", systemImage: "pencil") }
                Button { logging = item } label: { Label("Log a part of it", systemImage: "chart.pie") }
            }
            Button { choosingPicture = item } label: { Label("Choose picture", systemImage: "photo") }
            if !["usda", "bls", "dish", "off"].contains(item.source) {
                Button(role: .destructive) { delete(item) } label: { Label("Delete", systemImage: "trash") }
            }
        }
    }

    private func reload() async {
        let all = await repo.foodLibrary()
        noopWithAnimation(NoopMotion.reveal) {
            items = all
            loaded = true
        }
    }

    private func log(_ item: FoodItemRow) {
        let first = item.servings.first
        let draft = FoodDraft(name: item.name, brand: item.brand, serving: first?.label, servings: 1, grams: first?.grams,
                              nutrients: item.nutrients, source: item.source, barcode: item.barcode, foodId: item.id)
        NoopHaptics.play(.save)
        noopWithAnimation(NoopMotion.pop) { justLogged = item.id }
        Task {
            _ = await repo.addFood(draft, day: day, start: NoopCycleDay.logMoment(onDay: day))
            await reload()
            try? await Task.sleep(for: .seconds(1.6))
            if justLogged == item.id { noopWithAnimation(NoopMotion.fade) { justLogged = nil } }
        }
    }

    private func then(_ next: @escaping () -> Void) {
        page = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            next()
        }
    }

    private func toggleFavourite(_ item: FoodItemRow) {
        var changed = item
        changed.favorite.toggle()
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            noopWithAnimation(NoopMotion.pop) { items[i] = changed }
        }
        Task { await repo.saveFoodItem(changed) }
    }

    private func delete(_ item: FoodItemRow) {
        noopWithAnimation(NoopMotion.reveal) { items.removeAll { $0.id == item.id } }
        Task { await repo.deleteFoodItem(id: item.id) }
        NoopFoodPhotos.remove(for: item.id)
    }
}
