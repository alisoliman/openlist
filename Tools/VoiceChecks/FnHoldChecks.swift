import CoreGraphics
import Foundation

/// Hold fn to talk's state machine (`FnHoldGesture`): a hold starts, a tap
/// or a shortcut with fn never does, and letting go stops; and the monitor
/// never watches keys in a review session. No Input Monitoring needed.
@MainActor
func runFnHoldChecks() async throws {
    var gesture = FnHoldGesture()
    // A quick tap does what macOS does with fn, and nothing here.
    check(gesture.handle(.fnDown(withModifiers: false)) == .arm(1), "fn down arms the hold's timer")
    check(gesture.handle(.fnUp) == .none && gesture.handle(.held(1)) == .none && !gesture.isHolding,
          "A tap let go before the threshold starts nothing, even when its timer fires late")
    // A hold starts listening, and letting go stops it.
    check(gesture.handle(.fnDown(withModifiers: false)) == .arm(2), "Each press arms its own timer")
    check(gesture.handle(.held(1)) == .none, "An earlier press's timer is ignored")
    check(gesture.handle(.held(2)) == .start && gesture.isHolding, "Held past the threshold, it starts listening")
    check(gesture.handle(.otherKey) == .none && gesture.isHolding, "Keys typed while holding don't stop it")
    check(gesture.handle(.fnDown(withModifiers: false)) == .none, "A repeated fn down is ignored")
    check(gesture.handle(.fnUp) == .stop && !gesture.isHolding, "Letting go stops listening")
    // fn as part of a shortcut never starts.
    check(gesture.handle(.fnDown(withModifiers: false)) == .arm(3) && gesture.handle(.otherKey) == .none
          && gesture.handle(.held(3)) == .none && gesture.handle(.fnUp) == .none, "fn-arrow or fn-F5 never starts listening")
    check(gesture.handle(.fnDown(withModifiers: true)) == .none && gesture.handle(.fnUp) == .none,
          "fn with ⌘, ⌥, ⌃ or ⇧ already held never starts listening")
    // Listening ended another way: letting go no longer stops anything.
    check(gesture.handle(.fnDown(withModifiers: false)) == .arm(4) && gesture.handle(.held(4)) == .start, "Another hold starts")
    gesture.release()
    check(gesture.handle(.fnUp) == .none, "After Stop or Escape, letting go of fn does nothing")
    check(FnHoldGesture.threshold >= 0.25 && FnHoldGesture.threshold <= 0.4, "A hold is about 0.3 s")

    // A review session never watches keys, whatever its settings say.
    let review = FnHoldMonitor(allowsRegistration: false)
    review.refresh(enabled: true, asks: true)
    check(review.status == .reviewSession, "Review sessions never install the fn monitor")
    review.refresh(enabled: false)
    check(review.status == .off, "Turned off, the monitor stands down")

    // The tap's life, with Input Monitoring granted and taken away, and keys
    // played in as the tap would see them.
    var allowed = true, starts = 0, stops = 0
    let monitor = FnHoldMonitor(allowsRegistration: true, permitted: { allowed }, request: { allowed }, makeTap: { _ in true })
    monitor.onStart = { starts += 1; return true }
    monitor.onStop = { stops += 1 }
    func hold() async throws {
        let previousStarts = starts
        monitor.receive(.flagsChanged, keyCode: 63, flags: .maskSecondaryFn)
        let deadline = ContinuousClock.now + .seconds(3)
        while starts == previousStarts && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
    }
    monitor.refresh(enabled: true, asks: true)
    check(monitor.status == .on, "Allowed, the monitor watches fn")
    try await hold()
    check(starts == 1, "A hold starts listening")
    allowed = false
    monitor.recheckPermission()
    check(monitor.status == .denied && stops == 1, "Input Monitoring taken away mid-hold: the tap goes, listening stops, Settings says denied")
    allowed = true
    monitor.recheckPermission()
    check(monitor.status == .on, "Allowed again, it watches fn again once Openlist is back in front")
    try await hold()
    allowed = false
    monitor.receive(.tapDisabledByUserInput, keyCode: 0, flags: [])
    check(monitor.status == .denied && starts == 2 && stops == 2, "The tap turned off by macOS without the permission isn't turned back on")
    allowed = true
    monitor.refresh(enabled: true)
    try await hold()
    monitor.refresh(enabled: false)
    check(starts == 3 && stops == 3 && monitor.status == .off, "Turning the switch off mid-hold stops listening")
    monitor.receive(.flagsChanged, keyCode: 63, flags: [])
    check(stops == 3, "and letting go afterwards stops nothing more")
}
