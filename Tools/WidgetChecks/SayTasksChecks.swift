import Foundation

/// The Say tasks control's listening state, which the apps set and the
/// control reads.
func sayTasksChecks() {
    let now = WidgetSnapshot.canvasNow(calendar: calendar)
    let suite = "openlist.widget-checks.say-tasks.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    var reloads = 0
    func set(_ listening: Bool, at offset: TimeInterval) {
        SayTasksState.set(listening: listening, at: now.addingTimeInterval(offset), defaults: defaults) { reloads += 1 }
    }
    check(!SayTasksState.isListening(at: now, defaults: defaults), "the control starts as the mic")
    set(true, at: 0)
    check(SayTasksState.isListening(at: now.addingTimeInterval(30), defaults: defaults) && reloads == 1,
          "a capture listening shows on the control, which reloads once")
    check(!SayTasksState.isListening(at: now.addingTimeInterval(SayTasksState.lapse + 1), defaults: defaults),
          "a listening that never said it stopped lapses")
    set(true, at: SayTasksState.lapse - 60)
    check(SayTasksState.isListening(at: now.addingTimeInterval(SayTasksState.lapse + 120), defaults: defaults),
          "listening that goes on refreshes its time before the lapse")
    check(reloads == 1, "a refresh that changes nothing shown doesn't reload the control")
    set(false, at: SayTasksState.lapse + 130)
    check(!SayTasksState.isListening(at: now.addingTimeInterval(SayTasksState.lapse + 131), defaults: defaults) && reloads == 2,
          "and it stops, reloading the control, when the capture does")
    set(false, at: SayTasksState.lapse + 140)
    check(reloads == 2, "clearing it again (quitting, going to the background) reloads nothing")
    defaults.removePersistentDomain(forName: suite)
}
