import Foundation
@testable import OpenlistWorkbench

// The app's Debug override of Foundation.Date.now is module-local. Use the
// app's single pin here too, so both sides of a check read the same clock.
extension Date {
    nonisolated static var now: Date { Date().addingTimeInterval(ReviewClock.offset) }
}

// Give scheduled UI work a chance to finish on a loaded runner. The
// deadline and run loop use real elapsed time, independent of ReviewClock.
func eventually(_ condition: @autoclosure () -> Bool) -> Bool {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    return true
}
