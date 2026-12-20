import WidgetKit
import SwiftUI
import ActivityKit
import StrandDesign

struct SyncLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SyncActivityAttributes.self) { context in

            HStack(spacing: 14) {
                syncGlyph(context.state.phase)
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.title)
                        .font(.caption).foregroundStyle(StrandPalette.textSecondary)
                    Text(context.state.status)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(StrandPalette.textPrimary)
                    if let detail = context.state.detail {
                        Text(detail).font(.caption2).foregroundStyle(StrandPalette.textSecondary)
                    }
                }
                Spacer()
                if syncIsActive(context.state.phase) {
                    syncElapsed(since: context.state.startedAt)
                        .font(.system(.headline, design: .rounded).monospacedDigit())
                        .foregroundStyle(StrandPalette.textPrimary)
                }
            }
            .padding()
            .activityBackgroundTint(StrandPalette.surfaceBase)
            .activitySystemActionForegroundColor(StrandPalette.textPrimary)
            .widgetURL(WidgetLink.strap.url)
        } dynamicIsland: { context in

            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label { Text(context.state.status) } icon: { syncGlyph(context.state.phase) }
                        .font(.subheadline)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if syncIsActive(context.state.phase) {
                        syncElapsed(since: context.state.startedAt)
                            .font(.system(.subheadline, design: .rounded).monospacedDigit())
                    }
                }
            } compactLeading: {

                syncGlyph(context.state.phase)
            } compactTrailing: {

                Text(context.state.chunks > 0 ? "\(context.state.chunks)" : "…")
                    .monospacedDigit()
            } minimal: {
                syncGlyph(context.state.phase)
            }
            .widgetURL(WidgetLink.strap.url)
        }
    }
}

func syncIsActive(_ phase: SyncActivityAttributes.Phase) -> Bool {
    phase == .connecting || phase == .syncing
}

func syncElapsed(since start: Date) -> some View {
    Text(timerInterval: start...Date.distantFuture, countsDown: false)
}

@ViewBuilder
func syncGlyph(_ phase: SyncActivityAttributes.Phase) -> some View {
    switch phase {
    case .connecting, .syncing:
        Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(StrandPalette.statusPositive)
    case .done:
        Image(systemName: "checkmark.circle.fill").foregroundStyle(StrandPalette.statusPositive)
    case .interrupted:
        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(StrandPalette.statusCritical)
    }
}
