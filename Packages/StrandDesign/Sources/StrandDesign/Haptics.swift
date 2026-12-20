import SwiftUI
#if os(watchOS)
import WatchKit
#elseif canImport(UIKit)
import UIKit
#endif

public enum StrandHaptic {
    case selection
    case light
    case commit
    case success
    case warning

    #if os(watchOS)

    private func fire() {
        let device = WKInterfaceDevice.current()
        switch self {
        case .selection: device.play(.click)
        case .light:     device.play(.click)
        case .commit:    device.play(.success)
        case .success:   device.play(.success)
        case .warning:   device.play(.failure)
        }
    }
    #elseif canImport(UIKit)

    private func fire() {
        switch self {
        case .selection: UISelectionFeedbackGenerator().selectionChanged()
        case .light:     UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .commit:    UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        case .success:   UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .warning:   UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
    }
    #endif

    public func play() {
        #if os(watchOS)
        fire()
        #elseif canImport(UIKit)
        fire()
        #endif
    }
}

public extension View {

    @ViewBuilder
    func strandHaptic<V: Equatable>(_ haptic: StrandHaptic, trigger: V) -> some View {
        #if os(iOS)
        if #available(iOS 17.0, *) {
            self.sensoryFeedback(trigger: trigger) { _, _ in haptic.sensory }
        } else { self }
        #else
        self
        #endif
    }
}

#if os(iOS)
@available(iOS 17.0, *)
private extension StrandHaptic {
    var sensory: SensoryFeedback {
        switch self {
        case .selection: return .selection
        case .light:     return .impact(weight: .light)
        case .commit:    return .impact(weight: .heavy)
        case .success:   return .success
        case .warning:   return .warning
        }
    }
}
#endif
