#if os(iOS)
import Foundation
import AppIntents

public enum DrinkLogging {

    @MainActor public static var log: ((String, Int?) async -> String)?
}

enum DrinkKind: String, AppEnum {
    case water, sparkling, electrolyte, tea, coffee, milk, juice, beer, wine

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Drink"
    static let caseDisplayRepresentations: [DrinkKind: DisplayRepresentation] = [
        .water: "Water", .sparkling: "Sparkling water", .electrolyte: "Electrolyte drink", .tea: "Tea",
        .coffee: "Coffee", .milk: "Milk", .juice: "Juice", .beer: "Beer", .wine: "Wine",
    ]
}

struct LogDrinkIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log a Drink"
    static let description = IntentDescription("Logs your usual glass of water, or another drink, without opening Noop Aura.")

    static let isDiscoverable = false

    @Parameter(title: "Drink", default: .water)
    var drink: DrinkKind

    @Parameter(title: "Millilitres", description: "Leave empty for your usual size.")
    var millilitres: Int?

    init() {}

    init(drink: DrinkKind, millilitres: Int? = nil) {
        self.drink = drink
        self.millilitres = millilitres
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let line = await DrinkLogging.log?(drink.rawValue, millilitres) ?? String(localized: "Open Noop Aura once, then try again.")
        return .result(dialog: IntentDialog(stringLiteral: line))
    }
}
#endif
