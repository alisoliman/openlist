//
//  TodaySkeleton.swift
//  OpenlistiOS
//

import SwiftUI

/// Today before there's a single task: ghost rows where the day's tasks
/// will be, and Add a task.
struct TodaySkeleton: View {
    let add: () -> Void

    var body: some View {
        OLSkeletonState(.rows(3), title: "No tasks yet",
                        message: "What’s due, planned or flagged today gathers here.",
                        actionTitle: "Add a task", action: add)
    }
}
