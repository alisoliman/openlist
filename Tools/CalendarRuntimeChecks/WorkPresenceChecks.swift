import Foundation
import SwiftData

/// The iPhone's presence policy: its app is suspended while its user works,
/// so a clock gap keeps work recording and a relaunch can carry the open
/// session on. The Mac's default, pausing where the app last saw the work, is
/// covered by the gap and restart checks in main.swift.
func checkWorkPresencePolicy() throws {
    let lifetime = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
    let fixture = Store(context: lifetime.mainContext)
    fixture.bootstrap()
    let preferences = UserDefaults(suiteName: "openlist.presence.checks.\(UUID().uuidString)")!
    let source = ExternalCalendarSource(defaults: preferences, fixtureBusyTimes: [])
    var asked: [UUID] = []
    let phone = WorkPresencePolicy(pausesAfterClockGap: false, adoptsOpenSession: { asked.append($0.id); return true })
    let planner = CalendarCoordinator(store: fixture, defaults: preferences, externalCalendars: source, presence: phone)
    let work = Block(kind: .task, text: "Draft Q3 OKRs", listID: fixture.inboxList()!.id)
    work.selectedForDay = date(); work.schedulingEstimateMinutes = 90
    fixture.context.insert(work); fixture.save()
    planner.bootstrap(now: date(), monitorsEnabled: false)
    check(asked.isEmpty, "with no open session, the policy is never asked")

    check(planner.start(task: work, now: date(14, 10)), "work starts under the iPhone's policy")
    planner.tick(now: date(14, 10, 40))
    check(planner.activeSession?.taskID == work.id, "a suspended app's clock gap keeps the iPhone's work recording")
    check(planner.trackedMinutes(for: work, now: date(14, 10, 40)) == 40, "the time the app was suspended counts as work")

    let session = planner.activeSession!
    let relaunched = CalendarCoordinator(store: fixture, defaults: preferences, externalCalendars: source, presence: phone)
    relaunched.bootstrap(now: date(14, 11), monitorsEnabled: false)
    check(asked == [session.id], "a relaunch asks the policy about this device's open session")
    check(relaunched.activeSession?.id == session.id && relaunched.resumeTaskID == nil && relaunched.notice == nil,
          "an adopted session keeps running instead of pausing at its last heartbeat")
    check(relaunched.trackedMinutes(for: work, now: date(14, 11)) == 60,
          "an adopted session counts from its start")
    relaunched.pause(now: date(14, 11, 5))
    check(session.endedAt == date(14, 11, 5) && relaunched.resumeTaskID == work.id, "Pause after adoption records up to the tap")

    check(relaunched.start(task: work, now: date(14, 12)), "work starts again")
    relaunched.tick(now: date(14, 12, 2), checkClockGap: false)
    let declining = WorkPresencePolicy(pausesAfterClockGap: false, adoptsOpenSession: { _ in false })
    let declined = CalendarCoordinator(store: fixture, defaults: preferences, externalCalendars: source, presence: declining)
    declined.bootstrap(now: date(14, 13), monitorsEnabled: false)
    check(declined.activeSession == nil && declined.resumeTaskID == work.id, "a session the policy declines is offered to resume")
    check(fixture.workSessions(taskID: work.id).allSatisfy { $0.endedAt != nil }
          && fixture.workSessions(taskID: work.id).contains { $0.endedAt == date(14, 12, 2) },
          "a declined session closes at its last heartbeat, as on the Mac")

    fixture.toggleCompletion(work, now: date(14, 13, 1))
    let stale = WorkSession(task: work, deviceID: fixture.calendarDeviceID!, startedAt: date(14, 13, 2))
    fixture.context.insert(stale); fixture.save()
    asked = []
    let afterDone = CalendarCoordinator(store: fixture, defaults: preferences, externalCalendars: source, presence: phone)
    afterDone.bootstrap(now: date(14, 14), monitorsEnabled: false)
    check(asked.isEmpty && afterDone.activeSession == nil && stale.endedAt != nil,
          "an open session of a completed task is never adopted")
}

