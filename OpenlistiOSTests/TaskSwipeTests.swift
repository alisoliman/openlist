import Foundation
import Testing
@testable import OpenlistiOS

@MainActor
struct TaskSwipeTests {
    @Test func futureTimedTasksOfferNotificationPermissionAfterSaving() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        var offers = 0
        phone.env.actions.onFutureReminderSaved = { offers += 1 }
        let future = phone.env.now.addingTimeInterval(86_400)

        phone.env.actions.schedule([task], on: future, includesTime: false)
        #expect(offers == 0)
        phone.env.actions.schedule([task], on: phone.env.now.addingTimeInterval(-60), includesTime: true)
        #expect(offers == 0)
        phone.env.actions.schedule([task], on: future, includesTime: true)
        #expect(offers == 1)
        #expect(task.dueDate == future)

        let snapshot = CaptureDueDate.chosen(future, includesTime: true)
            .snapshot(CaptureParse("Call home", reference: phone.env.now), defaultDay: nil,
                      calendar: phone.env.settings.calendar)
        let captured = try phone.store.saveCapture(snapshot, destinationID: nil)
        phone.env.actions.reportCapture(captured)
        #expect(offers == 2)

        let reading = try #require(phone.list("Reading"))
        phone.store.setArchived(true, for: reading)
        phone.env.actions.schedule([task], on: future.addingTimeInterval(60), includesTime: true)
        #expect(offers == 2, "An inactive task must not trigger a permission request")
    }

    @Test func verticalAndDiagonalDragsRemainScrollGestures() {
        #expect(!TaskSwipeMotion.isHorizontal(x: 0, y: 100))
        #expect(!TaskSwipeMotion.isHorizontal(x: 100, y: 100))
        #expect(!TaskSwipeMotion.isHorizontal(x: -30, y: 100))
        #expect(TaskSwipeMotion.isHorizontal(x: 100, y: 20))
        #expect(TaskSwipeMotion.isHorizontal(x: -100, y: 20))
    }

    @Test func swipingRightDatesAndLeftSelectsUntilChanged() {
        let defaults = TestDefaults.make()
        let preferences = TaskSwipePreferences(defaults: defaults)
        #expect(preferences.right == .date)
        #expect(preferences.left == .select)
        #expect(preferences.summary == "Date · Select")
        preferences.set(.complete, for: .left)
        let reloaded = TaskSwipePreferences(defaults: defaults)
        #expect(reloaded.right == .date)
        #expect(reloaded.left == .complete)
        #expect(reloaded.summary == "Date · Done")
        reloaded.set(.complete, for: .right)
        #expect(reloaded.right == .complete)
        #expect(reloaded.left == .date, "Picking the other side's action swaps them")
        #expect(TaskSwipePreferences(defaults: defaults).left == .date)
    }

    @Test func unknownAndDuplicateSavedChoicesHaveUsableDefaults() {
        let defaults = TestDefaults.make()
        defaults.set("removed-action", forKey: "phone.swipe.right")
        defaults.set("date", forKey: "phone.swipe.left")
        let preferences = TaskSwipePreferences(defaults: defaults)
        #expect(preferences.right == .date)
        #expect(preferences.left == .select)
        // The old two shortcuts' keys mean nothing now.
        let old = TestDefaults.make()
        old.set("star", forKey: "phone.swipe.first")
        #expect(TaskSwipePreferences(defaults: old).summary == "Date · Select")
    }

    @Test func addingToTodayKeepsDueDateAndUndoRestoresMembership() throws {
        for offset in [-3, 0, 4] {
            let phone = try TestPhone(seeded: true)
            let task = try #require(phone.task("Start Piranesi"))
            let due = try #require(TestClock.calendar.date(byAdding: .day, value: offset, to: TestClock.mockupNow))
            phone.env.actions.schedule([task], on: due, includesTime: true)
            #expect(task.selectedForDay == nil)
            phone.env.actions.addToToday(task)
            #expect(task.isPlanned(on: TestClock.mockupNow, calendar: TestClock.calendar))
            #expect(task.dueDate == due)
            #expect(task.includesTime)
            #expect(phone.env.tray.message?.actionTitle == "Undo")
            phone.env.tray.performAction()
            #expect(task.selectedForDay == nil)
            #expect(task.dueDate == due)
            #expect(task.includesTime)
        }
    }

    @Test func repeatedLongRightNeverRemovesTodayOrCompletesTask() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.addToToday(task)
        let selected = task.selectedForDay
        phone.env.actions.addToToday(task)
        #expect(task.selectedForDay == selected)
        #expect(!task.isCompleted)
        #expect(task.dueDate == nil)
        #expect(phone.env.tray.message?.actionTitle == "Undo")
        phone.env.tray.performAction()
        #expect(task.selectedForDay == nil)
    }

    @Test func completedAndClosingTasksCannotBeAddedByFullSwipe() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.toggle(task)
        phone.env.actions.addToToday(task)
        #expect(task.selectedForDay == nil)
        phone.env.actions.settle(task.id)
        phone.env.actions.addToToday(task)
        #expect(task.isCompleted)
        #expect(task.selectedForDay == nil)
    }

    @Test func archivedAncestorsPreventTodayUntilTheSourceIsActiveAgain() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        let reading = try #require(phone.list("Reading"))
        let parent = try #require(phone.list("Home"))
        #expect(phone.store.moveList(reading, under: parent.id))
        let activeSnapshot = phone.store.listHierarchy()
        #expect(phone.env.actions.canAddToToday(task, hierarchy: activeSnapshot))

        phone.store.setArchived(true, for: parent)
        #expect(!reading.isArchived, "The inherited archive must be checked, not just the child's flag")
        #expect(!phone.env.actions.canAddToToday(task))
        #expect(!phone.env.actions.canAddToToday(task, hierarchy: phone.store.listHierarchy()))
        phone.env.actions.addToToday(task)
        #expect(task.selectedForDay == nil)
        #expect(task.dueDate == nil)
        #expect(phone.env.tray.message == nil, "An archived task must not report that it was added to Today")

        // A stale gesture snapshot may still allow the drag, but the action
        // above must recheck the live source rather than trusting that snapshot.
        #expect(phone.env.actions.canAddToToday(task, hierarchy: activeSnapshot))
        phone.store.setArchived(false, for: parent)
        #expect(phone.env.actions.canAddToToday(task))
        phone.env.actions.addToToday(task)
        #expect(task.isPlanned(on: TestClock.mockupNow, calendar: TestClock.calendar))
        phone.env.tray.performAction()
        #expect(task.selectedForDay == nil)
    }
}
