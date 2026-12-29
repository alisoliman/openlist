//
//  NextToolbar.swift
//  openlist
//

import SwiftUI

/// The window's top strip over every page, which draws its own title and
/// +: it takes no room, and holds only Show Sidebar while the sidebar is
/// hidden, and the strip the window drags from. It also announces the work
/// under way to VoiceOver as it starts, pauses and ends; the work itself
/// shows where the design puts it: Today's Up next, the Calendar's
/// card, Focus and its menu-bar clock.
struct NextToolbar: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nxTrafficLightsInset) private var trafficLightsInset

    private var workbench: Workbench { env.workbench }

    var body: some View {
        HStack(spacing: 6) {
            // With the sidebar hidden, the way to show it again by pointer.
            if !workbench.showsSidebar {
                Button { workbench.toggleSidebar() } label: {
                    Image(systemName: "sidebar.left").font(.system(size: NXType.body, weight: .medium))
                        .frame(width: 17, height: 17)
                        .overlay(alignment: .topTrailing) { NXAgentsDot().offset(x: 3, y: -2) }
                }
                .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.06), radius: 6,
                                                padding: EdgeInsets(top: 3, leading: 3, bottom: 3, trailing: 3),
                                                foreground: NX.ink(0.6)))
                .help("Show Sidebar (⌘\\)")
                .accessibilityLabel("Show Sidebar")
            }
            Spacer(minLength: 8)
        }
        .padding(.leading, 18 + trafficLightsInset)
        .padding(.trailing, 18)
        .frame(height: 52)
        .background(alignment: .top) {
            // The strip is the bar's top 38pt, above the page's header and
            // its +, so the window drags from its top with the sidebar hidden too.
            Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture())
                .frame(height: 38)
        }
        .onChange(of: recordingAnnouncement) { _, announcement in
            guard let announcement else { return }
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                userInfo: [.announcement: announcement, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
        .zIndex(40)
    }

    /// Only meaningful transitions announce; timer ticks and suggestions do not.
    private var recordingAnnouncement: String? {
        let calendar = env.calendar
        if let notice = calendar.notice { return notice }
        if let conflict = calendar.workConflict, let session = calendar.activeSession, session.occurrenceID == conflict.occurrenceID {
            return "Still recording. \(session.title) is running into \(workbench.conflictLabel(conflict, inSentence: true))."
        }
        if let session = calendar.activeSession { return "Recording work on \(session.title)." }
        if let title = calendar.completedWorkTitle { return "Completed \(title). Recording stopped." }
        if let task = calendar.resumableTask { return "Paused \(task.displayTitle). No time is being recorded." }
        return nil
    }
}
