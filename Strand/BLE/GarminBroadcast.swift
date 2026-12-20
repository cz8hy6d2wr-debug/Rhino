import Foundation

public enum GarminBroadcast {

    public static func isGarmin(name: String) -> Bool {
        ExperimentalBrand.recognise(name: name) == .garmin
    }

    public static let broadcastHint: [String] = [
        "On your Garmin watch, press and hold the menu button (or open the controls menu).",
        "Find Heart Rate or Sensors, then turn on Broadcast Heart Rate.",
        "While it's broadcasting, your watch shows up here as a regular heart-rate strap.",
        "Keep the watch awake and not connected to another app, then scan.",
    ]
}
