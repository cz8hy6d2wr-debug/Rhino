import Foundation

public enum TestCentreLayout {

    static func rank(_ p: TestPriority) -> Int {
        switch p {
        case .high: return 0
        case .med: return 1
        case .low: return 2
        }
    }

    public static func order(_ modes: [TestMode], is5MG: Bool) -> [TestMode] {
        modes
            .filter { is5MG || !$0.requires5MG }
            .enumerated()
            .sorted { a, b in
                let ra = rank(a.element.priority), rb = rank(b.element.priority)
                return ra == rb ? a.offset < b.offset : ra < rb
            }
            .map { $0.element }
    }

    public static func visibleModes(is5MG: Bool) -> [TestMode] {
        order(TestModeRegistry.all, is5MG: is5MG)
    }
}

public extension TestCentreLayout {

    static func statusText(for mode: TestMode, active: Bool, elapsedSeconds: Double?,
                           capturedUnits: Int? = nil) -> String {
        guard active else { return "Off" }
        switch mode.capture {
        case .toggle:
            return "On"
        case let .guided(unit, defaultCount):
            let k: Int
            if let captured = capturedUnits {

                k = min(max(captured, 0), defaultCount)
            } else {

                let elapsed = max(0, elapsedSeconds ?? 0)
                let dayIndex = Int(ceil(elapsed / 86_400.0))
                k = min(max(dayIndex, 1), defaultCount)
            }
            return "Capturing \(k) of \(defaultCount) \(unit.rawValue)"
        }
    }
}
