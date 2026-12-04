import SwiftUI
import WidgetKit
import ActivityKit

/// Lock screen and Dynamic Island: "Volleyball in 24 min, Adnan drives".
struct PickupLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PickupAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: context.attributes.symbol).font(.title2).foregroundStyle(.tint).frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.title).font(.headline)
                    if !context.state.detail.isEmpty {
                        Text(context.state.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(context.state.startsAt, style: .timer).font(.title3.weight(.heavy)).monospacedDigit()
                    Text("until start").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .activityBackgroundTint(Color(.systemBackground).opacity(0.85))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: context.attributes.symbol).font(.title2) }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.startsAt, style: .timer).font(.title3.weight(.heavy)).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading) {
                        Text(context.attributes.title).font(.headline)
                        if !context.state.detail.isEmpty { Text(context.state.detail).font(.caption) }
                    }
                }
            } compactLeading: {
                Image(systemName: context.attributes.symbol)
            } compactTrailing: {
                Text(context.state.startsAt, style: .timer).monospacedDigit().frame(maxWidth: 52)
            } minimal: {
                Image(systemName: context.attributes.symbol)
            }
        }
    }
}
