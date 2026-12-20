import SwiftUI

import UIKit
public typealias PlatformImage = UIImage

extension Image {

    init(platformImage: PlatformImage) {
        self.init(uiImage: platformImage)
    }
}

enum PlatformPasteboard {
    static func copy(_ string: String) {
        UIPasteboard.general.string = string
    }
}

enum Platform {

    static var deviceNoun: String {
        return "iPhone"
    }

    static var deviceNounPhrase: String { String(localized: "this \(deviceNoun)") }
}

enum PlatformOpen {
    @MainActor static func url(_ url: URL) {
        UIApplication.shared.open(url)
    }
}

enum ScreenIdle {
    enum Reason: Hashable {

        case session

        case strapSync

        case workout
    }

    static let strapSyncKeepAwakeKey = "syncKeepScreenOn"

    @MainActor private static var holds: Set<Reason> = []

    @MainActor static var isHeld: Bool { !holds.isEmpty }

    @MainActor static func keepAwake(_ on: Bool) {
        hold(.session, on)
    }

    @MainActor static func hold(_ reason: Reason, _ on: Bool) {
        if on { holds.insert(reason) } else { holds.remove(reason) }
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = !holds.isEmpty
        #endif
    }
}

#if os(iOS)
import SwiftUI

struct NoopWorkoutScreenAwake: ViewModifier {
    static let settingKey = "workoutKeepScreenOn"
    static let quietSeconds: TimeInterval = 15 * 60

    let activity: AnyHashable
    @AppStorage(Self.settingKey) private var enabled = false
    @State private var lastActivity = Date()

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(TapGesture().onEnded { touched() })
            .onAppear { touched() }
            .onDisappear { ScreenIdle.hold(.workout, false) }
            .onChange(of: activity) { _, _ in touched() }
            .onChange(of: enabled) { _, _ in touched() }
            .task(id: lastActivity) {

                try? await Task.sleep(for: .seconds(Self.quietSeconds))
                guard !Task.isCancelled else { return }
                ScreenIdle.hold(.workout, false)
            }
    }

    private func touched() {
        lastActivity = Date()
        ScreenIdle.hold(.workout, enabled)
    }
}

extension View {
    func noopWorkoutScreenAwake(activity: AnyHashable) -> some View { modifier(NoopWorkoutScreenAwake(activity: activity)) }
}
#endif
