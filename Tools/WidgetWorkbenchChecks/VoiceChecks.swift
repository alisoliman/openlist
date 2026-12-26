import AppKit
import Foundation
@testable import OpenlistWorkbench

/// MacVoice through the app's own Workbench (`NXVoiceDraft`): rows heard
/// while listening, stopping the way it started, review and ↵, saving
/// without review, corrections, ×, saying more, Escape, Undo, partial
/// failures and the chips each row shows. Fixtures stand in for the
/// microphone and the speech model.
@MainActor
func runVoiceWorkbenchChecks() async throws {
    let previousAfter = settings.afterVoiceCapture
    defer { settings.afterVoiceCapture = previousAfter }
    func settle() async { for _ in 0..<30 { await Task.yield() } }
    func captured(_ prefix: String, in listID: UUID = home.id) -> [Block] {
        store.blocks(inList: listID).filter { $0.kind == .task && $0.text.hasPrefix(prefix) && $0.trashID == nil }
    }
    let inbox = store.inboxList()!
    let draft = NXVoiceDraft(store: store, settings: settings)
    draft.workbench = workbench
    var ended = 0
    draft.onListeningEnded = { ended += 1 }
    let toHome = NXVoiceDraft.Destination(listID: home.id)
    let shortcut = NXVoiceDraft.Trigger.key("⌃⇧⌥Space")

    // Rows as they're heard, the words still being said under them.
    settings.afterVoiceCapture = .reviewBeforeSaving
    check(draft.start(shortcut, destination: toHome, source: .fixture("Voice card first\nVoice card second\n~Voice card still")),
          "the voice shortcut opens the voice card listening")
    await settle()
    check(draft.isOpen && draft.isListening && draft.rows.map(\.task.snapshot.title) == ["Voice card first", "Voice card second"]
          && draft.pending == "Voice card still", "each finished sentence is a row as it's said, the one still being said under them")
    let firstIDs = draft.rows.map(\.id)
    check(!draft.start(.click, destination: NXVoiceDraft.Destination(), source: .fixture("Other")) && draft.isListening,
          "Say Tasks again while listening neither stops nor restarts it")
    check(!draft.start(shortcut, destination: toHome) && !draft.isListening, "the key that started listening stops it")
    await settle()
    check(draft.rows.map(\.task.snapshot.title) == ["Voice card first", "Voice card second", "Voice card still"]
          && draft.rows.prefix(2).map(\.id) == firstIDs && draft.pending.isEmpty && ended > 0,
          "once stopped, everything said is read, and rows already shown keep their place")
    check(captured("Voice card").isEmpty && draft.isOpen, "by default the rows wait for ↵")
    draft.drop(draft.rows[1].id)
    check(draft.rows.map(\.task.snapshot.title) == ["Voice card first", "Voice card still"], "× leaves a row out")
    draft.addAll()
    check(captured("Voice card").map(\.text).sorted() == ["Voice card first", "Voice card still"] && draft.rows.isEmpty
          && draft.added?.count == 2 && draft.added?.text == "Added 2 tasks", "↵ adds every row, and the toast says how many")
    check(draft.canUndo && workbench.canUndo, "what ↵ added can be undone, from the toast and the window")
    draft.undo()
    check(captured("Voice card").isEmpty && draft.added?.undone == true && !draft.canUndo, "Undo takes all of them back")

    // × while listening takes out that row, not the same words said after it.
    draft.start(shortcut, destination: toHome, source: .fixture("Voice twice\nVoice twice tomorrow at 5"))
    await settle()
    draft.drop(draft.rows[0].id)
    draft.stop()
    await settle()
    check(draft.rows.map(\.task.snapshot.title) == ["Voice twice"] && draft.rows[0].task.snapshot.includesTime,
          "a task said again after × stays")
    draft.start(shortcut, destination: toHome, source: .fixture("Voice dropped"))
    await settle()
    draft.drop(draft.rows.last!.id)
    draft.stop()
    await settle()
    check(draft.rows.map(\.task.snapshot.title) == ["Voice twice"], "and one × took out stays out once it's read")
    draft.discard()

    // Hold fn with "Save spoken tasks without review": letting go saves.
    settings.afterVoiceCapture = .saveAutomatically
    draft.start(.fn, destination: toHome, source: .fixture("Voice held one\nVoice held two"))
    check(draft.trigger == .fn && draft.trigger.stopHint.lead == "release" && draft.trigger.stopHint.key == "fn",
          "held fn says to release fn to stop")
    check(draft.voice.listener.length == .held, "a hold doesn't stop at a pause")
    draft.releaseFn()
    await settle()
    check(captured("Voice held").count == 2 && draft.added?.count == 2, "letting go of fn saves at once without review")
    workbench.undoLast()
    check(captured("Voice held").isEmpty, "one Undo removes the whole batch")

    // ↵ while listening adds what's read, even in review mode.
    settings.afterVoiceCapture = .reviewBeforeSaving
    draft.start(.click, destination: toHome, source: .fixture("Voice enter one\nVoice enter two"))
    check(draft.trigger.stopHint.key == nil && draft.voice.listener.length == .capture, "a click stops at a pause")
    draft.addAll()
    await settle()
    check(captured("Voice enter").count == 2 && draft.added?.count == 2, "↵ while listening adds everything once it's read")
    workbench.undoLast()

    // ↵ while what was said is being read adds all of it, the words still
    // being said when listening stopped included.
    draft.start(shortcut, destination: toHome, source: .fixture("Voice reading one\nVoice reading two\n~Voice reading three"))
    draft.stop()
    check(draft.isReading, "stopped, what was said is being read")
    draft.addAll()
    await settle()
    check(captured("Voice reading").map(\.text).sorted() == ["Voice reading one", "Voice reading three", "Voice reading two"]
          && draft.added?.count == 3, "↵ while reading adds every row and the sentence that was still being said")
    workbench.undoLast()
    // ↵ over rows waiting, with nothing more heard, still adds them.
    draft.start(shortcut, destination: toHome, source: .fixture("Voice kept one\nVoice kept two"))
    draft.stop()
    await settle()
    draft.start(shortcut, destination: toHome, source: .fixture("   "))
    draft.addAll()
    await settle()
    check(captured("Voice kept").count == 2 && draft.added?.count == 2 && draft.failure == nil,
          "↵ while saying more over rows waiting, with nothing more heard, adds the rows")
    workbench.undoLast()

    // Escape forgets, and a late callback can't bring it back.
    draft.start(shortcut, destination: toHome, source: .fixture("Voice escaped"))
    let lateStop = draft.voice.listener.onStop
    draft.discard()
    lateStop?("Voice escaped late")
    await settle()
    check(!draft.isOpen && draft.rows.isEmpty && !draft.isListening && captured("Voice escaped").isEmpty,
          "esc discards, and late words never save")
    draft.start(shortcut, destination: toHome, source: .fixture("Voice newer"))
    let staleStop = draft.voice.listener.onStop
    draft.discard()
    draft.start(shortcut, destination: toHome, source: .fixture("Voice newest"))
    staleStop?("Voice stale")
    check(draft.isListening && captured("Voice").isEmpty, "an old callback cannot stop or save a newer recording")
    draft.discard()

    // Corrections, read as they're said.
    draft.start(shortcut, destination: toHome, source: .fixture("Voice call Robin tomorrow\nMake that Friday\nVoice buy milk\nScratch that"))
    await settle()
    let friday = draft.rows.first?.task.snapshot.date.map { Calendar.current.component(.weekday, from: $0) }
    check(draft.rows.count == 1 && friday == 6, "“make that Friday” moves the last row, “scratch that” drops one")
    draft.stop()
    await settle()
    check(draft.rows.count == 1 && draft.rows[0].task.snapshot.date.map { Calendar.current.component(.weekday, from: $0) } == 6,
          "and the final reading agrees")

    // Saying more keeps the rows waiting, and where they go, for review.
    settings.afterVoiceCapture = .saveAutomatically
    draft.start(.fn, destination: NXVoiceDraft.Destination(listID: inbox.id), source: .fixture("Voice more"))
    check(draft.destination.listID == home.id && draft.rows.count == 1, "saying more keeps the rows and their destination")
    draft.releaseFn()
    await settle()
    check(draft.rows.map(\.task.snapshot.title) == ["Voice call Robin", "Voice more"] && draft.added == nil && captured("Voice").isEmpty,
          "speech over rows waiting stays for review, even with automatic saving")
    draft.addAll()
    check(captured("Voice call Robin").count == 1 && captured("Voice more").count == 1, "both are added together")
    workbench.undoLast()
    settings.afterVoiceCapture = .reviewBeforeSaving

    // A list that can't take tasks keeps what it couldn't add, with why.
    let gone = store.createList(title: "Voice gone")
    store.setArchived(true, for: gone)
    draft.start(shortcut, destination: NXVoiceDraft.Destination(listID: gone.id),
                source: .fixture("Voice partial first on the Home list\nVoice partial second"))
    draft.stop()
    await settle()
    draft.addAll()
    check(captured("Voice partial first").count == 1 && draft.rows.map(\.task.snapshot.title) == ["Voice partial second"]
          && draft.saveFailure?.hasPrefix("“Voice partial second” wasn’t added.") == true && draft.isOpen,
          "a partial failure adds what it can and keeps the rest, with why")
    workbench.undoLast()
    draft.discard()

    // Nothing heard: the card says so, and closes by itself.
    draft.start(shortcut, destination: toHome, source: .fixture("   "))
    draft.stop()
    await settle()
    check(draft.failure == .nothingHeard && draft.isOpen, "silence says it didn't catch that")
    draft.discard()
    draft.start(shortcut, destination: toHome, source: .fixtureFailure(.microphoneDenied))
    await settle()
    check(draft.failure == .microphoneDenied && draft.isOpen && !draft.isListening, "a denied microphone says so on the card")
    check(draft.isMicrophoneOff, "a denied microphone is \"Openlist can't hear you\" in the card's place")
    // Type instead: the typed field of where voice started, aimed the same way.
    var typedInstead: [(NXVoiceDraft.Typing, NXVoiceDraft.Destination)] = []
    let typesInstead = draft.onTypeInstead
    draft.onTypeInstead = { typedInstead.append(($0, $1)) }
    draft.typeInstead()
    check(!draft.isOpen && typedInstead.count == 1 && typedInstead[0].0 == .quickCapture && typedInstead[0].1 == toHome,
          "Type instead from another app closes the card and opens Quick capture for the same list")
    draft.start(.key("⌥⌘R"), destination: toHome, typing: .window, source: .fixtureFailure(.microphoneDenied))
    await settle()
    draft.typeInstead()
    check(typedInstead.count == 2 && typedInstead[1].0 == .window, "Type instead from the window opens its new-task row")
    draft.onTypeInstead = typesInstead

    // Each row's chips: its day (Today from Today), its list unless it's
    // the Inbox, its red deadline, labels and the flag.
    let today = NXVoiceDraft.Destination(listID: inbox.id, forToday: true)
    draft.start(shortcut, destination: today, source: .fixture("Voice chips plain\nVoice chips on the Home list, due tomorrow, it's urgent"))
    draft.stop()
    await settle()
    let plain = NXVoiceChip.chips(for: draft.rows[0], in: draft)
    let rich = NXVoiceChip.chips(for: draft.rows[1], in: draft)
    check(plain.map(\.text) == ["Today"], "an undated row from Today shows Today, and no Inbox chip: \(plain.map(\.text))")
    check(rich.map(\.kind) == [.day, .list(home.id), .deadline, .flag] && rich[1].text == "Home" && rich[2].text == "Due tomorrow",
          "a list named, a deadline and the flag each have a chip: \(rich.map(\.text))")
    draft.discard()
    let calendar = Calendar.current
    let thursday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 20, minute: 58))!
    let february = calendar.date(from: DateComponents(year: 2027, month: 2, day: 28))!
    check(NXVoiceChip.deadlineText(february, now: thursday) == "Due Sun 28 Feb", "a deadline months off reads as MacVoice writes it")

    // Where tasks said in the window go.
    workbench.go(.list(home.id))
    check(workbench.voiceDestination().listID == home.id && !workbench.voiceDestination().forToday, "in a list, into that list")
    workbench.go(.today)
    check(workbench.voiceDestination().listID == inbox.id && workbench.voiceDestination().forToday, "on Today, due today")

    // The panel's keys.
    func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) -> VoicePanel.Key? {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
            .flatMap(VoicePanel.key(for:))
    }
    check(key(36, "\r") == .add && key(76, "\r") == .add && key(53, "\u{1B}") == .discard && key(6, "z", .command) == .undo
          && key(15, "r", [.command, .option]) == .stopInApp && key(36, "\r", .shift) == nil,
          "↵ adds, esc discards, ⌘Z undoes and ⌥⌘R stops in the panel")
}
