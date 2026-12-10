import Foundation

/// Hold fn to talk's state machine (`FnHoldGesture`): a hold starts, a tap
/// or a shortcut with fn never does, and letting go stops; and the monitor
/// never watches keys in a review session. No Input Monitoring needed.
@MainActor
func runFnHoldChecks() {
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
}
