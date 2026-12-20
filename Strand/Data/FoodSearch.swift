import Foundation
import WhoopStore

struct FoodCandidate: Identifiable, Equatable {
    var id: String
    var name: String
    var brand: String?
    var barcode: String?

    var source: String

    var servings: [FoodServing]
    var nutrients: Nutrients

    var imageURL: URL? = nil

    var estimate: NutrientEstimate? = nil

    var kcalPerReference: Double { nutrients[.energy] ?? nutrients.energyFromMacros }

    var usualServing: Int { servings.count > 1 ? 1 : 0 }

    func item(deviceId: String, now: Int) -> FoodItemRow {
        FoodItemRow(id: "food-" + (barcode ?? UUID().uuidString), deviceId: deviceId, name: name, brand: brand,
                    barcode: barcode, source: source, servings: servings, nutrients: nutrients, createdAt: now,
                    estimate: estimate)
    }

    init(id: String, name: String, brand: String? = nil, barcode: String? = nil, source: String,
         servings: [FoodServing], nutrients: Nutrients) {
        self.id = id
        self.name = name
        self.brand = brand
        self.barcode = barcode
        self.source = source
        self.servings = servings.isEmpty ? [FoodServing(label: "1 serving")] : servings
        self.nutrients = nutrients
    }

    init(_ item: FoodItemRow) {
        self.init(id: item.id, name: item.name, brand: item.brand, barcode: item.barcode, source: item.source,
                  servings: item.servings, nutrients: item.nutrients)
        estimate = item.estimate
    }
}

struct BarcodeHint: Equatable {
    var name: String
    var brand: String?
    var imageURL: URL?
}

enum BarcodeFind: Equatable {
    case food(FoodCandidate)
    case named(BarcodeHint)
    case none
}

enum OpenFoodFacts {
    static let productURL = "https://world.openfoodfacts.org/api/v2/product/"
    static let searchURL = "https://search.openfoodfacts.org/search"

    static let userAgent = "NoopAura/1 (iOS)"
    static let fields = "code,product_name,product_name_en,brands,serving_size,serving_quantity,serving_quantity_unit,quantity,nutriments,categories_tags,image_front_small_url,image_front_url"

    static let productsURL = "https://world.openproductsfacts.org/api/v2/product/"

    static func product(barcode: String, session: URLSession = .shared) async throws -> FoodCandidate? {
        try await record(barcode: barcode, base: productURL, session: session).flatMap(candidate)
    }

    static func record(barcode: String, base: String, session: URLSession = .shared) async throws -> [String: Any]? {
        let digits = barcode.filter(\.isNumber)
        guard !digits.isEmpty, var url = URLComponents(string: base + digits + ".json") else { return nil }
        url.queryItems = [URLQueryItem(name: "fields", value: fields)]
        guard let u = url.url else { return nil }
        let data = try await get(u, session: session)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              (root["status"] as? Int) == 1, let product = root["product"] as? [String: Any] else { return nil }
        return product
    }

    static func hint(_ p: [String: Any]) -> BarcodeHint? {
        let name = productName(p)
        guard !name.isEmpty else { return nil }
        return BarcodeHint(name: name, brand: brand(p),
                           imageURL: imageURL(p["image_front_small_url"]) ?? imageURL(p["image_front_url"]))
    }

    static func isPlainWater(_ p: [String: Any]) -> Bool {
        let tags = (p["categories_tags"] as? [String]) ?? []
        guard tags.contains(where: { ["en:spring-waters", "en:mineral-waters", "en:natural-mineral-waters"].contains($0) })
        else { return false }
        return !tags.contains { $0.contains("flavoured") || $0.contains("sweetened") || $0.contains("soda") || $0.contains("juice") }
    }

