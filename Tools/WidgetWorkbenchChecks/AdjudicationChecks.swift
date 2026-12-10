import AppKit
import Foundation

@MainActor
private final class RecorderCheckWindow: NSWindow {
    var fixtureIsKey = true
    override var isKeyWindow: Bool { fixtureIsKey }
}

@MainActor
func runWorkbenchAdjudicationChecks() async throws {
    var failures: [String] = []
    func expect(_ condition: Bool, _ message: String) {
        print("\(condition ? "PASS" : "FAIL"): \(message)")
        if !condition { failures.append(message) }
    }
    // Quick capture keeps where a task came from: itself, a page it
    // attached, or the app that shared through it.
    func added(_ draft: QuickCaptureDraft, _ text: String) -> Block? {
        draft.captureText = text
        guard case let .saved(block, _) = draft.addCapture() else { return nil }
        return block
    }
    let quick = QuickCaptureDraft(store: store, settings: settings, request: QuickCaptureRequest(listID: home.id))
    expect(added(quick, "Source plain quick capture")?.source == .quickCapture, "2030: a quick capture's source is quick capture")
    quick.attachBrowserPage(title: "TAP Air Portugal · Amsterdam → Lisbon", url: URL(string: "https://example.com/tap"), appName: "Safari")
    let page = added(quick, "Source book this flight")?.source
    expect(page?.kind == .browser && page?.label == "Safari · TAP Air Portugal · Amsterdam → Lisbon" && page?.url?.host() == "example.com",
           "2030: an attached page is the task's source")
    quick.detachPage()
    expect(quick.captureSource == .quickCapture, "2030: × takes the page off")
    let shared = QuickCaptureDraft(store: store, settings: settings,
                                   request: QuickCaptureRequest(listID: home.id, text: "Source shared words", note: "https://example.com/shared"))
    if case let .saved(block, _) = shared.addCapture() {
        expect(block.source?.kind == .shareSheet && block.source?.url?.absoluteString == "https://example.com/shared",
               "2030: words shared through Services keep the link they came from")
    } else {
        expect(false, "2030: a shared capture saves")
    }
    for title in ["Source plain quick capture", "Source book this flight", "Source shared words"] {
        if let block = store.allLists().flatMap({ store.blocks(inList: $0.id) }).first(where: { $0.text == title }) {
            _ = store.trashBlocks([block])
        }
    }

    // The voice card's Undo reaches what ↵ added with the main window or
    // without it, and outlives the window's own undo manager.
    let originalManager = workbench.undoManager
    defer { workbench.undoManager = originalManager }
    settings.afterVoiceCapture = .reviewBeforeSaving
    for hasMainWindow in [true, false] {
        workbench.undoManager = hasMainWindow ? originalManager : nil
        let voice = NXVoiceDraft(store: store, settings: settings)
        voice.workbench = workbench
        voice.start(.click, destination: NXVoiceDraft.Destination(listID: home.id), source: .fixture("Adjudication voice \(hasMainWindow)"))
        voice.addAll()
        for _ in 0..<30 { await Task.yield() }
        let ids = store.blocks(inList: home.id).filter { $0.text == "Adjudication voice \(hasMainWindow)" }.map(\.id)
        expect(ids.count == 1 && voice.added?.count == 1 && voice.canUndo,
               "1: the voice toast says what was added, with Undo (main window: \(hasMainWindow))")
        if hasMainWindow { expect(workbench.canUndo, "1: what the voice card added is also the window's to undo") }
        voice.undo()
        expect(ids.allSatisfy { store.block(id: $0) == nil }, "1: the toast's Undo removes its batch (main window: \(hasMainWindow))")
        expect(!workbench.log.contains { $0.taskID.map(ids.contains) == true }, "1: Undo removes its matching Changes entries")
    }
    workbench.undoManager = originalManager

    var temporaryManager: UndoManager? = UndoManager()
    weak var retainedManager = temporaryManager
    workbench.undoManager = temporaryManager
    let retained = NXVoiceDraft(store: store, settings: settings)
    retained.workbench = workbench
    retained.start(.click, destination: NXVoiceDraft.Destination(listID: home.id), source: .fixture("Adjudication closed main window"))
    retained.addAll()
    for _ in 0..<30 { await Task.yield() }
    workbench.undoManager = nil
    temporaryManager = nil
    expect(retainedManager != nil && retained.canUndo, "1: closing the main window cannot release the voice card's Undo")
    retained.undo()
    workbench.undoManager = originalManager

    // Rows pasted into Quick add that a list can't take: the rest stay, with why.
    workbench.undoManager = nil
    let partialDraft = QuickCaptureDraft(store: store, settings: settings, request: QuickCaptureRequest(listID: home.id))
    let unavailable = store.createList(title: "Adjudication unavailable")
    store.setArchived(true, for: unavailable)
    partialDraft.captureListID = unavailable.id
    let partialTasks = [SpokenTask(snapshot: CaptureSnapshot(title: "Adjudication saved subset"), listID: home.id),
                        SpokenTask(snapshot: CaptureSnapshot(title: "Adjudication unsaved remainder"))]
    partialDraft.spokenTasks = partialTasks
    var partialCloses = 0
    partialDraft.complete(partialDraft.addCapture(), workbench: workbench, keepOpen: false) { _ in partialCloses += 1 }
    expect(partialCloses == 0 && partialDraft.notice?.failed == true && partialDraft.canUndoCapture
           && partialDraft.spokenTasks.map(\.id) == [partialTasks[1].id],
           "1: partial failure keeps only unsaved rows and independent Undo for the saved subset")
    partialDraft.undoCapture()
    expect(partialDraft.spokenTasks.map(\.id) == [partialTasks[1].id] && partialDraft.notice?.failed == true,
           "1: undoing a partial success preserves the unsaved recovery rows and failure")
    partialDraft.endPresentation()
    workbench.undoManager = originalManager

    let earlier = QuickCaptureDraft(store: store, settings: settings, request: QuickCaptureRequest(listID: home.id))
    earlier.show(NXCaptureNotice(text: "A previous success"))
    let laterFailure = NXCaptureNotice(text: "Manual recovery needed", failed: true)
    earlier.show(laterFailure)
    try await Task.sleep(for: .milliseconds(2250))
    expect(earlier.notice == laterFailure, "1: a previous success timer cannot hide a later save error")

    let typedDraft = QuickCaptureDraft(store: store, settings: settings, request: QuickCaptureRequest(listID: home.id))
    typedDraft.captureText = "Adjudication ordinary typed task"
    var typedCloses = 0
    typedDraft.complete(typedDraft.addCapture(), workbench: workbench, keepOpen: false) { _ in typedCloses += 1 }
    expect(typedCloses == 1, "1: ordinary typed Return still saves and closes immediately")

    var releasedDraft: QuickCaptureDraft? = QuickCaptureDraft(store: store, settings: settings, request: QuickCaptureRequest(listID: home.id))
    weak var observedDraft = releasedDraft
    releasedDraft?.show(NXCaptureNotice(text: "Transient success"))
    releasedDraft = nil
    expect(observedDraft == nil, "1: a pending feedback timer does not retain its dismissed draft")

    _ = NSApplication.shared
    let window = RecorderCheckWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                         styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    other.isReleasedWhenClosed = false
    let recorder = NXShortcutRecorder.RecorderView()
    window.contentView = recorder
    var cancelled = 0
    var received = 0
    let typed = QuickCaptureHotKey(route: .typed, allowsRegistration: true) { _, _ in .success {} }
    let global = QuickCaptureHotKey(route: .voice, allowsRegistration: true) { _, _ in .success {} }
    typed.register()
    global.register()
    typed.unregister()
    global.unregister()
    recorder.cancelled = {
        cancelled += 1
        typed.register()
        global.register()
    }
    recorder.received = { _ in received += 1 }
    recorder.begin()
    let ownEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0,
                                   windowNumber: window.windowNumber, context: nil, characters: "k",
                                   charactersIgnoringModifiers: "k", isARepeat: false, keyCode: 40)!
    expect(recorder.performKeyEquivalent(with: ownEvent) && received == 1,
           "6: the recorder still receives commands belonging to its own key window")
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0,
                                windowNumber: other.windowNumber, context: nil, characters: "k",
                                charactersIgnoringModifiers: "k", isARepeat: false, keyCode: 40)!
    expect(!recorder.performKeyEquivalent(with: event) && received == 1,
           "6: shortcut recording cannot consume commands belonging to another window")
    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: other)
    expect(cancelled == 0, "6: another window's resignation does not cancel the recorder")
    window.fixtureIsKey = false
    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
    expect(cancelled == 1 && typed.isRegistered && global.isRegistered,
           "6: own-window blur ends recording and restores both suspended shortcut registrations")
    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
    expect(cancelled == 1, "6: repeated blur cannot restore registrations twice")
    typed.unregister()
    global.unregister()
    window.fixtureIsKey = true
    recorder.begin()
    window.contentView = nil
    expect(cancelled == 2 && typed.isRegistered && global.isRegistered,
           "6: removing the recorder also restores both suspended registrations")
    window.fixtureIsKey = false
    other.close()
    window.close()
    check(failures.isEmpty, "Workbench adjudication regressions: \(failures.joined(separator: "; "))")
}
