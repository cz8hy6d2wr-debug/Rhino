import SwiftUI
import PhotosUI
import WhoopStore

struct NoopFoodAISheet: View {
    let day: String

    var startingAt: Date? = nil

    var startingText = ""

    var initialItems: [FoodAI.Item] = []

    var unknown: [String] = []
    var onDone: () -> Void = {}

    var startingPhoto: UIImage? = nil

    var pickItems: (([FoodAI.Item]) -> Void)? = nil

    var showsAllKinds = false

    var editingEntry: (entry: LogEntryRow, food: FoodLogRow)? = nil

    var startingScan: NoopFoodCameraResult? = nil

    private enum Step { case find, review }

    @Environment(Repository.self) private var repo
    @Environment(\.dismiss) private var dismiss

    @State private var step: Step = .find
    @State private var text = ""

    @State private var typedCount: Double?

    @State private var items: [FoodAI.Item] = []
    @State private var missing: [String] = []
    @State private var results: [FoodCandidate] = []

    @State private var resultsFor = ""
    @State private var searchTask: Task<Void, Never>?
    @State private var opened: Set<String> = []

    @State private var found: [UUID: FoodCandidate] = [:]
    @State private var kinds: [UUID: [FoodAI.Item]] = [:]
    @State private var suggestions = FoodSuggestions()
    @State private var recents: [FoodItemRow] = []
    @State private var at = Date()
    @State private var scanning = false
    @State private var cameraMode: NoopFoodCameraMode?
    @State private var labelFor: String?
    @State private var barcodes: [String: String] = [:]
    @State private var makingRecipe = false
    @State private var thinking = false
    @State private var failure: String?
    @State private var photo: PhotosPickerItem?
    @State private var pendingPhoto: UIImage?
    @State private var editing: FoodAI.Item?
    @State private var amountFor: FoodAI.Item?

    @State private var partAmount: NoopFoodPartTarget?
    @State private var details: NoopFoodDetailsTarget?
    @State private var showingTotals = false

    @State private var lookingUp = false

    @State private var committing = false

    @State private var recognizing: (image: UIImage?, words: String)?

    @State private var photos: [UIImage] = []
    @State private var photoOf: [UUID: UIImage] = [:]

    @State private var describing = false

    @State private var photoNote = ""
    @FocusState private var typing: Bool
    @FocusState private var noting: Bool

    private var total: Nutrients { Nutrients.total(items.map(\.nutrients)) }
    private var kcal: Double { items.reduce(0) { $0 + $1.kcal } }
    private var moment: Date { at }
    private var isEditing: Bool { editingEntry != nil }