    private static func productName(_ p: [String: Any]) -> String {
        ((p["product_name"] as? String) ?? (p["product_name_en"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func brand(_ p: [String: Any]) -> String? {
        let b: String? = {
            if let list = p["brands"] as? [String] { return list.first }
            return (p["brands"] as? String)?.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }
        }()
        return b?.isEmpty == true ? nil : b
    }

    static func search(_ words: String, limit: Int = 20, session: URLSession = .shared) async throws -> [FoodCandidate] {
        let q = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2, var url = URLComponents(string: searchURL) else { return [] }
        url.queryItems = [URLQueryItem(name: "q", value: q), URLQueryItem(name: "page_size", value: String(limit)),
                          URLQueryItem(name: "fields", value: fields)]
        guard let u = url.url else { return [] }
        let data = try await get(u, session: session)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hits = root["hits"] as? [[String: Any]] else { return [] }
        return dedupe(hits.compactMap(candidate))
    }

    static func dedupe(_ list: [FoodCandidate]) -> [FoodCandidate] {
        var seen = Set<String>()
        return list.filter { c in
            func plain(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
            let key = [plain(c.name), plain(c.brand ?? ""), String(Int(c.kcalPerReference.rounded()))].joined(separator: "|")
            return seen.insert(key).inserted
        }
    }

    private static func get(_ url: URL, session: URLSession) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    static func candidate(_ p: [String: Any]) -> FoodCandidate? {
        let name = productName(p)
        guard !name.isEmpty else { return nil }
        var per100 = nutrients((p["nutriments"] as? [String: Any]) ?? [:])
        if per100[.energy] == nil, per100.energyFromMacros == 0, isPlainWater(p) {
            per100[.energy] = 0; per100[.protein] = 0; per100[.carbs] = 0; per100[.fat] = 0
        }
        guard per100[.energy] != nil || per100.energyFromMacros > 0 else { return nil }
        let brand = brand(p)
        let unit = (p["serving_quantity_unit"] as? String)?.lowercased()
        let quantity = (p["quantity"] as? String)?.lowercased() ?? ""
        let liquid = unit == "ml" || quantity.contains("ml") || quantity.range(of: #"\d\s*l\b"#, options: .regularExpression) != nil
            || isPlainWater(p)
        var servings = [FoodServing(label: liquid ? "100 ml" : "100 g", grams: 100)]
        if let grams = number(p["serving_quantity"]), grams > 0, abs(grams - 100) > 0.5 {
            let label = (p["serving_size"] as? String).map(cleanServing) ?? "1 serving"
            servings.append(FoodServing(label: label, grams: grams))
        }
        let code = (p["code"] as? String) ?? number(p["code"]).map { String(Int($0)) }
        var found = FoodCandidate(id: "off-" + (code ?? name), name: name, brand: brand?.isEmpty == true ? nil : brand,
                                  barcode: code, source: "off", servings: servings, nutrients: per100)
        found.imageURL = imageURL(p["image_front_small_url"]) ?? imageURL(p["image_front_url"])
        return found
    }

    static func imageURL(_ value: Any?) -> URL? {
        guard let text = value as? String, let url = URL(string: text), url.scheme == "https",
              let host = url.host, host.hasSuffix(".openfoodfacts.org") || host.hasSuffix(".openproductsfacts.org") else { return nil }
        return url
    }

    static func cleanServing(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "1 serving" }
        if let r = t.range(of: #"^(\d+(?:[.,]\d+)?)\s*(g|ml)$"#, options: .regularExpression) {
            let num = t[r].prefix { $0.isNumber || $0 == "." || $0 == "," }
            let unit = t[r].dropFirst(num.count).trimmingCharacters(in: .whitespaces)
            return "\(num) \(unit)"
        }
        return t
    }

    static func nutrients(_ n: [String: Any]) -> Nutrients {
        func v(_ key: String) -> Double? { number(n[key + "_100g"]) }
        var out = Nutrients()
        if let kcal = v("energy-kcal") {
            out[.energy] = kcal
        } else if let kj = v("energy-kj") ?? v("energy") {
            out[.energy] = kj / 4.184
        }
        let grams: [(String, Nutrient)] = [("proteins", .protein), ("carbohydrates", .carbs), ("fat", .fat),
                                           ("fiber", .fiber), ("sugars", .sugar), ("added-sugars", .addedSugar),
                                           ("saturated-fat", .saturatedFat), ("trans-fat", .transFat),
                                           ("monounsaturated-fat", .monoFat), ("polyunsaturated-fat", .polyFat)]
        for (key, nutrient) in grams { if let x = v(key) { out[nutrient] = x } }
        let milli: [(String, Nutrient)] = [("cholesterol", .cholesterol), ("sodium", .sodium), ("potassium", .potassium),
                                           ("calcium", .calcium), ("iron", .iron), ("magnesium", .magnesium),
                                           ("zinc", .zinc), ("phosphorus", .phosphorus), ("vitamin-c", .vitaminC),
                                           ("vitamin-e", .vitaminE), ("vitamin-b1", .thiamin), ("vitamin-b2", .riboflavin),
                                           ("vitamin-pp", .niacin), ("vitamin-b6", .vitaminB6), ("caffeine", .caffeine)]
        for (key, nutrient) in milli { if let x = v(key) { out[nutrient] = x * 1000 } }
        let micro: [(String, Nutrient)] = [("vitamin-a", .vitaminA), ("vitamin-d", .vitaminD), ("vitamin-k", .vitaminK),
                                           ("vitamin-b12", .vitaminB12), ("vitamin-b9", .folate), ("selenium", .selenium),
                                           ("iodine", .iodine)]
        for (key, nutrient) in micro { if let x = v(key) { out[nutrient] = x * 1_000_000 } }

        if out[.sodium] == nil, let salt = v("salt") { out[.sodium] = salt / 2.5 * 1000 }
        return out
    }

    private static func number(_ any: Any?) -> Double? {
        if let d = any as? Double { return d.isFinite ? d : nil }
        if let i = any as? Int { return Double(i) }
        if let s = any as? String { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        if let n = any as? NSNumber { return n.doubleValue }
        return nil
    }
}

extension Repository {

    func libraryMatches(_ words: String) async -> [FoodCandidate] {
        let terms = words.lowercased().split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard !terms.isEmpty else { return [] }
        return await foodLibrary().filter { item in
            let hay = (item.name + " " + (item.brand ?? "")).lowercased()
            return terms.allSatisfy { hay.contains($0) }
        }.map(FoodCandidate.init)
    }

    func lookUpBarcode(_ code: String) async -> FoodCandidate? {
        if case .food(let found) = await findBarcode(code) { return found }
        return nil
    }

    func findBarcode(_ code: String) async -> BarcodeFind {
        if let store = await storeHandle(),
           let known = try? await store.foodItem(deviceId: LogBook.deviceId, barcode: code) {
            return .food(FoodCandidate(known))
        }
        if let branded = try? await UsdaBranded.product(barcode: code) { return .food(branded) }
        var named: BarcodeHint?
        for base in [OpenFoodFacts.productURL, OpenFoodFacts.productsURL] {
            guard let p = try? await OpenFoodFacts.record(barcode: code, base: base) else { continue }
            if let found = OpenFoodFacts.candidate(p) { return .food(found) }
            if named == nil { named = OpenFoodFacts.hint(p) }
        }
        return named.map(BarcodeFind.named) ?? .none
    }
}

enum UsdaBranded {
    static let searchURL = "https://api.nal.usda.gov/fdc/v1/foods/search"

    static var apiKey: String? { key(Bundle.main.object(forInfoDictionaryKey: "UsdaFdcApiKey") as? String) }

    static func key(_ raw: String?) -> String? {
        guard let key = raw?.trimmingCharacters(in: .whitespaces), !key.isEmpty, !key.hasPrefix("$(") else { return nil }
        return key
    }

    static let numbers: [String: Nutrient] = [
        "208": .energy, "203": .protein, "205": .carbs, "204": .fat, "291": .fiber, "269": .sugar, "606": .saturatedFat,
        "645": .monoFat, "646": .polyFat, "605": .transFat, "601": .cholesterol, "307": .sodium, "306": .potassium,
        "301": .calcium, "303": .iron, "304": .magnesium, "309": .zinc, "305": .phosphorus, "401": .vitaminC,
        "320": .vitaminA, "328": .vitaminD, "418": .vitaminB12, "415": .vitaminB6, "435": .folate, "404": .thiamin,
        "405": .riboflavin, "406": .niacin, "323": .vitaminE, "430": .vitaminK, "317": .selenium, "262": .caffeine,
        "221": .alcohol, "539": .addedSugar]

    static func product(barcode code: String, session: URLSession = .shared) async throws -> FoodCandidate? {
        guard let key = apiKey else { return nil }
        let digits = code.filter(\.isNumber)
        guard !digits.isEmpty, var url = URLComponents(string: searchURL) else { return nil }
        url.queryItems = [URLQueryItem(name: "api_key", value: key), URLQueryItem(name: "dataType", value: "Branded"),
                          URLQueryItem(name: "query", value: query(barcode: digits)), URLQueryItem(name: "pageSize", value: "5")]
        guard let u = url.url else { return nil }
        var request = URLRequest(url: u)
        request.setValue(OpenFoodFacts.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await session.data(for: request)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let foods = root["foods"] as? [[String: Any]] else { return nil }

        let trimmed = digits.drop { $0 == "0" }
        guard let food = foods.first(where: { (($0["gtinUpc"] as? String) ?? "").drop { $0 == "0" } == trimmed }) else { return nil }
        return candidate(food, barcode: digits)
    }

    static func query(barcode digits: String) -> String {
        let core = String(digits.drop { $0 == "0" })
        let lengths = [12, 13, 14].filter { $0 >= core.count }
        return lengths.map { "gtinUpc:" + String(repeating: "0", count: $0 - core.count) + core }.joined(separator: " OR ")
    }

    static func candidate(_ food: [String: Any], barcode: String) -> FoodCandidate? {
        var n = Nutrients()
        for entry in (food["foodNutrients"] as? [[String: Any]]) ?? [] {
            guard let number = entry["nutrientNumber"] as? String, let nutrient = numbers[number],
                  let value = (entry["value"] as? NSNumber)?.doubleValue else { continue }
            n[nutrient] = value
        }
        guard n[.energy] != nil, let name = food["description"] as? String else { return nil }
        var servings = [FoodServing(label: "100 g", grams: 100)]
        if let size = (food["servingSize"] as? NSNumber)?.doubleValue, size > 0,
           ["g", "grm", "gram", "grams"].contains(((food["servingSizeUnit"] as? String) ?? "").lowercased()) {
            let label = (food["householdServingFullText"] as? String).map { "\($0) (\(Int(size.rounded())) g)" }
                ?? "1 serving (\(Int(size.rounded())) g)"
            servings.append(FoodServing(label: label, grams: size))
        }
        return FoodCandidate(id: "usda-branded-\(barcode)", name: name.capitalized,
                             brand: (food["brandName"] as? String) ?? (food["brandOwner"] as? String),
                             barcode: barcode, source: "usda-branded", servings: servings, nutrients: n)
    }
}
