import Foundation

/// The Say tasks control's listening state, which the apps set and the
/// control reads.
func sayTasksChecks() {
    let now = WidgetSnapshot.canvasNow(calendar: calendar)
    let suite = "openlist.widget-checks.say-tasks.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    check(!SayTasksState.isListening(at: now, defaults: defaults), "the control starts as the mic")
    SayTasksState.set(listening: true, at: now, defaults: defaults)
    check(SayTasksState.isListening(at: now.addingTimeInterval(30), defaults: defaults), "a capture listening shows on the control")
    check(!SayTasksState.isListening(at: now.addingTimeInterval(SayTasksState.lapse + 1), defaults: defaults),
          "a listening that never said it stopped lapses")
    SayTasksState.set(listening: false, at: now.addingTimeInterval(40), defaults: defaults)
    check(!SayTasksState.isListening(at: now.addingTimeInterval(41), defaults: defaults), "and stops when the capture does")
    defaults.removePersistentDomain(forName: suite)

}
