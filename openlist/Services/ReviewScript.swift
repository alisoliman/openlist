//
//  ReviewScript.swift
//  openlist
//
//  A review session's `OpenlistReviewScript`: keys, pointer moves and
//  clicks played into the app's own window, so motion can be recorded on
//  the running app without Accessibility access (build/motion, the
//  plan's motion checks). Debug and Dev review sessions only.
//
//  Steps, separated by ";": "wait 1.5", "key d" (a character, or esc,
//  return, delete, space, up, down, left, right, with cmd+, opt+, shift+ or ctrl+
//  before it), "command down" or "command up", "move 640,300",
//  "click 640,300", "rightclick 640,300" and "cmdclick 640,300" (points from the window's
//  top-left; the last with Command held, as a ⌘-click), "hold 640,300" (a
//  click held a third of a second), "type <words>" (a key
//  at a time, into the main window), "hover <title>" (the pointer over the
//  task's row), "toggle <title>"
//  (the task's checkbox, as a click on it does), "open <title>" (its
//  details card, as a double click opens it), "close" (the card closed, as
//  Esc does), "detach <title>" (the task in a window of its own, as Open in
//  new window does), "window <title>" (the keys and clicks after it go to the
//  task window of that title, as if it had become key; "window main" back to
//  the main window), "undo" and "redo" (that window's Undo, as Edit ▸ Undo
//  sends it), "undo-state" (each window's Undo and Redo, written to the
//  session's temporary folder), "closewindow" (the task window picked, or
//  the main window, closed), "quick <words>" (Quick capture's panel, the
//  words typed into it), "voice stop|add|esc|undo|window", "voice hover
//  <row>" and "voice drop <row>" (MacVoice's card), "voice type" (Openlist
//  can't hear you's Type instead), "offline on|off" (the Offline line coming
//  and going), "pane <name>" (a Settings pane), "zoom <hour height>" (the
//  Calendar's hours), "drop <title>|<weekday, 0 Monday>|<HH:mm>" (the task
//  held over the Calendar there; "drop off" ends it), "new [<row title>|]<typed>"
//  (the page's new-task row under that row, or at the top with no title,
//  the words typed into it; "↵" or "⇧↵" at the end adds), "row <typed>"
//  (more words typed into the open row, "↵" or "⇧↵" too), "paste
//  <line>/<line>" (lines pasted into the open new-task row), "pastetext
//  <line>/<line>" (lines pasted into the field being written, as Edit ▸
//  Paste does, from a pasteboard of the script's own), "newtask
//  date|deadline|say" (the open row's date panel, or its Say it instead),
//  "edit <title>" (write in a task's list line), "pick <title>",
//  "select <title>" and "extend <title>" (a click, ⌘-click
//  or ⇧-click on that task's row), "lift <x>,<y>[|<list title>|day:<n>]"
//  (the selected or focused rows lifted as a drag lifts them, held at that
//  point over the list or the day n days from today; "lift off" lets go),
//  "land" (dropped where they're held), "bardate" (the select bar's
//  Date, its panel rising from the bar), "donefold" (Today's Done today
//  fold opened or closed), "rows-state" (the rows the page publishes,
//  the selection and the focus, written to the session's temporary folder)
//  and "menubar open|close|add|field|esc", "menubar type <words>" and
//  "menubar state <label>" (MacMenuBar's panel: its New task focused,
//  typed into and added, Esc pressed in it, and whether it's open noted in
//  menubar-state.txt in the temporary folder).
//

#if DEBUG
import AppKit
import SwiftData
import SwiftUI

