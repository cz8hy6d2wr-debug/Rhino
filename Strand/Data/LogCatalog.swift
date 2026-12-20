import Foundation

struct LogItem: Identifiable, Hashable, Codable, Sendable {
    enum Group: String, CaseIterable, Codable, Sendable {
        case drinks, food, supplements, recovery, sleepSetup, health, medicines, substances, lightAndBody, tally, custom

        var title: String {
            switch self {
            case .drinks: "Drinks"
            case .food: "Food"
            case .supplements: "Supplements"
            case .recovery: "Recovery"
            case .sleepSetup: "Sleep setup"
            case .health: "Health"
            case .medicines: "Medicines"
            case .substances: "Substances"
            case .lightAndBody: "Light & body"
            case .tally: "Tally"
            case .custom: "Yours"
            }
        }
    }

    enum When: String, Codable, Sendable { case day, night }

    enum Kind: Hashable, Codable, Sendable {

        case yesNo

        case count

        case scale

        case amount(unit: String)
    }

    let id: String
    let name: String

    let symbol: String
    let group: Group
    let when: When
    let kind: Kind

    let aliases: [String]

    let questions: [String]

    var colorKey: String? = nil

    var question: String { questions.first ?? name }
}

enum LogCatalog {

    private static func item(_ id: String, _ name: String, _ symbol: String, _ group: LogItem.Group,
                             _ when: LogItem.When = .day, _ kind: LogItem.Kind = .yesNo,
                             aliases: [String] = [], questions: [String] = []) -> LogItem {
        LogItem(id: id, name: name, symbol: symbol, group: group, when: when, kind: kind,
                aliases: aliases, questions: questions)
    }

