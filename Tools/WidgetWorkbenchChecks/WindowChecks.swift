import AppKit
import Foundation
@testable import OpenlistWorkbench

// The window's own navigation and focus, through the app's Workbench: the
// focus moving on to the row beside one that leaves, the details staying
// open through Back and handing their task to a window of its own, and
// Delete everything leaving no page it took away in the history. Last, as Delete everything empties the library.

@MainActor
func runWindowWorkbenchChecks() {
    _ = NSApplication.shared
    let navigator = workbench.navigator

    // A row leaving hands the focus to the one beside it.
    let a = UUID(), b = UUID(), c = UUID(), d = UUID()
    check(Workbench.neighbour(of: b, leaving: [b], in: [a, b, c, d]) == c, "the row after one leaving takes the focus")
    check(Workbench.neighbour(of: b, leaving: [b, c], in: [a, b, c, d]) == d, "past the rows leaving with it")
    check(Workbench.neighbour(of: d, leaving: [d], in: [a, b, c, d]) == c, "with none after it, the row before it")
    check(Workbench.neighbour(of: b, leaving: [a, b, c, d], in: [a, b, c, d]) == nil, "with every row gone, none")
    check(Workbench.neighbour(of: UUID(), leaving: [], in: [a, b]) == nil, "a row not on show has none")

    // D on the focused row moves the focus on, so J goes on from there, not the top.
    let flights = task("Book the flights"), bags = task("Pack the bags"), plants = task("Water the plants")
    workbench.visibleIDs = [flights.id, bags.id, plants.id]
    workbench.focusID = bags.id
    workbench.trash([bags.id])
    check(workbench.focusID == plants.id, "trashing the focused row focuses the row after it")
    workbench.flushClosings()
    workbench.visibleIDs = [flights.id, plants.id]
    workbench.trash([plants.id])
    check(workbench.focusID == flights.id, "and the last row's, the row before it")
    workbench.flushClosings()
    check(bags.trashID != nil && plants.trashID != nil, "fixture: the rows land in Trash")

    // The details belong to the window: Back and Forward keep them open.
    workbench.go(.today)
    workbench.go(.calendar)
    navigator.openTask(flights.id)
    navigator.goBack()
    check(navigator.route == .today && navigator.openTaskID == flights.id, "Back keeps the details open")
    // Open in new window hands the task to a window of its own and closes
    // the card; with no window to open, nothing changes.
    var opened: [UUID] = []
    workbench.openInWindow(flights.id)
    check(navigator.openTaskID == flights.id, "with no window to open it in, the card stays")
    workbench.openTaskWindow = { opened.append($0) }
    workbench.openInWindow(flights.id)
    check(opened == [flights.id] && navigator.openTaskID == nil, "Open in new window opens its window and closes the card")
    workbench.openTaskWindow = nil

    // Delete everything takes the pages it took away out of the history,
    // and the task out of the details.
    workbench.go(.list(home.id))
    workbench.go(.today)
    workbench.go(.settings)
    check(workbench.resetLibrary(), "fixture: Delete everything finishes")
    check(navigator.openTaskID == nil && navigator.backRoute == .today, "Delete everything leaves no page it deleted behind Back")
    navigator.goBack()
    check(navigator.route == .today && !navigator.canGoBack, "and the visits either side of one it took join")
}
