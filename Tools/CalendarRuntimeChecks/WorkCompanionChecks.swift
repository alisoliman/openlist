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
    // Flagged, so the planner takes it first.
    first.selectedForDay = date(); first.schedulingEstimateMinutes = 30; first.isFlagged = true
    let second = Block(kind: .task, text: "Review the proposal", listID: first.listID)
    second.selectedForDay = date(); second.schedulingEstimateMinutes = 30
    fixture.context.insert(first); fixture.context.insert(second); fixture.save()
    planner.bootstrap(now: date(), monitorsEnabled: false)
    let reference = WorkTaskReference(first)
    check(!planner.workNotificationsEnabled, "background suggestions require opt-in")
    let anchors = planner.plan.blocks.map(\.start)
    let secondSlot = planner.plan.blocks.first { $0.taskID == second.id }!
    check(planner.moveOverlaps(secondSlot, to: date()).isEmpty && planner.plan.blocks.map(\.start) == anchors && fixture.placements().isEmpty,
          "a move's preview never mutates saved placements or the plan, and never names flexible work, which the calendar doesn't draw")
    planner.quietWork(reference, now: date())
    check(planner.startNudge == nil && planner.plan.blocks.map(\.start) == anchors, "Later quiets the suggestion without moving the plan")
    planner.tick(now: date(14, 9, 5), checkClockGap: false)
    check(planner.startNudge?.taskID != first.id, "a missed-start replan cannot bypass occurrence-based quieting")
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
    first.schedulingEstimateMinutes = 30; first.selectedForDay = date(); first.isFlagged = true
    fixture.clearCalendarHistory()
    planner.replan(now: date(14, 20))
    check(planner.start(task: first, now: date(14, 20)), "Start working records outside the list's hours")
    check(planner.activeSession?.startedAt == date(14, 20) && !planner.plan.blocks.contains { $0.isActive }, "work outside the list's hours has no block in the plan")
    planner.tick(now: date(14, 20, 45), checkClockGap: false)
    check(planner.activeSession != nil && planner.workExtension == nil && planner.workConflict == nil, "past its estimate outside hours, work simply keeps recording")
    check(planner.visibleBlocks.first { $0.isActive }?.end == date(14, 20, 45), "and each heartbeat draws it up to now")
    planner.stopWorking(now: date(14, 20, 50))
    check(planner.trackedMinutes(for: first, now: date(14, 21)) == 50, "work outside hours records every minute until Stop")
    first.isCompleted = true; fixture.save(); planner.tick(now: date(14, 20, 50), checkClockGap: false)
    check(planner.resumableTask == nil, "external completion invalidates stale Resume")
    withExtendedLifetime(lifetime) {}
}
