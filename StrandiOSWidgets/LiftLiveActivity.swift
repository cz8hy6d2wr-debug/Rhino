import WidgetKit
import SwiftUI
import ActivityKit
import StrandDesign

struct LiftLiveActivity: Widget {
    private let banner = LiftBanner()

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiftActivityAttributes.self) { context in
            banner.lockScreen(context.state)
                .activityBackgroundTint(NoopPalette.canvas)
                .activitySystemActionForegroundColor(NoopPalette.textPrimary)
                .widgetURL(URL(string: "noop://lift-live"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    banner.expandedLeading(context.state)

                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 5) {
                        banner.totalClock(context.state)
                        Image(systemName: "clock.fill").font(.system(size: 12)).foregroundStyle(NoopPalette.textSecondary)
                    }
                    .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    banner.expandedBottom(context.state)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 4)
                }
            } compactLeading: {
                banner.stateMark(context.state, size: 7)
                    .frame(width: 18, height: 18)
            } compactTrailing: {
                banner.clock(context.state, compact: true)
                    .frame(minWidth: 36, alignment: .trailing)
            } minimal: {
                banner.stateMark(context.state, size: 8)
                    .frame(width: 22, height: 22)
            }
            .widgetURL(URL(string: "noop://lift-live"))
        }
    }
}
