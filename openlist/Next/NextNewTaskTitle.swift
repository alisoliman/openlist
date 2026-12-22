//
//  NextNewTaskTitle.swift
//  openlist
//
//  The new-task row's title field: an AppKit text field with a field
//  editor of its own, which sees every change before it's made, typed,
//  pasted, dropped or ⌥↩ alike. Two lines or more coming in at once add a
//  task each and leave the title as it was; a line break with no more than
//  one line comes in as a space. The editor is the title's alone, with an
//  Undo of its own for what's typed, apart from the app's one Undo
//  (`NXSharedUndo`), which ⌘Z in the title reaches once its typing is
//  undone: a paste's tasks come back from there.
//

import AppKit
import SwiftUI

/// What an edit to the title does with the text coming in.
enum NXNewTaskTitleEdit: Equatable {
    /// Words, or nothing: as typed.
    case accept
    /// Two lines or more: a task each, and the title as it was.
    case lines(String)
    /// A line break with no more than one line, from ⌥↩ or a line copied
    /// with its break: a space in its place.
    case flatten(String)

    static func reading(_ replacement: String) -> NXNewTaskTitleEdit {
        guard replacement.contains(where: \.isNewline) else { return .accept }
        if CaptureLines.tasks(in: replacement) != nil { return .lines(replacement) }
        return .flatten(replacement.replacingOccurrences(of: #"[ \t]*[\r\n]+[ \t]*"#, with: " ", options: .regularExpression))
    }
}

/// The title's own field editor.
final class NXNewTaskTitleEditor: NSTextView {
    /// Lines that came in at once, which the row adds as tasks.
    var onLines: ((String) -> Void)?
    /// What's typed in the title, undone in it.
    let typingUndo = UndoManager()

    /// ⇧⌘Z may go forward in the app's Undo: it was the last ⌘Z here, and
    /// nothing has been typed since. Redo goes last in, first out.
    private var redoesShared = true

    override var undoManager: UndoManager? { typingUndo }

    /// The manager ⌘Z works on here: the title's typing while there is
    /// some, then the window's, the app's one Undo; ⇧⌘Z the same, back.
    private func manager(redoing: Bool) -> UndoManager? {
        if redoing { return typingUndo.canRedo ? typingUndo : redoesShared ? window?.undoManager : nil }
        return typingUndo.canUndo ? typingUndo : window?.undoManager
    }

    @objc func undo(_ sender: Any?) {
        guard let manager = manager(redoing: false) else { return }
        if manager !== typingUndo {
            // The typing is older than the step taken back here: its own
            // Redo would otherwise come before that step's.
            typingUndo.removeAllActions()
            redoesShared = true
        }
        manager.undo()
    }

    @objc func redo(_ sender: Any?) { manager(redoing: true)?.redo() }

    /// What's typed is the newest step: no Redo of the app's from here.
    override func didChangeText() {
        super.didChangeText()
        if !typingUndo.isUndoing, !typingUndo.isRedoing { redoesShared = false }
    }

    /// The title's own history, done with: its words changed from outside it.
    func forgetTyping() {
        typingUndo.removeAllActions()
        redoesShared = true
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)):
            let manager = manager(redoing: false)
            item.title = manager?.undoMenuItemTitle ?? "Undo"
            return manager?.canUndo == true
        case #selector(redo(_:)):
            let manager = manager(redoing: true)
            item.title = manager?.redoMenuItemTitle ?? "Redo"
            return manager?.canRedo == true
        default:
            return super.validateMenuItem(item)
        }
    }

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard let replacementString else { return super.shouldChangeText(in: affectedCharRange, replacementString: nil) }
        switch NXNewTaskTitleEdit.reading(replacementString) {
        case .accept:
            return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        case let .lines(text):
            // Refused, so the field's own Undo step for it never exists.
            DispatchQueue.main.async { [onLines] in onLines?(text) }
            return false
        case let .flatten(line):
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.insertText(line, replacementRange: affectedCharRange)
                // The caret after it, as after any words typed.
                self.setSelectedRange(NSRange(location: affectedCharRange.location + (line as NSString).length, length: 0))
            }
            return false
        }
    }
}