    private var importedFrom: String? {
        editingEntry.flatMap { OtherAppMeals.isImported($0.entry.id) ? ($0.food.brand ?? String(localized: "another app")) : nil }
    }
    private var mealWord: String { FoodLog.mealName(at: moment).noopLocalized }
    private var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Group {
            switch step {
            case .find: findStep.transition(.opacity)
            case .review: reviewStep.transition(.opacity)
            }
        }
        .noopSheetHeader {
            NoopSheetHeader(title: headerTitle,
                            subtitle: pickItems != nil ? nil : "\(mealWord) · \(moment.formatted(date: .omitted, time: .shortened))",
                            closeLabel: "Cancel") { dismiss() } trailing: {
                if step == .review, !isEditing {
                    NoopSheetAction(title: "Add more") {
                        noopWithAnimation(NoopMotion.settle) { step = .find }
                        typing = true
                    }
                }
            }
        }
        .background(NoopCanvasFill())
        .preferredColorScheme(.dark)
        .noopAnimation(NoopMotion.settle, value: step)
        .noopAnimation(NoopMotion.reveal, value: items)
        .noopAnimation(NoopMotion.reveal, value: thinking)
        .onAppear(perform: start)
        .onChange(of: text) { _, words in search(words) }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { attach(image) }
                photo = nil
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            NoopFoodCamera(canPhotograph: FoodAI.canPhotograph, startMode: cameraMode ?? .barcode) { result in
                scanning = false
                camera(result)
            }
        }
        .sheet(isPresented: $makingRecipe) {
            NoopRecipeSheet { _ in }
                .environment(repo)
                .noopSheet()
        }
        .sheet(item: $editing) { item in
            NoopFoodAIEditSheet(item: item) { fixed in
                if let i = items.firstIndex(where: { $0.id == fixed.id }) { items[i] = fixed }
            }
            .noopSheet([.medium, .large])
        }
        .sheet(item: $amountFor) { item in amountPanel(item) }
        .sheet(item: $partAmount) { target in partPanel(target) }
        .sheet(item: $details) { target in
            NoopFoodDetailsSheet(item: target.item, food: target.food, day: NoopCycleDay.day(for: at),
                                 actionTitle: target.food == nil ? String(localized: "Done") : String(localized: "Pick")) {
                details = nil
                if let food = target.food { addFound(food, title: target.item.name) }
            }
            .environment(repo)
            .noopSheet()
        }
        .sheet(isPresented: $showingTotals) {
            NoopNutritionFactsSheet(total: total).noopSheet()
        }
        .task {
            if let startingPhoto, pendingPhoto == nil { attach(startingPhoto) }
            if let startingScan { camera(startingScan) }
            guard !isEditing, pickItems == nil else { return }
            suggestions = await repo.foodSuggestions(day: day, at: at)
            recents = await repo.foodLibrary()
        }
    }

    private var headerTitle: String {
        if pickItems != nil { return String(localized: "Add ingredients") }
        if isEditing { return String(localized: "Edit food") }
        return step == .find ? String(localized: "Find food") : String(localized: "Log food")
    }

    private func start() {
        at = editingEntry?.entry.start.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? startingAt ?? Date()
        if let editingEntry {
            items = [FoodAI.Item(logged: editingEntry.food)]
            step = .review
            return
        }
        if !initialItems.isEmpty || !unknown.isEmpty {
            items = initialItems
            missing = unknown
            step = initialItems.isEmpty ? .find : .review
            if let first = unknown.first { text = first }
            return
        }
        let parts = MealReader.parts(startingText)
        if parts.count > 1 {

            Task { await read(startingText) }
        } else if let one = parts.first {
            typedCount = one.count
            text = one.food
        } else {
            text = startingText
        }
        typing = startingText.isEmpty && startingScan == nil && startingPhoto == nil
    }

    private var findStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.cardGap) {
                searchField
                if !items.isEmpty || !missing.isEmpty { tray }
                if lookingUp { lookingUpRow.transition(.opacity) }
                if let pendingPhoto { photoCard(pendingPhoto) }
                if let recognizing { recognizingRow(recognizing).transition(.opacity.combined(with: .scale(scale: 0.97))) }
                if let failure {
                    Text(failure)
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.warm)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if query.count < 2 {
                    if pickItems == nil, pendingPhoto == nil { startCards }
                } else {
                    resultGroups
                    if resultsFor == query, results.isEmpty, !thinking { notFound(query) }
                }
            }
            .padding(.horizontal, NoopSpace.gutter)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, 120)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if !items.isEmpty {
                NoopActionButton(title: pickItems != nil ? addTitle : nextTitle,
                                 systemImage: pickItems != nil ? "plus" : "arrow.right", enabled: !committing) {
                    if pickItems != nil { add() } else {
                        typing = false
                        noopWithAnimation(NoopMotion.settle) { step = .review }
                    }
                }
                .padding(.horizontal, NoopSpace.gutter)
                .padding(.bottom, NoopSpace.s)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
    }

    private var nextTitle: String {
        let k = Int(kcal.rounded()).formatted()
        return items.count == 1 ? String(localized: "Next · 1 food · \(k) kcal") : String(localized: "Next · \(items.count) foods · \(k) kcal")
    }

    private var searchField: some View {
        HStack(spacing: NoopSpace.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(NoopHTMLColor.copy)
            TextField("", text: $text, prompt: Text("Search foods, or type a meal").foregroundStyle(NoopHTMLColor.muted))
                .focused($typing)
                .font(NoopHTMLFont.sans(NoopType.body))
                .foregroundStyle(NoopHTMLColor.ink)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit(submit)
            if !text.isEmpty {
                Button {
                    text = ""
                    typing = true
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(NoopHTMLColor.muted)
                        .frame(width: 32, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(NoopPlainHitStyle())
                .accessibilityLabel("Clear")
            }
            if FoodAI.canPhotograph {
                PhotosPicker(selection: $photo, matching: .images) {
                    Image(systemName: "photo").font(.system(size: 16, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
                        .frame(width: 36, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Photo of the plate")
            }
            Button {
                typing = false
                labelFor = nil
                cameraMode = .barcode
                scanning = true
            } label: {
                Image(systemName: "barcode.viewfinder").font(.system(size: 18, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.07), in: Circle())
            }
            .buttonStyle(NoopHTMLPressStyle())
            .accessibilityLabel("Scan a barcode or label")
        }
        .padding(.leading, NoopSpace.m)
        .padding(.trailing, NoopSpace.xs)
        .frame(minHeight: 56)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    private var tray: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: NoopSpace.xs) {
                ForEach(items) { item in
                    HStack(spacing: 6) {
                        NoopFoodIcon(id: nil, name: item.name, size: 22)
                        Text(item.servings == 1 ? item.name : "\(item.servings.formatted(.number.precision(.fractionLength(0...2)))) × \(item.name)")
                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.ink)
                            .lineLimit(1)
                            .frame(maxWidth: 170, alignment: .leading)
                        Button { remove(item) } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(NoopHTMLColor.copy)
                                .frame(width: 28, height: 36).contentShape(Rectangle())
                        }
                        .buttonStyle(NoopPlainHitStyle())
                        .accessibilityLabel("Take \(item.name) out")
                    }
                    .padding(.leading, 8)
                    .frame(height: 38)
                    .background(Color.white.opacity(0.09), in: Capsule())
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
                ForEach(missing, id: \.self) { name in
                    Button { text = name } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "questionmark").font(.system(size: 11, weight: .bold)).foregroundStyle(NoopHTMLColor.warm)
                            Text(name).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.warm)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .background(NoopHTMLColor.warm.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityHint("Searches it again")
                }
            }
        }
        .scrollClipDisabled()
    }

    private enum Shelf: String, CaseIterable { case yours, common, packaged }

    private func shelf(_ food: FoodCandidate) -> Shelf {
        if food.id.hasPrefix("food-") { return .yours }
        return ["usda", "bls", "dish"].contains(food.source) ? .common : .packaged
    }

    private func shelfTitle(_ s: Shelf) -> String {
        switch s {
        case .yours: String(localized: "Your foods")
        case .common: String(localized: "Everyday foods")
        case .packaged: String(localized: "Packaged")
        }
    }

    @ViewBuilder private var resultGroups: some View {
        ForEach(Shelf.allCases, id: \.self) { s in
            let foods = results.filter { shelf($0) == s }
            if !foods.isEmpty {
                let open = opened.contains(s.rawValue)
                let shown = Array(foods.prefix(open ? 25 : 6))
                let names = MealReader.kinds(shown.map(\.name), typed: FoodDatabase.terms(query))
                VStack(alignment: .leading, spacing: NoopSpace.headerToCard) {
                    NoopSectionLabel(shelfTitle(s))
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, food in
                            if index > 0 { divider }
                            resultRow(food, title: NoopFoodSheet.shortName(food, kind: names[index], typed: FoodDatabase.terms(query)))
                        }
                        if foods.count > 6 {
                            divider
                            Button {
                                noopWithAnimation(NoopMotion.settle) {
                                    if open { opened.remove(s.rawValue) } else { opened.insert(s.rawValue) }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Text((open ? "Show fewer" : "See more").noopLocalized)
                                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .bold))
                                }
                                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.blueLight)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(NoopPlainHitStyle())
                        }
                    }
                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                }
                .padding(.top, NoopSpace.xs)
            }
        }
    }

    private func resultRow(_ food: FoodCandidate, title: String) -> some View {
        let picked = found.values.contains { $0.id == food.id }
        let serving = food.servings[food.usualServing]
        let factor = serving.grams.flatMap { g in food.servings[0].grams.map { g / max($0, 0.0001) } } ?? 1
        return HStack(spacing: NoopSpace.s) {
            Button { details = NoopFoodDetailsTarget(item: FoodAI.Item(candidate: food).named(title), food: food) } label: {
                HStack(spacing: NoopSpace.s) {

                    foodPicture(food, name: title, size: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(title)
                                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                                .lineLimit(1)
                            NoopFoodTrustMark(source: food.source)
                        }
                        Text("\(Int((food.kcalPerReference * factor).rounded())) kcal · \(NoopFoodWords.amount(serving: serving.label, grams: serving.grams))")
                            .font(NoopHTMLFont.sans(NoopType.caption))
                            .foregroundStyle(NoopHTMLColor.copy)
                            .monospacedDigit()
                            .lineLimit(1)
                        if let brand = food.brand, !brand.isEmpty {
                            Text(brand).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopPlainHitStyle())
            .accessibilityHint("Shows what is in it")
            Button { addFound(food, title: title) } label: {
                Image(systemName: picked ? "checkmark" : "plus")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(picked ? NoopHTMLColor.aquaInk : NoopHTMLColor.ink)
                    .frame(width: 34, height: 34)
                    .background(picked ? NoopHTMLColor.aqua : Color.white.opacity(0.09), in: Circle())
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NoopHTMLPressStyle())
            .accessibilityLabel(picked ? "Picked" : "Pick \(title)")
        }
        .padding(.leading, NoopSpace.cardPadding)
        .padding(.trailing, NoopSpace.xs)
        .frame(minHeight: 60)
    }

    @ViewBuilder private func foodPicture(_ food: FoodCandidate, name: String, size: CGFloat) -> some View {
        if food.imageURL != nil, !NoopFoodIcon.knows(name) {
            NoopPackPicture(url: food.imageURL, localID: food.id.hasPrefix("food-") ? food.id : nil, fallbackSymbol: "fork.knife",
                            name: name, side: size)
        } else {
            NoopFoodIcon(id: food.id.hasPrefix("food-") ? food.id : nil, name: name, size: size)
        }
    }

    private func notFound(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            Text("\u{201C}\(name)\u{201D} is not in any list yet.")
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.copy)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: NoopSpace.xs) {
                    if FoodAI.canAsk {
                        NoopChip(title: "Ask Svea", systemImage: "sparkle", isOn: false) { estimate(name) }
                    }
                    NoopChip(title: "Scan label", systemImage: "text.viewfinder", isOn: false) {
                        labelFor = name
                        cameraMode = .label
                        scanning = true
                    }
                    NoopChip(title: "Type it", systemImage: "square.and.pencil", isOn: false) { typeIt(name) }
                }
            }
            .modifier(NoopCardScroll())
        }
        .padding(NoopSpace.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    private var divider: some View {
        Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5).padding(.leading, 64)
    }

    private func photoCard(_ image: UIImage) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(alignment: .top, spacing: NoopSpace.s) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("What is it?".noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text("A few words help Svea: the dish, what is in it, the menu's numbers.".noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button {
                    pendingPhoto = nil
                    photoNote = ""
                } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(NoopHTMLColor.muted)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(NoopPlainHitStyle())
                .accessibilityLabel("Remove photo")
            }
            TextField("", text: $photoNote, prompt: Text("Beetroot khachapuri, half eaten").foregroundStyle(NoopHTMLColor.muted),
                      axis: .vertical)
                .focused($noting)
                .lineLimit(1...3)
                .font(NoopHTMLFont.sans(NoopType.body))
                .foregroundStyle(NoopHTMLColor.ink)
                .padding(.horizontal, NoopSpace.s)
                .frame(minHeight: 48)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                .submitLabel(.go)
                .onSubmit(estimatePhoto)
            NoopActionButton(title: "Estimate", systemImage: "sparkles", size: .medium, enabled: !thinking) { estimatePhoto() }
        }
        .padding(NoopSpace.cardPadding)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    private var lookingUpRow: some View {
        HStack(spacing: NoopSpace.s) {
            ProgressView().tint(NoopHTMLColor.blueLight)
            Text("Looking up the barcode…".noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
        }
        .padding(NoopSpace.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    private func recognizingRow(_ r: (image: UIImage?, words: String)) -> some View {
        HStack(spacing: NoopSpace.s) {
            ZStack {
                if let image = r.image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous).fill(Color.black.opacity(0.45)))
                } else {
                    RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous).fill(Color.white.opacity(0.07))
                        .frame(width: 48, height: 48)
                }
                ProgressView().tint(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text((r.image == nil ? "Estimating" : "Recognizing foods").noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                if !r.words.isEmpty {
                    Text(r.words).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(NoopSpace.s)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var againFoods: (title: String, foods: [FoodLogRow])? {
        if let usual = suggestions.usual { return (String(localized: "Your usual \(usual.meal.lowercased())"), usual.foods) }
        guard !suggestions.yesterday.isEmpty else { return nil }
        return (String(localized: "Same as yesterday's \(FoodLog.mealName(at: at).lowercased())"), suggestions.yesterday)
    }

    private var usualNow: [FoodItemRow] {
        let score = suggestions.score
        return recents.filter { score[FoodRanker.key($0.name)] != nil }
            .sorted { score[FoodRanker.key($0.name)]! > score[FoodRanker.key($1.name)]! }
            .prefix(6).map { $0 }
    }

    private var startButtons: some View {
        HStack(spacing: NoopSpace.s) {
            startButton("Scan", "barcode.viewfinder") {
                typing = false
                labelFor = nil
                cameraMode = .barcode
                scanning = true
            }
            if FoodAI.canPhotograph {
                startButton("Photo", "camera") {
                    typing = false
                    cameraMode = .photo
                    scanning = true
                }
            }
            if FoodAI.canAsk {
                startButton("Describe", "text.bubble") {
                    describing = true
                    typing = true
                }
            }
        }
    }

    private func startButton(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
            }
            .frame(maxWidth: .infinity, minHeight: 76)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    @ViewBuilder private var startCards: some View {
        startButtons
        if describing {
            Label("Say what you ate, then press Return. Svea estimates it.".noopLocalized, systemImage: "sparkles")
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(NoopHTMLColor.blueLight)
        }
        if let again = againFoods {
            Button {
                NoopHaptics.play(.tick)
                items += again.foods.map(FoodAI.Item.init(logged:))
            } label: {
                HStack(spacing: NoopSpace.s) {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.08), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(again.title).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        let k = again.foods.reduce(0) { $0 + ($1.nutrients[.energy] ?? $1.nutrients.energyFromMacros) }
                        Text("\(again.foods.map(\.name).formatted(.list(type: .and))) · \(Int(k.rounded())) kcal")
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "plus").font(.system(size: 13, weight: .bold)).foregroundStyle(NoopHTMLColor.copy)
                }
                .padding(NoopSpace.cardPadding)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            }
            .buttonStyle(NoopHTMLPressStyle())
        }
        if !usualNow.isEmpty {
            NoopSectionLabel("Usually around now").padding(.top, NoopSpace.xs)
            VStack(spacing: 0) {
                ForEach(Array(usualNow.enumerated()), id: \.element.id) { index, food in
                    if index > 0 { divider }
                    resultRow(FoodCandidate(food), title: food.name)
                }
            }
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        }
        Button { typing = false; makingRecipe = true } label: {
            HStack(spacing: NoopSpace.s) {
                Image(systemName: "square.stack.3d.up").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.08), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Make a recipe").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Text("Your shake or dish, from its ingredients").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
                Spacer()
                Image(systemName: "chevron.right").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold)).foregroundStyle(NoopHTMLColor.chevronDim)
            }
            .padding(.horizontal, NoopSpace.cardPadding)
            .frame(minHeight: 60)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        }
        .buttonStyle(NoopHTMLPressStyle())
        .padding(.top, NoopSpace.xs)
    }

    private var reviewStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.cardGap) {
                if !photos.isEmpty { photoStrip }
                ForEach(items) { item in
                    card(item).transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                }
                ForEach(missing, id: \.self) { name in
                    Button {
                        text = name
                        noopWithAnimation(NoopMotion.settle) { step = .find }
                    } label: {
                        Label(String(localized: "Find \u{201C}\(name)\u{201D}"), systemImage: "magnifyingglass")
                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.warm)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .padding(.horizontal, NoopSpace.cardPadding)
                            .background(NoopHTMLColor.warm.opacity(0.10), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                }
                if pickItems == nil { whenRow }
                if let importedFrom {
                    Text(String(localized: "Logged in \(importedFrom). Change or delete it there, and Aura follows."))
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, NoopSpace.s)
                } else if isEditing {
                    NoopActionButton(title: "Delete", systemImage: "trash", variant: .destructive) { delete() }
                        .padding(.top, NoopSpace.s)
                }
            }
            .padding(.horizontal, NoopSpace.gutter)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, 170)
        }
        .safeAreaInset(edge: .bottom) {
            if !items.isEmpty {
                VStack(spacing: NoopSpace.s) {
                    Button { showingTotals = true } label: {
                        HStack(spacing: NoopSpace.m) {
                            macroFigure("macro-energy", "\(Int(kcal.rounded()).formatted()) kcal")
                            ForEach(Nutrient.macros, id: \.self) { n in
                                macroFigure("macro-\(n.rawValue)", "\(NoopFoodMacroUse.grams(total[n] ?? 0)) g")
                                    .accessibilityLabel("\(NoopMacroTone.name(n)) \(NoopFoodMacroUse.grams(total[n] ?? 0)) grams")
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(NoopHTMLColor.faint)
                        }
                        .padding(.horizontal, NoopSpace.cardPadding)
                        .frame(minHeight: 52)
                        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityHint("Shows every nutrient")
                    if importedFrom == nil {
                        NoopActionButton(title: isEditing ? String(localized: "Save") : addTitle,
                                         systemImage: isEditing ? "checkmark" : "plus", enabled: !thinking && !committing) { isEditing ? save() : add() }
                    }
                }
                .padding(.horizontal, NoopSpace.gutter)
                .padding(.bottom, NoopSpace.s)
            }
        }
    }

    private var photoStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: NoopSpace.xs) {
                ForEach(Array(photos.enumerated()), id: \.offset) { _, image in
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                        .overlay(alignment: .bottomLeading) {
                            Text(at.formatted(date: .omitted, time: .shortened))
                                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(4)
                                .background(Color.black.opacity(0.45), in: Capsule())
                                .padding(4)
                        }
                }
            }
        }
        .accessibilityLabel("Photos of this meal")
    }

    private func macroFigure(_ mark: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            Image(mark).resizable().scaledToFit().frame(width: 16, height: 16)
            Text(value)
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
                .monospacedDigit()
                .contentTransition(.numericText(value: kcal))
        }
        .lineLimit(1)
        .fixedSize()
    }

    private var addTitle: String {
        let k = Int(kcal.rounded()).formatted()
        if pickItems != nil { return String(localized: "Add \(items.count) · \(k) kcal") }
        return items.count == 1 ? String(localized: "Add to \(mealWord) · \(k) kcal")
            : String(localized: "Add \(items.count) to \(mealWord) · \(k) kcal")
    }

    private func card(_ item: FoodAI.Item) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(spacing: NoopSpace.s) {
                if let plate = photoOf[item.id], !NoopFoodIcon.knows(item.name) {
                    Image(uiImage: plate).resizable().scaledToFill().frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                } else if let listed = found[item.id] {
                    foodPicture(listed, name: item.name, size: 48)
                } else {
                    NoopFoodIcon(id: nil, name: item.name, size: 48)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(item.name)
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.ink)
                            .lineLimit(2)
                        NoopFoodTrustMark(source: item.source)
                    }
                    Text(sourceWords(item))
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .lineLimit(1)
                }
                Spacer(minLength: NoopSpace.xs)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Int(item.kcal.rounded()).formatted())
                        .font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: item.kcal))
                    Text("kcal").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { details = NoopFoodDetailsTarget(item: item, food: nil) }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Shows what is in it")
            Button { amountFor = item } label: {
                HStack {
                    Text(amountWords(item))
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .monospacedDigit()
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(NoopHTMLColor.faint)
                }
                .padding(.horizontal, NoopSpace.s)
                .frame(minHeight: 44)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
            }
            .buttonStyle(NoopHTMLPressStyle())
            .accessibilityLabel("Amount: \(amountWords(item))")
            if let ways = kinds[item.id], ways.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: NoopSpace.xs) {
                        ForEach(ways) { way in
                            NoopChip(title: way.kind ?? MealReader.plainLabel,
                                     isOn: Self.tableName(way) == Self.tableName(item)) { swap(item, to: way) }
                        }
                    }
                }
                .modifier(NoopCardScroll())
            }
            if !item.parts.isEmpty { ingredients(item) }
            HStack {
                if !isEditing {
                    Button { remove(item) } label: {
                        Label("Remove".noopLocalized, systemImage: "trash")
                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                            .foregroundStyle(NoopHTMLColor.red.opacity(0.85))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(NoopPlainHitStyle())
                }
                Spacer()
                Button { editing = item } label: {
                    Label("Edit numbers".noopLocalized, systemImage: "slider.horizontal.3")
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .frame(minHeight: 44)
                }
                .buttonStyle(NoopPlainHitStyle())
                .accessibilityHint("Change its name or numbers")
            }
        }
        .padding(NoopSpace.cardPadding)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .task(id: item.kindQuery) {
            guard kinds[item.id] == nil else { return }
            kinds[item.id] = await MealReader.choices(item.kindQuery, library: await repo.foodLibrary())
        }
    }

    private func sourceWords(_ item: FoodAI.Item) -> String {
        if let brand = found[item.id]?.brand, !brand.isEmpty { return brand }
        if found[item.id]?.id.hasPrefix("food-") == true { return String(localized: "Your food") }
        if !item.parts.isEmpty { return String(localized: "Estimate · \(item.parts.count) ingredients") }
        return FoodTrust.of(source: item.source).title ?? String(localized: "Your food")
    }

    private func ingredients(_ dish: FoodAI.Item) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Made of".noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(NoopHTMLColor.faint)
                .padding(.bottom, 4)
            ForEach(dish.parts) { part in
                HStack(spacing: NoopSpace.s) {
                    NoopFoodIcon(id: nil, name: part.name, size: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(part.name.prefix(1).uppercased() + part.name.dropFirst())
                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                            .foregroundStyle(NoopHTMLColor.ink)
                            .lineLimit(1)
                        Text("\(Int(part.kcal.rounded())) kcal")
                            .font(NoopHTMLFont.sans(NoopType.caption))
                            .foregroundStyle(NoopHTMLColor.copy)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 0)
                    Button { partAmount = NoopFoodPartTarget(dish: dish.id, part: part.id) } label: {
                        Text("\(Int((part.grams ?? 0).rounded())) g")
                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.ink)
                            .monospacedDigit()
                            .padding(.horizontal, 10)
                            .frame(minHeight: 32)
                            .background(Color.white.opacity(0.08), in: Capsule())
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityLabel("\(part.name), \(Int((part.grams ?? 0).rounded())) grams")
                    Button { removePart(part.id, from: dish.id) } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(NoopHTMLColor.muted)
                            .frame(width: 36, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(NoopPlainHitStyle())
                    .accessibilityLabel("Take \(part.name) out")
                }
            }
        }
        .padding(NoopSpace.s)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
    }

    private func removePart(_ part: UUID, from dish: UUID) {
        guard let i = items.firstIndex(where: { $0.id == dish }) else { return }
        NoopHaptics.play(.remove)
        noopWithAnimation(NoopMotion.settle) {
            items[i].parts.removeAll { $0.id == part }
            items[i] = items[i].rebuilt()
        }
    }

    private func partPanel(_ target: NoopFoodPartTarget) -> some View {
        let part = items.first { $0.id == target.dish }?.parts.first { $0.id == target.part }
        let grams = part?.grams ?? 100
        let units = [("g", 1.0), ("oz", 28.3495)].map { NoopAmountUnit(label: $0.0, perUnit: $0.1) }
        return NoopAmountPanel(title: part?.name ?? "", units: units, start: grams) { amount, _ in
            guard let i = items.firstIndex(where: { $0.id == target.dish }),
                  let j = items[i].parts.firstIndex(where: { $0.id == target.part }), amount > 0 else { return }
            var p = items[i].parts[j]
            let f = amount / max(p.grams ?? amount, 0.0001)
            p.nutrients = p.nutrients.scaled(by: f)
            p.grams = amount
            p.serving = "\(Int(amount.rounded())) g"
            noopWithAnimation(NoopMotion.quick) {
                items[i].parts[j] = p
                items[i] = items[i].rebuilt()
            }
        }
        .noopSheet([.height(NoopAmountPanel.height)])
    }

    private var whenRow: some View {
        HStack {
            Label("When".noopLocalized, systemImage: "clock")
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.copy)
            Spacer()
            DatePicker("", selection: $at, in: ...Date().addingTimeInterval(3600), displayedComponents: [.date, .hourAndMinute])
                .labelsHidden()
        }
        .padding(.horizontal, NoopSpace.cardPadding)
        .frame(minHeight: 56)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    private func isDrink(_ item: FoodAI.Item) -> Bool {
        NoopFoodWords.isDrink(name: item.name + " " + (found[item.id]?.brand ?? ""),
                              portions: [item.serving, item.unit ?? ""] + (found[item.id]?.servings.map(\.label) ?? []))
    }

    private func amountWords(_ item: FoodAI.Item) -> String {
        let words = NoopFoodWords.amount(serving: item.serving, grams: item.grams)
        guard isDrink(item) else { return words }
        return words.replacingOccurrences(of: #"(\d+(\.\d+)?) g\b"#, with: "$1 ml", options: .regularExpression)
    }

    private func amountUnits(_ item: FoodAI.Item) -> [NoopAmountUnit] {
        guard let grams = item.grams, grams > 0, item.servings > 0 else {
            return [NoopAmountUnit(label: NoopFoodWords.portion(item.unit ?? item.serving), perUnit: 1, isServing: true)]
        }
        let each = grams / item.servings
        var portions: [NoopAmountUnit] = []
        func addPortion(_ label: String, _ g: Double?) {
            let clean = NoopFoodWords.portion(label)
            guard let g, g > 0, !clean.isEmpty, clean.range(of: #"^\d+(\.\d+)? ?(g|ml)$"#, options: .regularExpression) == nil,
                  !portions.contains(where: { $0.label == clean }) else { return }
            portions.append(NoopAmountUnit(label: clean, perUnit: g, isServing: true))
        }
        addPortion(item.unit ?? item.serving, each)

        let said = NoopFoodWords.portion(item.serving)
        if let r = said.range(of: #"^(\d+(\.\d+)?) (.+)$"#, options: .regularExpression),
           let n = Double(said[r].split(separator: " ").first ?? ""), n > 1 {
            let word = said[r].split(separator: " ").dropFirst().joined(separator: " ")
            addPortion("1 " + word, grams / n)
        }
        if let listed = found[item.id], let ref = listed.servings.first?.grams, ref > 0 {
            for s in listed.servings { addPortion(s.label, s.grams) }
        }
        let mass = [("g", 1.0), ("oz", 28.3495), ("lb", 453.592)].map { NoopAmountUnit(label: $0.0, perUnit: $0.1) }
        let volume = [("ml", 1.0), ("fl oz", 29.574), ("L", 1000.0), ("cup", 240.0)].map { NoopAmountUnit(label: $0.0, perUnit: $0.1) }
        return portions + (isDrink(item) ? volume + mass : mass + volume)
    }

    private func amountPanel(_ item: FoodAI.Item) -> some View {
        let units = amountUnits(item)
        let weighed = (item.grams ?? 0) > 0 && item.servings > 0
        let start = weighed ? item.grams! : item.servings
        let startUnit = weighed ? (units.first { $0.isServing } ?? units.first) : units.first
        return NoopAmountPanel(title: item.name, units: units, start: start, startUnit: startUnit) { amount, _ in
            guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
            let each = weighed ? item.grams! / item.servings : 1
            noopWithAnimation(NoopMotion.quick) { items[i] = items[i].scaled(to: max(0.01, amount / each)) }
        }
        .noopSheet([.height(NoopAmountPanel.height)])
    }

    private func search(_ raw: String) {
        searchTask?.cancel()
        let words = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        failure = nil
        guard words.count >= 2, !isEditing else {
            results = []
            resultsFor = ""
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let food = MealReader.parts(words).first?.food ?? words
            let own = await repo.libraryMatches(food)
            let everyday = await FoodDatabase.shared.search(food, limit: 25).map(\.candidate)
            guard !Task.isCancelled else { return }
            let local = own + everyday.filter { e in !own.contains { $0.name == e.name } }
            noopWithAnimation(NoopMotion.fade) {
                results = local
                if !local.isEmpty { resultsFor = words }
            }

            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            let packaged = food.count >= 3 ? ((try? await OpenFoodFacts.search(food)) ?? []) : []
            guard !Task.isCancelled else { return }
            noopWithAnimation(NoopMotion.fade) {
                results = local + packaged.prefix(25)
                resultsFor = words
            }
        }
    }

    private func submit() {
        let words = query
        guard words.count >= 2 else { return }
        if describing, FoodAI.canAsk {
            describing = false
            text = ""
            estimate(words)
            return
        }
        if MealReader.parts(words).count > 1 {
            text = ""
            Task { await read(words) }
        } else if let first = results.first {
            addFound(first, title: first.name)
        }
    }

    private func read(_ words: String) async {
        let reading = await MealReader.read(words, library: await repo.foodLibrary())
        items += reading.items
        missing += reading.unknown.filter { !missing.contains($0) }
    }

    private func addFound(_ food: FoodCandidate, title: String) {
        NoopHaptics.play(.tick)
        if let i = items.firstIndex(where: { found[$0.id]?.id == food.id }) {
            items[i] = items[i].scaled(to: items[i].servings + 1)
            return
        }
        var item = FoodAI.Item(candidate: food)
        item.name = title
        if let n = typedCount, n > 0 { item = item.scaled(to: n) }
        typedCount = nil
        found[item.id] = food
        items.append(item)
        missing.removeAll { query.lowercased().contains($0.lowercased()) }
    }

    private func remove(_ item: FoodAI.Item) {
        NoopHaptics.play(.remove)
        items.removeAll { $0.id == item.id }
        found[item.id] = nil
        if items.isEmpty, step == .review, !isEditing { step = .find }
    }

    private func swap(_ item: FoodAI.Item, to way: FoodAI.Item) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        var next = way.scaled(to: item.servings)
        next.id = item.id
        items[i] = next
    }

    private static func tableName(_ item: FoodAI.Item) -> String {
        item.serving.components(separatedBy: " · ").last ?? item.name
    }

    private func estimate(_ name: String) {
        missing.removeAll { $0 == name }
        recognizing = (nil, name)
        run(replacing: false) { try await FoodAI.describe(name) }
    }

    private func estimatePhoto() {
        guard let pendingPhoto, let jpeg = Self.jpeg(pendingPhoto) else { return }
        noting = false
        let note = photoNote.trimmingCharacters(in: .whitespacesAndNewlines)
        recognizing = (pendingPhoto, note)
        let plate = pendingPhoto
        photos.append(plate)
        run(replacing: false, photo: plate) { try await FoodAI.photo(jpeg, note: note) }
        self.pendingPhoto = nil
        photoNote = ""
    }

    private func attach(_ image: UIImage) {
        pendingPhoto = image
        failure = nil
        typing = false
        noting = true
    }

    private func run(replacing: Bool, photo: UIImage? = nil, _ job: @escaping () async throws -> [FoodAI.Item]) {
        thinking = true
        failure = nil
        Task {
            do {
                let found = await FoodAI.grounded(try await job(), foods: .shared)
                NoopHaptics.play(.save)
                if let photo { for item in found { photoOf[item.id] = photo } }
                noopWithAnimation(NoopMotion.settle) {
                    if replacing { items = found } else { items += found }
                }
            } catch let f as FoodAI.Failure {
                NoopHaptics.play(.cancel)
                failure = f.message
            } catch {
                failure = error.localizedDescription
            }
            thinking = false
            noopWithAnimation(NoopMotion.fade) { recognizing = nil }
        }
    }

    static func jpeg(_ image: UIImage) -> Data? {
        let side = max(image.size.width, image.size.height)
        let scale = min(1, 1280 / max(side, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let small = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return small.jpegData(compressionQuality: 0.75)
    }

    private func camera(_ result: NoopFoodCameraResult) {
        switch result {
        case .barcode(let code): Task { await scanned(code) }
        case .label(let rows): label(rows)
        case .photo(let image): attach(image)
        }
    }

    private func scanned(_ code: String) async {
        noopWithAnimation(NoopMotion.fade) { lookingUp = true }
        let answer = await repo.findBarcode(code)
        noopWithAnimation(NoopMotion.fade) { lookingUp = false }
        switch answer {
        case .food(let food):
            addFound(food, title: FoodAI.Item(candidate: food).name)
        case .named(let hint):
            NoopHaptics.play(.tick)
            barcodes[hint.name] = code
            if !missing.contains(hint.name) { missing.append(hint.name) }
            text = hint.name
        case .none:
            NoopHaptics.play(.cancel)
            let name = String(localized: "Scanned product")
            barcodes[name] = code
            labelFor = name
            failure = String(localized: "No list knows that barcode yet. Scan its nutrition label, or type it.")
            if !missing.contains(name) { missing.append(name) }
        }
    }

    private func label(_ rows: [String]) {
        let read = FoodLabelReader.read(rows: rows)
        guard !read.nutrients.isEmpty else {
            NoopHaptics.play(.cancel)
            failure = String(localized: "Couldn't read a nutrition table there. Try again with the table filling the frame.")
            return
        }
        var per = read.nutrients
        var serving = read.reference ?? read.serving
        if let ref = read.reference, let ref100 = ref.grams, let portion = read.serving, let g = portion.grams, g > 0 {
            per = read.nutrients.scaled(by: g / ref100)
            serving = portion
        }
        NoopHaptics.play(.save)
        let name = labelFor ?? String(localized: "From the label")
        var item = FoodAI.Item(name: name, serving: serving?.label ?? String(localized: "1 serving"), grams: serving?.grams,
                               nutrients: per, source: "label")
        item.barcode = barcodes[name]
        missing.removeAll { $0 == name }
        items.append(item)
        labelFor = nil
        if name == String(localized: "From the label") || name == String(localized: "Scanned product") { editing = item }
    }

    private func typeIt(_ name: String) {
        var item = FoodAI.Item(name: name.prefix(1).uppercased() + name.dropFirst(), serving: String(localized: "1 serving"),
                               grams: nil, nutrients: Nutrients(), source: "custom")
        item.barcode = barcodes[name]
        missing.removeAll { $0 == name }
        items.append(item)
        editing = item
    }

    private func save() {
        guard !committing, let editingEntry, let item = items.first else { return }
        committing = true
        var food = editingEntry.food
        food.name = item.name
        food.serving = item.unit ?? item.serving
        food.servings = item.servings
        food.grams = item.grams
        food.nutrients = item.nutrients
        var entry = editingEntry.entry
        entry.start = Int(at.timeIntervalSince1970)
        entry.day = NoopCycleDay.day(for: at)
        NoopHaptics.play(.save)
        dismiss()
        Task {
            await repo.updateFood(entry, food: food)
            onDone()
        }
    }

    private func delete() {
        guard !committing, let editingEntry else { return }
        committing = true
        NoopHaptics.play(.remove)
        dismiss()
        Task {
            await repo.deleteLogEntry(editingEntry.entry)
            onDone()
        }
    }

    private func add() {
        guard !committing else { return }
        committing = true
        let list = items
        let start = Int(at.timeIntervalSince1970)
        if let pickItems {
            pickItems(list)
            NoopHaptics.play(.add)
            dismiss()
            return
        }

        if !usualNow.isEmpty {
            for item in list { FoodRankerMemory.record(offered: usualNow.prefix(3).map(\.name), picked: item.name) }
        }

        NoopHaptics.play(.add)
        dismiss()
        let day = NoopCycleDay.day(for: at)
        let listed = found
        let plates = photoOf
        Task {
            var photos: [(URL, String)] = []
            for item in list {
                var foodId: String?

                if let online = listed[item.id], !online.id.hasPrefix("food-"), !["usda", "bls", "dish"].contains(online.source) {
                    let kept = online.item(deviceId: LogBook.deviceId, now: start)
                    await repo.saveFoodItem(kept)
                    if let url = online.imageURL { photos.append((url, kept.id)) }
                    foodId = kept.id
                } else if let own = listed[item.id], own.id.hasPrefix("food-") {
                    foodId = own.id
                } else if let plate = plates[item.id] {

                    let id = "photo-" + UUID().uuidString
                    NoopFoodPhotos.save(plate, for: id)
                    foodId = id
                }
                await repo.addFood(FoodDraft(name: item.name, serving: item.unit ?? item.serving, servings: item.servings, grams: item.grams,
                                             nutrients: item.nutrients,
                                             source: FoodTrust.of(source: item.source) == .ai ? "svea" : "text", barcode: item.barcode,
                                             foodId: foodId),
                                   day: day, start: start)
            }

            for item in list where ["custom", "label"].contains(item.source) {
                await repo.saveFoodItem(FoodItemRow(id: "food-" + UUID().uuidString, deviceId: LogBook.deviceId, name: item.name,
                                                    barcode: item.barcode, source: item.source,
                                                    servings: [FoodServing(label: item.unit ?? item.serving, grams: item.grams)],
                                                    nutrients: item.nutrients.scaled(by: 1 / max(item.servings, 0.01)),
                                                    createdAt: start))
            }

            let fresh = list.filter { FoodTrust.of(source: $0.source) == .ai }
            await repo.rememberFoods(fresh)
            if !fresh.isEmpty { NoopTips.donate(NoopTips.memorySaved) }
            onDone()

            for (url, id) in photos {
                if let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data) {
                    NoopFoodPhotos.save(image, for: id)
                }
            }
        }
    }
}

struct NoopCardScroll: ViewModifier {
    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, NoopSpace.cardPadding, for: .scrollContent)
            .padding(.horizontal, -NoopSpace.cardPadding)
    }
}

