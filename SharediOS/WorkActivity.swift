//
//  WorkActivity.swift
//  SharediOS
//

import ActivityKit
import AppIntents
import Foundation

/// The Live Activity of Focus (`PhoneLive`, `PhoneIsland`): the Today ring,
/// "Focus" and its round dots, the task, the round's time left, and Pause
/// and Done. The app starts it when work starts, updates it as the work
/// pauses, breaks and resumes (and as Today's ring fills), and ends it when
/// the work stops.
nonisolated struct WorkActivityAttributes: ActivityAttributes {
    /// `FocusActivityState`, shared so the Mac's render harness can draw it.
    typealias ContentState = FocusActivityState

    /// The task and occurrence the work is on, which its buttons name.
    var taskID: String
    var occurrenceID: String
}

// The Live Activity's buttons run in the app, as the widgets' do, even from
// the Lock Screen.
extension PauseWorkIntent: LiveActivityIntent {}
extension ResumeWorkIntent: LiveActivityIntent {}
extension FinishWorkIntent: LiveActivityIntent {}