/// The field the title is typed into, its text drawn clear under the
/// row's tinted copy.
final class NXNewTaskTitleTextField: NSTextField {
    let editor: NXNewTaskTitleEditor = {
        let editor = NXNewTaskTitleEditor(frame: .zero)
        editor.isFieldEditor = true
        editor.allowsUndo = true
        editor.isRichText = false
        return editor
    }()
    var onFocus: ((Bool) -> Void)?

    override class var cellClass: AnyClass? {
        get { Cell.self }
        set {}
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocus?(true) }
        return became
    }

    final class Cell: NSTextFieldCell {
        override func fieldEditor(for controlView: NSView) -> NSTextView? {
            (controlView as? NXNewTaskTitleTextField)?.editor ?? super.fieldEditor(for: controlView)
        }

        override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
            let text = super.setUpFieldEditorAttributes(textObj)
            // The words are drawn clear; the caret is the ink's.
            (text as? NSTextView)?.insertionPointColor = .labelColor
            return text
        }
    }
}

/// The title field in SwiftUI.
struct NXNewTaskTitleField: NSViewRepresentable {
    @Binding var text: String
    let font: NSFont
    /// Bumped to put the keyboard in the title, the caret after its words.
    let focusRequest: Int
    let onFocus: (Bool) -> Void
    let onLines: (String) -> Void
    /// VoiceOver's actions on the field: Add Task, and the others.
    let actions: [(name: String, run: () -> Void)]

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NXNewTaskTitleTextField {
        let field = NXNewTaskTitleTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = font
        field.textColor = .clear
        // A long draft scrolls inside the title field. Its intrinsic
        // width shouldn't grow the entire capture card.
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.lineBreakMode = .byClipping
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = context.coordinator
        field.stringValue = text
        field.setAccessibilityLabel("New task")
        field.setAccessibilityHelp("Type the task. A date, @list or #list, #label or ! for the flag is read as you type. "
            + "Return adds it and opens another; Shift-Return adds it and opens it.")
        field.setAccessibilityIdentifier("newtask.title")
        return field
    }

    func updateNSView(_ field: NXNewTaskTitleTextField, context: Context) {
        context.coordinator.parent = self
        field.onFocus = onFocus
        field.editor.onLines = onLines
        field.font = font
        field.setAccessibilityCustomActions(actions.map { action in
            NSAccessibilityCustomAction(name: action.name) { action.run(); return true }
        })
        // A change made outside the field (a token taken out, a word
        // completed, a script's typing): the field shows it, and its own
        // Undo steps, which no longer match its words, go.
        let editor = field.currentEditor() as? NSTextView
        if (editor?.string ?? field.stringValue) != text {
            if let editor {
                editor.string = text
                editor.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            } else {
                field.stringValue = text
            }
            // Focused or not: its history no longer matches its words.
            field.editor.forgetTyping()
        }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            DispatchQueue.main.async {
                guard let window = field.window else { return }
                if field.currentEditor() == nil { window.makeFirstResponder(field) }
                // After what's written, rather than all of it selected.
                (field.currentEditor() as? NSTextView)?.setSelectedRange(NSRange(location: (field.stringValue as NSString).length,
                                                                                length: 0))
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: NXNewTaskTitleField
        var focusRequest: Int

        init(_ parent: NXNewTaskTitleField) {
            self.parent = parent
            // The first update puts the keyboard there.
            focusRequest = parent.focusRequest - 1
        }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else { return }
            let words = (field.currentEditor() as? NSTextView)?.string ?? field.stringValue
            if parent.text != words { parent.text = words }
        }

        func controlTextDidEndEditing(_ note: Notification) {
            parent.onFocus(false)
        }
    }
}
