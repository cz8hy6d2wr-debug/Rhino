#if os(iOS)
import Foundation

public enum LiveActivityStyle: String, CaseIterable, Identifiable {

    case pulse

    case ring

    case minimal

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pulse: String(localized: "Pulse")
        case .ring: String(localized: "Ring")
        case .minimal: String(localized: "Minimal")
        }
    }

    static let key = "noop.liveActivity.style"

    public static var current: LiveActivityStyle {
        UserDefaults(suiteName: WidgetSnapshot.suiteName)?.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .pulse
    }

    public static func set(_ style: LiveActivityStyle) {
        UserDefaults(suiteName: WidgetSnapshot.suiteName)?.set(style.rawValue, forKey: key)
    }
}
#endif
