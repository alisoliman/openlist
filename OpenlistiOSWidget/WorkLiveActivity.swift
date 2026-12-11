//
//  WorkLiveActivity.swift
//  OpenlistiOSWidget
//

import ActivityKit
import UIKit
import SwiftUI
import WidgetKit

/// Focus on the Lock Screen (`PhoneLive`) and in the Dynamic Island
/// (`PhoneIsland`): the Today ring, "Focus" with the four rounds as dots,
/// the task, and "18:42" counting down on the activity's own clock, so it
/// moves without updates and doesn't flash when one comes; Pause (Resume)
/// and Done under them. The island shows the ring and the timer compact,
/// the ring alone minimal, and the card with "Focus · round 2 of 4"
/// expanded; the system animates between them.
struct WorkLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkActivityAttributes.self) { context in
            // The Lock Screen hands a Live Activity a dark colour scheme in
            // either appearance (iOS 27, which draws it on its glass), so the
            // card reads the system's appearance from the trait collection:
            // `PhoneLive`'s light card in light, the island's colours in dark.
            let palette: FocusPalette = UITraitCollection.current.userInterfaceStyle == .dark ? .dark : .light
            FocusLockScreenView(state: context.state, taskID: UUID(uuidString: context.attributes.taskID),
                                occurrenceID: UUID(uuidString: context.attributes.occurrenceID), palette: palette)
                .activityBackgroundTint(palette.card)
                .activitySystemActionForegroundColor(palette.text)
                .widgetURL(WidgetLink.working.url)
        } dynamicIsland: { context in
            let taskID = UUID(uuidString: context.attributes.taskID)
            let occurrenceID = UUID(uuidString: context.attributes.occurrenceID)
            let clock = context.state.clock(at: .now)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    FocusIslandCard(state: context.state, clock: clock, taskID: taskID, occurrenceID: occurrenceID)
                        .dynamicTypeSize(...WidgetType.largest)
                }
            } compactLeading: {
                FocusCompactRing(state: context.state)
                    .padding(.leading, 2)
            } compactTrailing: {
                FocusCompactTimer(state: context.state)
                    .dynamicTypeSize(...WidgetType.largest)
            } minimal: {
                FocusCompactRing(state: context.state)
            }
            .widgetURL(WidgetLink.working.url)
            .keylineTint(FocusPalette.dark.text)
        }
    }
}