struct NoopFoodPartTarget: Identifiable {
    let id = UUID()
    let dish: UUID
    let part: UUID
}

struct NoopFoodDetailsTarget: Identifiable {
    let id = UUID()
    let item: FoodAI.Item
    let food: FoodCandidate?
}

struct NoopFoodDetailsSheet: View {
    let item: FoodAI.Item
    var food: FoodCandidate? = nil
    let day: String
    let actionTitle: String
    let action: () -> Void

    @Environment(Repository.self) private var repo
    @Environment(ProfileStore.self) private var profile
    @Environment(\.dismiss) private var dismiss
    @State private var eaten: Nutrients?
    @State private var targets: NutritionTargets?
    @State private var showingAll = false

    private var kcal: Double { item.kcal }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.cardGap) {
                HStack(spacing: NoopSpace.s) {
                    if let food, food.imageURL != nil, !NoopFoodIcon.knows(item.name) {
                        NoopPackPicture(url: food.imageURL, fallbackSymbol: "fork.knife", name: item.name, side: 60)
                    } else {
                        NoopFoodIcon(id: nil, name: item.name, size: 60)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(item.name)
                                .font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium))
                                .foregroundStyle(NoopHTMLColor.ink)
                                .lineLimit(2)
                            NoopFoodTrustMark(source: item.source)
                        }
                        Text([food?.brand, FoodTrust.of(source: item.source).title,
                              NoopFoodWords.amount(serving: item.serving, grams: item.grams)].compactMap { $0 }.joined(separator: " · "))
                            .font(NoopHTMLFont.sans(NoopType.caption))
                            .foregroundStyle(NoopHTMLColor.copy)
                    }
                }
                ringCard
                if let fit = fitLine {
                    Label(fit.words, systemImage: fit.good ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(fit.good ? NoopHTMLColor.green : NoopHTMLColor.warm)
                        .padding(NoopSpace.cardPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                }
                keyNutrients
            }
            .padding(.horizontal, NoopSpace.gutter)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, 100)
        }
        .safeAreaInset(edge: .bottom) {
            NoopActionButton(title: actionTitle, systemImage: food == nil ? "checkmark" : "plus") {
                action()
                if food == nil { dismiss() }
            }
            .padding(.horizontal, NoopSpace.gutter)
            .padding(.bottom, NoopSpace.s)
        }
        .noopSheetHeader {
            NoopSheetHeader(title: String(localized: "Details")) { dismiss() } trailing: { EmptyView() }
        }
        .background(NoopCanvasFill())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingAll) { NoopNutritionFactsSheet(total: item.nutrients).noopSheet() }
        .task {
            eaten = await repo.foodDay(day).total
            targets = NutritionNow.targets(repo: repo, profile: profile, day: day, goals: NutritionGoals.load()).targets
        }
    }

    private var ringCard: some View {
        let n = item.nutrients
        let split = [(Nutrient.protein, 4.0), (.carbs, 4.0), (.fat, 9.0)].map { ($0.0, (n[$0.0] ?? 0) * $0.1) }
        let sum = max(1, split.reduce(0) { $0 + $1.1 })
        return HStack(spacing: NoopSpace.l) {
            ZStack {
                NoopMacroSplitRing(nutrients: n, width: 10)
                VStack(spacing: 0) {
                    Text(Int(kcal.rounded()).formatted())
                        .font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .monospacedDigit()
                    Text("kcal").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
            }
            .frame(width: 116, height: 116)
            VStack(alignment: .leading, spacing: NoopSpace.s) {
                ForEach(split, id: \.0) { macro, kc in
                    HStack(spacing: 8) {
                        Image("macro-\(macro.rawValue)").resizable().scaledToFit().frame(width: 16, height: 16)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(NoopFoodMacroUse.grams(n[macro] ?? 0)) g")
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                                .monospacedDigit()
                            Text("\(NoopMacroTone.name(macro).noopLocalized) · \(Int((kc / sum * 100).rounded()))%")
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(NoopMacroTone.color(macro))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(NoopSpace.cardPadding)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    private var fitLine: (words: String, good: Bool)? {
        guard let eaten, let targets, targets.calories > 0 else { return nil }
        let eatenKcal = eaten[.energy] ?? eaten.energyFromMacros
        let left = targets.calories - eatenKcal - kcal
        let proteinLeft = targets.protein - (eaten[.protein] ?? 0) - (item.nutrients[.protein] ?? 0)
        if left < 0 { return (String(localized: "\(Int((-left).rounded()).formatted()) kcal past today's goal"), false) }
        let protein = proteinLeft > 0.5 ? String(localized: " · \(Int(proteinLeft.rounded())) g protein to go")
            : String(localized: " · protein goal met")
        return (String(localized: "Leaves \(Int(left.rounded()).formatted()) kcal today") + protein, true)
    }

    private var keyNutrients: some View {
        let shown: [Nutrient] = [.fiber, .sugar, .saturatedFat, .sodium, .caffeine].filter { item.nutrients[$0] != nil }
        return VStack(spacing: 0) {
            ForEach(shown, id: \.self) { n in
                HStack {
                    Text(NoopNutritionFactsSheet.label(n).noopLocalized).foregroundStyle(NoopHTMLColor.inkSoft)
                    Spacer()
                    Text("\(NoopFoodMacroUse.grams(item.nutrients[n] ?? 0)) \(NoopMacroTone.unit(n))")
                        .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                }
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .padding(.horizontal, NoopSpace.cardPadding)
                .frame(minHeight: 44)
                Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5).padding(.leading, NoopSpace.cardPadding)
            }
            Button { showingAll = true } label: {
                HStack {
                    Text("All nutrients".noopLocalized)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                }
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.blueLight)
                .padding(.horizontal, NoopSpace.cardPadding)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopPlainHitStyle())
        }
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }
}

extension FoodAI.Item {

    func named(_ name: String) -> FoodAI.Item {
        var out = self
        out.name = name
        return out
    }

    init(candidate c: FoodCandidate) {
        self = MealReader.item(for: MealReader.Part(food: c.name), candidate: c)
        if let brand = c.brand, !brand.isEmpty, !name.lowercased().contains(brand.lowercased()) { name = "\(name) · \(brand)" }
        barcode = c.barcode
    }

    init(logged f: FoodLogRow) {
        let one = f.serving ?? String(localized: "1 serving")
        self.init(name: f.name, serving: f.servings == 1 ? one : "\(f.servings.formatted(.number.precision(.fractionLength(0...2)))) × \(one)",
                  grams: f.grams, nutrients: f.nutrients, source: f.source, servings: f.servings, unit: one)
        barcode = f.barcode
    }

    var kindQuery: String {
        guard let kind, name.lowercased().hasPrefix(kind.lowercased() + " ") else { return name }
        return String(name.dropFirst(kind.count + 1))
    }

    func scaled(to n: Double) -> FoodAI.Item {
        guard servings > 0, n > 0 else { return self }
        let f = n / servings
        var out = self
        out.servings = n
        out.grams = grams.map { $0 * f }
        out.nutrients = nutrients.scaled(by: f)
        let one = unit ?? serving
        out.unit = one
        out.serving = n == 1 ? one : "\(n.formatted(.number.precision(.fractionLength(0...2)))) × \(one)"
        out.parts = parts.map { p in
            var q = p
            q.grams = p.grams.map { $0 * f }
            q.nutrients = p.nutrients.scaled(by: f)
            q.serving = q.grams.map { "\(Int($0.rounded())) g" } ?? p.serving
            return q
        }
        return out
    }
}

private struct NoopFoodAIEditSheet: View {
    @State var item: FoodAI.Item
    let done: (FoodAI.Item) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            TextField("Name", text: $item.name)
                .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
            ForEach([Nutrient.energy, .protein, .carbs, .fat], id: \.self) { n in
                HStack {
                    Text(NoopMacroTone.name(n).noopLocalized).foregroundStyle(NoopHTMLColor.ink)
                    Spacer()
                    TextField("–", value: Binding(get: { item.nutrients[n] ?? 0 }, set: { item.nutrients[n] = $0 }),
                              format: .number.precision(.fractionLength(0...1)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 100)
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text(NoopMacroTone.unit(n)).foregroundStyle(NoopHTMLColor.copy).frame(width: 34, alignment: .leading)
                }
                .font(NoopHTMLFont.sans(NoopType.subhead))
                .monospacedDigit()
                .frame(minHeight: 44)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NoopSpace.l)
        .padding(.top, NoopSpace.s)
        .noopSheetHeader {
            NoopSheetHeader(title: "Fix it", closeLabel: "Cancel") { dismiss() } trailing: {
                NoopSheetAction(title: "Done") { done(item); dismiss() }
            }
        }
        .background(NoopCanvasFill())
        .preferredColorScheme(.dark)
    }
}

struct NoopCameraPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