    static let items: [LogItem] = [

        item("water", "Water", "drop", .drinks, .day, .amount(unit: "ml"), aliases: ["glass", "bottle", "h2o"], questions: ["Water"]),
        item("coffee", "Coffee", "cup.and.saucer", .drinks, .day, .count,
             aliases: ["espresso", "latte", "flat white", "cappuccino", "americano", "caffeine"], questions: ["Coffee"]),
        item("lateCaffeine", "Late caffeine", "cup.and.heat.waves", .drinks,
             aliases: ["afternoon coffee", "coffee late"],
             questions: ["Did you have caffeine late in the day?", "Coffee after 2pm"]),
        item("tea", "Tea", "mug", .drinks, .day, .count, aliases: ["green tea", "matcha", "chai"]),
        item("energyDrink", "Energy drink", "bolt", .drinks, .day, .count, aliases: ["red bull", "monster", "pre-workout"]),
        item("alcohol", "Alcohol", "wineglass", .drinks, .night, .count,
             aliases: ["beer", "wine", "drink", "cocktail", "vodka", "whisky", "spirits"], questions: ["Alcohol"]),
        item("electrolytes", "Electrolytes", "bubbles.and.sparkles", .drinks, aliases: ["lmnt", "salts", "ors"]),
        item("addedSugar", "Added sugar", "cube", .drinks, aliases: ["sugar", "soda", "sweets", "dessert"]),
        item("dairy", "Dairy", "waterbottle", .drinks, aliases: ["milk", "cheese", "yogurt"]),

        item("meal", "Meal", "fork.knife", .food, .day, .count, aliases: ["lunch", "dinner", "breakfast", "food", "ate"], questions: ["Meal"]),
        item("fast", "Fast", "timer", .food, aliases: ["fasting", "intermittent fasting", "start fast"]),
        item("lateMeal", "Late meal", "moon.stars", .food, .night,
             aliases: ["late dinner", "ate late", "snack before bed"],
             questions: ["Did you eat close to bedtime?", "Big meal late"]),
        item("vegetarian", "Vegetarian", "carrot", .food),
        item("vegan", "Vegan", "leaf", .food, aliases: ["plant based"]),
        item("keto", "Keto", "flame", .food),
        item("lowCarb", "Low carb", "chart.bar.xaxis", .food),
        item("glutenFree", "Gluten-free", "laurel.leading", .food),
        item("dairyFree", "Dairy-free", "nosign", .food),

        item("magnesium", "Magnesium", "pills", .supplements, .night, aliases: ["mag", "glycinate"],
             questions: ["Did you take magnesium?"]),
        item("melatonin", "Melatonin", "moon.zzz", .supplements, .night),
        item("creatine", "Creatine", "pills", .supplements),
        item("fishOil", "Fish oil", "fish", .supplements, aliases: ["omega 3", "omega-3"]),
        item("zinc", "Zinc", "pills", .supplements),
        item("calcium", "Calcium", "pills", .supplements),
        item("ashwagandha", "Ashwagandha", "leaf", .supplements),
        item("turmeric", "Turmeric", "leaf", .supplements, aliases: ["curcumin"]),
        item("probiotics", "Probiotics", "allergens", .supplements),
        item("vitaminA", "Vitamin A", "pills", .supplements),
        item("vitaminB6", "Vitamin B6", "pills", .supplements),
        item("vitaminB12", "Vitamin B12", "pills", .supplements),
        item("vitaminC", "Vitamin C", "pills", .supplements),
        item("vitaminD", "Vitamin D", "sun.max", .supplements, aliases: ["d3"]),
        item("vitaminE", "Vitamin E", "pills", .supplements),
        item("vitaminK", "Vitamin K", "pills", .supplements, aliases: ["k2"]),
        item("multivitamin", "Multivitamin", "pills", .supplements, aliases: ["multi"]),
        item("iron", "Iron", "pills", .supplements),
        item("collagen", "Collagen", "pills", .supplements),
        item("protein", "Protein", "takeoutbag.and.cup.and.straw", .supplements, aliases: ["whey", "shake"]),

        item("sauna", "Sauna", "flame", .recovery, aliases: ["steam", "infrared"], questions: ["Did you use a sauna?"]),
        item("iceBath", "Ice bath", "snowflake", .recovery, aliases: ["cold plunge", "plunge"]),
        item("coldShower", "Cold shower", "shower", .recovery),
        item("hotTub", "Hot tub", "bathtub", .recovery, aliases: ["jacuzzi", "bath"]),
        item("massage", "Massage", "hand.raised", .recovery),
        item("percussion", "Massage gun", "hammer", .recovery, aliases: ["theragun", "percussive"]),
        item("compression", "Compression", "figure.walk.motion", .recovery, aliases: ["normatec", "boots"]),
        item("redLight", "Red light", "lightbulb", .recovery),
        item("acupuncture", "Acupuncture", "staroflife", .recovery),
        item("cupping", "Cupping", "circle.circle", .recovery),
        item("physio", "Physical therapy", "figure.cooldown", .recovery, aliases: ["physio", "pt"]),
        item("stretching", "Stretching", "figure.flexibility", .recovery, aliases: ["mobility"]),
        item("breathing", "Breathing", "wind", .recovery, aliases: ["breathwork", "box breathing"]),
        item("mindfulness", "Mindfulness", "brain.head.profile", .recovery, aliases: ["meditation", "meditate"]),
        item("talkTherapy", "Talk therapy", "bubble.left.and.bubble.right", .recovery, aliases: ["therapy", "counselling"]),
        item("footBath", "Foot bath", "drop.circle", .recovery),

        item("mouthTape", "Mouth tape", "mouth", .sleepSetup, .night),
        item("eyeMask", "Eye mask", "eye.slash", .sleepSetup, .night, aliases: ["sleep mask"]),
        item("earPlugs", "Ear plugs", "ear", .sleepSetup, .night, aliases: ["earplugs"]),
        item("whiteNoise", "White noise", "waveform", .sleepSetup, .night, aliases: ["brown noise", "fan"]),
        item("nasalStrip", "Nasal strip", "nose", .sleepSetup, .night),
        item("coolingMattress", "Cooling mattress", "thermometer.snowflake", .sleepSetup, .night, aliases: ["eight sleep", "chilipad"]),
        item("weightedBlanket", "Weighted blanket", "bed.double", .sleepSetup, .night),
        item("humidifier", "Humidifier", "humidifier", .sleepSetup, .night),
        item("petInBedroom", "Pet in bedroom", "pawprint", .sleepSetup, .night, aliases: ["dog", "cat"]),
        item("sharedBed", "Shared bed", "person.2", .sleepSetup, .night, aliases: ["partner"],
             questions: ["Did you share your bed?"]),
        item("deviceInBed", "Screen in bed", "iphone", .sleepSetup, .night, aliases: ["phone in bed", "scrolling", "screens"],
             questions: ["Did you view a screen in bed?", "Screens in bed"]),
        item("readingInBed", "Reading in bed", "book", .sleepSetup, .night, aliases: ["read", "book"],
             questions: ["Did you read before bed?"]),
        item("cpap", "CPAP", "lungs", .sleepSetup, .night),
        item("blueLightGlasses", "Blue-light glasses", "eyeglasses", .sleepSetup, .night),

        item("mood", "Mood", "face.smiling", .health, .night, .scale, aliases: ["feeling", "how was the day"]),
        item("stress", "Stressful day", "exclamationmark.triangle", .health, aliases: ["stressed", "hard day", "anxious"],
             questions: ["Did you feel stressed?", "Hard day"]),
        item("sick", "Sick", "facemask", .health, aliases: ["ill", "cold", "flu"], questions: ["Did you feel sick or ill?"]),
        item("weight", "Weight", "scalemass", .health, .day, .amount(unit: "kg"), aliases: ["weigh", "weighed", "scale"]),
        item("fever", "Fever", "thermometer.high", .health),
        item("injury", "Injury", "bandage", .health, aliases: ["hurt", "pain"]),
        item("allergies", "Seasonal allergies", "allergens", .health, aliases: ["hay fever", "pollen"]),
        item("sleepInterruption", "Woken in the night", "alarm", .health, .night, aliases: ["woke up", "baby", "noise"]),
        item("cramps", "Cramps", "bolt.heart", .health),

        item("headache", "Headache", "brain.head.profile", .health, aliases: ["migraine", "head ache"]),
        item("fatigue", "Fatigue", "battery.25percent", .health, aliases: ["tired", "exhausted", "low energy"]),
        item("soreMuscles", "Sore muscles", "figure.strengthtraining.traditional", .health, aliases: ["doms", "sore", "aching"]),
        item("brainFog", "Brain fog", "cloud", .health, aliases: ["poor focus", "foggy", "can't focus"]),
        item("anxiety", "Anxious", "waveform.path.ecg", .health, aliases: ["anxiety", "nervous", "worried"]),
        item("lowMood", "Low mood", "cloud.rain", .health, aliases: ["sad", "down", "depressed"]),
        item("nausea", "Nausea", "tornado", .health, aliases: ["nauseous", "sick to my stomach"]),
        item("bloating", "Bloating", "circle.dashed", .health, aliases: ["bloated", "gas"]),
        item("heartburn", "Heartburn", "flame", .health, aliases: ["reflux", "acid"]),
        item("upsetStomach", "Upset stomach", "staroflife", .health, aliases: ["stomach ache", "diarrhea", "constipation"]),
        item("congestion", "Stuffy nose", "nose", .health, aliases: ["congestion", "blocked nose", "runny nose"]),
        item("soreThroat", "Sore throat", "mouth", .health, aliases: ["throat"]),
        item("cough", "Cough", "lungs", .health, aliases: ["coughing"]),
        item("backPain", "Back pain", "figure.walk", .health, aliases: ["back ache", "lower back"]),
        item("jointPain", "Joint pain", "figure.cooldown", .health, aliases: ["knee pain", "joints"]),
        item("dizziness", "Dizziness", "circle.hexagonpath", .health, aliases: ["dizzy", "lightheaded"]),
        item("poorSleep", "Restless night", "moon.zzz", .health, .night, aliases: ["insomnia", "couldn't sleep", "woke up a lot"]),
        item("pms", "PMS", "drop.halffull", .health),
        item("pregnant", "Pregnant", "figure.and.child.holdinghands", .health),
        item("travelling", "Travelling", "airplane", .health, aliases: ["flight", "jet lag", "trip"]),

        item("painMeds", "Pain medicine", "cross.vial", .medicines, aliases: ["ibuprofen", "paracetamol", "painkiller"]),
        item("sleepMeds", "Sleep medicine", "bed.double.circle", .medicines, .night, aliases: ["sleeping pill"]),
        item("antiAnxiety", "Anti-anxiety", "cross.vial", .medicines),
        item("adhdMeds", "ADHD medicine", "cross.vial", .medicines, aliases: ["adderall", "ritalin"]),
        item("birthControl", "Birth control", "cross.vial", .medicines, aliases: ["the pill"]),
        item("weightLossMeds", "Weight-loss medicine", "syringe", .medicines, aliases: ["ozempic", "glp-1", "mounjaro"]),

        item("tobacco", "Tobacco", "smoke", .substances, aliases: ["cigarette", "smoke", "nicotine", "vape"]),
        item("cannabis", "Cannabis", "leaf", .substances, aliases: ["weed", "thc"]),
        item("cbd", "CBD", "drop", .substances),

        item("morningSun", "Morning sunlight", "sunrise", .lightAndBody, aliases: ["sunlight", "morning light"]),
        item("daylight", "Daylight 20+ min", "sun.max", .lightAndBody, aliases: ["outside", "walk outside"]),
        item("naturalWake", "Woke with daylight", "sun.horizon", .lightAndBody),
        item("artificialWake", "Woke with artificial light", "lamp.desk", .lightAndBody),
        item("nap", "Nap", "zzz", .lightAndBody, .day, .count, aliases: ["siesta", "power nap"], questions: ["Nap"]),
        item("intimacy", "Intimacy", "heart", .lightAndBody, .night, .count, aliases: ["sex"], questions: ["Intimacy"]),
    ] + Tally.items

