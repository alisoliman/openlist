import Foundation
@testable import OpenlistWorkbench

// The app's Debug override of Foundation.Date.now is module-local. Use the
// app's single pin here too, so both sides of a check read the same clock.
extension Date {
    nonisolated static var now: Date { Date().addingTimeInterval(ReviewClock.offset) }
}
