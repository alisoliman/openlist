import Foundation
import SwiftData

func checkWorkCompanion() throws {
    let lifetime = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
    let fixture = Store(context: lifetime.mainContext)
    fixture.bootstrap()
    let preferences = UserDefaults(suiteName: "openlist.work.checks.\(UUID().uuidString)")!
    let source = ExternalCalendarSource(defaults: preferences, fixtureBusyTimes: [])
    let planner = CalendarCoordinator(store: fixture, defaults: preferences, externalCalendars: source)
    let first = Block(kind: .task, text: "Prepare the plan", listID: fixture.inboxList()!.id)
    first.selectedForDay = date(); first.schedulingEstimateMinutes = 30
    let second = Block(kind: .task, text: "Review the proposal", listID: first.listID)
    second.selectedForDay = date(); second.schedulingEstimateMinutes = 30
    fixture.context.insert(first); fixture.context.insert(second); fixture.save()
    fixture.setPlacement(for: first, start: date(), end: date(14, 9, 30), isPinned: true)
    planner.bootstrap(now: date(), monitorsEnabled: false)
    let reference = WorkTaskReference(first)
    check(!planner.workNotificationsEnabled, "background suggestions require opt-in")
    check(planner.startNudge?.taskID == first.id, "a slot that has started offers Start")
    planner.quietWork(reference, now: date())
    check(planner.startNudge == nil, "Later quiets the suggestion")
    planner.tick(now: date(14, 9, 5), checkClockGap: false)
    check(planner.startNudge?.taskID != first.id, "a later tick cannot bypass occurrence-based quieting")
    let restored = CalendarCoordinator(store: fixture, defaults: preferences, externalCalendars: source)
    restored.bootstrap(now: date(14, 9, 6), monitorsEnabled: false)
    check(restored.quietUntil[reference.occurrenceID.uuidString] == date(14, 9, 15).timeIntervalSince1970, "quieting survives a coordinator restart")
    check(planner.start(task: first, now: date()), "explicit start records the selected occurrence")
    planner.stopWorking(now: date(14, 9, 5))
    check(planner.activeSession == nil && planner.resumableTask?.id == first.id && !first.isCompleted, "Stop saves time, keeps the task open, and offers Resume")
    check(fixture.workSessions(taskID: first.id).first?.durationMinutes() == 5, "manual Stop records the actual five minutes")
    let afterStop = CalendarCoordinator(store: fixture, defaults: preferences, externalCalendars: source)
    afterStop.bootstrap(now: date(14, 9, 10), monitorsEnabled: false)
    check(afterStop.resumableTask?.id == first.id && afterStop.activeSession == nil, "a stopped session survives reopening without counting the gap")
    check(planner.start(task: first, now: date(14, 9, 10)), "Resume starts another work segment")
    check(planner.start(task: second, now: date(14, 9, 12)), "starting a different task switches straight away")
    check(planner.activeSession?.taskID == second.id && planner.resumableTask == nil, "the switched-from task is not left waiting to resume")
    check(fixture.workSessions().filter { $0.endedAt == nil }.count == 1, "switch leaves exactly one open segment")
    check(fixture.workSessions(taskID: first.id).first?.durationMinutes() == 2, "switch saves the prior segment at the click time")
    planner.complete(task: second, now: date(14, 9, 14))
    check(second.isCompleted && planner.activeSession == nil && planner.completedWorkTitle == second.displayTitle, "completion reports the task that stopped recording")
    // Saving the completion can replan at once, invalidating the occurrence
    // it finished: that's the completion's own news, not a stale warning.
    let third = Block(kind: .task, text: "Send the notes", listID: first.listID)
    third.selectedForDay = date(); third.schedulingEstimateMinutes = 30
    fixture.context.insert(third); fixture.save()
    check(planner.start(task: third, now: date(14, 9, 15)), "a third task starts recording")
    fixture.onDidSave = { planner.tick(now: date(14, 9, 20), checkClockGap: false, materialChange: true) }
    planner.complete(task: third, now: date(14, 9, 20))
    fixture.onDidSave = nil
    check(planner.notice == nil && planner.completedWorkTitle == third.displayTitle,
          "synchronous completion replan does not publish a stale occurrence warning")

    // Start is never refused: outside the list's hours work records with no block to grow.
    first.schedulingEstimateMinutes = 30; first.selectedForDay = date()
    fixture.clearCalendarHistory()
    planner.replan(now: date(14, 20))
    check(planner.start(task: first, now: date(14, 20)), "Start working records outside the list's hours")
    check(planner.activeSession?.startedAt == date(14, 20), "and from the moment it was started")
    planner.tick(now: date(14, 20, 45), checkClockGap: false)
    check(planner.activeSession != nil && planner.workExtension == nil && planner.workConflict == nil, "past its estimate outside hours, work simply keeps recording")
    check(planner.visibleBlocks.first { $0.isActive }?.end == date(14, 20, 45), "and each heartbeat draws it up to now")
    planner.stopWorking(now: date(14, 20, 50))
    check(planner.trackedMinutes(for: first, now: date(14, 21)) == 50, "work outside hours records every minute until Stop")
    first.isCompleted = true; fixture.save(); planner.tick(now: date(14, 20, 50), checkClockGap: false)
    check(planner.resumableTask == nil, "external completion invalidates stale Resume")

    // Started before its list's hours, it has them to end in once they begin.
    let standUp = FixedBusyTime(id: "stand-up", title: "Stand-up", start: date(15, 9, 10), end: date(15, 9, 30))
    let early = CalendarCoordinator(store: fixture, defaults: preferences,
                                    externalCalendars: ExternalCalendarSource(defaults: preferences, fixtureBusyTimes: [standUp]))
    let agenda = Block(kind: .task, text: "Read the agenda", listID: first.listID)
    agenda.schedulingEstimateMinutes = 30
    fixture.context.insert(agenda); fixture.save()
    early.bootstrap(now: date(15, 8, 50), monitorsEnabled: false)
    check(early.start(task: agenda, now: date(15, 8, 50)) && early.visibleBlocks.first { $0.isActive }?.end == date(15, 9, 20),
          "work started before the hours is drawn to its estimate")
    var changes = 0
    early.onWidgetStateChange = { changes += 1 }
    early.tick(now: date(15, 8, 55), checkClockGap: false)
    check(changes == 0, "a heartbeat that draws nothing new leaves the widgets alone")
    early.tick(now: date(15, 9, 1), checkClockGap: false)
    check(early.visibleBlocks.first { $0.isActive }?.end == standUp.start && changes == 1, "and to the next meeting once they begin")
    early.stopWorking(now: date(15, 9, 5))
    withExtendedLifetime(lifetime) {}
}

