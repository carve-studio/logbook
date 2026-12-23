import ActivityKit
import SwiftUI
import WidgetKit

@main struct FocusWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusAttributes.self) { context in
            FocusCard(count: context.state, over: context.isStale).activityBackgroundTint(Tone.paper)
        } dynamicIsland: { context in
            let count = context.state, over = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Ring(count: count, over: over).frame(width: 36, height: 36).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(count.title).hand(17, bold: true).lineLimit(2)
                        Text(count.words(over)).hand(14).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) { Clock(count: count, over: over).hand(20).monospacedDigit().multilineTextAlignment(.trailing).frame(width: 64, alignment: .trailing) }
            } compactLeading: {
                Ring(count: count, over: over).frame(width: 20, height: 20)
            } compactTrailing: {
                Clock(count: count, over: over).monospacedDigit().multilineTextAlignment(.trailing).frame(width: 46, alignment: .trailing)
            } minimal: {
                Ring(count: count, over: over).frame(width: 20, height: 20)
            }
        }
    }
}
