import Foundation
import Testing
@testable import OpenlistiOS

/// How a swiped row moves (`PhoneSwipeDate`, `PhoneSelect`): one for one,
/// then rubber-banding; letting go acts by distance alone.
@MainActor
struct TaskSwipeMotionTests {
    @Test func theRowFollowsTheFingerThenRubberBands() {
        #expect(TaskSwipeMotion.offset(for: 30) == 30)
        #expect(TaskSwipeMotion.offset(for: -TaskSwipeMotion.follows) == -TaskSwipeMotion.follows)
        let past = TaskSwipeMotion.offset(for: 120)
        #expect(past > TaskSwipeMotion.follows && past < 120, "Past its reach the row gives less than the finger")
        #expect(TaskSwipeMotion.offset(for: -120) == -past, "Both ways alike")
        #expect(TaskSwipeMotion.offset(for: 2000) < TaskSwipeMotion.follows + TaskSwipeMotion.stretch)
        #expect(TaskSwipeMotion.offset(for: 300) > TaskSwipeMotion.offset(for: 200), "Still moving, never back")
    }

    @Test func lettingGoActsPastTheThresholdOnly() {
        #expect(!TaskSwipeMotion.commits(TaskSwipeMotion.threshold - 1))
        #expect(TaskSwipeMotion.commits(TaskSwipeMotion.threshold))
        #expect(TaskSwipeMotion.commits(-TaskSwipeMotion.threshold))
        #expect(!TaskSwipeMotion.commits(-40))
    }

    @Test func theCueFollowsBothDirectionsRightUpToTheThreshold() {
        let threshold = TaskSwipeMotion.threshold
        #expect(TaskSwipeMotion.progress(for: 0) == 0)
        #expect(TaskSwipeMotion.progress(for: threshold / 2) == 0.5)
        #expect(TaskSwipeMotion.progress(for: -threshold / 2) == 0.5)
        #expect(TaskSwipeMotion.progress(for: threshold - 1) < 1)
        #expect(TaskSwipeMotion.progress(for: -threshold) == 1)
        #expect(TaskSwipeMotion.progress(for: 5 * threshold) == 1)
    }

    @Test func theReleaseCannotSwitchActionsOrActBeforeTheCue() {
        let threshold = TaskSwipeMotion.threshold
        #expect(TaskSwipeMotion.commits(threshold, after: threshold))
        #expect(TaskSwipeMotion.commits(-threshold, after: -threshold - 10))
        #expect(!TaskSwipeMotion.commits(-threshold, after: threshold))
        #expect(!TaskSwipeMotion.commits(threshold, after: -threshold))
        #expect(!TaskSwipeMotion.commits(threshold, after: threshold - 1))
        #expect(!TaskSwipeMotion.commits(threshold - 1, after: threshold))
    }
}
