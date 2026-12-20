import AppIntents
import SwiftUI
import WidgetKit

@available(iOS 18.0, *)
struct SyncStrapControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.noop.control.sync") {
            ControlWidgetButton(action: SyncStrapControlIntent()) {
                Label("Sync Strap", systemImage: "arrow.triangle.2.circlepath")
            }
        }
        .displayName("Sync Strap")
        .description("Pull your strap's history into Noop Aura.")
    }
}

@available(iOS 18.0, *)
struct AddFoodControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.noop.control.addfood") {
            ControlWidgetButton(action: OpenAddFoodIntent()) {
                Label("Add Food", systemImage: "fork.knife")
            }
        }
        .displayName("Add Food")
        .description("Open Noop Aura ready to log what you ate.")
    }
}

@available(iOS 18.0, *)
struct FastControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.noop.control.fast") {
            ControlWidgetButton(action: ToggleFastIntent()) {
                Label("Fast", systemImage: "timer")
            }
        }
        .displayName("Fast")
        .description("Start a fast, or end the one running.")
    }
}

@available(iOS 18.0, *)
struct LiveHeartRateControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.noop.control.liveheart") {
            ControlWidgetButton(action: LiveHeartRateControlIntent()) {
                Label("Live Heart Rate", systemImage: "heart.fill")
            }
        }
        .displayName("Live Heart Rate")
        .description("Show or hide your heart rate on the Lock Screen.")
    }
}

@available(iOS 18.0, *)
struct LogWaterControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.noop.control.logwater") {
            ControlWidgetButton(action: LogDrinkIntent()) {
                Label("Log Water", systemImage: "drop.fill")
            }
        }
        .displayName("Log Water")
        .description("Log your usual glass of water without opening Noop Aura.")
    }
}