    private static let byId: [String: LogItem] = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    private static let byQuestion: [String: LogItem] = {
        var out: [String: LogItem] = [:]

        for item in items { for q in item.questions + [item.name] { out[q] = item } }
        return out
    }()

    static func item(id: String) -> LogItem? { byId[id] ?? (id == food.id ? food : nil) }

    static let food = item("food", "Food", "fork.knife", .food, .day, .amount(unit: "kcal"), aliases: [])
    static func item(forQuestion question: String) -> LogItem? { byQuestion[question] }

    static let defaultEnabled: [String] = ["mood", "alcohol", "magnesium", "lateMeal", "deviceInBed", "stress"]

    static let automatic: Set<String> = ["lateCaffeine"]
    static let caffeineItems: Set<String> = ["coffee", "tea", "energyDrink"]

    static let symptomItems: Set<String> = ["headache", "fatigue", "soreMuscles", "brainFog", "anxiety", "lowMood", "nausea",
                                            "bloating", "heartburn", "upsetStomach", "congestion", "soreThroat", "cough",
                                            "backPain", "jointPain", "dizziness", "poorSleep", "sick", "fever", "cramps"]

    struct Option: Identifiable, Hashable {
        let label: String
        var amount: Double?
        var unit: String?

        var minutes: Int?
        var note: String?
        var id: String { label }
    }