/// A slot given while the disk is full is saved by the running work's next
/// heartbeat, and drawn then.
func checkHeartbeatAfterFailedSave() throws {
    let lifetime = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
    defer { withExtendedLifetime(lifetime) {} }
    var isFull = false
    let fixture = Store(context: lifetime.mainContext) {
        if isFull { throw CocoaError(.fileWriteOutOfSpace) }
        try $0.save()
    }
    fixture.bootstrap()
    let preferences = UserDefaults(suiteName: "openlist.heartbeat.checks.\(UUID().uuidString)")!
    let planner = CalendarCoordinator(store: fixture, defaults: preferences,
                                      externalCalendars: ExternalCalendarSource(defaults: preferences, fixtureBusyTimes: []))
    let memo = Block(kind: .task, text: "Write the memo", listID: fixture.inboxList()!.id)
    let parcel = Block(kind: .task, text: "Fetch the parcel", listID: memo.listID)
    fixture.context.insert(memo); fixture.context.insert(parcel); fixture.save()
    planner.bootstrap(now: date(), monitorsEnabled: false)
    var now = date()
    fixture.onDidSave = { planner.storeDidChange(now: now) }
    check(planner.start(task: memo, now: now), "work is running as the disk fills up")
    isFull = true
    fixture.setPlacement(for: parcel, start: date(14, 15), end: date(14, 16))
    check(fixture.hasUnsavedChanges, "a slot given then can't be saved")
    isFull = false
    now = date(14, 9, 1)
    planner.tick(now: now, checkClockGap: false)
    check(!fixture.hasUnsavedChanges && planner.visibleBlocks.contains { $0.taskID == parcel.id },
          "once there's room, the next heartbeat saves it and the calendar draws it")
}
