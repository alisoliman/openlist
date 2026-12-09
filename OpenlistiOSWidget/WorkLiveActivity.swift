//
//  WorkLiveActivity.swift
//  OpenlistiOSWidget
//

import ActivityKit
import SwiftUI
import WidgetKit

/// Focus on the Lock Screen and in the Dynamic Island (`Widgets` artboard):
/// a dark card with the round's ring draining round Pause, "Pomodoro 2 of
/// 4", the task, and "18:42" counting down on the activity's own clock, so
/// it moves without updates and doesn't flash when one comes. The island
/// shows the ring and the timer compact, the ring alone minimal, and the
/// card with Done expanded; the system animates between them.
struct WorkLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkActivityAttributes.self) { context in
            FocusLockScreenView(state: context.state, taskID: UUID(uuidString: context.attributes.taskID),
                                occurrenceID: UUID(uuidString: context.attributes.occurrenceID))
                .activityBackgroundTint(FocusInk.card)
                .activitySystemActionForegroundColor(FocusInk.text)
                .widgetURL(WidgetLink.working.url)
        } dynamicIsland: { context in
            let taskID = UUID(uuidString: context.attributes.taskID)
            let occurrenceID = UUID(uuidString: context.attributes.occurrenceID)
            let clock = context.state.clock(at: .now)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    FocusRingButton(state: context.state, clock: clock, taskID: taskID, occurrenceID: occurrenceID, size: 52)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    FocusTimer(clock: clock, size: 30)
                        .dynamicTypeSize(...WidgetType.largest)
                        .padding(.trailing, 4)
                        .frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.center) {
                    FocusHeadline(state: context.state, clock: clock)
                        .dynamicTypeSize(...WidgetType.largest)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    FocusExpandedBottom(state: context.state, taskID: taskID, occurrenceID: occurrenceID)
                        .dynamicTypeSize(...WidgetType.largest)
                        .padding(.horizontal, 4)
                        .padding(.top, 6)
                }
            } compactLeading: {
                FocusCompactRing(state: context.state)
            } compactTrailing: {
                FocusCompactTimer(state: context.state)
                    .dynamicTypeSize(...WidgetType.largest)
            } minimal: {
                FocusCompactRing(state: context.state)
            }
            .widgetURL(WidgetLink.working.url)
            .keylineTint(FocusInk.text)
        }
    }
}
