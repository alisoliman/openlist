//
//  StateWords.swift
//  openlist
//

import CoreGraphics
import Foundation

/// The words of "When things don't work" (MacStates), which the Mac draws
/// as it is and the iPhone as sheets, the same on both.
nonisolated enum StateWords {
    // Microphone off.
    static let micOffTitle = "Openlist can’t hear you"
    /// `device` as the platform names itself: "Mac", "iPhone", "iPad".
    static func micOffDetail(device: String) -> String {
        "Microphone access is off. Speech stays on this \(device) either way."
    }
    static let typeInstead = "Type instead"
    static let openSettings = "Open Settings"

    // Calendar not allowed yet.
    static let calendarTitle = "See your events next to your tasks"
    static let calendarDetail = "Openlist reads busy time to plan around it. It never edits your calendars."
    static let allowCalendar = "Allow calendar"
    /// The four grey blocks over it: each one's height and its ink's opacity.
    static let calendarBlocks: [(height: CGFloat, opacity: Double)] = [(60, 0.06), (84, 0.09), (44, 0.06), (70, 0.08)]
}
