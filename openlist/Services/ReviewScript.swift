//
//  ReviewScript.swift
//  openlist
//
//  A review session's `OpenlistReviewScript`: keys, pointer moves and
//  clicks played into the app's own window, so motion can be recorded on
//  the running app without Accessibility access (build/motion, the 2030
//  plan's motion checks). Debug and Dev review sessions only.
//
//  Steps, separated by ";": "wait 1.5", "key d" (a character, or esc,
//  return, delete, space, up, down, left, right, with cmd+, opt+, shift+ or ctrl+
//  before it), "move 640,300" and
//  "click 640,300" (points from the window's top-left), "hold 640,300" (a
//  click held a third of a second), "type <words>" (a key
//  at a time, into the main window), "toggle <title>"
//  (the task's checkbox, as a click on it does), "quick <words>" (Quick
//  capture's panel, the words typed into it), "new [<row title>|]<typed>"
//  (the page's new-task row under that row, or at the top with no title,
//  the words typed into it; "↵" or "⇧↵" at the end adds), "row <typed>"
//  (more words typed into the open row, "↵" or "⇧↵" too), "paste
//  <line>/<line>" (lines pasted into the open new-task row), "pastetext
//  <line>/<line>" (lines pasted into the field being written, as Edit ▸
//  Paste does, from a pasteboard of the script's own) and "undo" (Edit ▸
//  Undo, from the field being written).
//

#if DEBUG
import AppKit
import SwiftData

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
                case "type":
                    // Words typed a key at a time into the key window, the Quick Add panel included.
                    for character in argument {
                        key(String(character))
                        try? await Task.sleep(for: .milliseconds(70))
                    }
                case "move", "click":
                    let xy = argument.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                    guard xy.count == 2 else { continue }
                    pointer(CGPoint(x: xy[0], y: xy[1]), click: parts[0] == "click")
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
                case "pastetext":
                    let pasteboard = NSPasteboard(name: NSPasteboard.Name("solimanali.openlist.review-script"))
                    pasteboard.clearContents()
                    pasteboard.setString(argument.replacingOccurrences(of: "/", with: "\n"), forType: .string)
                    (window?.firstResponder as? NSTextView)?.readSelection(from: pasteboard, type: .string)
                case "undo":
                    _ = (window?.firstResponder ?? window)?.tryToPerform(Selector(("undo:")), with: nil)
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

    /// A key, with modifiers before it: "cmd+z", "opt+cmd+s".
    private static func key(_ spec: String) {
        // The key window, as a key press goes: the Quick Add panel when it's
        // up, or the sheet over the main window (with the screen locked, no
        // window is key).
        guard let window = NSApp.windows.first(where: \.isKeyWindow) ?? window.map({ $0.attachedSheet ?? $0 }) else { return }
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
            "esc": (53, "\u{1B}"), "return": (36, "\r"), "delete": (51, "\u{7F}"), "space": (49, " "),
            "left": (123, "\u{F702}"), "right": (124, "\u{F703}"), "down": (125, "\u{F701}"), "up": (126, "\u{F700}"),
        ]
        let (code, characters) = codes[name] ?? (keyCode(for: name), name)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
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
                                     "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, " ": 49, "\\": 42,
                                     "=": 24, "+": 24, "-": 27]
        return map[character.lowercased()] ?? 0
    }

    /// A pointer move, or a click, at a point from the window's top-left.
    private static func pointer(_ point: CGPoint, click: Bool) {
        pointer(point, types: click ? [.mouseMoved, .leftMouseDown, .leftMouseUp] : [.mouseMoved])
    }

    private static func pointer(_ point: CGPoint, types: [NSEvent.EventType]) {
        guard let window = NSApp.windows.first(where: \.isKeyWindow) ?? window, let content = window.contentView else { return }
        let location = NSPoint(x: point.x, y: content.frame.height - point.y)
        let screen = window.convertPoint(toScreen: location)
        if let main = NSScreen.screens.first {
            CGWarpMouseCursorPosition(CGPoint(x: screen.x, y: main.frame.height - screen.y))
        }
        for type in types {
            guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                 clickCount: type == .mouseMoved ? 0 : 1, pressure: type == .leftMouseDown ? 1 : 0)
            else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }
}
#endif
