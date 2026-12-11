import AppKit
import Foundation
import UserNotifications

/// Delivers only background nudges; foreground feedback stays in the calendar.
/// All mutation actions validate the whole current nudge and its occurrence.
@MainActor
final class CalendarNotificationBridge {
    private struct Nudge {
        let identifier: String
        let taskID: UUID
        let occurrenceID: UUID
        let category: String
        let title: String
        let body: String
    }

    private let store: Store
    private let calendar: CalendarCoordinator
    private let workbench: Workbench
    private let service: NotificationService
    /// Opens the main window again if it was closed, as a reminder's click
    /// does: the Calendar and the details a click opens are that window's.
    var openMainWindow: (() -> Void)?
    /// Clears the window before the Calendar shows there, as every arrival
    /// from outside it does. The app installs it.
    var prepare: () -> Void = {}
    private var updateTask: Task<Void, Never>?
    private var lastPostedID: String?
    private var deliveredStarts: Set<String> = Set(ReviewSession.defaults.stringArray(forKey: "work.deliveredStarts") ?? [])
    private var observers: [NSObjectProtocol] = []

    init(store: Store, calendar: CalendarCoordinator, workbench: Workbench,
         service: NotificationService = .shared) {
        self.store = store
        self.calendar = calendar
        self.workbench = workbench
        self.service = service
        guard ReviewSession.identifier == nil else { return }
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            let observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
            observers.append(observer)
        }
    }

    /// Call after coordinator nudge changes and once after bootstrap. The task
    /// yields once so a synchronous replan's intermediate nudges never escape.
    func update() {
        guard ReviewSession.identifier == nil else { return }
        updateTask?.cancel()
        updateTask = Task { [weak self] in
            await Task.yield()
            guard let self, !Task.isCancelled else { return }
            guard calendar.workNotificationsEnabled, !NSApp.isActive, let nudge = currentNudge else {
                await service.clearCalendarNudges()
                return
            }
            let alreadyPresent = await service.clearCalendarNudges(except: nudge.identifier)
            guard !Task.isCancelled, !NSApp.isActive, currentNudge?.identifier == nudge.identifier else { return }
            if alreadyPresent { lastPostedID = nudge.identifier; return }
            if nudge.category == NotificationService.calendarStartCategory && deliveredStarts.contains(nudge.identifier) { return }
            guard lastPostedID != nudge.identifier, await service.authorizeCalendarNudgeIfNeeded() else { return }
            guard !Task.isCancelled, !NSApp.isActive, currentNudge?.identifier == nudge.identifier else { return }
            let posted = await service.postCalendarNudge(identifier: nudge.identifier, title: nudge.title, body: nudge.body,
                                                         category: nudge.category, taskID: nudge.taskID, occurrenceID: nudge.occurrenceID)
            // A response or replan can race notification delivery. Never leave
            // the old action available after its matching nudge disappeared.
            guard currentNudge?.identifier == nudge.identifier, !NSApp.isActive else {
                service.removeCalendarNudge(identifier: nudge.identifier)
                return
            }
            if posted {
                lastPostedID = nudge.identifier
                if nudge.category == NotificationService.calendarStartCategory {
                    deliveredStarts.insert(nudge.identifier)
                    ReviewSession.defaults.set(Array(deliveredStarts), forKey: "work.deliveredStarts")
                }
            }
        }
    }

    /// The delegate passes only parsed values; no notification framework types
    /// enter the scheduling coordinator or its deterministic runtime checks.
    func handle(action: String, identifier: String, taskID: UUID, occurrenceID: UUID) {
        guard ReviewSession.identifier == nil else { return }
        service.removeCalendarNudge(identifier: identifier)
        guard action != UNNotificationDismissActionIdentifier else { return }
        if action == UNNotificationDefaultActionIdentifier {
            // In the main window, cleared first, as a reminder lands: the
            // task opens as its block on the Calendar opens it.
            openMainWindow?()
            prepare()
            // On the slot's day, whichever range the Calendar was stepped or moved to.
            workbench.showOnCalendar(slotOf: taskID, occurrenceID: occurrenceID)
            if let task = store.block(id: taskID), task.occurrenceID == occurrenceID {
                workbench.focusID = nil
                workbench.navigator.openTask(taskID)
            }
            NSApp.activate(ignoringOtherApps: true)
            update()
            return
        }
        guard let nudge = currentNudge, nudge.identifier == identifier,
              nudge.taskID == taskID, nudge.occurrenceID == occurrenceID,
              let task = store.block(id: taskID), task.occurrenceID == occurrenceID, !task.isCompleted else {
            update()
            return
        }
        switch action {
        case NotificationService.calendarStartAction where nudge.category == NotificationService.calendarStartCategory:
            // Focus, full window, as Up next's ▶ opens it.
            openMainWindow?()
            prepare()
            NSApp.activate(ignoringOtherApps: true)
            workbench.openFocus(on: taskID)
        case NotificationService.calendarLaterAction where nudge.category == NotificationService.calendarStartCategory:
            calendar.quietWork(WorkTaskReference(task))
        case TaskNotificationAction.done.rawValue:
            // As a reminder's Done: at once, with the window's Undo.
            workbench.complete([taskID], settleNow: true, clearsSelection: false)
        default: break
        }
        update()
    }

    /// Planned work's nudges, worded as a reminder is (MacNotify): the
    /// task's title over its list and what's happening, "Home · 14:00 · 90
    /// min" as its block starts, or "Home · estimate almost reached" as its
    /// work nears the estimate, with what the plan moves to make room.
    private var currentNudge: Nudge? {
        if let nudge = calendar.overrunNudge,
           let task = store.block(id: nudge.taskID), task.occurrenceID == nudge.occurrenceID, !task.isCompleted {
            let dates = "\(stamp(nudge.estimatedEnd)).\(stamp(nudge.proposedEnd))"
            let id = "\(NotificationService.calendarRequestPrefix)overrun.\(nudge.taskID).\(nudge.occurrenceID).heads-up.\(dates).\(nudge.movedTaskCount)"
            let count = nudge.movedTaskCount
            let impact = count == 0 ? "" : ", moving \(count) other \(count == 1 ? "task" : "tasks")"
            return Nudge(identifier: id, taskID: nudge.taskID, occurrenceID: nudge.occurrenceID,
                         category: NotificationService.calendarHeadsUpCategory, title: task.displayTitle,
                         body: detail(of: task, "estimate almost reached\(impact)"))
        }
        if let nudge = calendar.startNudge,
           let task = store.block(id: nudge.taskID), task.occurrenceID == nudge.occurrenceID, !task.isCompleted {
            let reminder = calendar.quietUntil[nudge.occurrenceID.uuidString] ?? 0
            let id = "\(NotificationService.calendarRequestPrefix)start.\(nudge.taskID).\(nudge.occurrenceID).\(reminder)"
            let block = calendar.visibleBlocks.first { $0.taskID == nudge.taskID && $0.occurrenceID == nudge.occurrenceID }
            let slot = block.map { "\(NXFormat.clock($0.start)) · \(NXUpNext.duration(Int($0.durationMinutes.rounded())))" }
            return Nudge(identifier: id, taskID: nudge.taskID, occurrenceID: nudge.occurrenceID,
                         category: NotificationService.calendarStartCategory, title: task.displayTitle,
                         body: detail(of: task, slot ?? "planned now"))
        }
        return nil
    }

    /// "Home · …": the task's list, then `what`.
    private func detail(of task: Block, _ what: String) -> String {
        [store.list(id: task.listID)?.displayTitle ?? "", what].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Date's exact bit pattern avoids rounding two distinct nudge windows into
    /// the same notification identity or accepting a response for the old one.
    private func stamp(_ date: Date) -> String { String(date.timeIntervalSinceReferenceDate.bitPattern) }
}