    private static func notes(_ names: String...) -> [Option] { names.map { Option(label: $0, note: $0) } }
    private static func lasting(_ minutes: Int...) -> [Option] { minutes.map { Option(label: "\($0) min", minutes: $0) } }

    static func options(for id: String) -> [Option] {
        switch id {
        case "coffee":
            [("Espresso", 63.0), ("Filter", 95), ("Latte", 75), ("Cold brew", 155), ("Decaf", 3)]
                .map { Option(label: "\($0.0), \(Int($0.1)) mg", amount: $0.1, unit: "mg") }
        case "tea": notes("Black", "Green", "Matcha", "Chai")
        case "alcohol": notes("Beer", "Wine", "Cocktail", "Spirits")
        case "meal": notes("Breakfast", "Lunch", "Dinner", "Snack")
        case "sauna": lasting(10, 15, 20, 30)
        case "iceBath": lasting(2, 3, 5, 10)
        case "coldShower": lasting(1, 2, 5)
        case "nap": lasting(20, 30, 60, 90)
        case "hotTub", "massage", "stretching", "breathing", "mindfulness": lasting(5, 10, 20, 30)
        default: []
        }
    }

    static func custom(question: String, numeric: Bool = false) -> LogItem {
        let picked = JournalCatalogStore.picked(for: question)
        return LogItem(id: "q:" + question, name: question,
                       symbol: picked?.symbol.flatMap { isPicture($0) ? nil : $0 } ?? symbol(forName: question), group: .custom,
                       when: .day, kind: numeric ? .count : .yesNo, aliases: [], questions: [question],
                       colorKey: picked?.color)
    }

    static func isPicture(_ name: String) -> Bool { name.hasPrefix("food3d-") || name.hasPrefix("log3d-") }

    static func symbol(forName name: String) -> String { match(forName: name)?.symbol ?? "circle.dashed" }

    static func resolve(_ phrase: String) -> LogItem? {
        let text = phrase.lowercased()
        var best: (item: LogItem, end: String.Index, length: Int)?
        for item in items {
            for term in [item.name.lowercased()] + item.aliases + item.questions.map({ $0.lowercased() }) where !term.isEmpty {
                guard let r = text.range(of: term, options: .backwards) else { continue }
                if let b = best, r.upperBound < b.end || (r.upperBound == b.end && term.count <= b.length) { continue }
                best = (item, r.upperBound, term.count)
            }
        }
        return best?.item
    }

    static func match(forName name: String) -> LogItem? {
        let text = name.lowercased()
        return items.first { item in ([item.name.lowercased()] + item.aliases).contains { text.contains($0) } }
    }
}
