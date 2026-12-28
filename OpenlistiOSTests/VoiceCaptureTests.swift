import CoreGraphics
import Testing
import UIKit
@testable import OpenlistiOS

@MainActor
struct VoiceCaptureTests {
    @Test func dockTouchAndAccessibilityActionsAreDistinct() {
        let control = OLCaptureButton.CaptureControl()
        #expect(control.isAccessibilityElement)
        #expect(control.accessibilityTraits.contains(.button))
        var actions: [CapturePress.Action] = []
        control.perform = { actions.append($0) }
        control.sendActions(for: .touchDown)
        control.sendActions(for: .touchUpInside)
        #expect(actions == [.typed])
        #expect(control.accessibilityActivate())
        #expect(control.accessibilitySayTasks())
        #expect(actions == [.typed, .typed, .voice])
        control.sendActions(for: .touchDown)
        control.sendActions(for: .touchCancel)
        control.sendActions(for: .touchUpInside)
        #expect(actions == [.typed, .typed, .voice])
    }

    /// A slight tremble still means voice.
    @Test func aHoldLetGoInPlaceSaysTasks() {
        var press = CapturePress()
        press.begin()
        _ = press.recognizeHold(at: CGPoint(x: 10, y: 10))
        let moved = press.move(to: CGPoint(x: 14, y: 12))
        #expect(!moved)
        let ended = press.endHold()
        #expect(ended == .voice)
        #expect(!press.isPressed && !press.isLifted)
    }

    /// Crossing the drag threshold keeps the lift alive even after the
    /// touch leaves the control.
    @Test func aHoldMovedIsADrag() {
        var press = CapturePress()
        press.begin()
        _ = press.recognizeHold(at: CGPoint(x: 400, y: 900))
        _ = press.move(to: CGPoint(x: 400, y: 880))
        press.cancel()
        #expect(press.isLifted && press.isDragging)
        let ended = press.endHold()
        #expect(ended == nil)
        let tap = press.end(inside: true)
        #expect(tap == nil)
    }

    /// A lift that beat the hold's timer, after the hold's time with the
    /// finger in place, still says tasks, once.
    @Test func aLateHoldStillSaysTasks() {
        var press = CapturePress()
        press.begin()
        let late = press.end(inside: true, heldLongEnough: true)
        #expect(late == .voice)
        press.begin()
        let lifted = press.recognizeHold()
        #expect(lifted)
        let tap = press.end(inside: true, heldLongEnough: true)
        #expect(tap == nil)
        let ended = press.endHold()
        #expect(ended == .voice)
        press.begin()
        let outside = press.end(inside: false, heldLongEnough: true)
        #expect(outside == nil)
    }
}
