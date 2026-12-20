#if os(iOS)
import Foundation
import AppIntents
import WidgetKit

public enum StacksLogging {
    @MainActor public static var toggle: ((String) async -> Void)?

    static func flipShown(_ id: String, now: Date = Date()) {
        guard var panels = WidgetPanels.load(), var stacks = panels.stacks,
              let index = stacks.capsules.firstIndex(where: { $0.id == id }) else { return }

        if !Calendar.current.isDate(panels.updated, inSameDayAs: now) {
            stacks.capsules = stacks.capsules.map { var c = $0; c.taken = false; return c }
            panels.updated = now
        }
        stacks.capsules[index].taken.toggle()
        panels.stacks = stacks
        let previous = WidgetPanels.load()
        guard panels.saveIfChanged(previous: previous) else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: "StacksWidget")
    }
}

struct TakeStackItemIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Take a Supplement"
    static let description = IntentDescription("Ticks one of today's supplements off in Aura, or back on.")

    static let isDiscoverable = false

    @Parameter(title: "Stack entry")
    var entry: String

    init() {}

    init(entry: String) {
        self.entry = entry
    }

    func perform() async throws -> some IntentResult {
        StacksLogging.flipShown(entry)
        await StacksLogging.toggle?(entry)
        return .result()
    }
}
#endif