@MainActor
enum ReviewScript {
    static func run(_ script: String, env: AppEnvironment) {
        let steps = script.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        Task { @MainActor in
            for step in steps {
                let parts = step.split(separator: " ", maxSplits: 1).map(String.init)
                let argument = parts.count > 1 ? parts[1] : ""
                switch parts[0] {
                case "wait":
                    try? await Task.sleep(for: .seconds(Double(argument) ?? 0.5))
                case "key":
                    key(argument)
                case "command":
                    key(argument == "down" ? "cmd+command" : "command")
                case "type":
                    // Words typed a key at a time into the key window, the Quick Add panel included.
                    for character in argument {
                        key(String(character))
                        try? await Task.sleep(for: .milliseconds(70))
                    }
                case "move", "click", "cmdclick", "rightclick":
                    let xy = argument.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                    guard xy.count == 2 else { continue }
                    if parts[0] == "cmdclick" {
                        pointer(CGPoint(x: xy[0], y: xy[1]), types: [.mouseMoved, .leftMouseDown, .leftMouseUp], flags: .command)
                    } else if parts[0] == "rightclick" {
                        pointer(CGPoint(x: xy[0], y: xy[1]), types: [.mouseMoved, .rightMouseDown, .rightMouseUp])
                    } else {
                        pointer(CGPoint(x: xy[0], y: xy[1]), click: parts[0] == "click")
                    }
                case "hold":
                    // A click held a third of a second, so its press shows.
                    let xy = argument.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                    guard xy.count == 2 else { continue }
                    pointer(CGPoint(x: xy[0], y: xy[1]), types: [.mouseMoved, .leftMouseDown])
                    try? await Task.sleep(for: .milliseconds(330))
                    pointer(CGPoint(x: xy[0], y: xy[1]), types: [.leftMouseUp])
                case "hover":
                    // The row of the task with this title, or none.
                    let kind = BlockKind.task.rawValue
                    let tasks = (try? env.store.context.fetch(FetchDescriptor<Block>(
                        predicate: #Predicate { $0.kindRaw == kind && $0.text == argument }))) ?? []
                    env.workbench.reviewHoverID = tasks.first(where: { $0.trashID == nil })?.id
                case "quick":
                    // Quick capture's panel, as ⌃Space opens it, with words typed into it.
                    QuickCapturePanel.shared.show()
                    if !argument.isEmpty { QuickCapturePanel.shared.reviewType(argument) }
                case "voice":
                    // MacVoice's card: "voice stop", "voice add", "voice esc",
                    // "voice undo", "voice type" (Type instead, with the
                    // microphone off), "voice hover <row>" (its ×, from 0) or
                    // "voice drop <row>".
                    guard let draft = VoicePanel.shared.draft else { continue }
                    let words = argument.split(separator: " ").map(String.init)
                    let row = words.count > 1 ? Int(words[1]).flatMap { draft.rows.indices.contains($0) ? draft.rows[$0].id : nil } : nil
                    switch words.first {
                    case "stop": draft.stop()
                    case "add": draft.addAll()
                    case "esc": draft.discard()
                    case "undo": draft.undo()
                    case "hover": draft.reviewHoverRow = row
                    case "drop": if let row { draft.drop(row) }
                    // ⌥⌘R's route, over Openlist's window whatever else is open.
                    case "window": env.presentVoiceCapture()
                    // Openlist can't hear you's Type instead.
                    case "type": draft.typeInstead()
                    default: break
                    }
                case "handoffs":
                    // Use the ordinary capture path in an isolated sample library.
                    guard HandoffSample.current != nil else { continue }
                    if !argument.isEmpty { _ = try? env.store.saveCapture(.init(title: argument), destinationID: nil) }
                    env.workbench.go(.handoffs)
                case "handoff":
                    // The review app only. A task opened by OpenlistOpenRoute,
                    // with a sample answer or the empty composer.
                    guard HandoffSample.current != nil, let id = env.workbench.inspectedTaskID,
                          let task = env.store.block(id: id), let listID = task.listID else { continue }
                    if let action = TaskHandoff.Action.allCases.first(where: { $0.identifier == argument }) {
                        try? await env.chatGPT.loadModels()
                        env.chatGPT.send(TaskHandoff(taskID: id, listID: listID, title: task.text, note: nil,
                                                     instructions: "", action: action, agent: .codex, model: "sample"))
                    } else if argument == "open" { env.workbench.handoffRequest = id }
                case "offline":
                    // The Offline line coming and going: "offline on" or "offline off".
                    env.sync.reviewOffline = argument != "off"
                case "pane":
                    // The Settings window's pane, as its sidebar picks it.
                    env.workbench.settingsPane = NXSettingsTab(rawValue: argument)
                case "zoom":
                    // The Calendar's hours to this height, frame by frame, as a pinch moves them.
                    guard let target = Double(argument) else { continue }
                    let start = env.workbench.calendarHourHeight
                    for step in 1...30 {
                        env.workbench.calendarHourHeight = Workbench.clampHourHeight(start + (CGFloat(target) - start) * CGFloat(step) / 30)
                        try? await Task.sleep(for: .milliseconds(16))
                    }
                case "drop":
                    // "<task title>|<day of the week, 0 Monday>|<HH:mm>" shows where it would land; "drop off" ends it.
                    let pieces = argument.split(separator: "|").map(String.init)
                    guard pieces.count == 3, let offset = Int(pieces[1]) else { env.workbench.reviewDrop = nil; continue }
                    let time = pieces[2].split(separator: ":").compactMap { Int($0) }
                    let kind = BlockKind.task.rawValue, title = pieces[0]
                    let tasks = (try? env.store.context.fetch(FetchDescriptor<Block>(
                        predicate: #Predicate { $0.kindRaw == kind && $0.text == title }))) ?? []
                    let calendar = env.settings.calendar
                    guard let task = tasks.first(where: { $0.trashID == nil }), time.count == 2,
                          let monday = calendar.dateInterval(of: .weekOfYear, for: .now)?.start,
                          let day = calendar.date(byAdding: .day, value: offset, to: monday),
                          let start = calendar.date(bySettingHour: time[0], minute: time[1], second: 0, of: day) else { continue }
                    env.workbench.reviewDrop = Workbench.ReviewDrop(taskID: task.id, start: start)
                case "new":
                    await newTask(argument, env: env)
                case "row":
                    await write(argument, env: env)
                case "paste":
                    env.workbench.addNewTasks(pasted: argument.replacingOccurrences(of: "/", with: "\n"))
                case "newtask":
                    // The open row's date panel, its deadline's, or its Say it instead.
                    switch argument {
                    case "date", "deadline": env.workbench.openNewTaskDatePanel(deadline: argument == "deadline")
                    case "say": if let destination = env.workbench.sayNewTask() { env.presentVoiceCapture(for: destination) }
                    default: break
                    }
                case "pastetext":
                    let pasteboard = NSPasteboard(name: NSPasteboard.Name("solimanali.openlist.review-script"))
                    pasteboard.clearContents()
                    pasteboard.setString(argument.replacingOccurrences(of: "/", with: "\n"), forType: .string)
                    ((targetWindow ?? window)?.firstResponder as? NSTextView)?.readSelection(from: pasteboard, type: .string)
                case "open":
                    let kind = BlockKind.task.rawValue
                    let tasks = (try? env.store.context.fetch(FetchDescriptor<Block>(
                        predicate: #Predicate { $0.kindRaw == kind && $0.text == argument }))) ?? []
                    if let task = tasks.first(where: { $0.trashID == nil }) { env.workbench.inspect(task.id) }
                case "close":
                    env.navigator.closeTask()
                case "detach":
                    let kind = BlockKind.task.rawValue
                    let tasks = (try? env.store.context.fetch(FetchDescriptor<Block>(
                        predicate: #Predicate { $0.kindRaw == kind && $0.text == argument }))) ?? []
                    if let task = tasks.first(where: { $0.trashID == nil }) { env.workbench.openInWindow(task.id) }
                case "window":
                    targetTitle = argument == "main" ? nil : argument
                    // As that window becoming key says it, which a locked
                    // screen never lets one do.
                    if let target = targetWindow ?? window {
                        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: target)
                    }
                case "undo-state":
                    // Each window's Undo and Redo as Edit ▸ shows them, into the
                    // session's temporary folder, for the recording to read.
                    let lines = NSApp.windows.filter { $0.isVisible && $0.canBecomeMain }.map { window in
                        let manager = window.undoManager
                        return "\(window.title)\t\(manager?.canUndo == true ? manager!.undoMenuItemTitle : "Undo (off)")"
                            + "\t\(manager?.canRedo == true ? manager!.redoMenuItemTitle : "Redo (off)")"
                            + "\t\(manager.map { $0 === env.workbench.sharedUndo } == true ? "shared" : "own")"
                    }
                    let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("openlist-undo-state.txt")
                    let previous = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
                    try? (previous + lines.joined(separator: "\n") + "\n--\n").write(to: file, atomically: true, encoding: .utf8)
                case "rows-state":
                    // The rows the page publishes, the selection and the focus,
                    // by title, into the session's temporary folder.
                    let workbench = env.workbench
                    let titles: @MainActor ([UUID]) -> String = { ids in
                        ids.map { env.store.block(id: $0)?.displayTitle ?? "?" }.joined(separator: " | ")
                    }
                    let line = "route \(env.navigator.route)\nvisible \(titles(workbench.visibleIDs))\n"
                        + "selected \(titles(workbench.selectedVisibleIDs)) (\(workbench.selection.count) in all)\n"
                        + "focus \(titles(workbench.focusID.map { [$0] } ?? []))\n--\n"
                    let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("openlist-rows-state.txt")
                    let previous = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
                    try? (previous + line).write(to: file, atomically: true, encoding: .utf8)
                case "closewindow":
                    // The task window picked, or with none the main window.
                    (targetWindow ?? window)?.performClose(nil)
                    targetTitle = nil
                case "undo", "redo":
                    // As Edit ▸ Undo sends it: to what has the keys first (the
                    // new-task title's own typing), else the window's.
                    let target = targetWindow ?? window
                    let action = Selector(("\(parts[0]):"))
                    if let responder = target?.firstResponder, responder !== target,
                       responder.responds(to: action) {
                        _ = responder.tryToPerform(action, with: nil)
                    } else {
                        let manager = target?.undoManager
                        if parts[0] == "undo" { manager?.undo() } else { manager?.redo() }
                    }
                case "edit", "pick", "select", "extend":
                    // Enter its text, or click, ⌘-click or ⇧-click the row.
                    let kind = BlockKind.task.rawValue
                    let tasks = (try? env.store.context.fetch(FetchDescriptor<Block>(
                        predicate: #Predicate { $0.kindRaw == kind && $0.text == argument }))) ?? []
                    if let task = tasks.first(where: { $0.trashID == nil }) {
                        if parts[0] == "edit" {
                            env.workbench.document?.edit(task.id)
                        } else {
                            env.workbench.click(task.id, command: parts[0] == "select", shift: parts[0] == "extend")
                        }
                    }
                case "lift":
                    lift(argument, env: env)
                case "donefold":
                    // Today's Done today fold opened or closed, as its button does.
                    withAnimation(NXMotion.state(env.workbench.style)) { env.workbench.todayShowsDone.toggle() }
                case "bardate":
                    // The select bar's Date, as a click on it opens the panel
                    // (a locked screen's window takes no first click).
                    env.workbench.openSelectBarDatePanel(env.workbench.selectedVisibleIDs)
                case "land":
                    // Dropped where it's held: moved into the list, or planned for the day.
                    guard let held = env.workbench.reviewLift else { continue }
                    env.workbench.reviewLift = nil
                    if let listID = held.listID { env.workbench.move(held.ids, to: listID) }
                    else if let day = held.day { env.workbench.plan(held.ids, forDay: day) }
                case "menubar":
                    // MacMenuBar's panel: "menubar open", "menubar close",
                    // "menubar field" (its New task takes the keyboard),
                    // "menubar type <words>", "menubar add", "menubar esc",
                    // "menubar state <label>".
                    let pieces = argument.split(separator: " ", maxSplits: 1).map(String.init)
                    switch pieces.first ?? "" {
                    case "open": NXMenuBarItem.shared.openPanel()
                    case "close": NXMenuBarItem.shared.closePanel()
                    case "type": await NXMenuBarItem.shared.reviewType(pieces.count > 1 ? pieces[1] : "")
                    case "add": NXMenuBarItem.shared.reviewAdd()
                    case "field": NXMenuBarItem.shared.reviewFocusField()
                    case "esc": NXMenuBarItem.shared.reviewEscape()
                    case "state": NXMenuBarItem.shared.reviewNoteState(pieces.count > 1 ? pieces[1] : "")
                    default: break
                    }
                case "toggle":
                    let kind = BlockKind.task.rawValue
                    let tasks = (try? env.store.context.fetch(FetchDescriptor<Block>(
                        predicate: #Predicate { $0.kindRaw == kind && $0.text == argument }))) ?? []
                    if let task = tasks.first(where: { $0.trashID == nil }) { env.workbench.toggle(task.id) }
                default:
                    break
                }
            }
        }
    }

    /// "<x>,<y>[|<list title>|day:<n>]": the selected rows, or the focused
    /// one, held up at that point as a drag lifts them (or those already
    /// held, moved there), over the list or the Calendar day n days from
    /// today; "off" lets them go.
    static func lift(_ spec: String, env: AppEnvironment) {
        let workbench = env.workbench
        let pieces = spec.split(separator: "|", maxSplits: 1).map(String.init)
        let xy = (pieces.first ?? "").split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard xy.count == 2 else { workbench.reviewLift = nil; return }
        // What's held stays held as it moves, onto another page too.
        let ids = workbench.reviewLift?.ids
            ?? (workbench.selectedVisibleIDs.isEmpty ? workbench.focusID.map { [$0] } ?? [] : workbench.selectedVisibleIDs)
        guard !ids.isEmpty else { return }
        var lift = Workbench.ReviewLift(ids: ids, point: CGPoint(x: xy[0], y: xy[1]))
        if pieces.count > 1 {
            let over = pieces[1]
            if over.hasPrefix("day:"), let offset = Int(over.dropFirst(4)) {
                lift.day = Calendar.current.date(byAdding: .day, value: offset, to: Calendar.current.startOfDay(for: .now))
            } else {
                lift.listID = env.store.allLists(includeArchived: false).first { $0.displayTitle == over }?.id
            }
        }
        workbench.reviewLift = lift
    }

    /// "[<row title>|]<typed>": the page's new-task row under the row of the
    /// task with that title (at the top with none), the words typed into it
    /// a key at a time, and a final "↵" or "⇧↵" pressed.
    static func newTask(_ spec: String, env: AppEnvironment) async {
        let pieces = spec.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let title = pieces.count > 1 ? pieces[0] : "", workbench = env.workbench
        let kind = BlockKind.task.rawValue
        let tasks = title.isEmpty ? [] : (try? env.store.context.fetch(FetchDescriptor<Block>(
            predicate: #Predicate { $0.kindRaw == kind && $0.text == title }))) ?? []
        workbench.focusID = tasks.first(where: { $0.trashID == nil })?.id
        workbench.newTask()
        try? await Task.sleep(for: .milliseconds(600))
        await write(pieces.last ?? "", env: env)
    }

    /// Words typed into the open new-task row a key at a time, and a final
    /// "↵" or "⇧↵" pressed.
    static func write(_ words: String, env: AppEnvironment) async {
        let workbench = env.workbench
        var typed = words
        let next: NXNewTaskNext? = typed.hasSuffix("⇧↵") ? .details : typed.hasSuffix("↵") ? .another : nil
        if typed.hasSuffix("⇧↵") { typed.removeLast(2) } else if typed.hasSuffix("↵") { typed.removeLast() }
        for character in typed {
            workbench.newTaskDraft.captureText.append(character)
            try? await Task.sleep(for: .milliseconds(80))
        }
        if let next {
            try? await Task.sleep(for: .milliseconds(400))
            workbench.addNewTask(then: next)
        }
    }

    private static var window: NSWindow? {
        NSApp.windows.filter { $0.isVisible && $0.canBecomeMain }.max { $0.frame.width < $1.frame.width }
    }

    /// The task window "window <title>" picked, which keys and clicks go to.
    private static var targetTitle: String?
    private static var targetWindow: NSWindow? {
        guard let targetTitle else { return nil }
        return NSApp.windows.first { $0.isVisible && $0.title == targetTitle }
    }

    /// A key, with modifiers before it: "cmd+z", "opt+cmd+s".
    private static func key(_ spec: String) {
        // The key window, as a key press goes: the Quick Add panel when it's
        // up, or the sheet over the main window (with the screen locked, no
        // window is key).
        guard let window = targetWindow ?? NSApp.windows.first(where: \.isKeyWindow) ?? window.map({ $0.attachedSheet ?? $0 })
        else { return }
        var parts = spec.count > 1 ? spec.split(separator: "+").map(String.init) : [spec]
        let name = parts.count > 1 ? parts.removeLast() : spec
        var flags: NSEvent.ModifierFlags = []
        for part in parts {
            switch part {
            case "cmd": flags.insert(.command)
            case "opt": flags.insert(.option)
            case "shift": flags.insert(.shift)
            case "ctrl": flags.insert(.control)
            default: break
            }
        }
        let codes: [String: (UInt16, String)] = [
            "command": (55, ""), "esc": (53, "\u{1B}"), "return": (36, "\r"), "delete": (51, "\u{7F}"), "space": (49, " "),
            "left": (123, "\u{F702}"), "right": (124, "\u{F703}"), "down": (125, "\u{F701}"), "up": (126, "\u{F700}"),
        ]
        let (code, characters) = codes[name] ?? (keyCode(for: name), name)
        let types: [NSEvent.EventType] = name == "command" ? [.flagsChanged] : [.keyDown, .keyUp]
        for type in types {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: characters,
                                               charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
            else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }

    private static func keyCode(for character: String) -> UInt16 {
        let map: [String: UInt16] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
                                     "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21,
                                     "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35,
                                     "]": 30, "[": 33, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, " ": 49, "\\": 42,
                                     "=": 24, "+": 24, "-": 27]
        return map[character.lowercased()] ?? 0
    }

    /// A pointer move, or a click, at a point from the window's top-left.
    private static func pointer(_ point: CGPoint, click: Bool) {
        pointer(point, types: click ? [.mouseMoved, .leftMouseDown, .leftMouseUp] : [.mouseMoved])
    }

    private static func pointer(_ point: CGPoint, types: [NSEvent.EventType], flags: NSEvent.ModifierFlags = []) {
        guard let window = targetWindow ?? NSApp.windows.first(where: \.isKeyWindow) ?? window,
              let content = window.contentView else { return }
        let location = NSPoint(x: point.x, y: content.frame.height - point.y)
        let screen = window.convertPoint(toScreen: location)
        if let main = NSScreen.screens.first {
            CGWarpMouseCursorPosition(CGPoint(x: screen.x, y: main.frame.height - screen.y))
        }
        for type in types {
            guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: flags,
                                                 timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                 clickCount: type == .mouseMoved ? 0 : 1, pressure: type == .leftMouseDown ? 1 : 0)
            else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }
}
#endif