/// The clock rests while no work runs. Work that starts still has to get its
/// first tick in time, or the wait reads as time away and pauses it.
func checkClock() throws {
    let lifetime = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
    defer { withExtendedLifetime(lifetime) {} }
    let fixture = Store(context: lifetime.mainContext)
    fixture.bootstrap()
    func add(_ title: String) -> Block {
        let task = Block(kind: .task, text: title, listID: fixture.inboxList()!.id)
        task.schedulingEstimateMinutes = 90
        fixture.context.insert(task); fixture.save()
        return task
    }
    func launch(_ presence: WorkPresencePolicy = .pausesWhenUnobserved, now: Date = .now, clock: Bool = true,
                meetings: [FixedBusyTime] = []) -> (CalendarCoordinator, ExternalCalendarSource) {
        let source = ExternalCalendarSource(defaults: defaults, fixtureBusyTimes: meetings)
        let planner = CalendarCoordinator(store: fixture, defaults: defaults, externalCalendars: source, presence: presence)
        planner.bootstrap(now: now, monitorsEnabled: clock)
        return (planner, source)
    }
    let first = add("Draft Q3 OKRs"), second = add("Review the proposal")

    // The timer itself, by the moment its next tick counts from, so a slow
    // machine can't change the answer.
    /// Whether the clock is slow and ticks five minutes after a look at the
    /// calendars at `look`, a second over, so it finds them due.
    func rests(_ planner: CalendarCoordinator, from look: Date) -> Bool {
        abs(planner.nextTick!.timeIntervalSince(look) - 301) < 1
    }
    func isQuick(_ planner: CalendarCoordinator) -> Bool { planner.nextTick! < Date.now.addingTimeInterval(16) }
    /// The timer's next tick at the latest its tolerance lets it come.
    func nextTick(of planner: CalendarCoordinator) -> Date { planner.nextTick!.addingTimeInterval(planner.clockInterval / 10) }
    // Opened so long ago that the first tick is half a minute late.
    let late = Date.now, opened = late.addingTimeInterval(-331)
    let (planner, _) = launch(now: opened)
    check(rests(planner, from: opened), "with no work running, the clock ticks five minutes after it looked at the calendars")
    planner.tick(now: late)
    check(rests(planner, from: late), "a tick that came late puts the next off as much, so that one finds them due too")
    check(planner.start(task: first) && isQuick(planner), "work started after a quiet spell doesn't wait for the slow clock's next tick")
    planner.tick(now: nextTick(of: planner))
    check(planner.activeSession?.taskID == first.id && planner.notice == nil, "so it's still running at the next tick")
    check(planner.start(task: second) && isQuick(planner), "switching tasks keeps the clock quick")
    planner.tick(now: nextTick(of: planner))
    check(planner.activeSession?.taskID == second.id, "and the switched-to work runs on past its first tick")
    planner.pause()
    check(rests(planner, from: late) && planner.resumableTask?.id == second.id, "paused work lets the clock rest until the calendars are due")
    planner.workNotificationsEnabled = true
    check(isQuick(planner), "notifications about planned work keep the clock quick, to come as a slot starts")
    check(planner.start(task: second), "work resumes with notifications on")
    planner.pause()
    check(isQuick(planner), "and pausing doesn't slow it then")
    planner.workNotificationsEnabled = false
    check(rests(planner, from: late), "turned off, they let it rest again")
    let woken = Date.now
    planner.handleMacReturn(now: woken)
    check(rests(planner, from: woken), "the Mac waking looks at the calendars, and the five minutes start over")

    // A session carried on at launch, as a review copy's and an iPhone's are.
    check(planner.start(task: first), "a session is left open")
    let session = planner.activeSession!
    let again = Date.now
    let (relaunched, _) = launch(WorkPresencePolicy(adoptsOpenSession: { _ in true }), now: again)
    check(relaunched.activeSession?.id == session.id && isQuick(relaunched), "a session adopted at launch starts the clock quick")
    relaunched.tick(now: nextTick(of: relaunched))
    check(relaunched.activeSession?.id == session.id, "and is still running at its first tick")
    // Another device closing it is a save like any other.
    session.endedAt = .now
    fixture.save()
    relaunched.storeDidChange()
    check(relaunched.activeSession == nil && rests(relaunched, from: again), "work closed by another device lets the clock rest")

    // What the slow clock notices, at its own pace.
    let meeting = FixedBusyTime(id: "review", title: "Design review", start: date(14, 15), end: date(14, 16))
    let (idle, calendars) = launch(now: date(14, 9), clock: false, meetings: [meeting])
    check(idle.nextTick == nil, "with its monitors off, the coordinator runs no clock")
    var told = 0
    idle.onWidgetStateChange = { told += 1 }
    var now = date(14, 9), looks = 0
    func quietHour(editing: Bool = false) -> (ticks: Int, changes: Int) {
        let end = now.addingTimeInterval(3600), revision = calendars.revision
        var ticks = 0
        while now.addingTimeInterval(idle.clockInterval) <= end {
            now += idle.clockInterval
            ticks += 1
            if editing {
                looks += 1
                calendars.editFixture([FixedBusyTime(id: "review", title: "Design review \(looks)", start: meeting.start, end: meeting.end)])
            }
            idle.tick(now: now)
        }
        return (ticks, calendars.revision - revision)
    }
    check(quietHour() == (12, 0) && told == 0, "an hour with nothing to do takes 12 ticks, and none says the calendars or the plan changed")
    check(quietHour(editing: true) == (12, 12), "each looks at the calendars, which finds a change EventKit didn't report")
    let slot = fixture.setPlacement(for: first, start: now, end: now.addingTimeInterval(240), isPinned: true)!
    idle.storeDidChange(now: now)
    now += idle.clockInterval
    told = 0
    idle.tick(now: now)
    check(idle.plan.assessments.first { $0.taskID == first.id }?.conflicts.contains(AdaptiveScheduler.missedPlacementConflict) == true && told == 1,
          "a slot gone by is noticed at the next tick, which tells the widgets")
    func suggestion() -> Date? { idle.plan.blocks.first { $0.taskID == first.id }?.start }
    let suggested = suggestion()
    check(quietHour() == (12, 0) && suggestion() != suggested && told == 1, "from then on the planner only moves its own suggestion, which tells nobody")
    let another = fixture.setPlacement(for: first, start: date(14, 14), end: date(14, 14, 30), isPinned: true)!
    idle.storeDidChange(now: now)
    let planned = idle.plan.blocks.filter { $0.taskID == first.id }.map(\.placementID)
    told = 0
    idle.tick(now: date(14, 17))
    check(planned == [nil, another.id] && told == 1, "a slot that went by in one long gap with a suggestion ahead of it is told too")
    fixture.removePlacement(slot)
    fixture.removePlacement(another)
    idle.tick(now: date(14, 23, 58))
    calendars.editFixture([])
    idle.tick(now: date(15, 0, 3))
    check(idle.plan.start == calendar.startOfDay(for: date(15)) && calendars.busyTimes.isEmpty,
          "the first tick after midnight plans the new day and looks at the calendars for it")

    // Paused work that can't go on is dropped by the change that ended it.
    check(idle.start(task: second, now: date(15, 9)), "work to pause starts")
    idle.pause(now: date(15, 9, 10))
    second.isCompleted = true
    fixture.save()
    idle.storeDidChange(now: date(15, 9, 11))
    check(idle.resumeTaskID == nil, "finished elsewhere, paused work is no longer offered, without waiting for a tick")

    // Coming back to an iPhone app ticks after a suspension of any length.
    calendars.editFixture([meeting])
    idle.tick(now: date(15, 9, 13))
    check(calendars.busyTimes.isEmpty, "a tick two minutes after a look leaves the calendars alone")
    idle.tick(now: date(16, 8))
    check(calendars.busyTimes.count == 1 && idle.plan.start == calendar.startOfDay(for: date(16)), "one after a day away looks at them and plans the new day")

    // The same day starting at another hour is no new day to the system, but
    // the widgets count late tasks from it.
    let (travelling, _) = launch()
    var heard = false
    travelling.onWidgetStateChange = { heard = true }
    let home = NSTimeZone.default
    defer { NSTimeZone.default = home }
    NSTimeZone.default = TimeZone(secondsFromGMT: home.secondsFromGMT() - 3600)!
    NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
    let deadline = Date.now.addingTimeInterval(10)
    while !heard, Date.now < deadline { RunLoop.main.run(until: .now.addingTimeInterval(0.02)) }
    check(heard && travelling.plan.start == Calendar.current.startOfDay(for: .now),
          "a new time zone plans the day again and tells the widgets, without waiting for the slow clock")
}
