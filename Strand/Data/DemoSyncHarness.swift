#if DEBUG
import Foundation

enum DemoSyncHarness {

    static private(set) var active = false

    static let batteryPercent: Double = 72
    static let charging = false

    static let idleSeconds: Double = 5.0

    static let chunkTicks = 3
    static let chunkIntervalSeconds: Double = 1.2

    static func applyLaunchArgsIfNeeded() {
        active = CommandLine.arguments.contains("--demo-sync")
    }
}
#endif
