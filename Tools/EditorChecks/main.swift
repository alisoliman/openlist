import AppKit
import CoreText
import SwiftData
import SwiftUI

// Register the bundled display serif as the app does at launch, before
// anything resolves the editor's heading font.
CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: "Shared/Fonts/InstrumentSerif-Regular.ttf") as CFURL, .process, nil)

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    precondition(condition(), message)
    checks += 1
}

let schema = Schema([TaskList.self, Block.self, SidebarSection.self, TaskLabel.self, Attachment.self, ActivityEvent.self, WorkSession.self, CompletionRecord.self, SchedulePlacement.self])
let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
let store = Store(context: container.mainContext)
store.context.autosaveEnabled = false
store.bootstrap()
let list = store.createList(title: "Undo fixtures")
check(store.blocks(inList: list.id).isEmpty, "Creating a list must not persist placeholder tasks")
let document = DocumentContext(listID: list.id)
let first = store.appendBlock(kind: .task, text: "First", to: document)
let second = store.appendBlock(kind: .task, text: "Second", to: document)
let secondID = second.id
let child = store.insertChild(kind: .task, text: "Child", of: second)
let childID = child.id
let due = Date.now.addingTimeInterval(100_000)
second.dueDate = due
second.reminderAt = due.addingTimeInterval(-600)
second.includesTime = true
second.note = "Keep this note"
second.priority = .high
second.isStarred = true
let label = store.findOrCreateLabel(named: "undo-fixture")!
second.labelIDs = [label.id]
second.recurrence = Recurrence(frequency: .daily)
let rich = NSMutableAttributedString(string: "Second")
RichTextCodec.toggleTrait(.boldFontMask, in: rich, range: NSRange(location: 0, length: rich.length), kind: .task)
store.setContent(second, attributed: rich)
let richData = second.richData
let filename = "editor-undo-\(UUID().uuidString).txt"
let bytes = Data("attachment survives undo and redo".utf8)
try MediaStore.shared.restoreFile(bytes, filename: filename)
defer { MediaStore.shared.delete(filename: filename) }
let attachment = Attachment(blockID: second.id, filename: filename, displayName: "note.txt", contentType: "text/plain", byteCount: bytes.count)
let attachmentID = attachment.id
store.context.insert(attachment)
store.save()

let undo = UndoManager()
undo.groupsByEvent = false
undo.beginUndoGrouping()
store.undoableEditorEdit(in: list.id, name: "Delete", undoManager: undo) {
    store.deleteBlock(second, liftChildren: true)
    store.save()
}
undo.endUndoGrouping()
check(store.block(id: secondID) == nil, "Deleting a line removes its row")
check(store.block(id: childID)?.parentID == nil, "What was under the line stays, a level up")
check(store.attachments(for: secondID).isEmpty && MediaStore.shared.fileContents(filename: filename) == nil, "Deleting a line removes its files")
check(undo.canUndo, "Deleting registers an undo action")
// A later unrelated metadata edit to another task must not be rolled back.
first.mediaCaption = "Unrelated later caption"
store.save()
undo.undo()
let restored = store.block(id: secondID)!
check(first.text == "First" && restored.text == "Second", "Undo restores the line's text")
check(restored.richData == richData, "Undo restores rich content")
check(restored.note == "Keep this note" && first.note.isEmpty && first.mediaCaption == "Unrelated later caption", "Undo restores notes without overwriting unrelated fields")
check(restored.dueDate == due && restored.reminderAt == due.addingTimeInterval(-600), "Undo restores schedule and reminder")
check(restored.isStarred && restored.priority == .high && restored.labelIDs == [label.id], "Undo restores flags and labels")
check(restored.recurrence?.frequency == .daily, "Undo restores recurrence")
check(store.block(id: childID)?.parentID == secondID, "Undo restores original child relationship")
check(store.attachments(for: secondID).first?.id == attachmentID, "Undo restores original attachment identity")
check(MediaStore.shared.fileContents(filename: filename) == bytes, "Undo restores deleted attachment bytes")
check(undo.canRedo, "Undo registers redo")
undo.redo()
check(store.block(id: secondID) == nil && store.block(id: childID)?.parentID == nil, "Redo deletes the line again")
undo.undo()
check(store.attachments(for: secondID).first?.filename == filename && MediaStore.shared.fileContents(filename: filename) == bytes, "Repeated undo restores attachment again")

undo.removeAllActions()
undo.beginUndoGrouping()
store.undoableEditorEdit(in: list.id, name: "Added a line", undoManager: undo) {
    _ = store.insertBlock(kind: .task, text: "Added", after: first)
    store.save()
}
undo.endUndoGrouping()
let countAfterAdd = store.blocks(inList: list.id).count
undo.undo()
check(first.text == "First" && store.blocks(inList: list.id).count == countAfterAdd - 1, "Undoing an added line removes it")
undo.redo()
check(store.blocks(inList: list.id).count == countAfterAdd, "Redo adds the line again")

undo.removeAllActions()
let destination = store.createList(title: "Move destination")
undo.beginUndoGrouping()
store.undoableEditorEdit(in: Set([list.id, destination.id]), name: "Move task", undoManager: undo) {
    _ = store.move(store.block(id: secondID)!, toParent: nil, above: nil, in: destination.id)
    store.save()
}
undo.endUndoGrouping()
check(store.block(id: secondID)?.listID == destination.id && store.block(id: childID)?.listID == destination.id, "Cross-list move includes descendants")
undo.undo()
check(store.block(id: secondID)?.listID == list.id && store.block(id: childID)?.listID == list.id, "Cross-list undo returns task and descendants to source")
undo.redo()
check(store.block(id: secondID)?.listID == destination.id && store.attachments(for: secondID).first?.id == attachmentID, "Cross-list redo retains attachments")
undo.undo()

undo.removeAllActions()
let image = store.appendBlock(kind: .image, to: document)
let imageID = image.id
let imageFile = "editor-image-\(UUID().uuidString).png"
try MediaStore.shared.restoreFile(bytes, filename: imageFile)
defer { MediaStore.shared.delete(filename: imageFile) }
image.mediaFilename = imageFile
store.save()
undo.beginUndoGrouping()
store.undoableEditorEdit(in: list.id, name: "Delete image", undoManager: undo) {
    store.deleteBlock(image)
}
undo.endUndoGrouping()
check(MediaStore.shared.fileContents(filename: imageFile) == nil, "Deleting image removes file")
undo.undo()
check(store.block(id: imageID)?.mediaFilename == imageFile && MediaStore.shared.fileContents(filename: imageFile) == bytes, "Image undo restores row and file")
undo.redo()
check(store.block(id: imageID) == nil && MediaStore.shared.fileContents(filename: imageFile) == nil, "Image redo removes restored file")

let removedList = store.createList(title: "Permanent deletion fixture")
undo.removeAllActions()
undo.beginUndoGrouping()
store.undoableEditorEdit(in: removedList.id, name: "New task", undoManager: undo) {
    _ = store.appendBlock(kind: .task, text: "Cannot resurrect", to: DocumentContext(listID: removedList.id))
    store.save()
}
undo.endUndoGrouping()
let removedListID = removedList.id
store.trashList(removedList)
undo.undo()
check(store.blocks(inList: removedListID).isEmpty && store.editorNotice?.contains("unavailable") == true, "Undo waits for a retained list to be restored before applying its edits")

store.setArchived(true, for: list)
check(!NotificationService.shared.scheduled.contains(secondID), "Archiving cancels reminders")
store.setArchived(false, for: list)
check(NotificationService.shared.scheduled.contains(secondID), "Unarchiving restores future reminders")

let plain = RichTextCodec.decode(nil, plainText: "Remote formatting", kind: .task)
let formatted = NSMutableAttributedString(attributedString: plain)
RichTextCodec.toggleTrait(.boldFontMask, in: formatted, range: NSRange(location: 0, length: 6), kind: .task)
let plainSignature = BlockTextView.ContentSignature(attributedText: plain, kind: .task, isCompleted: false)
let formattedSignature = BlockTextView.ContentSignature(attributedText: formatted, kind: .task, isCompleted: false)
check(plainSignature != formattedSignature, "Formatting-only imports invalidate the native editor content signature")
let decoded = RichTextCodec.decode(RichTextCodec.encode(formatted, kind: .task), plainText: formatted.string, kind: .task)
check(formattedSignature == BlockTextView.ContentSignature(attributedText: decoded, kind: .task, isCompleted: false), "A local formatting round trip does not unnecessarily rewrite native text storage")
formatted.replaceCharacters(in: NSRange(location: 0, length: 6), with: "Edited")
check(formattedSignature.attributedText.string == "Remote formatting", "Editor signatures retain immutable content snapshots")

let editor = BlockTextView(blockID: UUID(), kind: .task, isCompleted: false, attributedText: plain, isFocused: false, focusToken: 0, callbacks: BlockEditorCallbacks())
let coordinator = editor.makeCoordinator()
let native = BlockNSTextView(frame: .zero)
coordinator.apply(plain, to: native, kind: .task, isCompleted: false)
native.setSelectedRange(NSRange(location: 3, length: 2))
coordinator.apply(decoded, to: native, kind: .task, isCompleted: false)
let remoteFont = native.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
check(remoteFont.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true, "The native text storage receives imported formatting")
check(native.selectedRange() == NSRange(location: 3, length: 2), "Applying remote formatting preserves the user's selection")

native.coordinator = coordinator
var editedArchive: Data?
coordinator.parent.callbacks.onChange = { editedArchive = RichTextCodec.encode($0, kind: .task) }
coordinator.apply(plain, to: native, kind: .task, isCompleted: false)
native.setSelectedRange(NSRange(location: 0, length: 6))
native.toggleBold(nil)
let formattingEcho = RichTextCodec.decode(editedArchive, plainText: native.string, kind: .task)
check(coordinator.signature == BlockTextView.ContentSignature(attributedText: formattingEcho, kind: .task, isCompleted: false), "Native formatting updates its signature before the model echo, avoiding a redundant restyle")
native.textStorage?.append(NSAttributedString(string: "!", attributes: RichTextCodec.baseAttributes(for: .task)))
native.setSelectedRange(NSRange(location: native.string.utf16.count, length: 0))
coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: native))
let typingEcho = RichTextCodec.decode(editedArchive, plainText: native.string, kind: .task)
check(coordinator.signature == BlockTextView.ContentSignature(attributedText: typingEcho, kind: .task, isCompleted: false), "Ordinary typing still produces a matching model echo without resetting native editing")

// Format ▸ Add Link… asks in the window's Next sheet, which answers once the
// menu action has returned, for the text it asked about.
check(BlockNSTextView.linkURL(from: " example.com\n") == URL(string: "https://example.com")
    && BlockNSTextView.linkURL(from: "http://example.com") == URL(string: "http://example.com")
    && BlockNSTextView.linkURL(from: "  ") == nil, "A typed link is trimmed, with https:// when it names no scheme")
check(BlockNSTextView.linkURL(from: "https://") == nil && BlockNSTextView.linkURL(from: " http:// ") == nil
    && BlockNSTextView.linkURL(from: "https:///path") == nil
    && BlockNSTextView.linkURL(from: "openlist://item/x") == URL(string: "openlist://item/x"),
      "Add Link's prefilled https:// alone, or any web address with no host, applies nothing")
var linkPrompt: LinkPrompt?
native.setSelectedRange(NSRange(location: 0, length: 6))
BlockNSTextView.linkPrompter = { linkPrompt = $0 }
native.promptForLink(nil)
check(linkPrompt?.text == "Remote" && linkPrompt?.currentURL == "", "⌘L asks about the selected text, with no link yet")
native.setSelectedRange(NSRange(location: 3, length: 0))
linkPrompt?.answer(.apply("example.com"))
let linkedEcho = RichTextCodec.decode(editedArchive, plainText: native.string, kind: .task)
check(native.textStorage?.attribute(.link, at: 0, effectiveRange: nil) as? URL == URL(string: "https://example.com")
    && native.textStorage?.attribute(.link, at: 6, effectiveRange: nil) == nil
    && linkedEcho.attribute(.link, at: 5, effectiveRange: nil) != nil, "Apply links just the text asked about, and reports the edit")
linkPrompt = nil
native.setSelectedRange(NSRange(location: 0, length: 6))
native.promptForLink(nil)
check(linkPrompt?.currentURL == "https://example.com", "⌘L on a link asks with the link it has, which Remove Link takes away")
linkPrompt?.answer(.remove)
check(native.textStorage?.attribute(.link, at: 0, effectiveRange: nil) == nil
    && RichTextCodec.decode(editedArchive, plainText: native.string, kind: .task).attribute(.link, at: 0, effectiveRange: nil) == nil,
    "Remove Link unlinks the text, and reports the edit")
native.setSelectedRange(NSRange(location: 0, length: 6))
native.promptForLink(nil)
let changedMeanwhile = RichTextCodec.decode(nil, plainText: "Edited elsewhere", kind: .task)
coordinator.apply(changedMeanwhile, to: native, kind: .task, isCompleted: false)
linkPrompt?.answer(.apply("example.org"))
check(native.textStorage?.attribute(.link, at: 0, effectiveRange: nil) == nil,
    "An answer for text that changed while the sheet was up links nothing")
// The Format menu sends its actions on to the window under a sheet, where the
// line that asked keeps its selection: it neither formats nor asks again there.
_ = NSApplication.shared
let sheetHost = NSWindow(contentRect: CGRect(x: -10000, y: -10000, width: 320, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
let linkSheetWindow = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: .titled, backing: .buffered, defer: false)
let underSheet = BlockNSTextView(frame: CGRect(x: 0, y: 0, width: 320, height: 40))
underSheet.textStorage?.setAttributedString(NSAttributedString(string: "Remote", attributes: RichTextCodec.baseAttributes(for: .task)))
sheetHost.contentView?.addSubview(underSheet)
underSheet.setSelectedRange(NSRange(location: 0, length: 6))
let isBoldUnderSheet = {
    (underSheet.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        .map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true
}
let boldItem = NSMenuItem(title: "Bold", action: #selector(BlockNSTextView.toggleBold(_:)), keyEquivalent: "")
sheetHost.beginSheet(linkSheetWindow) { _ in }
linkPrompt = nil
underSheet.toggleBold(nil)
underSheet.promptForLink(nil)
check(!isBoldUnderSheet() && linkPrompt == nil && !underSheet.validateUserInterfaceItem(boldItem),
    "Under a sheet, the Format menu neither formats the selection behind it nor asks for a link again")
sheetHost.endSheet(linkSheetWindow)
underSheet.toggleBold(nil)
check(isBoldUnderSheet() && underSheet.validateUserInterfaceItem(boldItem), "Once the sheet has gone, the Format menu formats the line again")
// Right-click in a line being written shows the text's own menu with the
// Format menu's styles after Paste, and none of AppKit's font, colour or
// layout styles, which the document doesn't keep.
let rightClick = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 4, y: 20), modifierFlags: [], timestamp: 0,
                                    windowNumber: sheetHost.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
let writingMenu = underSheet.menu(for: rightClick)!
func menuActions(_ menu: NSMenu) -> [String] {
    menu.items.flatMap { item in (item.action.map { [NSStringFromSelector($0)] } ?? []) + (item.submenu.map(menuActions) ?? []) }
}
let writingActions = menuActions(writingMenu)
let topActions = writingMenu.items.map { $0.isSeparatorItem ? "-" : $0.action.map(NSStringFromSelector) ?? "" }
let formatActions = ["toggleBold:", "toggleItalic:", "toggleStrikethrough:", "toggleInlineCode:", "promptForLink:"]
check(!["orderFrontFontPanel:", "addFontTrait:", "underline:", "orderFrontColorPanel:", "changeLayoutOrientation:"]
        .contains(where: writingActions.contains),
    "A line being written offers none of AppKit's font, underline, colour or layout styles")
check(topActions.firstIndex(of: "pasteAsPlainText:").map { Array(topActions[($0 + 1)...].prefix(7)) } == ["-"] + formatActions + ["-"]
        && writingActions.contains("checkSpelling:"),
    "It offers the Format menu's styles after Paste, and keeps Spelling")
check(topActions.first != "-" && topActions.last != "-" && !zip(topActions, topActions.dropFirst()).contains { $0 == "-" && $1 == "-" },
    "Taking the styles out leaves no stray separators")
let writingBold = writingMenu.items.first { $0.action == #selector(BlockNSTextView.toggleBold(_:)) }!
writingMenu.update()
let boldWithSelection = writingBold.isEnabled
underSheet.setSelectedRange(NSRange(location: 0, length: 0))
writingMenu.update()
check(boldWithSelection && !writingBold.isEnabled && writingBold.target === underSheet,
    "Its styles act on the line's selection, and only while it has one, as the Format menu's")
underSheet.removeFromSuperview()
BlockNSTextView.linkPrompter = nil
coordinator.apply(plain, to: native, kind: .task, isCompleted: false)

let unstruckParent = coordinator.parent
let completedTitle = RichTextCodec.decode(nil, plainText: "Done", kind: .quote, isCompleted: true)
check(RichTextCodec.restylingCompletion(of: completedTitle, kind: .quote, struck: true).isEqual(to: completedTitle)
    && RichTextCodec.restylingCompletion(of: completedTitle, kind: .quote, struck: false).isEqual(to: RichTextCodec.decode(nil, plainText: "Done", kind: .quote)),
    "Completion restyling matches decoding in either state")
let userStruck = NSMutableAttributedString(attributedString: RichTextCodec.decode(nil, plainText: "Keep this", kind: .task))
RichTextCodec.toggleStrikethrough(in: userStruck, range: NSRange(location: 0, length: 4))
check(RichTextCodec.restylingCompletion(of: RichTextCodec.restylingCompletion(of: userStruck, kind: .task, struck: true), kind: .task, struck: false).isEqual(to: userStruck),
    "Unstriking a task keeps the user's own strikethrough")
// The list document draws a task's strike over its text, so it can draw
// across as the design's does: the text itself only fades.
let doneTitle = RichTextCodec.decode(nil, plainText: "Done task", kind: .task, isCompleted: true)
coordinator.parent = BlockTextView(blockID: UUID(), kind: .task, isCompleted: true, drawsStrike: false,
    attributedText: doneTitle, isFocused: false, focusToken: 0, callbacks: unstruckParent.callbacks)
coordinator.apply(doneTitle, to: native, kind: .task, isCompleted: true, drawsStrike: false)
let fadedAttributes = native.textStorage!.attributes(at: 0, effectiveRange: nil)
check(fadedAttributes[.strikethroughStyle] == nil && fadedAttributes[.foregroundColor] as? NSColor === NXEditor.completedInk
    && native.typingAttributes[.strikethroughStyle] == nil, "A done task whose strike is drawn over it only fades its text")
native.textStorage?.append(NSAttributedString(string: "!", attributes: native.typingAttributes))
native.setSelectedRange(NSRange(location: native.string.utf16.count, length: 0))
coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: native))
let fadedEcho = RichTextCodec.decode(editedArchive, plainText: native.string, kind: .task, isCompleted: true)
check(native.string == "Done task!" && coordinator.signature == BlockTextView.ContentSignature(attributedText: fadedEcho, kind: .task,
    isCompleted: true, drawsStrike: false), "Typing in it matches the model's echo without resetting native editing")
// Written, a done task reads at full ink, as the design's input does.
coordinator.parent = BlockTextView(blockID: UUID(), kind: .task, isCompleted: true, dimsStruck: false, drawsStrike: false,
    attributedText: doneTitle, isFocused: true, focusToken: 0, callbacks: unstruckParent.callbacks)
coordinator.apply(doneTitle, to: native, kind: .task, isCompleted: true, dimsStruck: false, drawsStrike: false)
let writtenAttributes = native.textStorage!.attributes(at: 0, effectiveRange: nil)
check(writtenAttributes[.strikethroughStyle] == nil && writtenAttributes[.foregroundColor] as? NSColor === NXEditor.ink
    && native.typingAttributes[.foregroundColor] as? NSColor === NXEditor.ink, "A done task being written reads at full ink, unstruck")
native.textStorage?.append(NSAttributedString(string: "?", attributes: native.typingAttributes))
native.setSelectedRange(NSRange(location: native.string.utf16.count, length: 0))
coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: native))
let writtenEcho = RichTextCodec.decode(editedArchive, plainText: native.string, kind: .task, isCompleted: true)
check(native.string == "Done task?" && coordinator.signature == BlockTextView.ContentSignature(attributedText: writtenEcho, kind: .task,
    isCompleted: true, dimsStruck: false, drawsStrike: false), "Typing in it matches the model's echo, done as it is")
check(BlockTextView.ContentSignature(attributedText: plain, kind: .task, isCompleted: false, drawsStrike: false)
    == BlockTextView.ContentSignature(attributedText: plain, kind: .task, isCompleted: false),
    "An open task's text is the same whoever draws its strike")
let drawnOver = RichTextCodec.restylingCompletion(of: userStruck, kind: .task, struck: true, strikes: false)
check(drawnOver.attribute(.strikethroughStyle, at: 0, effectiveRange: nil) != nil
    && drawnOver.attribute(.strikethroughStyle, at: 5, effectiveRange: nil) == nil,
    "The user's own strikethrough stays under a drawn strike")
coordinator.parent = unstruckParent

// The list document converts a line only on the design's prefixes.
func typedPrefix(_ text: String) -> BlockKind? {
    MarkdownInputRules.matchBlockPrefix(in: NSTextStorage(string: text), caret: (text as NSString).length,
                                        wasInsertion: true, kind: .task)?.kind
}
check(typedPrefix("## ") == .heading2 && typedPrefix("# ") == .heading1 && typedPrefix("- ") == .bullet
    && typedPrefix("* ") == .bullet && typedPrefix("[ ] ") == .task && typedPrefix("[] ") == .task
    && typedPrefix("> ") == .quote, "The design's prefixes convert a line")
check(["### ", "1. ", "1) ", "+ ", "``` ", "--- "].allSatisfy { typedPrefix($0) == nil },
    "Other Markdown prefixes stay as typed")
var prefixedKinds: [BlockKind] = []
coordinator.parent.callbacks.onMarkdownPrefix = { prefixedKinds.append($0) }
for typed in ["1. ", "## "] {
    coordinator.apply(NSAttributedString(), to: native, kind: .task, isCompleted: false)
    native.textStorage?.append(NSAttributedString(string: typed, attributes: RichTextCodec.baseAttributes(for: .task)))
    native.setSelectedRange(NSRange(location: native.string.utf16.count, length: 0))
    coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: native))
}
check(prefixedKinds == [.heading2] && native.string.isEmpty, "A line typed “1. ” keeps it; “## ” makes a subheading")
// Showing only tasks, no prefix turns a line into a kind that isn't drawn:
// "# " stays as typed.
let convertingParent = coordinator.parent
coordinator.parent.convertsPrefixes = false
coordinator.apply(NSAttributedString(), to: native, kind: .task, isCompleted: false)
native.textStorage?.append(NSAttributedString(string: "# ", attributes: RichTextCodec.baseAttributes(for: .task)))
native.setSelectedRange(NSRange(location: native.string.utf16.count, length: 0))
coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: native))
check(prefixedKinds == [.heading2] && native.string == "# ", "Showing only tasks, “# ” typed in a line stays as typed")
coordinator.parent = convertingParent
coordinator.parent.callbacks.onMarkdownPrefix = { _ in }

let inlineRange = NSRange(location: 0, length: 6)
let inlineEdits: [(String, (NSMutableAttributedString) -> Void)] = [
    ("italic", { RichTextCodec.toggleTrait(.italicFontMask, in: $0, range: inlineRange, kind: .task) }),
    ("strikethrough", { RichTextCodec.toggleStrikethrough(in: $0, range: inlineRange) }),
    ("inline code", { RichTextCodec.toggleInlineCode(in: $0, range: inlineRange, kind: .task) }),
    ("link", { RichTextCodec.setLink(URL(string: "https://example.invalid"), in: $0, range: inlineRange) }),
]
for (name, edit) in inlineEdits {
    let content = NSMutableAttributedString(attributedString: plain)
    edit(content)
    let signature = BlockTextView.ContentSignature(attributedText: content, kind: .task, isCompleted: false)
    let roundTrip = RichTextCodec.decode(RichTextCodec.encode(content, kind: .task), plainText: content.string, kind: .task)
    check(signature != plainSignature, "Remote \(name) changes invalidate the editor signature")
    check(signature == BlockTextView.ContentSignature(attributedText: roundTrip, kind: .task, isCompleted: false), "Local \(name) echoes preserve native editing without a redundant restyle")
}
// The list document's Turn into card opens under its line whenever it fits on the page.
let cardPage = CGRect(x: 0, y: 300, width: 800, height: 600)
check(!SlashMenuLayout.cardOpensAbove(line: CGRect(x: 40, y: 500, width: 600, height: 20), height: 200, viewport: cardPage),
    "The Turn into card opens under a line with room below it, as the design places it")
check(SlashMenuLayout.cardOpensAbove(line: CGRect(x: 40, y: 800, width: 600, height: 20), height: 200, viewport: cardPage),
    "Near the bottom of the page, the card opens above its line, where it can be seen")
check(!SlashMenuLayout.cardOpensAbove(line: CGRect(x: 40, y: 330, width: 600, height: 20), height: 580, viewport: cardPage)
    && SlashMenuLayout.cardOpensAbove(line: CGRect(x: 40, y: 860, width: 600, height: 20), height: 580, viewport: cardPage),
    "With room on neither side, the card takes the side with more")
check(!SlashMenuLayout.cardOpensAbove(line: CGRect(x: 40, y: 800, width: 600, height: 20), height: 200, viewport: .zero),
    "A line not on a page yet keeps the card under it")

let textStorage = NSTextStorage()
let layoutManager = NSLayoutManager()
let textContainer = NSTextContainer(size: CGSize(width: 180, height: CGFloat.greatestFiniteMagnitude))
textContainer.lineFragmentPadding = 0
layoutManager.addTextContainer(textContainer)
textStorage.addLayoutManager(layoutManager)
let input = BlockNSTextView(frame: CGRect(x: 0, y: 0, width: 180, height: 300), textContainer: textContainer)
input.textContainerInset = .zero
input.coordinator = coordinator
input.delegate = coordinator
let wrapped = RichTextCodec.decode(nil, plainText: "A long line that wraps across several visual rows with a /h2 suffix", kind: .task)
coordinator.apply(wrapped, to: input, kind: .task, isCompleted: false)
_ = input.height(fittingWidth: 180)
let trigger = (wrapped.string as NSString).range(of: "/h2").location
let wrappedCaret = input.caretRectLocal(at: trigger + 3)
check(wrappedCaret.minY > input.caretRectLocal(at: 0).minY && wrappedCaret.height > 0, "Caret geometry includes the wrapped line and a nonzero line height")
check(!input.isOnFirstLine(trigger) && input.isOnLastLine(wrapped.length), "Arrow boundaries use visual lines")
var lastQuery: String?
var queryRange = NSRange()
var slashReports = 0
coordinator.parent.callbacks.onSlashQuery = { query, range, _ in lastQuery = query; queryRange = range; slashReports += 1 }
input.setSelectedRange(NSRange(location: trigger + 3, length: 0))
input.insertText("x", replacementRange: input.selectedRange())
check(slashReports == 1 && lastQuery == nil, "A slash mid-line stays as typed; only one that starts the line opens Turn into")
// As the design's, the card is up while the line starts with "/", and its
// query is the whole line after it, spaces and later slashes too, however
// long, wherever the caret is.
func typeSlashLine(_ text: String, into existing: String = "", at caret: Int = 0) {
    coordinator.apply(RichTextCodec.decode(nil, plainText: existing, kind: .task), to: input, kind: .task, isCompleted: false)
    input.setSelectedRange(NSRange(location: caret, length: 0))
    for character in text { input.insertText(String(character), replacementRange: input.selectedRange()) }
}
typeSlashLine("/turn into/usr")
check(lastQuery == "turn into/usr" && queryRange == NSRange(location: 0, length: 14),
    "The Turn into query holds a space and a later slash, and covers the whole line")
typeSlashLine("/" + String(repeating: "x", count: 30))
check(lastQuery == String(repeating: "x", count: 30), "A query past 24 letters keeps the card up")
typeSlashLine("/", into: "Milk")
check(lastQuery == "Milk" && queryRange == NSRange(location: 0, length: 5) && OutlineSlashOption.matching("Milk").isEmpty,
    "A “/” typed before a line's text filters by all of it, as the design's, so nothing matches")
input.isSlashMenuOpen = true
input.setSelectedRange(NSRange(location: 3, length: 0))
check(lastQuery == "Milk", "Moving the caret leaves the query as it is")
input.setSelectedRange(NSRange(location: 1, length: 3))
check(lastQuery == "Milk", "So does a selection")
coordinator.dismissSlash(in: input)
input.isSlashMenuOpen = false
let reportsAfterEscape = slashReports
input.setSelectedRange(NSRange(location: 5, length: 0))
input.setSelectedRange(NSRange(location: 1, length: 0))
check(slashReports == reportsAfterEscape, "After Escape, moving the caret doesn't bring the card back")
input.insertText("x", replacementRange: input.selectedRange())
check(lastQuery == "xMilk", "Typing in the line after Escape brings the card back, as the design's next change does")
input.isSlashMenuOpen = true
input.insertText("", replacementRange: NSRange(location: 0, length: 1))
check(input.string == "xMilk" && lastQuery == nil, "Once the line doesn't start with “/”, the card closes")
input.isSlashMenuOpen = false
let reportsBeforeArrival = slashReports
coordinator.apply(RichTextCodec.decode(nil, plainText: "/usr/bin", kind: .task), to: input, kind: .task, isCompleted: false)
input.setSelectedRange(NSRange(location: 8, length: 0))
check(slashReports == reportsBeforeArrival, "The caret arriving in a line that starts with “/” opens no card until it changes, as the design's")
coordinator.parent = BlockTextView(blockID: UUID(), kind: .code, isCompleted: false, attributedText: input.attributedString(),
                                   isFocused: false, focusToken: 0, callbacks: coordinator.parent.callbacks)
lastQuery = "open"
coordinator.updateSlashQuery(in: input, textChanged: true)
check(lastQuery == nil, "Code blocks keep slash characters literal")
coordinator.parent = editor

// Paste, as the design's single-line inputs take it: several lines with
// nothing selected become lines of their own, Openlist content goes in
// after the line, and any other paste puts a space for each line break it
// brings. A code line keeps them.
let styledLines = NSMutableAttributedString(string: "One\r\nTwo\nThree\u{2028}Four", attributes: RichTextCodec.baseAttributes(for: .task))
RichTextCodec.toggleTrait(.boldFontMask, in: styledLines, range: NSRange(location: 5, length: 3), kind: .task)
let joinedLines = BlockNSTextView.joiningLines(styledLines)
func isBold(_ text: NSAttributedString, at index: Int) -> Bool {
    (text.attribute(.font, at: index, effectiveRange: nil) as? NSFont).map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true
}
check(joinedLines.string == "One Two Three Four" && isBold(joinedLines, at: 4) && !isBold(joinedLines, at: 0),
    "Pasted line breaks become spaces, “\\r\\n” one, the styling kept")
let pasteBoard = NSPasteboard(name: NSPasteboard.Name("openlist.editor-checks.\(UUID().uuidString)"))
defer { pasteBoard.releaseGlobally() }
let fragmentType = NSPasteboard.PasteboardType("solimanali.openlist.document-fragment")
let fragmentParent = FragmentBlock(id: UUID(), parentID: nil, kind: "task", text: "Parent")
var fragmentChild = FragmentBlock(id: UUID(), parentID: fragmentParent.id, kind: "task", text: "Child")
fragmentChild.note = "note"
let fragmentCode = FragmentBlock(id: UUID(), parentID: fragmentParent.id, kind: "code", text: "let a = 1\n  let b = 2")
let fragmentData = try DocumentFragment(roots: [fragmentParent.id], blocks: [fragmentParent, fragmentChild, fragmentCode],
                                        labels: []).encoded()
var pastedLines: [String] = []
var pastedFragments = 0
var pastedContent: [[MarkdownInputRules.ParsedLine]] = []
var pastedPrefixes: [BlockKind] = []
let pastingCallbacks = coordinator.parent.callbacks
func paste(_ text: String, into line: String, selecting selection: NSRange, kind: BlockKind = .task,
           fragment: Data? = nil, matchingStyle: Bool = false, rich: NSAttributedString? = nil, convertsPrefixes: Bool = true) {
    var callbacks = pastingCallbacks
    callbacks.onPasteMultiline = { pastedLines.append($0); return true }
    callbacks.onPasteFragment = { pastedFragments += 1; return true }
    callbacks.onPasteLines = { pastedContent.append($0); return true }
    callbacks.onMarkdownPrefix = { pastedPrefixes.append($0) }
    coordinator.parent = BlockTextView(blockID: UUID(), kind: kind, isCompleted: false, attributedText: NSAttributedString(),
                                       isFocused: false, focusToken: 0, convertsPrefixes: convertsPrefixes, callbacks: callbacks)
    coordinator.apply(RichTextCodec.decode(nil, plainText: line, kind: kind), to: input, kind: kind, isCompleted: false)
    input.setSelectedRange(selection)
    pasteBoard.clearContents()
    pasteBoard.setString(text, forType: .string)
    if let fragment { pasteBoard.setData(fragment, forType: fragmentType) }
    if let rich { pasteBoard.setData(rich.rtf(from: NSRange(location: 0, length: rich.length), documentAttributes: [:]), forType: .rtf) }
    input.paste(from: pasteBoard, structured: !matchingStyle) { _ = input.readSelection(from: pasteBoard) }
}
paste("Eggs\nBread", into: "Buy ", selecting: NSRange(location: 4, length: 0))
check(pastedLines == ["Eggs\nBread"] && input.string == "Buy ", "Several lines pasted with nothing selected go to the outline, as lines")
paste("Eggs\nBread", into: "Buy Milk", selecting: NSRange(location: 4, length: 4))
check(pastedLines.count == 1 && input.string == "Buy Eggs Bread" && input.selectedRange() == NSRange(location: 14, length: 0),
    "Several lines pasted over a selection go in its place, a space for each break")
paste("Milk\n", into: "Buy ", selecting: NSRange(location: 4, length: 0))
check(pastedLines.count == 1 && input.string == "Buy Milk ", "One line with a break at its end pastes into the line, the break a space")
let fragmentMarkdown = "- [ ] Parent\n  - [ ] Child\n    > note"
paste(fragmentMarkdown, into: "Groceries", selecting: NSRange(location: 9, length: 0), fragment: fragmentData)
check(pastedFragments == 1 && input.string == "Groceries", "Openlist content pasted in a line with text goes in after it, whole")
paste(fragmentMarkdown, into: "", selecting: NSRange(location: 0, length: 0), fragment: fragmentData)
check(pastedFragments == 2 && input.string.isEmpty, "So does content pasted in an empty line")
paste(fragmentMarkdown, into: "Groceries", selecting: NSRange(location: 0, length: 9), fragment: fragmentData)
check(pastedFragments == 2 && input.string == "Parent Child let a = 1 let b = 2" && input.selectedRange() == NSRange(location: 32, length: 0),
    "Openlist content pasted over a selection goes in as the text of its lines, a space between them, with no Markdown")
paste(fragmentMarkdown, into: "Groceries", selecting: NSRange(location: 0, length: 9), fragment: fragmentData, matchingStyle: true)
check(pastedFragments == 2 && input.string == "Parent Child let a = 1 let b = 2", "So does Paste and Match Style over a selection")
paste(fragmentMarkdown, into: "Groceries", selecting: NSRange(location: 9, length: 0), fragment: fragmentData, matchingStyle: true)
check(pastedFragments == 2 && pastedLines.count == 1 && pastedContent.count == 1
        && pastedContent[0].map { "\($0.depth) \($0.kind.rawValue) \($0.text)" } == ["0 task Parent", "1 task Child", "1 code let a = 1\n  let b = 2"]
        && pastedContent[0][1].note == "note",
    "Paste and Match Style reads Openlist content as its lines, from the content rather than its Markdown")
paste("\nlet b = 2", into: "let a = 1", selecting: NSRange(location: 9, length: 0), kind: .code)
check(pastedLines.count == 1 && input.string == "let a = 1\nlet b = 2", "A code line keeps a paste's breaks")
let richLines = NSAttributedString(string: "Bold\nline", attributes: [.font: NSFont.boldSystemFont(ofSize: 13)])
paste(richLines.string, into: "Plain", selecting: NSRange(location: 0, length: 5), rich: richLines)
check(input.string == "Bold line" && isBold(input.attributedString(), at: 0), "Styled text pasted in a line keeps its style, its breaks spaces")
// A paste at the start of a line that leaves it starting with one of the
// design's prefixes converts it, as the design's change does. One further
// along, or in a code line, stays as pasted.
check(pastedPrefixes.isEmpty, "Pastes that leave no prefix at the start convert nothing")
paste("# Packing", into: "", selecting: NSRange(location: 0, length: 0))
check(pastedPrefixes == [.heading1] && input.string == "Packing", "A heading's prefix pasted into an empty line makes it a heading")
paste("- [ ] Buy yen\n", into: "", selecting: NSRange(location: 0, length: 0))
check(pastedPrefixes.last == .bullet && input.string == "[ ] Buy yen ",
    "“- [ ] Buy yen” pasted as one line makes a list item, as only the design's “-” matches at its start")
paste("## ", into: "Packing", selecting: NSRange(location: 0, length: 0))
check(pastedPrefixes.last == .heading2 && input.string == "Packing", "A prefix pasted at the start of a line with text converts it")
paste("> Quoted", into: "Old", selecting: NSRange(location: 0, length: 3))
check(pastedPrefixes.last == .quote && input.string == "Quoted", "So does one pasted over a selection from the start")
paste("# Packing", into: "Buy ", selecting: NSRange(location: 4, length: 0))
check(pastedPrefixes.count == 4 && input.string == "Buy # Packing", "A prefix pasted further along the line stays as pasted")
paste("# x", into: "", selecting: NSRange(location: 0, length: 0), kind: .code)
check(pastedPrefixes.count == 4 && input.string == "# x", "A code line keeps a pasted prefix")
paste("# Packing", into: "", selecting: NSRange(location: 0, length: 0), convertsPrefixes: false)
check(pastedPrefixes.count == 4 && input.string == "# Packing", "Showing only tasks, a pasted prefix stays as pasted")
// Openlist content goes in as lines of their own under Paste and Match
// Style even as one line, so a copied task stays a task rather than a list
// item holding "[ ]".
let taskContent = DocumentFragment(roots: [fragmentParent.id], blocks: [fragmentParent], labels: [])
let taskMarkdown = FragmentMarkdown.render(taskContent)
let linesBeforeTask = pastedLines.count
paste(taskMarkdown, into: "", selecting: NSRange(location: 0, length: 0), fragment: try taskContent.encoded(), matchingStyle: true)
check(pastedLines.count == linesBeforeTask && pastedContent.count == 2 && pastedContent[1].map(\.kind) == [.task]
        && pastedContent[1][0].text == "Parent" && pastedPrefixes.count == 4 && input.string.isEmpty,
    "A copied task pasted with Paste and Match Style into an empty line goes in as its line, a task")
paste(taskMarkdown, into: "Groceries", selecting: NSRange(location: 9, length: 0), fragment: try taskContent.encoded(), matchingStyle: true)
check(pastedLines.count == linesBeforeTask && pastedContent.count == 3 && input.string == "Groceries",
    "So does one pasted in a line with text, after it")
paste("# x", into: "", selecting: NSRange(location: 0, length: 0), kind: .code, fragment: try taskContent.encoded(), matchingStyle: true)
check(pastedLines.count == linesBeforeTask && pastedContent.count == 3 && input.string == "# x", "A code line takes it as it is")
// Content of only images has no lines of text: its text goes in as other
// text does, rather than the paste going nowhere.
let imageContent = DocumentFragment(roots: [fragmentParent.id], blocks: [
    FragmentBlock(id: fragmentParent.id, parentID: nil, kind: "image", text: ""),
], labels: [])
paste(FragmentMarkdown.render(imageContent), into: "", selecting: NSRange(location: 0, length: 0),
      fragment: try imageContent.encoded(), matchingStyle: true)
check(pastedContent.count == 3 && pastedLines.count == linesBeforeTask && input.string == FragmentMarkdown.render(imageContent),
    "Content of only images pasted with Paste and Match Style goes in as its text")
// A text dropped into a line reads as a paste does: its breaks become spaces,
// and one at the start that leaves the line starting with a prefix converts
// it. Text dragged within the line itself stays as dropped.
final class TextDrop: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    let draggingSource: Any?
    let draggingLocation: NSPoint
    let draggingDestinationWindow: NSWindow?
    init(_ pasteboard: NSPasteboard, from source: Any?, at location: NSPoint, in window: NSWindow?) {
        (draggingPasteboard, draggingSource, draggingLocation, draggingDestinationWindow) = (pasteboard, source, location, window)
    }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .move, .generic] }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?, classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}
let dropLine = BlockNSTextView(frame: CGRect(x: 0, y: 0, width: 320, height: 40))
dropLine.coordinator = coordinator
dropLine.delegate = coordinator
sheetHost.contentView?.addSubview(dropLine)
func drop(_ text: String, into line: String, atEnd: Bool = false, fromItself: Bool = false) {
    var callbacks = pastingCallbacks
    callbacks.onMarkdownPrefix = { pastedPrefixes.append($0) }
    coordinator.parent = BlockTextView(blockID: UUID(), kind: .task, isCompleted: false, attributedText: NSAttributedString(),
                                       isFocused: false, focusToken: 0, callbacks: callbacks)
    coordinator.apply(RichTextCodec.decode(nil, plainText: line, kind: .task), to: dropLine, kind: .task, isCompleted: false)
    pasteBoard.clearContents()
    pasteBoard.setString(text, forType: .string)
    let point = dropLine.convert(NSPoint(x: atEnd ? 316 : 0, y: 8), to: nil)
    let info = TextDrop(pasteBoard, from: fromItself ? dropLine : nil, at: point, in: sheetHost)
    _ = dropLine.draggingEntered(info)
    _ = dropLine.draggingUpdated(info)
    check(dropLine.prepareForDragOperation(info) && dropLine.performDragOperation(info), "The line takes a text dropped on it")
    dropLine.concludeDragOperation(info)
}
drop("# Packing", into: "")
check(pastedPrefixes.last == .heading1 && pastedPrefixes.count == 5 && dropLine.string == "Packing",
    "A heading's prefix dropped into an empty line makes it a heading")
drop("- Eggs\nBread", into: "Milk")
check(pastedPrefixes.last == .bullet && pastedPrefixes.count == 6 && dropLine.string == "Eggs BreadMilk",
    "One dropped at the start of a line with text converts it, its breaks spaces")
drop("# Packing", into: "Buy ", atEnd: true)
check(pastedPrefixes.count == 6 && dropLine.string == "Buy # Packing", "A prefix dropped further along stays as dropped")
drop("# Packing", into: "", fromItself: true)
check(pastedPrefixes.count == 6 && dropLine.string == "# Packing", "Text dragged within the line stays as dropped")
dropLine.removeFromSuperview()
coordinator.parent = editor

let selectedText = RichTextCodec.decode(nil, plainText: "Before DELETE After", kind: .task)
coordinator.apply(selectedText, to: input, kind: .task, isCompleted: false)
input.setSelectedRange(NSRange(location: 7, length: 7))
var returnedText = ""
var returnedCaret = -1
coordinator.parent.callbacks.onReturn = { caret, content in returnedCaret = caret; returnedText = content.string; return true }
// The list document's Return finishes the whole line, a selection and all.
check(coordinator.textView(input, doCommandBy: #selector(NSResponder.insertNewline(_:))), "Return is routed to the outline")
check(returnedText == "Before DELETE After" && returnedCaret == 7 && input.string == "Before DELETE After",
    "Return that finishes the line leaves its selected text in it")
var tabCaret = -1
coordinator.parent.callbacks.onTab = { _, caret in tabCaret = caret; return true }
check(coordinator.textView(input, doCommandBy: #selector(NSResponder.insertTab(_:))) && tabCaret == 7, "Indentation receives the original mid-text caret")
// With the / menu showing, Tab and ⇧Tab still nest and lift the line, as
// the design's do; only the arrows move the menu's highlight.
var slashCommands: [SlashMenuCommand] = []
var backtabs = 0
input.slashMenuCommand = { slashCommands.append($0) }
coordinator.parent.callbacks.onTab = { isBacktab, caret in tabCaret = caret; if isBacktab { backtabs += 1 }; return true }
input.isSlashMenuOpen = true
input.setSelectedRange(NSRange(location: 3, length: 0))
check(coordinator.textView(input, doCommandBy: #selector(NSResponder.insertTab(_:))) && tabCaret == 3
    && coordinator.textView(input, doCommandBy: #selector(NSResponder.insertBacktab(_:))) && backtabs == 1 && slashCommands.isEmpty,
    "Tab and ⇧Tab with the / menu showing reach the outline, not the menu")
check(coordinator.textView(input, doCommandBy: #selector(NSResponder.moveDown(_:)))
    && coordinator.textView(input, doCommandBy: #selector(NSResponder.moveUp(_:))) && slashCommands == [.next, .previous],
    "↓ and ↑ move the / menu's highlight")
input.isSlashMenuOpen = false
input.slashMenuCommand = nil
input.setSelectedRange(NSRange(location: 7, length: 7))
input.setSelectedRange(NSRange(location: 0, length: 2))
check(!coordinator.textView(input, doCommandBy: #selector(NSResponder.moveUp(_:))), "Up with selected text retains native selection behavior")
// ← and → off a line's ends stay in it, as the design's lines are single inputs.
var arrowsOut: [EditorArrow] = []
coordinator.parent.callbacks.onArrowOut = { direction, _ in arrowsOut.append(direction); return true }
input.setSelectedRange(NSRange(location: 0, length: 0))
let leftTaken = coordinator.textView(input, doCommandBy: #selector(NSResponder.moveLeft(_:)))
input.setSelectedRange(NSRange(location: input.string.utf16.count, length: 0))
let rightTaken = coordinator.textView(input, doCommandBy: #selector(NSResponder.moveRight(_:)))
check(!leftTaken && !rightTaken && arrowsOut.isEmpty, "← at a line's start and → at its end never leave the line")
coordinator.parent.callbacks.onArrowOut = { _, _ in false }
// ⇧↩ asks the outline first, with the / menu showing too, and types a break only when it declines.
var lineBreaksAsked = 0
coordinator.parent.callbacks.onLineBreak = { lineBreaksAsked += 1; return true }
input.isSlashMenuOpen = true
check(coordinator.textView(input, doCommandBy: #selector(NSResponder.insertLineBreak(_:))) && lineBreaksAsked == 1
    && !input.string.contains("\u{2028}"), "⇧↩ with the / menu showing is the outline's, and a claimed one types no break")
input.isSlashMenuOpen = false
coordinator.parent.callbacks.onLineBreak = { false }
input.setSelectedRange(NSRange(location: 6, length: 0))
check(coordinator.textView(input, doCommandBy: #selector(NSResponder.insertLineBreak(_:))) && input.string == "Before\u{2028} DELETE After",
    "⇧↩ the outline declines still types a soft break")
// macOS binds no key to ⇧↩, so it arrives as Return's insertNewline:.
func returnKey(_ flags: NSEvent.ModifierFlags, code: UInt16 = 36) -> NSEvent? {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                     characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: code)
}
check(BlockNSTextView.isShiftReturn(returnKey(.shift)) && BlockNSTextView.isShiftReturn(returnKey(.shift, code: 76)),
      "⇧↩ and ⇧Enter read as the line break Return's binding hides")
check(!BlockNSTextView.isShiftReturn(returnKey([])) && !BlockNSTextView.isShiftReturn(returnKey([.shift, .command]))
      && !BlockNSTextView.isShiftReturn(returnKey([.shift, .option])) && !BlockNSTextView.isShiftReturn(nil),
      "Return, ⇧⌘↩ and ⇧⌥↩ stay what they are")

coordinator.apply(RichTextCodec.decode(nil, plainText: "Line\u{2028}", kind: .task), to: input, kind: .task, isCompleted: false)
_ = input.height(fittingWidth: 180)
check(input.caretRectLocal(at: 5).minY > input.caretRectLocal(at: 0).minY, "A trailing soft break positions the caret on the empty line")
check(!input.isOnLastLine(2) && input.isOnLastLine(5) && !input.isOnFirstLine(5), "Arrows reach a trailing empty line before leaving the block")

// Use an unshown window: verify AppKit focus and clip coordinates without
// taking over the coordinating task's visible application.
_ = NSApplication.shared
let fixtureWindow = NSWindow(contentRect: CGRect(x: -10000, y: -10000, width: 320, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 320, height: 200))
let scrollDocument = NSView(frame: CGRect(x: 0, y: 0, width: 320, height: 800))
fixtureWindow.contentView = scroll
scroll.documentView = scrollDocument
scrollDocument.addSubview(input)
input.frame = CGRect(x: 40, y: 300, width: 260, height: 100)
let originalViewport = input.editorViewport
scroll.contentView.scroll(to: CGPoint(x: 0, y: 200))
check(input.editorViewport != originalViewport && input.editorViewport.height == scroll.contentView.bounds.height, "Native viewport follows scrolling in text-view coordinates")
coordinator.parent = BlockTextView(blockID: UUID(), kind: .task, isCompleted: false, attributedText: plain, isFocused: true, focusToken: 2, callbacks: BlockEditorCallbacks())
coordinator.apply(plain, to: input, kind: .task, isCompleted: false)
coordinator.syncFocus(view: input, shouldFocus: true, caret: 0, token: 1)
coordinator.syncFocus(view: input, shouldFocus: true, caret: 4, token: 2)
await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
    DispatchQueue.main.async { continuation.resume() }
}
check(input.selectedRange().location == 4, "A newer programmatic focus request supersedes an older deferred request")
input.insertText("X", replacementRange: input.selectedRange())
coordinator.syncFocus(view: input, shouldFocus: true, caret: 4, token: 2)
await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
    DispatchQueue.main.async { continuation.resume() }
}
check(input.selectedRange().location == 5, "Typing in the middle of a focused block does not reapply its pending caret")

// SwiftUI can redraw a line from inside the model's write of a keystroke,
// with the text the model held before it. That must neither take the
// keystroke back nor move the caret.
let focusedCallbacks = coordinator.parent.callbacks
let typed = RichTextCodec.decode(nil, plainText: "Ask", kind: .task)
coordinator.apply(typed, to: input, kind: .task, isCompleted: false)
input.setSelectedRange(NSRange(location: 3, length: 0))
var redrawnMidWrite = false
coordinator.parent.callbacks.onChange = { _ in
    coordinator.parent = BlockTextView(blockID: UUID(), kind: .task, isCompleted: false, attributedText: typed,
                                       isFocused: true, focusToken: 2, callbacks: focusedCallbacks)
    coordinator.updateContent(of: input)
    redrawnMidWrite = true
}
input.insertText("k", replacementRange: input.selectedRange())
check(redrawnMidWrite && input.string == "Askk" && input.selectedRange().location == 4,
    "A redraw from inside the text view's own write keeps the keystroke and the caret")
coordinator.parent = BlockTextView(blockID: UUID(), kind: .task, isCompleted: false,
                                   attributedText: RichTextCodec.decode(nil, plainText: "Ask about", kind: .task),
                                   isFocused: true, focusToken: 2, callbacks: focusedCallbacks)
coordinator.updateContent(of: input)
check(input.string == "Ask about", "Once the write is over, a change from outside still reaches the text view")

// A focus move tells the outline once it's carried out, including for a
// line SwiftUI puts in its window only after the update that sent the caret.
var appliedFocusTokens: [Int] = []
var landingCallbacks = focusedCallbacks
landingCallbacks.onFocusApplied = { appliedFocusTokens.append($0) }
coordinator.parent = BlockTextView(blockID: UUID(), kind: .task, isCompleted: false, attributedText: plain,
                                   isFocused: true, focusToken: 3, callbacks: landingCallbacks)
coordinator.apply(plain, to: input, kind: .task, isCompleted: false)
fixtureWindow.makeFirstResponder(nil)
input.removeFromSuperview()
coordinator.syncFocus(view: input, shouldFocus: true, caret: 2, token: 3)
await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
    DispatchQueue.main.async { continuation.resume() }
}
check(appliedFocusTokens.isEmpty && fixtureWindow.firstResponder !== input, "A line not in a window yet can't take the caret")
scrollDocument.addSubview(input)
await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
    DispatchQueue.main.async { continuation.resume() }
}
check(appliedFocusTokens == [3] && fixtureWindow.firstResponder === input && input.selectedRange().location == 2,
    "Put in its window later, the line takes the caret it was sent, and says so")
coordinator.parent = BlockTextView(blockID: UUID(), kind: .task, isCompleted: false, attributedText: plain,
                                   isFocused: true, focusToken: 2, callbacks: focusedCallbacks)

// Escape must hand the keyboard back to the window, otherwise the next
// single-key shortcut is typed into the row.
var windowHeldKeyboardOnEscape = false
coordinator.parent.callbacks.onEscape = { windowHeldKeyboardOnEscape = fixtureWindow.firstResponder === fixtureWindow }
fixtureWindow.makeFirstResponder(input)
check(fixtureWindow.firstResponder === input, "The fixture editor holds the keyboard before Escape")
check(coordinator.textView(input, doCommandBy: #selector(NSResponder.cancelOperation(_:))), "Escape is consumed by the editor")
check(windowHeldKeyboardOnEscape && fixtureWindow.firstResponder !== input, "Escape resigns the text view before the outline hears about it")
input.isSlashMenuOpen = true
fixtureWindow.makeFirstResponder(input)
windowHeldKeyboardOnEscape = false
check(coordinator.textView(input, doCommandBy: #selector(NSResponder.cancelOperation(_:))) && fixtureWindow.firstResponder === input && !windowHeldKeyboardOnEscape,
    "Escape with the slash menu open only closes the menu")
input.isSlashMenuOpen = false
coordinator.parent.callbacks.onEscape = {}

// The title's visible cap-height center must agree with its row center. A
// paragraph line-height multiplier previously shifted that baseline downward.
for kind: BlockKind in [.task, .paragraph, .heading1, .heading2, .heading3, .code] {
    input.textContainerInset = NSSize(width: 0, height: NXEditor.lineBoxInset(for: kind))
    coordinator.apply(RichTextCodec.decode(nil, plainText: "Task", kind: kind), to: input, kind: kind, isCompleted: false)
    let singleHeight = input.height(fittingWidth: 180)
    let font = NXEditor.nsFont(for: kind)
    let baseline = input.layoutManager!.location(forGlyphAt: 0).y + input.textContainerOrigin.y
    let opticalCenter = baseline - font.capHeight / 2
    check(abs(opticalCenter - singleHeight / 2) < 1.5, "\(kind) text is optically centered in its measured editor height")
    coordinator.apply(RichTextCodec.decode(nil, plainText: "", kind: kind), to: input, kind: kind, isCompleted: false)
    check(input.height(fittingWidth: 180) == singleHeight, "\(kind) empty and populated single-line editors have equal height")
}
coordinator.apply(RichTextCodec.decode(nil, plainText: "Line\u{2028}", kind: .task), to: input, kind: .task, isCompleted: false)
let trailingLineHeight = input.height(fittingWidth: 180)
check(input.caretRectLocal(at: 5).maxY <= trailingLineHeight, "Balanced insets still contain the caret after a trailing soft break")

// One editor typography, the Next list document's. A task title in the
// document's line box measures and sits like a Next row's title, which
// SwiftUI sets the way `NXStrikeText` does.
check(NXEditor.nsFont(for: .heading1) == NSFont.systemFont(ofSize: 20, weight: .bold)
    && NXEditor.nsFont(for: .heading2) == NSFont.systemFont(ofSize: 15.5, weight: .semibold)
    && NXEditor.nsFont(for: .heading3) == NSFont.systemFont(ofSize: 13.8, weight: .semibold)
    && NXEditor.nsFont(for: .task) == NSFont.systemFont(ofSize: 13.8)
    && NXEditor.nsFont(for: .bullet) == NSFont.systemFont(ofSize: 13.8)
    && NXEditor.nsFont(for: .paragraph) == NSFont.systemFont(ofSize: 13.5)
    && NXEditor.nsFont(for: .quote) == NSFont.systemFont(ofSize: 13.5)
    && NXEditor.nsFont(for: .code) == NSFont.monospacedSystemFont(ofSize: 14, weight: .regular),
    "Each kind uses the design's document font")
check(NXEditor.lineHeight(for: .task) == 13.8 * 1.45 && NXEditor.lineHeight(for: .paragraph) == 13.5 * 1.55
    && NXEditor.lineHeight(for: .heading1) == 20 * 1.3 && NXEditor.lineHeight(for: .heading2) == 15.5 * 1.35,
    "Each kind has the design's line height")
check(RichTextCodec.baseAttributes(for: .heading1)[.kern] as? CGFloat == -0.2 && RichTextCodec.baseAttributes(for: .task)[.kern] == nil,
    "Heading 1 keeps the design's −0.01em letter-spacing")
let spacedHeading = NSMutableAttributedString(attributedString: RichTextCodec.decode(nil, plainText: "Title", kind: .heading1))
RichTextCodec.toggleTrait(.italicFontMask, in: spacedHeading, range: NSRange(location: 0, length: 5), kind: .heading1)
let spacedArchive = RichTextCodec.encode(spacedHeading, kind: .heading1)!
let storedHeading = try! NSAttributedString(data: spacedArchive, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
check(storedHeading.attribute(.kern, at: 0, effectiveRange: nil) == nil, "Letter-spacing is presentation and never stored")
func nextTitleMetrics(_ text: String) -> (height: CGFloat, baseline: CGFloat) {
    let size = NXEditor.bodyPointSize
    let font = NSFont.systemFont(ofSize: size)
    let leading = max(0, size * 1.45 - (font.ascender - font.descender + font.leading))
    let host = NSHostingView(rootView: Text(text).font(.system(size: size)).lineSpacing(leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, leading / 2)
        .frame(width: 180, alignment: .leading))
    host.frame = CGRect(origin: .zero, size: host.fittingSize)
    host.layoutSubtreeIfNeeded()
    return (host.frame.height, host.firstBaselineOffsetFromTop)
}
input.textContainerInset = NSSize(width: 0, height: NXEditor.lineBoxInset(for: .task))
for (title, next) in [("Task", "Task"), ("Task one\u{2028}Task two", "Task one\nTask two")] {
    coordinator.apply(RichTextCodec.decode(nil, plainText: title, kind: .task), to: input, kind: .task, isCompleted: false)
    input.invalidateIntrinsicContentSize()
    let height = input.height(fittingWidth: 180)
    let baseline = input.layoutManager!.location(forGlyphAt: 0).y + input.textContainerOrigin.y
    let reference = nextTitleMetrics(next)
    check(reference.height > 0 && abs(height - reference.height) <= 0.5,
        "A \(title.contains("\u{2028}") ? "two-line" : "one-line") task in its line box is as tall as a Next row's title (\(height) vs \(reference.height))")
    check(abs(baseline - reference.baseline) <= 0.5,
        "A task in its line box shares a Next row title's first baseline (\(baseline) vs \(reference.baseline))")
}
for kind: BlockKind in [.task, .bullet, .paragraph, .heading1, .heading2, .heading3] {
    input.textContainerInset = NSSize(width: 0, height: NXEditor.lineBoxInset(for: kind))
    coordinator.apply(RichTextCodec.decode(nil, plainText: "Line", kind: kind), to: input, kind: kind, isCompleted: false)
    input.invalidateIntrinsicContentSize()
    check(abs(input.height(fittingWidth: 180) - NXEditor.lineHeight(for: kind)) < 0.05,
        "\(kind) fills the design's line box of \(NXEditor.lineHeight(for: kind))pt")
    coordinator.apply(RichTextCodec.decode(nil, plainText: "Line\u{2028}Line", kind: kind), to: input, kind: kind, isCompleted: false)
    input.invalidateIntrinsicContentSize()
    check(abs(input.height(fittingWidth: 180) - 2 * NXEditor.lineHeight(for: kind)) < 0.6,
        "\(kind) wraps onto the design's line pitch")
}
let taskAttributes = RichTextCodec.baseAttributes(for: .task)
check(taskAttributes[.foregroundColor] as? NSColor === NXEditor.ink
    && RichTextCodec.baseAttributes(for: .task)[.foregroundColor] as? NSColor === taskAttributes[.foregroundColor] as? NSColor
    && RichTextCodec.baseAttributes(for: .quote)[.foregroundColor] as? NSColor === NXEditor.secondaryInk
    && RichTextCodec.baseAttributes(for: .paragraph)[.foregroundColor] as? NSColor === NXEditor.secondaryInk
    && RichTextCodec.baseAttributes(for: .task, isCompleted: true)[.strikethroughColor] as? NSColor === NXEditor.strikeInk,
    "Editor colours are shared ink tokens, so content signatures stay equal")
let linkedLine = NSMutableAttributedString(attributedString: RichTextCodec.decode(nil, plainText: "Site", kind: .paragraph))
RichTextCodec.setLink(URL(string: "https://example.com")!, in: linkedLine, range: NSRange(location: 0, length: 4))
let linkedLineEcho = RichTextCodec.decode(RichTextCodec.encode(linkedLine, kind: .paragraph), plainText: "Site", kind: .paragraph)
check(linkedLine.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor === NXEditor.ink
    && linkedLineEcho.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor === NXEditor.ink,
    "A link run keeps the shared ink in storage, however it was made")
var accentedEditor = editor
accentedEditor.accentColor = NXEditor.accentBlue
let accentedView = BlockNSTextView(frame: .zero)
accentedEditor.applyAccent(to: accentedView)
check(accentedView.linkTextAttributes?[.foregroundColor] as? NSColor === NXEditor.accentBlue
    && accentedView.insertionPointColor === NXEditor.accentBlue
    && accentedView.linkTextAttributes?[.underlineStyle] as? Int == NSUnderlineStyle.single.rawValue,
    "Links and the caret take the chosen accent")
accentedEditor.accentColor = NXEditor.accentGreen
accentedEditor.applyAccent(to: accentedView)
check(accentedView.linkTextAttributes?[.foregroundColor] as? NSColor === NXEditor.accentGreen
    && accentedView.insertionPointColor === NXEditor.accentGreen,
    "Choosing another accent redraws links in it")
let writtenTitle = RichTextCodec.restylingCompletion(of: RichTextCodec.decode(nil, plainText: "Written", kind: .task), kind: .task,
                                                     struck: true, dimsCompleted: false)
check(writtenTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor === NXEditor.ink
    && writtenTitle.attribute(.strikethroughColor, at: 0, effectiveRange: nil) as? NSColor === NXEditor.strikeInk
    && writtenTitle.attribute(.strikethroughStyle, at: 0, effectiveRange: nil) != nil,
    "A done line that keeps its ink is struck in the strike ink")
check(BlockTextView.ContentSignature(attributedText: writtenTitle, kind: .task, isCompleted: true, dimsStruck: false).overridesCompletion
    && !BlockTextView.ContentSignature(attributedText: writtenTitle, kind: .task, isCompleted: false, dimsStruck: false).overridesCompletion,
    "Keeping the ink only matters for a done line")
let styledHeading = NSMutableAttributedString(attributedString: RichTextCodec.decode(nil, plainText: "Title", kind: .heading1))
RichTextCodec.toggleTrait(.italicFontMask, in: styledHeading, range: NSRange(location: 0, length: 5), kind: .heading1)
let headingEcho = RichTextCodec.decode(RichTextCodec.encode(styledHeading, kind: .heading1), plainText: "Title", kind: .heading1)
check((headingEcho.attribute(.font, at: 0, effectiveRange: nil) as? NSFont).map { NSFontManager.shared.traits(of: $0).contains(.italicFontMask) } == true,
    "Italic survives in a heading")
func fontTraits(_ content: NSAttributedString, at index: Int) -> NSFontTraitMask {
    NSFontManager.shared.traits(of: content.attribute(.font, at: index, effectiveRange: nil) as! NSFont)
}
let boldParagraph = NSMutableAttributedString(attributedString: RichTextCodec.decode(nil, plainText: "Title", kind: .paragraph))
RichTextCodec.toggleTrait(.boldFontMask, in: boldParagraph, range: NSRange(location: 0, length: 5), kind: .paragraph)
check(fontTraits(RichTextCodec.decode(RichTextCodec.encode(boldParagraph, kind: .paragraph), plainText: "Title", kind: .paragraph), at: 0).contains(.boldFontMask),
    "Bold the user applies in text survives a round trip")
// Heading 1 used to be system bold at 21pt, so runs styled in an older
// heading were archived bold with it. That weight was the heading's.
let legacyBold = NSFont.systemFont(ofSize: 21, weight: .bold)
let legacyHeading = NSMutableAttributedString(string: "Old title", attributes: [.font: legacyBold])
legacyHeading.addAttribute(.font, value: NSFontManager.shared.convert(legacyBold, toHaveTrait: .italicFontMask), range: NSRange(location: 4, length: 5))
let legacyArchive = legacyHeading.rtf(from: NSRange(location: 0, length: legacyHeading.length),
    documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
let legacyDecoded = RichTextCodec.decode(legacyArchive, plainText: "Old title", kind: .heading1)
check(legacyDecoded.attribute(.font, at: 0, effectiveRange: nil) as? NSFont == NXEditor.nsFont(for: .heading1),
    "An older heading's own bold reads as the heading")
check(fontTraits(legacyDecoded, at: 4).contains(.italicFontMask), "Italic in an older heading keeps its italic")
check(RichTextCodec.decode(RichTextCodec.encode(legacyDecoded, kind: .heading1), plainText: "Old title", kind: .heading1).isEqual(to: legacyDecoded),
    "The next save stores an older heading's runs corrected")

// The outline engine behind the list document, driven without a view.
let outlineList = store.createList(title: "Outline engine")
let outlineDocument = DocumentContext(listID: outlineList.id)
let parentTask = store.appendBlock(kind: .task, text: "Parent", to: outlineDocument)
let firstSubtask = store.insertChild(kind: .task, text: "First subtask", of: parentTask, at: .last)
let secondSubtask = store.insertChild(kind: .task, text: "Second subtask", of: parentTask, at: .last)
store.save()
let outlineEnv = AppEnvironment(store: store)
let listEditor = OutlineEditor(env: outlineEnv, document: outlineDocument)
func outlineRow(_ block: Block, in editor: OutlineEditor) -> BlockRow {
    editor.visibleRows(in: store.blocks(inList: outlineList.id)).first { $0.id == block.id }!
}
func listRows() -> [BlockRow] { listEditor.visibleRows(in: store.blocks(inList: outlineList.id)) }
check(listRows().map(\.id) == [parentTask.id, firstSubtask.id, secondSubtask.id] && listRows().map(\.depth) == [0, 1, 1],
    "A list document projects the whole list, from depth 0")

// The list is a floor: its top-level lines never outdent out of it.
check(listEditor.actions(for: outlineRow(parentTask, in: listEditor)).editorCallbacks.onTab(true, 0) && parentTask.parentID == nil,
    "Shift-Tab on a top-level line is consumed and keeps it at the top level")
check(listEditor.actions(for: outlineRow(secondSubtask, in: listEditor)).onTab(false, 0) && secondSubtask.parentID == firstSubtask.id,
    "Tab nests a subtask under the one above it")
check(listEditor.actions(for: outlineRow(secondSubtask, in: listEditor)).onTab(true, 0) && secondSubtask.parentID == parentTask.id,
    "Shift-Tab outdents a nested subtask one level")
var focusedIDs: [UUID] = []
var escapedIDs: [UUID] = []
listEditor.hooks.didFocus = { focusedIDs.append($0) }
listEditor.hooks.didEscape = { escapedIDs.append($0) }
listEditor.actions(for: outlineRow(parentTask, in: listEditor)).onFocus()
check(listEditor.focus.blockID == parentTask.id && focusedIDs.last == parentTask.id && outlineEnv.activeDocument == outlineDocument,
    "Focusing a row adopts the caret, claims menu commands and tells the host")
outlineEnv.pendingCommand = .outdent
listEditor.receiveCommand()
check(parentTask.parentID == nil && outlineEnv.pendingCommand == nil, "The Outdent command keeps a top-level line in the list")
listEditor.actions(for: outlineRow(firstSubtask, in: listEditor)).onFocus()

// Escape lets go of the caret and tells the host which block it left.
check(outlineEnv.navigator.selection == [firstSubtask.id], "Editing a row makes it the row selection")
listEditor.actions(for: outlineRow(firstSubtask, in: listEditor)).onEscape()
check(escapedIDs == [firstSubtask.id] && listEditor.focus.blockID == nil && outlineEnv.navigator.selection.isEmpty,
    "Escape releases the caret and selection, then reports the block to the host")

// With the caret gone, the host's keys can put it back.
check(listEditor.escapedBlockID == firstSubtask.id, "The outline remembers the block Escape left")
outlineEnv.activeDocument = nil
let tokenBeforeResume = listEditor.focus.token
check(listEditor.resumeEditing() && listEditor.focus.blockID == firstSubtask.id && listEditor.focus.caret == nil
    && listEditor.focus.token != tokenBeforeResume && outlineEnv.activeDocument == outlineDocument,
    "Resuming puts the caret back where the text view had it, and claims menu commands")
check(listEditor.escapedBlockID == nil && !listEditor.resumeEditing(), "Resuming lets go of the escaped block")
listEditor.actions(for: outlineRow(firstSubtask, in: listEditor)).onEscape()
listEditor.forgetEscape()
check(!listEditor.resumeEditing() && listEditor.focus.blockID == nil, "Once the host's keys move on, Escape's block is forgotten")
listEditor.actions(for: outlineRow(firstSubtask, in: listEditor)).onEscape()
listEditor.actions(for: outlineRow(secondSubtask, in: listEditor)).onFocus()
check(listEditor.escapedBlockID == nil, "Clicking into any row ends the wait to resume")

// Task commands are the host's; the outline runs only its own.
var claimed: [(EditorCommand, [UUID])] = []
listEditor.hooks.taskCommand = { command, ids in
    claimed.append((command, ids))
    return command == .toggleStar
}
outlineEnv.pendingCommand = .openDetails
listEditor.receiveCommand()
check(claimed.last?.0 == .openDetails && claimed.last?.1 == [secondSubtask.id] && outlineEnv.navigator.openTaskID == nil,
    "Details are the host's to open, never the navigator's behind its back")
listEditor.actions(for: outlineRow(firstSubtask, in: listEditor)).onFocus()
outlineEnv.pendingCommand = .toggleStar
listEditor.receiveCommand()
check(claimed.last?.0 == .toggleStar && claimed.last?.1 == [firstSubtask.id] && !firstSubtask.isStarred,
    "A host claims task commands for the command targets")
outlineEnv.pendingCommand = .setDueToday
listEditor.receiveCommand()
check(claimed.last?.0 == .setDueToday && firstSubtask.dueDate == nil, "A task command the host declines does nothing, with no second path through the store")
store.setDueDate(Calendar.current.startOfDay(for: .now), includesTime: false, for: firstSubtask)
// Lines a paste left selected refuse a line command in the tray, not a
// notice card, and reach no host.
var refusals: [String] = []
store.onRefusal = { refusals.append($0) }
let claimsBeforeRefusal = claimed.count
store.editorNotice = nil
outlineEnv.navigator.selection = [firstSubtask.id, secondSubtask.id]
outlineEnv.pendingCommand = .toggleStar
listEditor.receiveCommand()
check(refusals.count == 1 && store.editorNotice == nil && claimed.count == claimsBeforeRefusal && !firstSubtask.isStarred,
    "A task command on several selected lines is refused in the tray")
store.onRefusal = nil
outlineEnv.navigator.selection = [firstSubtask.id]
let menuElsewhere = store.createList(title: "Menu targets elsewhere")
outlineEnv.activeDocument = DocumentContext(listID: menuElsewhere.id)
outlineEnv.pendingCommand = .clearDueDate
listEditor.receiveCommand()
check(outlineEnv.pendingCommand == .clearDueDate && firstSubtask.dueDate != nil, "Only the active document runs menu commands")
outlineEnv.pendingCommand = nil

// The Task menu reads the tasks a command sent now would reach.
check(listEditor.commandTaskIDs == [firstSubtask.id], "The menu's targets are the task holding the caret")
let menuNote = store.insertChild(kind: .paragraph, text: "A text line", of: parentTask, at: .last)
let menuOtherTask = store.appendBlock(kind: .task, text: "Another list's task", to: DocumentContext(listID: menuElsewhere.id))
store.save()
listEditor.hooks.commandTargets = { [secondSubtask.id] }
listEditor.actions(for: outlineRow(menuNote, in: listEditor)).onFocus()
check(listEditor.commandTaskIDs.isEmpty, "A text line holding the caret leaves the menu no task, whatever the host targets")
listEditor.actions(for: outlineRow(menuNote, in: listEditor)).onEscape()
check(listEditor.commandTaskIDs == [secondSubtask.id], "With no caret, the menu reads the host's targets")
listEditor.hooks.commandTargets = { [menuOtherTask.id] }
check(listEditor.commandTaskIDs.isEmpty, "The host's targets count only in the document's list")
listEditor.hooks = OutlineHooks()
store.deleteBlock(menuNote)
store.save()

// Done tasks at the document's top level are the host's to list apart.
let doneAtTop = store.appendBlock(kind: .task, text: "Done at the top level", to: outlineDocument)
doneAtTop.isCompleted = true
store.save()
check(!listRows().contains { $0.id == doneAtTop.id }, "A done top-level task leaves the visible rows")
listEditor.completedTasksKeptVisible = [doneAtTop.id]
check(listRows().last?.id == doneAtTop.id, "The host can keep a done task on screen")
listEditor.documentDidChange()
check(listEditor.completedTasksKeptVisible.isEmpty && listEditor.focus.blockID == nil,
    "A document changing in place forgets the tasks its host kept visible")
store.deleteBlock(doneAtTop)
store.save()
let doneFirst = store.insertChild(kind: .task, text: "Done first", of: parentTask, at: .first)
doneFirst.isCompleted = true

// Nested rows outdent to the list's top level.
listEditor.actions(for: outlineRow(firstSubtask, in: listEditor)).onFocus()
outlineEnv.pendingCommand = .outdent
listEditor.receiveCommand()
check(firstSubtask.parentID == nil, "A list document outdents nested rows to its top level")

// Slash selection and arrows through void rows.
let noteBlock = store.appendBlock(kind: .paragraph, text: "/div", to: outlineDocument)
let afterNote = store.appendBlock(kind: .paragraph, text: "After", to: outlineDocument)
store.save()
listEditor.actions(for: outlineRow(noteBlock, in: listEditor)).onSlashQuery("div", NSRange(location: 0, length: 4), .zero)
check(listEditor.slash?.blockID == noteBlock.id, "Typing a slash query opens the menu on its row")
listEditor.handleSlashCommand(.confirm)
let dividerRows = listEditor.visibleRows(in: store.blocks(inList: outlineList.id))
let dividerIndex = dividerRows.firstIndex { $0.id == noteBlock.id }!
check(noteBlock.kind == .divider && listEditor.slash == nil && dividerRows[dividerIndex + 1].block.kind == .paragraph
    && listEditor.focus.blockID == dividerRows[dividerIndex + 1].id, "A divider from the slash menu is followed by a focused paragraph")
let beforeDivider = dividerRows[dividerIndex - 1]
// Drawn, then deleted behind the renderer's back: handlers must not reuse it.
_ = listEditor.rowsToDraw(in: store.blocks(inList: outlineList.id))
store.deleteBlock(dividerRows[dividerIndex + 1].block)
store.save()
check(listEditor.actions(for: beforeDivider).onArrowOut(.down, 0) && listEditor.focus.blockID == afterNote.id,
    "Arrows step over dividers to the next text row, past a drawn row that has gone")
let rowsBeforeReturn = listEditor.rowsToDraw(in: store.blocks(inList: outlineList.id))
check(rowsBeforeReturn.last?.id == afterNote.id, "The drawn rows end with the last text row")
check(listEditor.actions(for: outlineRow(afterNote, in: listEditor)).onReturn(5, store.attributedContent(of: afterNote))
    && listEditor.focus.blockID != afterNote.id && store.block(id: listEditor.focus.blockID)?.kind == .paragraph,
    "Return at the end of a row focuses a new row after it")
let returned = listEditor.focus.blockID!
listEditor.actions(for: outlineRow(store.block(id: returned)!, in: listEditor)).onChange(NSAttributedString(string: "Returned"))
check(listEditor.actions(for: outlineRow(afterNote, in: listEditor)).onArrowOut(.down, 0) && listEditor.focus.blockID == returned
    && store.block(id: returned) != nil, "An edit made here retires the drawn rows, so the next key sees the new row")

// Between renders, handlers read the drawn rows rather than the store.
let drawnBeforeAppend = listEditor.rowsToDraw(in: store.blocks(inList: outlineList.id))
let undrawn = store.appendBlock(kind: .paragraph, text: "Not drawn yet", to: outlineDocument)
store.save()
check(!listEditor.actions(for: drawnBeforeAppend.last!).onArrowOut(.down, 0), "Handlers between renders reuse the drawn rows")
_ = listEditor.rowsToDraw(in: store.blocks(inList: outlineList.id))
check(listEditor.actions(for: drawnBeforeAppend.last!).onArrowOut(.down, 0) && listEditor.focus.blockID == undrawn.id,
    "The next render's rows reach the handlers")
let shownRows = listEditor.rowsToDraw(in: store.blocks(inList: outlineList.id))
check(shownRows[shownRows.firstIndex { $0.id == parentTask.id }! + 1].id == doneFirst.id, "A completed subtask is drawn under its parent")
let doneTop = store.appendBlock(kind: .task, text: "Done at the top", to: outlineDocument)
doneTop.isCompleted = true
store.save()
let lastDrawn = listEditor.rowsToDraw(in: store.blocks(inList: outlineList.id)).last!
check(lastDrawn.id == undrawn.id && !listEditor.actions(for: lastDrawn).onArrowOut(.down, 0), "A done top-level task isn't drawn")
listEditor.completedTasksKeptVisible = [doneTop.id]
check(listEditor.actions(for: lastDrawn).onArrowOut(.down, 0) && listEditor.focus.blockID == doneTop.id,
    "Keeping a done task on screen retires the drawn rows")
listEditor.completedTasksKeptVisible = []

// A renderer keeps the rows it last drew until it draws again, so rows of a
// pasted subtree outlive the Undo that takes their blocks away. The next
// render, and every handler on such a row, must cope, and Redo's fresh
// models draw again.
let pasteList = store.createList(title: "Retained paste")
let pasteDocument = DocumentContext(listID: pasteList.id)
let pasteSource = store.appendBlock(kind: .task, text: "Pasted parent", to: pasteDocument)
let pasteSourceChild = store.insertChild(kind: .task, text: "Pasted child", of: pasteSource)
store.save()
let pastedFragment = try FragmentContent.capture([pasteSource.id], store: store)
let pasteEditor = OutlineEditor(env: outlineEnv, document: pasteDocument)
let pasteUndo = UndoManager()
pasteUndo.groupsByEvent = false
func pasteBlocks() -> [Block] { store.blocks(inList: pasteList.id) }
for _ in 0..<2 {
    pasteUndo.beginUndoGrouping()
    let pastedID = store.undoableEditorEdit(in: pasteList.id, name: "Paste content", undoManager: pasteUndo, includingNewLabels: true) {
        try! store.pasteFragment(pastedFragment, inList: pasteList.id, after: pasteSource.id)[0]
    }
    pasteUndo.endUndoGrouping()
    let drawn = pasteEditor.rowsToDraw(in: pasteBlocks())
    let retained = drawn.first { $0.id == pastedID }!
    check(retained.hasChildren && drawn.count == 4, "The pasted subtree is drawn after its source")
    pasteEditor.actions(for: retained).onFocus()
    check(pasteEditor.focus.blockID == pastedID, "The pasted parent takes the caret")
    pasteUndo.undo()
    check(store.block(id: pastedID) == nil, "Undo takes the pasted subtree away")
    check(retained.id == pastedID && Set([retained]).contains(retained), "Retained row identity and hashing require no deleted model reads")
    // The renderer's query can still hold the models Undo deleted.
    let redrawn = pasteEditor.rowsToDraw(in: drawn.map(\.block))
    check(redrawn.map(\.id) == [pasteSource.id, pasteSourceChild.id]
        && pasteEditor.visibleRows(in: pasteBlocks()).map(\.id) == redrawn.map(\.id),
        "The next render leaves the undone paste out, even from a query that still holds it")
    pasteEditor.visibleRowsDidChange(redrawn.map(\.id), from: drawn.map(\.id))
    pasteEditor.blocksDidChange(pasteBlocks().map(\.id))
    check(pasteEditor.focus.blockID == nil, "Undo taking the line with the caret lets the caret go")
    let late = pasteEditor.actions(for: retained)
    check(!late.onArrowOut(.up, 0) && !late.onArrowOut(.down, 0), "Arrows on a row Undo took away go nowhere")
    late.onFocus()
    check(pasteEditor.focus.blockID == nil && !outlineEnv.navigator.selection.contains(pastedID),
        "A row Undo took away never takes the caret")
    late.onChange(NSAttributedString(string: "Late edit"))
    check(store.block(id: pastedID) == nil && pasteSource.text == "Pasted parent", "A late edit on a row Undo took away writes nothing")
    pasteUndo.redo()
    let restored = pasteEditor.rowsToDraw(in: pasteBlocks())
    let fresh = restored.first { $0.id == pastedID }
    check(restored.count == 4 && fresh?.hasChildren == true && fresh?.block.modelContext != nil,
        "Redo's fresh models draw again with their subtree")
    check(pasteEditor.actions(for: fresh!).onArrowOut(.up, 0) && pasteEditor.focus.blockID == pasteSourceChild.id,
        "A row of Redo's model takes the keys again")
    pasteUndo.undo()
    pasteEditor.blocksDidChange(pasteBlocks().map(\.id))
}

// Markdown pasted or dropped as lines keeps to the document's nesting: a
// line goes under the one its indent names only when both are tasks or list
// items, two levels deep at most, counting where it lands, and otherwise
// beside it, in its order.
func pastedLines(_ markdown: String, after target: (DocumentContext) -> Block) -> [String] {
    let list = store.createList(title: "Pasted lines")
    let document = DocumentContext(listID: list.id)
    let anchor = target(document)
    store.save()
    let editor = OutlineEditor(env: outlineEnv, document: document)
    _ = editor.actions(for: editor.visibleRows(in: store.blocks(inList: list.id)).first { $0.id == anchor.id }!)
        .onPasteMultiline(markdown)
    return BlockTree.flatten(store.blocks(inList: list.id), respectCollapse: false).map { "\($0.depth) \($0.block.text)" }
}
func packing(_ document: DocumentContext) -> (pack: Block, socks: Block) {
    let pack = store.appendBlock(kind: .task, text: "Pack", to: document)
    let socks = store.insertChild(kind: .task, text: "Socks", of: pack, at: .last)
    _ = store.insertChild(kind: .task, text: "Shoes", of: pack, at: .last)
    return (pack, socks)
}
check(pastedLines("- a\n  # b\n  - c") { packing($0).socks } == ["0 Pack", "1 Socks", "1 a", "1 Shoes", "0 b", "0 c"],
    "A pasted heading never goes under a line, and a list item never under a heading")
check(pastedLines("- [ ] one\n  - [ ] two\n    - [ ] three\n      - [ ] four") { packing($0).socks }
    == ["0 Pack", "1 Socks", "1 one", "2 two", "2 three", "2 four", "1 Shoes"],
    "Pasted lines nest two levels deep at most, counting the line they're pasted after")
check(pastedLines("- a\n  - b\n- c") { store.appendBlock(kind: .task, text: "Start", to: $0) } == ["0 Start", "0 a", "1 b", "0 c"],
    "A pasted line back at the first line's indent goes beside it again")
check(pastedLines("Notes\n- [ ] Call") { store.insertChild(kind: .task, text: "", of: packing($0).pack, at: .last) }
    == ["0 Pack", "1 Socks", "1 Shoes", "0 Notes", "0 Call"],
    "Text pasted into an empty nested line takes it to the top, as typing does")

// The list document's rules, from the design.
let nextList = store.createList(title: "List document")
let nextDocument = DocumentContext(listID: nextList.id)
let nextEditor = OutlineEditor(env: outlineEnv, document: nextDocument)
var recorded: [(edit: OutlineEdit, name: String)] = []
nextEditor.hooks.nameEdit = { edit in
    switch edit {
    case .added: "Added"
    case .edited: "Edited"
    case .removedEmptyLine: "Removed an empty line"
    default: nil
    }
}
nextEditor.hooks.didRecordEdit = { recorded.append(($0, $1)) }
var addedLines: [UUID] = []
nextEditor.hooks.didAddLine = { addedLines.append($0) }
func nextRows() -> [BlockRow] { nextEditor.visibleRows(in: store.blocks(inList: nextList.id)) }
func nextActions(_ block: Block) -> BlockRowActions { nextEditor.actions(for: nextRows().first { $0.id == block.id }!) }
func nextDepth(_ block: Block) -> Int? { nextRows().first { $0.id == block.id }?.depth }
func nextIndex(_ block: Block) -> Int? { nextRows().firstIndex { $0.id == block.id } }
func content(_ block: Block) -> NSAttributedString { store.attributedContent(of: block) }
let before = store.appendBlock(kind: .heading1, text: "Before we go", to: nextDocument)
let renew = store.appendBlock(kind: .task, text: "Renew passports", to: nextDocument)
let book = store.appendBlock(kind: .task, text: "Book the ryokan", to: nextDocument)
let email = store.appendBlock(kind: .task, text: "Email Kasuga", to: nextDocument)
let pay = store.appendBlock(kind: .task, text: "Pay the deposit", to: nextDocument)
let confirm = store.appendBlock(kind: .task, text: "Confirm", to: nextDocument)
let prose = store.appendBlock(kind: .paragraph, text: "Notes", to: nextDocument)
let item = store.appendBlock(kind: .bullet, text: "JR pass", to: nextDocument)
store.save()

// Only tasks and list items nest, under a task or list item, two levels deep.
check(nextActions(renew).onTab(false, 0) && renew.parentID == nil, "A task right under a heading stays at the top")
check(nextActions(email).onTab(false, 0) && email.parentID == book.id && nextDepth(email) == 1, "A task indents under the task above")
check(nextActions(email).onTab(false, 0) && email.parentID == book.id, "A line goes at most one level deeper than the line above")
check(nextActions(pay).onTab(false, 0) && pay.parentID == book.id && nextIndex(pay) == nextIndex(email)! + 1,
    "The next task indents beside it, under the same task")
check(nextActions(pay).onTab(false, 0) && pay.parentID == email.id && nextDepth(pay) == 2, "A task reaches the second level")
_ = nextActions(confirm).onTab(false, 0)
_ = nextActions(confirm).onTab(false, 0)
check(confirm.parentID == email.id && nextDepth(confirm) == 2, "A task steps in one level at a time")
check(nextActions(confirm).onTab(false, 0) && confirm.parentID == email.id && nextDepth(confirm) == 2, "Two levels is as deep as a line goes")
check(nextActions(before).onTab(false, 0) && before.parentID == nil, "Headings never indent")
check(nextActions(prose).onTab(false, 0) && prose.parentID == nil, "Text never indents")
check(nextActions(item).onTab(false, 0) && item.parentID == nil, "A list item under text stays at the top")
check(nextActions(confirm).onTab(true, 0) && confirm.parentID == book.id && nextDepth(confirm) == 1, "Shift-Tab steps a line out")
_ = nextActions(confirm).onTab(false, 0)
// Tab keeps the caret in its line, so the indents join that line's edit.
check(nextEditor.lineStepName == "Edited", "The toolbar's Undo names the step the line being written commits as")
nextEditor.commitLine()
check(!recorded.isEmpty && recorded.allSatisfy { $0.name == "Edited" }, "Indenting the line being written is part of its edit")
check(nextEditor.lineStepName == nil, "With no line being written, Undo names the stack's own step")
recorded.removeAll()

// Return, as the design's onEditKey.
check(nextActions(before).onReturn(content(before).length, content(before)) && addedLines.count == 1, "Return at the end of a heading adds a line")
let afterHeading = store.block(id: addedLines[0])!
check(afterHeading.kind == .task && afterHeading.parentID == nil && nextIndex(afterHeading) == 1 && nextEditor.focus.blockID == afterHeading.id,
    "A heading is followed by a task, which takes the caret")
check(nextActions(afterHeading).onReturn(0, NSAttributedString()) && afterHeading.kind == .task && addedLines.count == 1,
    "Return on an empty top-level task does nothing")
// Undo finishes the line first, so the toolbar names only a step that registers.
check(nextEditor.isWritingLine && nextEditor.lineStepName == nil, "A new line left empty names no step of its own")
nextActions(afterHeading).onChange(NSAttributedString(string: "P"))
check(nextEditor.lineStepName == "Added", "A new line with text names the step that adds it")
nextActions(afterHeading).onChange(NSAttributedString())
check(nextEditor.lineStepName == nil, "A new line typed in and emptied again names no step: Undo takes back the one before")
nextEditor.commitLine()
check(store.block(id: afterHeading.id) == nil && recorded.isEmpty, "A new line left empty goes without an undo step")
check(nextActions(book).onReturn(content(book).length, content(book)), "Return at the end of a task with subtasks adds a line")
let firstChild = store.block(id: addedLines[1])!
check(firstChild.parentID == book.id && nextIndex(firstChild) == nextIndex(book)! + 1, "It becomes the task's first child")
check(nextActions(firstChild).onReturn(0, NSAttributedString()) && firstChild.parentID == nil && email.parentID == firstChild.id,
    "Return on an empty nested line steps it out, over the lines after it")
nextEditor.commitLine()
check(store.block(id: firstChild.id) == nil && email.parentID == book.id, "Taking the empty line out leaves those lines where they showed")
store.setCollapsed(true, for: book)
check(nextActions(book).onReturn(content(book).length, content(book)), "Return at the end of a collapsed task adds a line")
let afterCollapsed = store.block(id: addedLines[2])!
check(afterCollapsed.parentID == nil && nextIndex(afterCollapsed) == nextIndex(book)! + 1, "A collapsed task's new line follows it at its level")
nextEditor.commitLine()
store.setCollapsed(false, for: book)
check(nextActions(prose).onReturn(content(prose).length, content(prose)) && store.block(id: addedLines[3])?.kind == .paragraph,
    "Text is followed by text")
nextEditor.commitLine()
let emptyHeading = store.appendBlock(kind: .heading2, text: "", to: nextDocument)
store.save()
check(nextActions(emptyHeading).onReturn(0, NSAttributedString()) && emptyHeading.kind == .task, "Return on an empty heading makes it a task")
store.setPlainText(emptyHeading, "Walk the Philosopher's Path")
let whole = NSAttributedString(string: "Walk the Philosopher's Path")
check(nextActions(emptyHeading).onReturn(9, whole) && emptyHeading.text == "Walk the Philosopher's Path"
    && store.block(id: addedLines[4])?.text == "" && nextEditor.focus.blockID == addedLines[4] && nextEditor.focus.caret == 0,
    "Return mid-line finishes the whole line and opens an empty one, as the design's does")
nextEditor.commitLine()

// Backspace at the start of a line.
let headed = store.appendBlock(kind: .heading2, text: "On the ground", to: nextDocument)
let nestedItem = store.insertChild(kind: .bullet, text: "Nara", of: pay, at: .last)
store.save()
check(nextActions(headed).onBackspaceAtStart(content(headed)) && headed.kind == .paragraph, "Backspace turns a heading into text")
check(nextActions(nestedItem).onBackspaceAtStart(content(nestedItem)) && nestedItem.kind == .paragraph && nestedItem.parentID == nil,
    "A nested list item turns into text at the top level")
check(nextActions(confirm).onBackspaceAtStart(content(confirm)) && confirm.parentID == nil, "Backspace steps a nested task out")
let renewText = renew.text
check(nextActions(book).onBackspaceAtStart(content(book)) && store.block(id: book.id) != nil && renew.text == renewText,
    "Lines never merge")
nextEditor.commitLine()
recorded.removeAll()
let blank = store.appendBlock(kind: .task, text: "", to: nextDocument)
store.save()
nextActions(blank).onFocus()
let aboveBlank = nextRows()[nextIndex(blank)! - 1].id
check(nextActions(blank).onBackspaceAtStart(NSAttributedString()) && store.block(id: blank.id) == nil
    && nextEditor.focus.blockID == aboveBlank && nextEditor.focus.caret == -1,
    "Backspace in an empty line removes it and edits the end of the line above")
check(recorded.map(\.name) == ["Removed an empty line"], "Removing an empty line is its own undo step")
nextEditor.commitLine()
recorded.removeAll()

// The toolbar's Undo names what finishing the line being written registers.
nextActions(prose).onFocus()
check(nextEditor.lineStepName == nil, "A line the caret only arrived at names no step")
let proseText = prose.text
nextActions(prose).onChange(NSAttributedString(string: proseText + "!"))
check(nextEditor.lineStepName == "Edited", "A line being written names its edit")
nextActions(prose).onChange(NSAttributedString(string: proseText))
let typedBackName = nextEditor.lineStepName
nextEditor.commitLine()
check(prose.text == proseText && recorded.map(\.name) == (typedBackName.map { [$0] } ?? []),
    "A line typed back as it was names just the step finishing it records")
recorded.removeAll()
let spare = store.appendBlock(kind: .task, text: "Spare", to: nextDocument)
store.save()
nextActions(spare).onFocus()
nextActions(spare).onChange(NSAttributedString())
check(nextEditor.lineStepName == "Removed an empty line", "A line emptied names the step that takes it away, not an edit")
nextEditor.commitLine()
check(store.block(id: spare.id) == nil && recorded.map(\.name) == ["Removed an empty line"],
    "Finishing it records that step")
recorded.removeAll()

// Markdown shorthands.
nextActions(item).onMarkdownPrefix(.quote)
check(item.kind == .paragraph, "“> ” makes text, as in the design")
let deepItem = store.insertChild(kind: .bullet, text: "Deep", of: pay, at: .last)
store.save()
nextActions(deepItem).onMarkdownPrefix(.heading1)
check(deepItem.kind == .heading1 && deepItem.parentID == nil, "A heading made from a nested line comes out to the top")
nextActions(renew).onMarkdownPrefix(.bullet)
check(renew.kind == .bullet, "“- ” makes a list item")
nextActions(renew).onMarkdownPrefix(.task)
nextEditor.commitLine()

// The `/` menu: the design's five, and the editor's other kinds by name.
check(nextEditor.slashKinds(matching: "") == [.task, .heading1, .heading2, .bullet, .paragraph]
    && OutlineSlashOption.all.filter(\.isExtra).map(\.kind) == [.heading3, .numbered, .quote, .code, .divider, .image],
    "Turn into opens on the design's five kinds alone")
check(nextEditor.slashKinds(matching: "sub") == [.heading2] && nextEditor.slashKinds(matching: "text").first == .paragraph
    && nextEditor.slashKinds(matching: "h1") == [.heading1], "Turn into filters by label and the editor's search words")
check(nextEditor.slashKinds(matching: "u") == [.heading2, .bullet] && nextEditor.slashKinds(matching: "e") == [.heading1, .heading2, .bullet, .paragraph],
    "A letter brings up what the design's filter does, not every other kind whose name holds it")
// The design's slashOpts: its five, whose label holds the query.
let designSlashOptions: [(kind: BlockKind, label: String)] = [(.task, "Task"), (.heading1, "Heading"), (.heading2, "Subheading"),
                                                              (.bullet, "Bullet"), (.paragraph, "Text")]
func designSlashKinds(_ query: String) -> [BlockKind] {
    designSlashOptions.filter { query.isEmpty || $0.label.lowercased().contains(query) }.map { $0.kind }
}
check(nextEditor.slashKinds(matching: "s") == [.task, .heading2] && nextEditor.slashKinds(matching: "t") == [.task, .bullet, .paragraph]
    && nextEditor.slashKinds(matching: "l") == [.bullet] && nextEditor.slashKinds(matching: "h") == [.heading1, .heading2]
    && nextEditor.slashKinds(matching: "c").isEmpty,
    "A letter brings up no kind for its search words alone")
check("abcdefghijklmnopqrstuvwxyz0123456789".allSatisfy { nextEditor.slashKinds(matching: String($0)) == designSlashKinds(String($0)) },
    "Every letter filters Turn into as the design's slashOpts does")
check(["task ", " ", "he llo", "sub/"].allSatisfy { nextEditor.slashKinds(matching: $0).isEmpty && designSlashKinds($0).isEmpty },
    "A query the design's matches nothing for, a space or a later slash in it, matches nothing")
check(nextEditor.slashKinds(matching: "todo") == [.task] && nextEditor.slashKinds(matching: "hr") == [.divider]
    && nextEditor.slashKinds(matching: "co") == [.code],
    "From the second letter the editor's search words and the other kinds' names come in")
check(nextEditor.slashKinds(matching: "code") == [.code] && nextEditor.slashKinds(matching: "quo") == [.quote]
    && nextEditor.slashKinds(matching: "num") == [.numbered] && nextEditor.slashKinds(matching: "heading") == [.heading1, .heading2, .heading3]
    && nextEditor.slashKinds(matching: "div") == [.divider] && nextEditor.slashKinds(matching: "ima") == [.image],
    "The editor's other kinds come up for their names")
// As the design's card, each hint is the prefix that makes its kind as it's typed.
check(OutlineSlashOption.all.filter(\.isExtra).allSatisfy(\.hint.isEmpty)
    && OutlineSlashOption.all.filter { !$0.isExtra }.allSatisfy { option in
        typedPrefix(option.hint + " ").map { $0 == .quote ? .paragraph : $0 } == option.kind
    }, "Turn into shows a prefix only for the design's five, each one that makes its kind")

// ⇧↩ writes a task's note. The design's other lines hold one line each,
// and its Turn into card takes ⇧↩ as it takes Return.
var notesWritten: [UUID] = []
nextEditor.hooks.editNote = { notesWritten.append($0) }
nextActions(prose).onFocus()
check(nextActions(prose).onLineBreak() && notesWritten.isEmpty && nextEditor.focus.blockID == prose.id,
    "⇧↩ in text takes the key and types no break")
nextActions(confirm).onFocus()
check(nextActions(confirm).onLineBreak() && notesWritten == [confirm.id] && nextEditor.focus.blockID == nil,
    "⇧↩ in a task leaves its title for its note")
nextEditor.appendTask()
let untitledNew = nextEditor.focus.blockID!
check(nextEditor.actions(for: nextRows().first { $0.id == untitledNew }!).onLineBreak() && store.block(id: untitledNew) == nil
    && notesWritten == [confirm.id], "⇧↩ in a new empty task takes the line away and opens no note, as the design's")
let snippet = store.appendBlock(kind: .code, text: "let fare = 14_000", to: nextDocument)
store.save()
check(!nextActions(snippet).onLineBreak(), "A code line, one of the editor's own kinds, keeps ⇧↩'s soft break")
store.deleteBlock(snippet)
let slashed = store.appendBlock(kind: .task, text: "/", to: nextDocument)
store.save()
nextActions(slashed).onFocus()
nextActions(slashed).onSlashQuery("", NSRange(location: 0, length: 1), .zero)
nextEditor.handleSlashCommand(.next)
check(nextActions(slashed).onLineBreak() && slashed.kind == .heading1 && slashed.text.isEmpty && nextEditor.slash == nil
    && notesWritten == [confirm.id], "⇧↩ with the Turn into card open turns the line into the highlighted kind")
nextEditor.commitLine()
store.deleteBlock(slashed)
// With nothing matching, Return does nothing, as the design's does: the
// card stays up and the line keeps its "/". Tab still nests the line.
let slashHolder = store.appendBlock(kind: .task, text: "Holder", to: nextDocument)
let unmatched = store.appendBlock(kind: .task, text: "/xyz", to: nextDocument)
store.save()
nextActions(unmatched).onFocus()
nextActions(unmatched).onSlashQuery("xyz", NSRange(location: 0, length: 4), .zero)
nextEditor.handleSlashCommand(.confirm)
check(nextEditor.slash?.blockID == unmatched.id && unmatched.text == "/xyz" && unmatched.kind == .task,
    "Return with nothing matching keeps the Turn into card up and the line as typed")
check(nextActions(unmatched).onLineBreak() && nextEditor.slash?.blockID == unmatched.id && notesWritten == [confirm.id],
    "So does ⇧↩")
check(nextActions(unmatched).onTab(false, 4) && unmatched.parentID == slashHolder.id && nextEditor.slash?.blockID == unmatched.id,
    "Tab nests a line with the Turn into card open, and leaves the card up")
nextEditor.dismissSlashMenu()
nextEditor.commitLine()
store.deleteBlock(unmatched)
store.deleteBlock(slashHolder)
store.save()
nextEditor.hooks.editNote = nil

// Done top-level tasks leave the document; done subtasks stay in place.
email.isCompleted = true
let rowsWithDoneSubtask = nextRows()
check(rowsWithDoneSubtask.contains { $0.id == email.id } && rowsWithDoneSubtask.firstIndex { $0.id == email.id }! < rowsWithDoneSubtask.firstIndex { $0.id == confirm.id }!,
    "A done subtask stays where it was ticked")
book.isCompleted = true
check(nextRows().contains { $0.id == book.id } && nextRows().contains { $0.id == pay.id },
    "A done top-level task stays while a task under it is still open, so that task shows")
check(BlockTree.completedTasksHoldingOpenTasks(in: store.blocks(inList: nextList.id)) == [book.id],
    "The done tasks held on show are those with an open task below")
pay.isCompleted = true
check(!nextRows().contains { $0.id == book.id || $0.id == email.id || $0.id == pay.id }, "A done top-level task leaves with its subtree")
nextEditor.completedTasksKeptVisible = [book.id]
check(nextRows().contains { $0.id == book.id }, "The host can keep a done task in view")
nextEditor.completedTasksKeptVisible = []
book.isCompleted = false
email.isCompleted = false
pay.isCompleted = false

// A heading's section folds with it.
let later = store.appendBlock(kind: .heading1, text: "Later", to: nextDocument)
let laterTask = store.appendBlock(kind: .task, text: "Pack", to: nextDocument)
store.save()
let everything = BlockTree.flatten(store.blocks(inList: nextList.id), respectCollapse: false)
let sections = BlockTree.sections(in: everything)
check(sections[before.id]?.last?.id != later.id && sections[before.id]?.contains { $0.id == pay.id } == true
    && sections[later.id]?.map(\.id) == [laterTask.id], "A heading's section runs to the next heading of its level")
store.setCollapsed(true, for: before)
let folded = nextRows()
check(folded.first?.id == before.id && folded.dropFirst().first?.block.kind == .heading1
    && !folded.contains { $0.id == renew.id || $0.id == book.id } && folded.contains { $0.id == laterTask.id },
    "A collapsed heading hides its section, up to the next heading of its level")
store.setCollapsed(false, for: before)
check(nextRows().count > folded.count, "Expanding a heading shows its section again")

// Only the tasks, each under the tasks above it.
nextEditor.tasksOnly = true
check(nextRows().allSatisfy(\.block.isTask) && nextRows().first { $0.id == pay.id }?.depth == 2, "The Tasks presentation shows the tasks as an outline")
nextEditor.tasksOnly = false

// A line's edit is one undo step, named for what it was.
recorded.removeAll()
nextActions(prose).onFocus()
nextActions(prose).onChange(NSAttributedString(string: "Notes for the trip"))
nextActions(prose).onEndEditing(NSTextStorage())
check(recorded.count == 1 && recorded[0].edit == .edited(prose.id) && recorded[0].name == "Edited", "Leaving a line commits its edit")
nextEditor.appendTask()
let asked = store.block(id: nextEditor.focus.blockID!)!
nextActions(asked).onChange(NSAttributedString(string: "Ask Mika"))
nextEditor.commitLine()
check(recorded.count == 2 && recorded[1].edit == .added(asked.id), "A new line written and left is an added line")
nextActions(asked).onFocus()
nextActions(asked).onChange(NSAttributedString())
nextActions(asked).onEndEditing(NSTextStorage())
check(store.block(id: asked.id) == nil && recorded.last?.edit == .removedEmptyLine(asked.id), "A line left empty is removed")
nextActions(laterTask).onFocus()
nextActions(laterTask).onEndEditing(NSTextStorage())
check(recorded.count == 3 && nextEditor.focus.blockID == nil, "A line left unchanged records nothing and lets the caret go")
nextActions(laterTask).onFocus()
nextActions(laterTask).onMarkdownPrefix(.bullet)
nextActions(laterTask).onEndEditing(NSTextStorage())
check(recorded.count == 3 && nextEditor.focus.blockID == laterTask.id,
    "The text view a kind change replaces letting go keeps the line's edit and caret")
nextActions(laterTask).onFocus()
nextActions(laterTask).onEndEditing(NSTextStorage())
check(recorded.count == 4 && recorded.last?.edit == .edited(laterTask.id) && laterTask.kind == .bullet,
    "Leaving the line afterwards commits its edit, kind change and all")

// A line is stored trimmed as it's left, as the design's commit stores it.
nextEditor.appendTask()
let spaced = store.block(id: nextEditor.focus.blockID!)!
let spacedText = NSMutableAttributedString(string: "  Call mum \u{2028}", attributes: RichTextCodec.baseAttributes(for: .task))
RichTextCodec.toggleTrait(.boldFontMask, in: spacedText, range: NSRange(location: 2, length: 4), kind: .task)
nextActions(spaced).onChange(spacedText)
recorded.removeAll()
nextActions(spaced).onEndEditing(NSTextStorage())
check(spaced.text == "Call mum" && fontTraits(store.attributedContent(of: spaced), at: 0).contains(.boldFontMask)
    && !fontTraits(store.attributedContent(of: spaced), at: 5).contains(.boldFontMask)
    && recorded.map(\.edit) == [.added(spaced.id)], "A line left is trimmed at both ends, its styling kept, in its one step")
let olderSpacing = store.appendBlock(kind: .paragraph, text: "  Older spacing", to: nextDocument)
let indented = store.appendBlock(kind: .code, text: "", to: nextDocument)
store.save()
recorded.removeAll()
nextActions(olderSpacing).onFocus()
nextActions(olderSpacing).onEndEditing(NSTextStorage())
check(olderSpacing.text == "  Older spacing" && recorded.isEmpty, "A line the caret only passes through keeps its text")
nextActions(indented).onFocus()
nextActions(indented).onChange(NSAttributedString(string: "    return fare\u{2028}"))
nextActions(indented).onEndEditing(NSTextStorage())
check(indented.text == "    return fare\u{2028}", "Code, one of the editor's own kinds, keeps its indentation")
store.deleteBlock(olderSpacing)
store.deleteBlock(indented)
store.save()

// A commit the caret stays through, as a Task menu command's, keeps the
// spaces under the caret. The line is trimmed once the caret leaves it, in
// no step of its own: that commit's step holds what was written.
let everyResponder = nextEditor.firstResponders
nextEditor.appendTask()
let staying = store.block(id: nextEditor.focus.blockID!)!
let stayingCoordinator = BlockTextView(blockID: staying.id, kind: .task, isCompleted: false, attributedText: NSAttributedString(),
    isFocused: true, focusToken: 0, callbacks: BlockEditorCallbacks()).makeCoordinator()
let stayingView = BlockNSTextView(frame: .zero)
stayingView.coordinator = stayingCoordinator
nextEditor.firstResponders = { [stayingView] }
nextActions(staying).onChange(NSAttributedString(string: "Buy milk "))
recorded.removeAll()
nextEditor.commitLine()
check(staying.text == "Buy milk " && recorded.map(\.edit) == [.added(staying.id)], "A commit the caret stays through keeps the spaces under it")
nextEditor.commitLine()
check(staying.text == "Buy milk ", "So does another while it stays")
nextActions(staying).onEscape()
check(staying.text == "Buy milk" && recorded.count == 1, "Escape then trims the line, in no step of its own")
nextActions(staying).onFocus()
nextActions(staying).onChange(NSAttributedString(string: "Buy milk and eggs "))
nextEditor.commitLine()
nextActions(staying).onChange(NSAttributedString(string: "Buy milk and eggs  "))
nextActions(staying).onChange(NSAttributedString(string: "Buy milk and eggs "))
recorded.removeAll()
nextActions(staying).onEndEditing(NSTextStorage())
check(staying.text == "Buy milk and eggs" && recorded.isEmpty,
    "Written on after it and left as it was then, the line is trimmed as it's left, in no step of its own")
nextActions(staying).onFocus()
nextActions(staying).onChange(NSAttributedString(string: " Pack bags "))
nextEditor.commitLine()
check(staying.text == " Pack bags ", "The caret staying keeps them once more")
let showing = nextRows().map(\.id)
nextEditor.visibleRowsDidChange(showing.filter { $0 != staying.id }, from: showing)
check(staying.text == "Pack bags" && nextEditor.focus.blockID == nil, "A line leaving the page with the caret in it is trimmed as it goes")
nextActions(staying).onFocus()
nextActions(staying).onChange(NSAttributedString(string: "Pack bags "))
nextEditor.commitLine()
nextEditor.firstResponders = { [] }
nextEditor.commitLine()
check(staying.text == "Pack bags", "A later commit, once the caret has gone, trims it too")
nextEditor.firstResponders = everyResponder
store.deleteBlock(staying)
store.save()

// The store half: one Undo restores exactly what the edit touched.
let sessionUndo = UndoManager()
sessionUndo.groupsByEvent = false
let sessionLine = store.appendBlock(kind: .task, text: "Before", to: nextDocument)
let bystander = store.appendBlock(kind: .task, text: "Bystander", to: nextDocument)
store.save()
let session = store.beginEditorSession(in: nextList.id, covering: [sessionLine.id])
store.writeInEditorSession(session, to: sessionLine) { store.setPlainText(sessionLine, "After") }
let sessionChild = store.recordInEditorSession(session) { store.insertBlock(kind: .task, text: "Created", after: sessionLine) }
store.setPlainText(bystander, "Changed meanwhile")
sessionUndo.beginUndoGrouping()
check(store.commitEditorSession(session, name: "Edited", undoManager: sessionUndo) && sessionUndo.undoActionName == "Edited",
    "A line edit registers one named step")
sessionUndo.endUndoGrouping()
sessionUndo.undo()
check(store.block(id: sessionLine.id)?.text == "Before" && store.block(id: sessionChild.id) == nil && bystander.text == "Changed meanwhile",
    "Undo takes the whole edit back and leaves what else changed")
sessionUndo.redo()
check(store.block(id: sessionLine.id)?.text == "After" && store.block(id: sessionChild.id)?.text == "Created", "Redo puts the edit back")
let unchanged = store.beginEditorSession(in: nextList.id, covering: [bystander.id])
check(!store.commitEditorSession(unchanged, name: "Edited", undoManager: sessionUndo), "An edit that changed nothing registers nothing")

// A heading's section sits inside the sections of the headings above it
// with higher levels.
let sectionList = store.createList(title: "Sections")
let sectionDocument = DocumentContext(listID: sectionList.id)
let outerHeading = store.appendBlock(kind: .heading1, text: "Trip", to: sectionDocument)
let middleHeading = store.appendBlock(kind: .heading2, text: "Before", to: sectionDocument)
let sectionTask = store.appendBlock(kind: .task, text: "Renew passports", to: sectionDocument)
let otherHeading = store.appendBlock(kind: .heading2, text: "During", to: sectionDocument)
let innerHeading = store.appendBlock(kind: .heading3, text: "Kyoto", to: sectionDocument)
let innerTask = store.appendBlock(kind: .task, text: "Book the ryokan", to: sectionDocument)
let innerSubtask = store.insertChild(kind: .task, text: "Compare Gion", of: innerTask, at: .last)
let nextTopHeading = store.appendBlock(kind: .heading1, text: "Home", to: sectionDocument)
store.save()
let sectionRows = BlockTree.flatten(store.blocks(inList: sectionList.id), respectCollapse: false)
check(BlockTree.enclosingSections(of: sectionTask.id, in: sectionRows) == [middleHeading.id, outerHeading.id]
    && BlockTree.enclosingSections(of: innerSubtask.id, in: sectionRows) == [innerHeading.id, otherHeading.id, outerHeading.id],
    "A line sits in the section of the heading above it and of each higher heading above that")
check(BlockTree.enclosingSections(of: otherHeading.id, in: sectionRows) == [outerHeading.id]
    && BlockTree.enclosingSections(of: nextTopHeading.id, in: sectionRows).isEmpty,
    "A heading sits only in the sections of higher-level headings")

// The inspector's Add subtask writes a line at the end of the task's subtasks.
let addList = store.createList(title: "Add subtask")
let addDocument = DocumentContext(listID: addList.id)
let addEditor = OutlineEditor(env: outlineEnv, document: addDocument)
var addRecorded: [(edit: OutlineEdit, name: String)] = []
addEditor.hooks.didRecordEdit = { addRecorded.append(($0, $1)) }
func addRows() -> [BlockRow] { addEditor.visibleRows(in: store.blocks(inList: addList.id)) }
func addRow(_ block: Block) -> BlockRow { addRows().first { $0.id == block.id }! }
let foldingHeading = store.appendBlock(kind: .heading1, text: "Before we go", to: addDocument)
let ryokan = store.appendBlock(kind: .task, text: "Book the ryokan", to: addDocument)
let compare = store.insertChild(kind: .task, text: "Compare Gion", of: ryokan, at: .last)
let annex = store.insertChild(kind: .task, text: "Ask about the annex", of: compare, at: .last)
store.save()
store.setCollapsed(true, for: ryokan)
store.setCollapsed(true, for: foldingHeading)
check(!addRows().contains { $0.id == ryokan.id }, "The task starts folded away under its heading")
addEditor.appendSubtask(to: ryokan.id)
let added = addEditor.focus.blockID.flatMap { store.block(id: $0) }
check(added?.kind == .task && added?.parentID == compare.id
    && store.children(of: compare.id, listID: addList.id).last?.id == added?.id
    && addRows().firstIndex { $0.id == added?.id } == addRows().firstIndex { $0.id == annex.id }.map { $0 + 1 }
    && addRows().first { $0.id == added?.id }?.depth == 2,
    "Add subtask puts a task line, with the caret, after the task's last line and at its depth, as the design's Return there")
check(!ryokan.isCollapsed && !foldingHeading.isCollapsed && addRows().contains { $0.id == added?.id },
    "The task and the heading folding it open, so the new line shows")
addEditor.actions(for: addRow(added!)).onChange(NSAttributedString(string: "Pay the deposit"))
addEditor.commitLine()
check(addRecorded.last?.edit == .added(added!.id) && added?.text == "Pay the deposit", "The new subtask is one added line")
let annexChildren = store.children(of: annex.id, listID: addList.id).count
addEditor.appendSubtask(to: annex.id)
check(store.children(of: annex.id, listID: addList.id).count == annexChildren, "A task two levels down takes no subtask")

// Drags follow the design's nesting rules.
let heading = store.appendBlock(kind: .heading1, text: "On the ground", to: addDocument)
let pass = store.appendBlock(kind: .bullet, text: "JR pass", to: addDocument)
let loose = store.appendBlock(kind: .task, text: "Reserve the market tour", to: addDocument)
let pack = store.appendBlock(kind: .task, text: "Pack", to: addDocument)
let socks = store.insertChild(kind: .task, text: "Socks", of: pack, at: .last)
store.save()
addRecorded.removeAll()
addEditor.move([loose.id], relativeTo: addRow(ryokan), position: .inside)
check(loose.parentID == ryokan.id && addRecorded.map(\.edit) == [.dragged([loose.id])] && addRecorded.last?.name == "Move",
    "A task dragged into a task becomes its subtask, as one named move")
addEditor.move([heading.id], relativeTo: addRow(pass), position: .inside)
let rootOrder = store.children(of: nil, listID: addList.id).map(\.id)
check(heading.parentID == nil && rootOrder.firstIndex(of: heading.id) == rootOrder.firstIndex(of: pass.id)! + 1,
    "A heading dropped into a list item lands after it, at the top")
store.editorNotice = nil
let recordedMoves = addRecorded.count
addEditor.move([heading.id], relativeTo: addRow(compare), position: .before)
check(heading.parentID == nil && store.editorNotice != nil && addRecorded.count == recordedMoves,
    "A heading never goes beside a nested line")
store.editorNotice = nil
addEditor.move([pack.id], relativeTo: addRow(annex), position: .before)
check(pack.parentID == nil && socks.parentID == pack.id && store.editorNotice != nil,
    "A task whose subtasks would go past two levels stays where it is")
store.editorNotice = nil
let unmoved = store.children(of: nil, listID: addList.id).map(\.id)
addEditor.move([pass.id], relativeTo: addRow(heading), position: .before)
check(store.children(of: nil, listID: addList.id).map(\.id) == unmoved && addRecorded.count == recordedMoves,
    "A drop that changes nothing records nothing")

// Add subtask on a task with none makes its first; a last line past two
// levels, or under a line that holds no tasks, has the new one step up.
let depthList = store.createList(title: "Add subtask depth")
let depthDocument = DocumentContext(listID: depthList.id)
let depthEditor = OutlineEditor(env: outlineEnv, document: depthDocument)
func depthRows() -> [BlockRow] { depthEditor.visibleRows(in: store.blocks(inList: depthList.id)) }
func depthAdded() -> Block? { depthEditor.focus.blockID.flatMap { store.block(id: $0) } }
let yen = store.appendBlock(kind: .task, text: "Exchange yen", to: depthDocument)
let older = store.appendBlock(kind: .task, text: "Older outline", to: depthDocument)
let olderOne = store.insertChild(kind: .task, text: "One", of: older, at: .last)
let olderTwo = store.insertChild(kind: .task, text: "Two", of: olderOne, at: .last)
let olderThree = store.insertChild(kind: .task, text: "Three", of: olderTwo, at: .last)
let noted = store.appendBlock(kind: .task, text: "Noted", to: depthDocument)
let nestedText = store.insertChild(kind: .paragraph, text: "Nested text", of: noted, at: .last)
let underText = store.insertChild(kind: .task, text: "Under the text", of: nestedText, at: .last)
store.save()
depthEditor.appendSubtask(to: yen.id)
check(depthAdded()?.parentID == yen.id, "A task with no subtasks gets its first")
depthEditor.commitLine()
depthEditor.appendSubtask(to: older.id)
check(depthAdded()?.parentID == olderOne.id && depthRows().firstIndex { $0.id == depthAdded()?.id }
        == depthRows().firstIndex { $0.id == olderThree.id }.map { $0 + 1 },
    "After a line deeper than two levels, the new subtask goes no deeper than two")
depthEditor.commitLine()
depthEditor.appendSubtask(to: noted.id)
check(depthAdded()?.parentID == noted.id && depthRows().firstIndex { $0.id == depthAdded()?.id }
        == depthRows().firstIndex { $0.id == underText.id }.map { $0 + 1 },
    "After a line under text, the new subtask goes beside the text, under a task")
depthEditor.commitLine()

// A search hit shows through the heading folding it away.
let revealList = store.createList(title: "Reveal")
let revealDocument = DocumentContext(listID: revealList.id)
let revealEditor = OutlineEditor(env: outlineEnv, document: revealDocument)
let foldedHeading = store.appendBlock(kind: .heading1, text: "Before we go", to: revealDocument)
let foldedText = store.appendBlock(kind: .paragraph, text: "Kasuga replies in about a day", to: revealDocument)
store.save()
store.setCollapsed(true, for: foldedHeading)
func revealRows() -> [BlockRow] { revealEditor.visibleRows(in: store.blocks(inList: revealList.id)) }
check(!revealRows().contains { $0.id == foldedText.id }, "A folded heading hides the text under it")
let request = try ContentReveal.resolve(.block(foldedText.id), query: "Kasuga",
                                        blocks: store.blocks(inList: revealList.id), lists: [revealList])
outlineEnv.navigator.reveal(request)
check(revealEditor.reveal?.blockID == foldedText.id && revealRows().contains { $0.id == foldedText.id } && foldedHeading.isCollapsed,
    "A search hit shows through the heading folding it, which stays folded")
outlineEnv.navigator.finishReveal()
check(!revealRows().contains { $0.id == foldedText.id }, "Finishing the reveal folds the text away again")

// New lines never open out of sight, conversions carry what's under them,
// and a line's undo step is only what the line itself did.
let fixList = store.createList(title: "Document fixes")
let fixDocument = DocumentContext(listID: fixList.id)
let fixEditor = OutlineEditor(env: outlineEnv, document: fixDocument)
var fixRecorded: [OutlineEdit] = []
fixEditor.hooks.didRecordEdit = { edit, _ in fixRecorded.append(edit) }
func fixRows() -> [BlockRow] { fixEditor.visibleRows(in: store.blocks(inList: fixList.id)) }
func fixActions(_ block: Block) -> BlockRowActions { fixEditor.actions(for: fixRows().first { $0.id == block.id }!) }
func fixShows(_ id: UUID?) -> Bool { id.map { id in fixRows().contains { $0.id == id } } ?? false }

let foldHeading = store.appendBlock(kind: .heading1, text: "Kyoto", to: fixDocument)
let foldTask = store.appendBlock(kind: .task, text: "Book the ryokan", to: fixDocument)
store.save()
store.setCollapsed(true, for: foldHeading)
check(!fixShows(foldTask.id), "A folded heading hides its section")
check(fixActions(foldHeading).onReturn(content(foldHeading).length, content(foldHeading)) && fixShows(fixEditor.focus.blockID)
    && !foldHeading.isCollapsed, "Return at the end of a folded heading opens it, so the new line and its caret show")
fixEditor.commitLine()
store.setCollapsed(true, for: foldHeading)
fixEditor.appendTask()
check(fixShows(fixEditor.focus.blockID) && !foldHeading.isCollapsed, "A line added at the end of a folded last section shows")
fixEditor.commitLine()
store.setCollapsed(true, for: foldHeading)
store.setPlainText(foldHeading, "Kyoto trip")
check(fixActions(foldHeading).onReturn(5, content(foldHeading)) && fixShows(fixEditor.focus.blockID) && foldHeading.text == "Kyoto trip",
    "Return inside a folded heading keeps it whole and opens a line that shows")
fixEditor.commitLine()

// A line turned into a kind that doesn't nest keeps what was under it, as
// the design's convert leaves the depth of the lines under it alone.
let packing = store.appendBlock(kind: .task, text: "Pack", to: fixDocument)
let packedSocks = store.insertChild(kind: .task, text: "Socks", of: packing, at: .last)
let adapters = store.insertChild(kind: .task, text: "Adapters", of: packing, at: .last)
let typeA = store.insertChild(kind: .task, text: "Type A", of: adapters, at: .last)
store.save()
fixActions(packing).onFocus()
fixActions(packing).onMarkdownPrefix(.heading1)
func fixDepths(_ blocks: [Block]) -> [Int?] { blocks.map { block in fixRows().first { $0.id == block.id }?.depth } }
check(packing.kind == .heading1 && packing.parentID == nil && packedSocks.parentID == packing.id && adapters.parentID == packing.id
    && typeA.parentID == adapters.id && fixDepths([packing, packedSocks, adapters, typeA]) == [0, 1, 1, 2],
    "“# ” on a task with subtasks makes a heading with them still a level in under it")
let packed = fixRows().map(\.id)
check(packed.firstIndex(of: packedSocks.id) == packed.firstIndex(of: packing.id)! + 1
    && packed.firstIndex(of: adapters.id) == packed.firstIndex(of: packedSocks.id)! + 1, "They follow the heading in their order")
fixActions(packing).onMarkdownPrefix(.task)
check(packing.kind == .task && packedSocks.parentID == packing.id && fixDepths([packing, packedSocks, adapters, typeA]) == [0, 1, 1, 2],
    "Turned back into a task, it holds them as its subtasks again")
fixEditor.commitLine()
fixEditor.turn(packing.id, into: .paragraph)
check(packing.kind == .paragraph && fixDepths([packing, packedSocks, adapters, typeA]) == [0, 1, 1, 2],
    "A line's Turn Into text keeps them under it too")
fixEditor.turn(packing.id, into: .task)
let groceries = store.appendBlock(kind: .task, text: "Groceries", to: fixDocument)
let market = store.insertChild(kind: .bullet, text: "Market", of: groceries, at: .last)
let yuba = store.insertChild(kind: .task, text: "Yuba", of: market, at: .last)
let afterMarket = store.insertChild(kind: .bullet, text: "Nishiki", of: groceries, at: .last)
store.save()
fixActions(market).onFocus()
check(fixActions(market).onBackspaceAtStart(content(market)) && market.kind == .paragraph && market.parentID == nil
    && yuba.parentID == market.id && afterMarket.parentID == market.id && fixDepths([market, yuba, afterMarket]) == [0, 1, 1],
    "Backspace on a nested list item makes text at the top, with the lines under it and after it still a level in")
fixEditor.commitLine()

// Tab on the line after a heading's kept lines takes it in after them, as the
// design's indent goes by the line right above.
let keptList = store.createList(title: "Kept lines")
let keptDocument = DocumentContext(listID: keptList.id)
let keptEditor = OutlineEditor(env: outlineEnv, document: keptDocument)
func keptRows() -> [BlockRow] { keptEditor.visibleRows(in: store.blocks(inList: keptList.id)) }
func keptActions(_ block: Block) -> BlockRowActions { keptEditor.actions(for: keptRows().first { $0.id == block.id }!) }
let keptTrip = store.appendBlock(kind: .task, text: "Pack", to: keptDocument)
let keptSocks = store.insertChild(kind: .task, text: "Socks", of: keptTrip, at: .last)
let keptPassport = store.insertChild(kind: .task, text: "Passport", of: keptTrip, at: .last)
let keptAfter = store.appendBlock(kind: .task, text: "After", to: keptDocument)
let bareHeading = store.appendBlock(kind: .heading2, text: "Bare", to: keptDocument)
let keptLone = store.appendBlock(kind: .task, text: "Lone", to: keptDocument)
store.save()
keptActions(keptTrip).onFocus()
keptActions(keptTrip).onMarkdownPrefix(.heading1)
keptEditor.commitLine()
keptActions(keptAfter).onFocus()
check(keptActions(keptAfter).onTab(false, 0) && keptAfter.parentID == keptTrip.id
    && keptRows().map(\.id) == [keptTrip, keptSocks, keptPassport, keptAfter, bareHeading, keptLone].map(\.id)
    && keptRows().map(\.depth) == [0, 1, 1, 1, 0, 0],
    "Tab on the task after a heading's kept lines takes it in as the last of them")
check(keptActions(keptAfter).onTab(true, 0) && keptAfter.parentID == nil && keptRows().map(\.depth) == [0, 1, 1, 0, 0, 0],
    "⇧Tab takes it back out")
keptEditor.commitLine()
keptActions(keptLone).onFocus()
check(keptActions(keptLone).onTab(false, 0) && keptLone.parentID == nil,
    "A heading holding no lines takes none in, as the design's indent after a heading")
keptEditor.commitLine()

// The Tasks presentation's top level is the tasks': a done task a heading
// holds, with no task above it, leaves it as a done top-level task does.
keptPassport.isCompleted = true
keptPassport.completedAt = .now
store.save()
check(keptRows().contains { $0.id == keptPassport.id && $0.depth == 1 },
    "In the document a done task a heading holds stays struck in place, as the design's done subtasks")
keptEditor.tasksOnly = true
check(keptRows().map(\.id) == [keptSocks, keptAfter, keptLone].map(\.id) && keptRows().allSatisfy { $0.depth == 0 },
    "In the Tasks presentation it leaves, as a done top-level task")
let keptVisa = store.insertChild(kind: .task, text: "Visa", of: keptPassport, at: .last)
store.save()
check(keptRows().map(\.id) == [keptSocks, keptPassport, keptVisa, keptAfter, keptLone].map(\.id)
    && keptRows().map(\.depth) == [0, 0, 1, 0, 0],
    "One with a task still open under it stays, as a done top-level task does")
let keptBlocks = store.blocks(inList: keptList.id)
func keptParent(_ id: UUID) -> Block? { keptBlocks.first { $0.id == id } }
check(!BlockTree.hasTaskAncestor(keptPassport, parent: keptParent) && BlockTree.hasTaskAncestor(keptVisa, parent: keptParent)
    && BlockTree.completedTasksHoldingOpenTasks(in: keptBlocks, atTaskLevel: true) == [keptPassport.id]
    && BlockTree.completedTasksHoldingOpenTasks(in: keptBlocks).isEmpty,
    "A done task with no task above it is a top-level task for the Completed group of the Tasks presentation")
keptEditor.tasksOnly = false

// Something else changing the line's task isn't the line's edit.
fixRecorded.removeAll()
let ticked = store.appendBlock(kind: .task, text: "Ticked", to: fixDocument)
store.save()
fixActions(ticked).onFocus()
store.toggleCompletion(ticked)
fixEditor.commitLine()
check(ticked.isCompleted && fixRecorded.isEmpty, "A line whose task completes from elsewhere while it's open records no edit")
let netUndo = UndoManager()
netUndo.groupsByEvent = false
let netLine = store.appendBlock(kind: .task, text: "Draft", to: fixDocument)
store.save()
let net = store.beginEditorSession(in: fixList.id, covering: [netLine.id])
store.writeInEditorSession(net, to: netLine) { store.setPlainText(netLine, "Draft two") }
netLine.isStarred = true
netLine.dueDate = due
store.writeInEditorSession(net, to: netLine) { store.setPlainText(netLine, "Draft three") }
netUndo.beginUndoGrouping()
check(store.commitEditorSession(net, name: "Edited", undoManager: netUndo), "The line's own typing is still one step")
netUndo.endUndoGrouping()
netUndo.undo()
check(netLine.text == "Draft" && netLine.isStarred && netLine.dueDate == due,
    "Undoing it takes back the typing and leaves the star and date set meanwhile")
let bystanderChange = store.beginEditorSession(in: fixList.id, covering: [netLine.id])
netLine.isStarred = false
check(!store.commitEditorSession(bystanderChange, name: "Edited", undoManager: netUndo), "Only something else's change registers nothing")

// Only a line emptied in its edit, holding nothing but text, goes.
let untitled = store.appendBlock(kind: .task, text: "", to: fixDocument)
untitled.note = "Call before noon"
let spacer = store.appendBlock(kind: .paragraph, text: "", to: fixDocument)
let belowSpacer = store.appendBlock(kind: .task, text: "Last", to: fixDocument)
store.save()
fixRecorded.removeAll()
fixActions(untitled).onFocus()
fixActions(untitled).onEndEditing(NSTextStorage())
check(store.block(id: untitled.id) != nil && fixRecorded.isEmpty, "An untitled task with a note survives the caret passing")
fixActions(spacer).onFocus()
check(fixActions(spacer).onArrowOut(.down, 0) && store.block(id: spacer.id) != nil,
    "A blank line the caret passes through stays")
check(fixEditor.focus.blockID == belowSpacer.id && fixEditor.focus.caret == -1, "↓ puts the caret at the end of the next line")
fixEditor.commitLine()
let watering = store.appendBlock(kind: .task, text: "Water plants", to: fixDocument)
watering.dueDate = due
let trip = store.appendBlock(kind: .task, text: "Trip", to: fixDocument)
let tickets = store.insertChild(kind: .task, text: "Tickets", of: trip, at: .last)
store.save()
for emptied in [watering, trip] {
    fixActions(emptied).onFocus()
    fixActions(emptied).onChange(NSAttributedString())
    fixActions(emptied).onEndEditing(NSTextStorage())
}
check(store.block(id: watering.id) != nil && store.block(id: trip.id) != nil && tickets.parentID == trip.id,
    "A task emptied that holds a date, or has lines under it, keeps its line")
// A line keeps what was typed, as the design's does: only the capture
// card reads labels and dates out of it.
fixEditor.appendTask()
let labelled = store.block(id: fixEditor.focus.blockID!)!
fixActions(labelled).onChange(NSAttributedString(string: "#errands"))
fixEditor.commitLine()
check(store.block(id: labelled.id)?.text == "#errands" && labelled.labelIDs.isEmpty, "A line of a #label keeps it as its text")
fixEditor.appendTask()
let dated = store.block(id: fixEditor.focus.blockID!)!
fixActions(dated).onChange(NSAttributedString(string: "Call mum tomorrow every monday"))
_ = fixActions(dated).onReturn(0, content(dated))
fixEditor.commitLine()
check(dated.text == "Call mum tomorrow every monday" && dated.dueDate == nil && dated.recurrence == nil,
    "A task line finished with Return keeps its date and repeat words as written")

// Every line's edit says what it touched as it ends, a new line left empty
// too, which records nothing, so the change log owns what the line saved.
// Saved history takes what the line saved as it was written, the new task at
// Return, its title as typed, the line itself when it goes, as the design's
// one entry for it, or none, as the line ends.
var endedLines: [Set<UUID>] = []
fixEditor.hooks.didEndLine = { endedLines.append($0) }
func history(_ id: UUID) -> [ActivityEvent] { store.recentActivity().filter { $0.blockID == id } }
fixRecorded.removeAll()
fixEditor.appendTask()
let dropped = fixEditor.focus.blockID!
fixEditor.commitLine()
store.save()
check(store.block(id: dropped) == nil && fixRecorded.isEmpty && endedLines.count == 1 && endedLines[0].contains(dropped),
    "A new line left empty goes with no entry, and still says which line it was")
check(history(dropped).isEmpty, "A new line left empty leaves no saved history")
fixEditor.appendTask()
let writtenLine = store.block(id: fixEditor.focus.blockID!)!
fixActions(writtenLine).onChange(NSAttributedString(string: "Pack"))
store.save()
fixActions(writtenLine).onChange(NSAttributedString(string: "Pack the camera"))
check(history(writtenLine.id).isEmpty, "What a line saves as it's written waits for it to end")
let writtenEnd = Date.now
fixEditor.commitLine()
store.save()
check(fixRecorded.last == .added(writtenLine.id) && endedLines.count == 2 && endedLines[1].contains(writtenLine.id),
    "A line written and left records Added and says it touched its block")
check(history(writtenLine.id).map(\.kind) == [.created] && history(writtenLine.id).first?.title == "Pack the camera"
    && history(writtenLine.id).first?.change?.before == nil && history(writtenLine.id)[0].timestamp >= writtenEnd,
    "Its saved history is one creation, with the title as written, dated as the line ended")
fixEditor.commitLine()
check(endedLines.count == 2, "With no line open, nothing ends")
fixActions(writtenLine).onFocus()
fixActions(writtenLine).onChange(NSAttributedString(string: "Pack the"))
store.save()
fixActions(writtenLine).onChange(NSAttributedString(string: "Pack the big camera"))
fixEditor.commitLine()
store.save()
let edited = history(writtenLine.id).filter { $0.kind == .renamed }
check(edited.count == 1 && edited[0].change?.before?.title == "Pack the camera" && edited[0].change?.after?.title == "Pack the big camera",
    "A line edited is one retitling, from the title before it to the one it left")
let doneMeanwhile = store.appendBlock(kind: .task, text: "Charge", to: fixDocument)
store.save()
fixActions(doneMeanwhile).onFocus()
fixActions(doneMeanwhile).onChange(NSAttributedString(string: "Charge the batteries"))
store.toggleCompletion(doneMeanwhile)
store.save()
let savedMeanwhile = history(doneMeanwhile.id).filter { $0.kind != .created }
check(savedMeanwhile.map(\.kind) == [.completed] && savedMeanwhile[0].change?.after?.isCompleted == true,
    "A task completed while its line is written keeps its completion, not the typing it saved with")
fixEditor.commitLine()
store.save()
check(history(doneMeanwhile.id).filter { $0.kind == .renamed }.count == 1, "and the line's edit is its one retitling")
let emptiedLine = store.appendBlock(kind: .task, text: "Buy film", to: fixDocument)
let emptiedID = emptiedLine.id
store.save()
fixActions(emptiedLine).onFocus()
fixActions(emptiedLine).onChange(NSAttributedString())
store.save()
check(history(emptiedID).map(\.kind) == [.created], "The emptied title waits for the line to end")
fixActions(emptiedLine).onEndEditing(NSTextStorage())
store.save()
let removedLine = history(emptiedID).filter { $0.kind != .created }
check(store.block(id: emptiedID) == nil && removedLine.count == 1 && removedLine[0].kind == .deleted
    && removedLine[0].change?.removedEmptyLine == true && removedLine[0].change?.before?.title == "Buy film",
    "A line emptied and left goes as one removed empty line, not a rename and a trash")
// A new line turned into a heading has no task history, left empty or written.
fixEditor.appendTask()
let headedID = fixEditor.focus.blockID!
fixActions(store.block(id: headedID)!).onMarkdownPrefix(.heading2)
fixEditor.commitLine()
store.save()
check(store.block(id: headedID) == nil && history(headedID).isEmpty, "A new line made a heading and left empty leaves no saved history")
fixEditor.appendTask()
let headingLine = store.block(id: fixEditor.focus.blockID!)!
fixActions(headingLine).onMarkdownPrefix(.heading1)
fixActions(headingLine).onChange(NSAttributedString(string: "Day two"))
fixEditor.commitLine()
store.save()
check(headingLine.kind == .heading1 && history(headingLine.id).isEmpty, "nor does one made a heading and written")
// Something else taking the line's task, as another Mac might, ends the
// line: its history is saved and the host hears it ended.
fixEditor.appendTask()
let takenLine = store.block(id: fixEditor.focus.blockID!)!
let takenID = takenLine.id
fixActions(takenLine).onChange(NSAttributedString(string: "Print the tickets"))
store.save()
let endedBefore = endedLines.count
store.deleteBlock(takenLine)
store.save()
fixEditor.blocksDidChange(store.blocks(inList: fixList.id).map(\.id))
store.save()
check(endedLines.count == endedBefore + 1 && endedLines.last?.contains(takenID) == true,
    "A line whose block goes from elsewhere ends once, saying what it touched")
let takenHistory = history(takenID)
check(takenHistory.count == 2 && Set(takenHistory.map(\.kind)) == [.created, .deleted]
    && takenHistory.first { $0.kind == .created }?.title == "Print the tickets"
    && takenHistory.first { $0.kind == .deleted }?.change?.removedEmptyLine == nil,
    "Its task was added as written, and deleted elsewhere")
fixEditor.commitLine()
check(endedLines.count == endedBefore + 1, "and it doesn't end again")
fixEditor.hooks.didEndLine = { _ in }

// Taken out, a line's lines go where they show: not under a done task the document lists apart.
let doneAbove = store.appendBlock(kind: .task, text: "Done already", to: fixDocument)
let emptiedParent = store.appendBlock(kind: .task, text: "", to: fixDocument)
let stillOpen = store.insertChild(kind: .task, text: "Still open", of: emptiedParent, at: .last)
store.save()
doneAbove.isCompleted = true
store.save()
fixActions(emptiedParent).onFocus()
check(fixActions(emptiedParent).onBackspaceAtStart(NSAttributedString()) && store.block(id: emptiedParent.id) == nil
    && stillOpen.parentID == nil && fixShows(stillOpen.id), "Backspace in an empty line lifts its lines a level, past a done task above")

// A line that stops showing while it holds the caret lets the caret go.
fixActions(belowSpacer).onFocus()
fixEditor.visibleRowsDidChange(fixRows().map(\.id), from: fixRows().map(\.id).filter { $0 != belowSpacer.id })
check(fixEditor.focus.blockID == belowSpacer.id, "A line not drawn before keeps the caret sent to it")
fixEditor.visibleRowsDidChange(fixRows().map(\.id).filter { $0 != belowSpacer.id }, from: fixRows().map(\.id))
check(fixEditor.focus.blockID == nil, "A line folded or settled away while being written lets the caret go")

// The menu of a line that isn't a task.
let turned = store.appendBlock(kind: .heading2, text: "Food", to: fixDocument)
let underTurned = store.appendBlock(kind: .task, text: "Taste the yuba", to: fixDocument)
store.save()
fixEditor.turn(turned.id, into: .bullet)
check(turned.kind == .bullet, "Turn Into changes a line's kind")
_ = fixActions(underTurned).onTab(false, 0)
fixEditor.commitLine()
check(underTurned.parentID == turned.id, "A task goes under the list item it became")
fixEditor.deleteLine(turned.id)
check(store.block(id: turned.id) == nil && store.block(id: underTurned.id) != nil && fixShows(underTurned.id),
    "Delete takes the line out and keeps what was under it on show")

// Backspace in an empty first line takes the caret to the line below.
let firstList = store.createList(title: "Empty first line")
let firstDocument = DocumentContext(listID: firstList.id)
let firstEditor = OutlineEditor(env: outlineEnv, document: firstDocument)
let emptyFirst = store.appendBlock(kind: .task, text: "", to: firstDocument)
let secondLine = store.appendBlock(kind: .task, text: "Second", to: firstDocument)
store.save()
let firstRows = firstEditor.visibleRows(in: store.blocks(inList: firstList.id))
firstEditor.actions(for: firstRows[0]).onFocus()
check(firstEditor.actions(for: firstRows[0]).onBackspaceAtStart(NSAttributedString()) && store.block(id: emptyFirst.id) == nil
    && firstEditor.focus.blockID == secondLine.id && firstEditor.focus.caret == 0,
    "Backspace in an empty first line removes it and starts the line below")

// Showing only tasks, what headings and list items fold away still shows.
let tasksList = store.createList(title: "Tasks only")
let tasksDocument = DocumentContext(listID: tasksList.id)
let tasksEditor = OutlineEditor(env: outlineEnv, document: tasksDocument)
tasksEditor.tasksOnly = true
let laterSection = store.appendBlock(kind: .heading1, text: "Later", to: tasksDocument)
let inSection = store.appendBlock(kind: .task, text: "Pack", to: tasksDocument)
let shops = store.appendBlock(kind: .bullet, text: "Shops", to: tasksDocument)
let underShops = store.insertChild(kind: .task, text: "Tenugui", of: shops, at: .last)
let foldedTask = store.appendBlock(kind: .task, text: "Folded", to: tasksDocument)
let underFoldedTask = store.insertChild(kind: .task, text: "Hidden", of: foldedTask, at: .last)
store.save()
store.setCollapsed(true, for: laterSection)
store.setCollapsed(true, for: shops)
store.setCollapsed(true, for: foldedTask)
let onlyTasks = tasksEditor.visibleRows(in: store.blocks(inList: tasksList.id)).map(\.id)
check(onlyTasks == [inSection.id, underShops.id, foldedTask.id] && !onlyTasks.contains(underFoldedTask.id),
    "Showing only tasks, a folded heading or list item hides none, and a folded task still folds")

// A caret move is on its way until the line's text view carries it out,
// or a click puts the caret in another line. The list document holds the
// keys typed meanwhile for that line.
let movingList = store.createList(title: "Caret moves")
let movingDocument = DocumentContext(listID: movingList.id)
let movingEditor = OutlineEditor(env: outlineEnv, document: movingDocument)
let movingFirst = store.appendBlock(kind: .task, text: "First", to: movingDocument)
let movingSecond = store.appendBlock(kind: .task, text: "Second", to: movingDocument)
store.save()
func movingActions(_ block: Block) -> BlockRowActions {
    movingEditor.actions(for: movingEditor.visibleRows(in: store.blocks(inList: movingList.id)).first { $0.id == block.id }!)
}
check(movingEditor.appliedFocusToken == movingEditor.focus.token && !movingEditor.isMovingCaret, "No caret move is on its way before any is sent")
movingEditor.edit(movingFirst.id)
check(movingEditor.appliedFocusToken != movingEditor.focus.token && movingEditor.isMovingCaret, "A caret move is on its way once sent")
movingActions(movingFirst).onFocusApplied(movingEditor.focus.token)
check(movingEditor.appliedFocusToken == movingEditor.focus.token, "The line's text view carrying it out ends it")
movingEditor.edit(movingFirst.id, caret: 0)
check(movingEditor.appliedFocusToken != movingEditor.focus.token, "A move within the line holding the caret, as Tab's, is on its way too")
movingActions(movingSecond).onFocus()
check(movingEditor.appliedFocusToken == movingEditor.focus.token && movingEditor.focus.blockID == movingSecond.id,
    "A click into another line overtakes a move on its way")
movingActions(movingSecond).onMarkdownPrefix(.bullet)
check(movingSecond.kind == .bullet && movingEditor.focus.blockID == movingSecond.id
    && movingEditor.appliedFocusToken != movingEditor.focus.token,
    "A line turned into another kind sends the caret on to the text view that draws it")
movingEditor.commitLine()

// Only tasks fold the lines under them, and headings their sections: the
// lines that draw a caret to open them again, as the design's do.
let caretList = store.createList(title: "Folding")
let caretDocument = DocumentContext(listID: caretList.id)
let caretEditor = OutlineEditor(env: outlineEnv, document: caretDocument)
func caretRows() -> [UUID] { caretEditor.visibleRows(in: store.blocks(inList: caretList.id)).map(\.id) }
let caretHeading = store.appendBlock(kind: .heading1, text: "Kyoto", to: caretDocument)
let caretTask = store.appendBlock(kind: .task, text: "Pack", to: caretDocument)
let caretSubtask = store.insertChild(kind: .task, text: "Socks", of: caretTask, at: .last)
let caretDeeper = store.insertChild(kind: .task, text: "Wool", of: caretSubtask, at: .last)
let caretItem = store.appendBlock(kind: .bullet, text: "Shops", to: caretDocument)
let caretUnderItem = store.insertChild(kind: .bullet, text: "Tenugui", of: caretItem, at: .last)
let caretAlone = store.appendBlock(kind: .task, text: "Alone", to: caretDocument)
store.save()
store.setCollapsed(true, for: caretItem)
check(caretRows().contains(caretUnderItem.id), "A list item an older list left folded shows its lines, as it has no caret to open them")
store.setCollapsed(true, for: caretSubtask)
check(!caretRows().contains(caretDeeper.id) && caretRows().contains(caretSubtask.id), "A folded task still folds what's under it")
store.setCollapsed(false, for: caretSubtask)
store.setCollapsed(false, for: caretItem)
outlineEnv.activeDocument = caretDocument
store.setCollapsed(true, for: caretTask)
outlineEnv.pendingCommand = .collapseAll
caretEditor.receiveCommand()
check(caretHeading.isCollapsed && caretTask.isCollapsed && caretSubtask.isCollapsed && !caretDeeper.isCollapsed
    && !caretItem.isCollapsed && !caretAlone.isCollapsed,
    "Collapse All folds tasks with lines under them, folded away too, and headings with a section, and nothing else")
store.setCollapsed(true, for: caretItem)
outlineEnv.pendingCommand = .expandAll
caretEditor.receiveCommand()
check(!caretHeading.isCollapsed && !caretTask.isCollapsed && !caretSubtask.isCollapsed && !caretItem.isCollapsed,
    "Expand All opens every fold, one an older list left on a list item too")
store.setCollapsed(true, for: caretTask)
caretEditor.turn(caretTask.id, into: .bullet)
check(caretTask.kind == .bullet && !caretTask.isCollapsed && caretRows().contains(caretSubtask.id),
    "A folded task turned into a list item opens, as the design's convert makes the line anew")
store.setCollapsed(true, for: caretItem)
caretEditor.turn(caretItem.id, into: .heading2)
check(caretItem.kind == .heading2 && !caretItem.isCollapsed && caretRows().contains(caretUnderItem.id),
    "A list item an older list left folded turned into a heading shows its section, as the design's would")
store.setCollapsed(true, for: caretItem)
caretEditor.turn(caretItem.id, into: .heading1)
check(caretItem.kind == .heading1 && caretItem.isCollapsed && !caretRows().contains(caretUnderItem.id),
    "A folded heading turned into another heading stays folded, as the design's convert keeps it")
outlineEnv.activeDocument = nil

// Pasted lines each become a line of their own, as a line holds one line.
let pastedList = store.createList(title: "Pasted lines")
let pastedDocument = DocumentContext(listID: pastedList.id)
let pastedEditor = OutlineEditor(env: outlineEnv, document: pastedDocument)
func pastedTexts() -> [String] { pastedEditor.visibleRows(in: store.blocks(inList: pastedList.id)).map(\.block.text) }
let pasteTarget = store.appendBlock(kind: .task, text: "Shopping", to: pastedDocument)
store.save()
let pasteActions = pastedEditor.actions(for: pastedEditor.visibleRows(in: store.blocks(inList: pastedList.id))[0])
check(pasteActions.onPasteMultiline("- [ ] Milk\n- [ ] Eggs\n") && pastedTexts() == ["Shopping", "Milk", "Eggs"]
    && store.blocks(inList: pastedList.id).allSatisfy(\.isTask), "Copied lines ending in a break paste as tasks after the line")
check(pasteActions.onPasteMultiline("- [ ] Bread\r\n- [ ] Tea") && pastedTexts() == ["Shopping", "Bread", "Tea", "Milk", "Eggs"]
    && store.blocks(inList: pastedList.id).allSatisfy(\.isTask), "So do lines that end in “\\r\\n”")
check(pasteActions.onPasteMultiline("first\n\n  last line \t\nend")
    && Array(pastedTexts().prefix(4)) == ["Shopping", "first", "last line", "end"]
    && store.blocks(inList: pastedList.id).filter { !$0.isTask }.map(\.kind) == [.paragraph, .paragraph, .paragraph]
    && !pastedTexts().contains { $0.rangeOfCharacter(from: .newlines) != nil },
    "Text that doesn't read as lines of Markdown goes in a text line for each of its lines, trimmed as the design's commit trims")
pastedEditor.commitLine()
check(pasteTarget.text == "Shopping", "The line pasted after keeps its text")

// A fenced block comes in as one code line, the kind that keeps its breaks
// and indent; the text around it as trimmed text lines.
check(MarkdownInputRules.pasteLines("Run:\n```swift\n  let a = 1\n\n  let b = 2\n```\n  indented tail ").map(\.kind) == [.paragraph, .code, .paragraph]
    && MarkdownInputRules.pasteLines("Run:\n```swift\n  let a = 1\n\n  let b = 2\n```\n  indented tail ").map(\.text)
        == ["Run:", "  let a = 1\n\n  let b = 2", "indented tail"],
    "A fenced block pastes as one code line between trimmed text lines")
check(MarkdownInputRules.pasteLines("  ~~~\n    code\n  ~~~~\nafter").map(\.text) == ["  code", "after"],
    "An indented fence's code loses only the fence's indent, and a longer fence closes it")
check(MarkdownInputRules.pasteLines("Intro\n```\nopen to the end\n  still code").map(\.text) == ["Intro", "open to the end\n  still code"],
    "A fence left open runs to the end")
check(MarkdownInputRules.pasteLines("```a``` inline\nnext  ").map(\.kind) == [.paragraph, .paragraph]
    && MarkdownInputRules.pasteLines("```\n```\nafter").map(\.text) == ["after"],
    "Backticks inside a line open no fence, and an empty block is no line")
let fencedTarget = store.appendBlock(kind: .task, text: "Setup", to: pastedDocument)
store.save()
func pastedRows() -> [BlockRow] { pastedEditor.visibleRows(in: store.blocks(inList: pastedList.id)) }
func pastedActions(_ block: Block) -> BlockRowActions { pastedEditor.actions(for: pastedRows().first { $0.id == block.id }!) }
check(pastedActions(fencedTarget).onPasteMultiline("Run:\n```\n  let a = 1\n```\n  indented tail ")
    && pastedRows().suffix(4).map(\.block.kind) == [.task, .paragraph, .code, .paragraph]
    && pastedRows().suffix(4).map(\.block.text) == ["Setup", "Run:", "  let a = 1", "indented tail"],
    "Pasted, it's a code line, keeping its indent, between trimmed text lines")
pastedEditor.commitLine()

// Pasted lines keep to the document's rules: "> " makes text, or right under
// a pasted task its note, as Openlist content's Markdown writes one; lines
// nest only under pasted tasks and list items, two levels deep at most.
let nestedList = store.createList(title: "Nested paste")
let nestedDocument = DocumentContext(listID: nestedList.id)
let nestedEditor = OutlineEditor(env: outlineEnv, document: nestedDocument)
func nestedRows() -> [BlockRow] { nestedEditor.visibleRows(in: store.blocks(inList: nestedList.id)) }
func nestedActions(_ block: Block) -> BlockRowActions { nestedEditor.actions(for: nestedRows().first { $0.id == block.id }!) }
func nestedShape() -> [String] { nestedRows().map { "\($0.depth) \($0.block.kind.rawValue) \($0.block.text)" } }
let nestedTarget = store.appendBlock(kind: .task, text: "Trip", to: nestedDocument)
store.save()
check(nestedActions(nestedTarget).onPasteMultiline("- [ ] Parent\n  - [ ] Child\n    > note 2\\.5 kg\n    > second line\n- [ ] Next\n> Aside")
    && nestedShape() == ["0 task Trip", "0 task Parent", "1 task Child", "0 task Next", "0 paragraph Aside"]
    && nestedRows()[2].block.note == "note 2.5 kg\nsecond line" && nestedRows()[3].block.parentID == nil,
    "A note under a pasted task comes back as its note, a line back at the top goes there, and “> ” makes text")
nestedEditor.commitLine()
let nestedNext = nestedRows()[3].block
check(nestedActions(nestedNext).onPasteMultiline("- Bullet\n  > quoted\n  # Inner\n  - [ ] Under\n  - [ ] More\n    - [ ] Deep\n      - [ ] Deeper")
    && Array(nestedShape().dropFirst(3).prefix(8)) == ["0 task Next", "0 bullet Bullet", "0 paragraph quoted", "0 heading1 Inner",
                                           "0 task Under", "0 task More", "1 task Deep", "2 task Deeper"],
    "Text and a heading pasted a level in go at the top, the lines after them beside them, side by side as pasted")
nestedEditor.commitLine()
check(nestedActions(nestedRows().last!.block).onPasteMultiline("- [ ] a\n  - [ ] b\n    - [ ] c\n      - [ ] d\n    - [ ] e")
    && Array(nestedShape().suffix(6)) == ["0 paragraph Aside", "0 task a", "1 task b", "2 task c", "2 task d", "2 task e"],
    "Nothing pasted goes past two levels")
nestedEditor.commitLine()
let nestedChild = nestedRows()[2].block
let nestedLater = store.insertChild(kind: .task, text: "Later", of: nestedRows()[1].block, at: .last)
store.save()
check(nestedActions(nestedChild).onPasteMultiline("# Section\n- [ ] Item")
    && Array(nestedShape().prefix(6)) == ["0 task Trip", "0 task Parent", "1 task Child", "1 task Later", "0 heading1 Section", "0 task Item"]
    && nestedLater.parentID == nestedRows()[1].id,
    "A heading pasted after a nested line goes to the top after that line's task, which keeps its lines, and nothing goes under it")
nestedEditor.commitLine()

// Paste and Match Style of Openlist content builds its lines from the
// content, not from its Markdown, which is written for other apps: a title
// keeps its punctuation unescaped, and a task's star, labels, files and
// styling, and an image line, stay behind. Its note and completion come in.
let plainList = store.createList(title: "Plain content")
let plainDocument = DocumentContext(listID: plainList.id)
let plainEditor = OutlineEditor(env: outlineEnv, document: plainDocument)
func plainRows() -> [BlockRow] { plainEditor.visibleRows(in: store.blocks(inList: plainList.id)) }
func plainShape() -> [String] { plainRows().map { "\($0.depth) \($0.block.kind.rawValue) \($0.block.text)" } }
let plainTarget = store.appendBlock(kind: .task, text: "Errands", to: plainDocument)
store.save()
let travel = FragmentLabel(id: UUID(), name: "travel", accent: "violet")
var cleaning = FragmentBlock(id: UUID(), parentID: nil, kind: "task", text: "Pick up dry-cleaning (Tue).")
cleaning.isStarred = true
cleaning.labelIDs = [travel.id]
cleaning.note = "Ask for\n\nthe receipt"
cleaning.styles = [FragmentTextStyle(location: 0, length: 7, bold: true)]
cleaning.attachments = [FragmentAttachment(displayName: "ticket.pdf", contentType: "application/pdf",
                                           media: FragmentMedia(fileExtension: "pdf", data: Data("ticket".utf8)))]
var receipt = FragmentBlock(id: UUID(), parentID: cleaning.id, kind: "task", text: "Keep the #2 receipt")
receipt.isCompleted = true
let photo = FragmentBlock(id: UUID(), parentID: cleaning.id, kind: "image", text: "")
let aside = FragmentBlock(id: UUID(), parentID: nil, kind: "quote", text: "Closed on\nSundays")
let plainContent = DocumentFragment(roots: [cleaning.id, aside.id], blocks: [cleaning, receipt, photo, aside], labels: [travel])
check(FragmentMarkdown.render(plainContent).contains("dry\\-cleaning \\(Tue\\)\\. ⭐ #travel")
        && MarkdownInputRules.pasteLines(FragmentMarkdown.render(plainContent)).allSatisfy { $0.kind == .paragraph },
    "Its Markdown escapes the title, writes the star and label as text, and doesn't read back as lines")
let plainLines = MarkdownInputRules.pasteLines(of: plainContent)
check(plainLines.map { "\($0.depth) \($0.kind.rawValue) \($0.text)" }
        == ["0 task Pick up dry-cleaning (Tue).", "1 task Keep the #2 receipt", "0 paragraph Closed on Sundays"]
        && plainLines.map(\.isCompleted) == [false, true, false] && plainLines[0].note == "Ask for\n\nthe receipt",
    "Openlist content reads as its lines: kinds, places, plain text, completion and notes")
check(plainEditor.actions(for: plainRows()[0]).onPasteLines(plainLines)
        && plainShape() == ["0 task Errands", "0 task Pick up dry-cleaning (Tue).", "1 task Keep the #2 receipt", "0 paragraph Closed on Sundays"],
    "Pasted with Paste and Match Style, they go in after the line under the document's rules")
plainEditor.commitLine()
let plainTask = plainRows()[1].block
check(plainTask.note == "Ask for\n\nthe receipt" && !plainTask.isStarred && plainTask.labelIDs.isEmpty && plainTask.richData == nil
        && store.attachments(for: plainTask.id).isEmpty && plainRows()[2].block.isCompleted && plainTarget.text == "Errands",
    "The copy keeps its note and completion, with no star, label, file or styling")

// Text dropped on a line's row lands where the drop's indicator showed it,
// as a step of its own named for the lines it put in, and logged.
let dropList = store.createList(title: "Dropped text")
let dropDocument = DocumentContext(listID: dropList.id)
let dropEditor = OutlineEditor(env: outlineEnv, document: dropDocument)
let dropUndo = UndoManager()
dropUndo.groupsByEvent = false
dropEditor.windowUndoManager = { dropUndo }
var dropRecorded: [(edit: OutlineEdit, name: String)] = []
dropEditor.hooks.nameEdit = { edit in
    switch edit {
    case let .pasted(ids): ids.count == 1 ? "Added \(store.block(id: ids[0])?.text ?? "")" : "Added \(ids.count) lines"
    case let .edited(id): "Edited \(store.block(id: id)?.text ?? "")"
    default: nil
    }
}
dropEditor.hooks.didRecordEdit = { dropRecorded.append(($0, $1)) }
func dropRows() -> [BlockRow] { dropEditor.visibleRows(in: store.blocks(inList: dropList.id)) }
func dropShape() -> [String] { BlockTree.flatten(store.blocks(inList: dropList.id), respectCollapse: false).map { "\($0.depth) \($0.block.text)" } }
func dropID(_ text: String) -> UUID? { store.blocks(inList: dropList.id).first { $0.text == text }?.id }
func dropped(_ text: String, on block: Block, _ position: DropPosition) {
    dropUndo.beginUndoGrouping()
    dropEditor.dropText(text, on: block, position: position)
    dropUndo.endUndoGrouping()
}
let dropPack = store.appendBlock(kind: .task, text: "Pack", to: dropDocument)
let dropSocks = store.insertChild(kind: .task, text: "Socks", of: dropPack, at: .last)
let dropLater = store.appendBlock(kind: .heading1, text: "Later", to: dropDocument)
store.save()
dropped("- [ ] Passport", on: dropSocks, .before)
check(dropShape() == ["0 Pack", "1 Passport", "1 Socks", "0 Later"], "A text dropped above a line lands above it, at its depth")
check(dropRecorded.count == 1 && dropRecorded[0].edit == .pasted([dropID("Passport")!]) && dropRecorded[0].name == "Added Passport"
        && dropUndo.undoActionName == "Added Passport",
    "It's a step of its own, named for the line it put in and logged")
dropped("- [ ] Charger\n  - [ ] Cable", on: dropPack, .inside)
check(dropShape() == ["0 Pack", "1 Charger", "2 Cable", "1 Passport", "1 Socks", "0 Later"] && dropRecorded.last?.name == "Added Charger",
    "One dropped inside a line goes under it as its first lines")
store.setCollapsed(true, for: dropPack)
dropped("Notes\n- [ ] Call", on: dropPack, .inside)
check(dropShape() == ["0 Pack", "1 Charger", "2 Cable", "1 Passport", "1 Socks", "0 Notes", "0 Call", "0 Later"]
        && dropPack.isCollapsed && dropRecorded.last?.name == "Added 2 lines",
    "Lines that can't nest there land after the line and what's under it, as a line dragged there does")
dropped("- [ ] Umbrella", on: dropPack, .inside)
check(dropShape().prefix(2) == ["0 Pack", "1 Umbrella"] && !dropPack.isCollapsed && dropEditor.focus.blockID == dropID("Umbrella"),
    "A folded task a drop goes inside opens, and the caret ends the line dropped")
dropped("- [ ] First", on: dropPack, .before)
check(dropShape().first == "0 First" && dropShape()[1] == "0 Pack", "One dropped above the first line goes at the top")
// Lines that can't go as deep as the line they're dropped above go above
// the line holding it, so they still land above it.
dropped("# Section\nPlain text", on: dropSocks, .before)
check(dropShape().prefix(5) == ["0 First", "0 Section", "0 Plain text", "0 Pack", "1 Umbrella"]
        && dropShape().filter { $0.hasSuffix("Socks") } == ["1 Socks"] && dropRecorded.last?.name == "Added 2 lines",
    "A heading dropped above a subtask goes above its task")
dropUndo.undo()
check(dropID("Section") == nil && dropID("Plain text") == nil && dropShape().prefix(2) == ["0 First", "0 Pack"], "Undo takes it back")
dropped("Pack light", on: dropLater, .after)
check(dropShape().suffix(2) == ["0 Later", "0 Pack light"], "One dropped below a line lands below it")
dropUndo.undo()
check(dropID("Pack light") == nil && dropShape().suffix(1) == ["0 Later"] && dropID("First") != nil,
    "Undo takes back only that drop")
// A drop while a line is being written comes after that line's edit, a step
// of its own; the caret then ends the last line dropped.
dropRecorded.removeAll()
dropEditor.actions(for: dropRows().first { $0.id == dropSocks.id }!).onFocus()
dropEditor.actions(for: dropRows().first { $0.id == dropSocks.id }!).onChange(NSAttributedString(string: "Wool socks"))
dropped("- [ ] Hat", on: dropLater, .after)
check(dropRecorded.map(\.name) == ["Edited Wool socks", "Added Hat"] && dropEditor.focus.blockID == dropID("Hat"),
    "A drop while a line is written comes after that line's edit, and the caret ends it")
dropUndo.undo()
check(dropID("Hat") == nil && dropSocks.text == "Wool socks", "Undo takes back the drop, not the line written before it")
// Dropped on the line being written while it's still empty, it fills it.
dropEditor.appendTask()
let dropBlank = dropEditor.focus.blockID!
dropRecorded.removeAll()
dropped("- [ ] Scarf\n- [ ] Gloves", on: store.block(id: dropBlank)!, .before)
check(store.block(id: dropBlank)?.text == "Scarf" && dropShape().suffix(2) == ["0 Scarf", "0 Gloves"] && dropRecorded.isEmpty,
    "Dropped on the empty line being written, the text fills it, in that line's edit")
dropUndo.beginUndoGrouping()
dropEditor.commitLine()
dropUndo.endUndoGrouping()
check(dropRecorded.map(\.edit) == [.added(dropBlank)], "That line's edit then commits as the line added")

// Showing only tasks, no line turns into another kind it wouldn't draw, and
// Return opens a first subtask only under a task whose tasks show.
let onlyList = store.createList(title: "Tasks presentation")
let onlyDocument = DocumentContext(listID: onlyList.id)
let onlyEditor = OutlineEditor(env: outlineEnv, document: onlyDocument)
onlyEditor.tasksOnly = true
let onlyUndo = UndoManager()
onlyUndo.groupsByEvent = false
onlyEditor.windowUndoManager = { onlyUndo }
var onlyRecorded: [(edit: OutlineEdit, name: String)] = []
onlyEditor.hooks.nameEdit = { edit in
    switch edit {
    case let .pasted(ids): ids.count == 1 ? "Added \(store.block(id: ids[0])?.text ?? "")" : "Added \(ids.count) lines"
    default: nil
    }
}
onlyEditor.hooks.didRecordEdit = { onlyRecorded.append(($0, $1)) }
func onlyRows() -> [BlockRow] { onlyEditor.visibleRows(in: store.blocks(inList: onlyList.id)) }
func onlyActions(_ id: UUID) -> BlockRowActions { onlyEditor.actions(for: onlyRows().first { $0.id == id }!) }
func onlyID(_ text: String) -> UUID? { store.blocks(inList: onlyList.id).first { $0.text == text }?.id }
// One event's changes, as the window's undo manager groups them.
func onlyStep(_ body: () -> Void) {
    onlyUndo.beginUndoGrouping()
    body()
    onlyUndo.endUndoGrouping()
}
let onlyTrip = store.appendBlock(kind: .task, text: "Trip", to: onlyDocument)
let onlyNotes = store.insertChild(kind: .bullet, text: "Notes", of: onlyTrip, at: .last)
let onlyShop = store.appendBlock(kind: .task, text: "Shop", to: onlyDocument)
let onlyShops = store.insertChild(kind: .bullet, text: "Shops", of: onlyShop, at: .last)
let onlyTenugui = store.insertChild(kind: .task, text: "Tenugui", of: onlyShops, at: .last)
store.save()
onlyEditor.appendTask()
let onlyNew = onlyEditor.focus.blockID!
onlyActions(onlyNew).onSlashQuery("", NSRange(location: 0, length: 1), .zero)
check(onlyEditor.slash == nil, "Showing only tasks, “/” opens no Turn into card")
// A heading pasted into an empty task goes in after it, as a step of its
// own: the new task goes once a pasted task takes the caret, as a new line
// left empty does, with nothing to undo.
var onlyPasted = false
onlyStep { onlyPasted = onlyActions(onlyNew).onPasteMultiline("# Packing\n- [ ] Socks") }
let onlyPacking = onlyID("Packing"), onlySocks = onlyID("Socks")
check(onlyPasted && onlyPacking.flatMap(store.block(id:))?.kind == .heading1 && onlySocks.flatMap(store.block(id:))?.isTask == true
        && store.block(id: onlyNew) == nil && onlyEditor.focus.blockID == onlySocks && onlyRows().last?.id == onlySocks,
    "A heading pasted into an empty task goes in after it, and the task goes as the caret ends the pasted task")
check(onlyRecorded.map(\.edit) == [.pasted([onlyPacking!, onlySocks!])] && onlyRecorded.map(\.name) == ["Added 2 lines"]
        && onlyUndo.undoActionName == "Added 2 lines",
    "The paste is a step of its own, named for its lines and logged, not the empty line's removal")
onlyUndo.undo()
check(onlyID("Packing") == nil && onlyID("Socks") == nil && store.block(id: onlyNew) == nil && !onlyUndo.canUndo,
    "Its Undo takes back the pasted lines, with no empty task to bring back")
// With none of the pasted lines showing, the empty task keeps the caret.
onlyEditor.appendTask()
let onlyKept = onlyEditor.focus.blockID!
onlyRecorded.removeAll()
onlyStep { _ = onlyActions(onlyKept).onPasteMultiline("# Later\nSome text") }
check(store.block(id: onlyKept)?.kind == .task && onlyEditor.focus.blockID == onlyKept && onlyID("Later") != nil
        && onlyRecorded.map(\.name) == ["Added 2 lines"],
    "With none of them showing, the empty task keeps the caret, the paste still a step of its own")
onlyStep { onlyEditor.commitLine(leaving: true) }
check(store.block(id: onlyKept) == nil && onlyRecorded.count == 1, "Left empty, the task then goes with nothing to undo")
// So does text dropped on the empty task being written.
onlyEditor.appendTask()
let onlyTarget = onlyEditor.focus.blockID!
onlyRecorded.removeAll()
onlyStep { onlyEditor.dropText("# Gear\n- [ ] Tent", on: store.block(id: onlyTarget)!, position: .inside) }
check(onlyID("Gear") != nil && onlyEditor.focus.blockID == onlyID("Tent") && store.block(id: onlyTarget) == nil
        && onlyRows().last?.id == onlyID("Tent") && onlyRecorded.map(\.name) == ["Added 2 lines"],
    "Dropped on the empty task being written, a heading and task go in after it as a step of their own, and the task goes")
onlyStep { _ = onlyActions(onlyTrip.id).onReturn(4, store.attributedContent(of: onlyTrip)) }
let afterTrip = store.block(id: onlyEditor.focus.blockID!)!
check(afterTrip.parentID == nil && afterTrip.id != onlyNotes.id && onlyRows().firstIndex { $0.id == afterTrip.id } == 1,
    "Return on a task with only a list item under it adds a task beside it, as none shows under it")
onlyStep { onlyEditor.commitLine(leaving: true) }
onlyStep { _ = onlyActions(onlyShop.id).onReturn(4, store.attributedContent(of: onlyShop)) }
let underShop = store.block(id: onlyEditor.focus.blockID!)!
check(underShop.parentID == onlyShop.id && onlyRows().firstIndex { $0.id == underShop.id }
        == onlyRows().firstIndex { $0.id == onlyShop.id }.map { $0 + 1 } && onlyTenugui.parentID == onlyShops.id,
    "Return on one whose tasks show opens a first subtask")
onlyStep { onlyEditor.commitLine(leaving: true) }

// ⌘V of Openlist content after a line being written is a step of its own,
// after the line's edit, named for the lines it put in and logged.
let contentList = store.createList(title: "Content paste")
let contentDocument = DocumentContext(listID: contentList.id)
let contentEditor = OutlineEditor(env: outlineEnv, document: contentDocument)
let contentUndo = UndoManager()
contentUndo.groupsByEvent = false
contentEditor.windowUndoManager = { contentUndo }
let contentBoard = NSPasteboard(name: NSPasteboard.Name("openlist.editor-checks.content.\(UUID().uuidString)"))
defer { contentBoard.releaseGlobally() }
contentEditor.pasteboard = { contentBoard }
var contentRecorded: [(edit: OutlineEdit, name: String)] = []
contentEditor.hooks.nameEdit = { edit in
    switch edit {
    case let .pasted(ids): ids.count == 1 ? "Added “\(store.block(id: ids[0])?.text ?? "")”" : "Added \(ids.count) lines"
    case let .edited(id): "Edited “\(store.block(id: id)?.text ?? "")”"
    default: nil
    }
}
contentEditor.hooks.didRecordEdit = { contentRecorded.append(($0, $1)) }
func contentActions(_ id: UUID) -> BlockRowActions {
    contentEditor.actions(for: contentEditor.visibleRows(in: store.blocks(inList: contentList.id)).first { $0.id == id }!)
}
func contentShape() -> [String] {
    BlockTree.flatten(store.blocks(inList: contentList.id), respectCollapse: false).map { "\($0.depth) \($0.block.text)" }
}
func contentStep(_ body: () -> Void) {
    contentUndo.beginUndoGrouping()
    body()
    contentUndo.endUndoGrouping()
}
let contentMilk = store.appendBlock(kind: .task, text: "Milk", to: contentDocument)
let contentSource = store.createList(title: "Content source")
let sourceTent = store.appendBlock(kind: .task, text: "Tent", to: DocumentContext(listID: contentSource.id))
store.insertChild(kind: .task, text: "Pegs", of: sourceTent, at: .last)
store.save()
try FragmentClipboard.copy([sourceTent.id], store: store, to: contentBoard)
contentActions(contentMilk.id).onFocus()
contentActions(contentMilk.id).onChange(NSAttributedString(string: "Oat milk"))
var contentPasted = false
contentStep { contentPasted = contentActions(contentMilk.id).onPasteFragment() }
let contentTent = store.blocks(inList: contentList.id).first { $0.text == "Tent" }
check(contentPasted && contentShape() == ["0 Oat milk", "0 Tent", "1 Pegs"] && contentEditor.focus.blockID == contentTent?.id
        && contentEditor.focus.caret == 0,
    "⌘V of Openlist content goes in after the line, and its first line takes the caret")
check(contentRecorded.map(\.name) == ["Edited “Oat milk”", "Added “Tent”"] && contentRecorded.last?.edit == .pasted([contentTent!.id])
        && contentUndo.undoActionName == "Added “Tent”",
    "It's a step of its own after the line's edit, named for the line it put in and logged")
contentUndo.undo()
check(contentShape() == ["0 Oat milk"] && contentUndo.undoActionName == "Edited “Oat milk”",
    "Its Undo takes back only the pasted lines")
contentUndo.undo()
check(contentShape() == ["0 Milk"], "The line's edit is the step under it")
// Pasted in a new line left empty, it's the only step: the line goes as the
// pasted lines take the caret, with nothing to undo.
contentEditor.appendTask()
let contentBlank = contentEditor.focus.blockID!
contentRecorded.removeAll()
contentStep { _ = contentActions(contentBlank).onPasteFragment() }
check(store.block(id: contentBlank) == nil && contentShape() == ["0 Milk", "0 Tent", "1 Pegs"]
        && contentRecorded.map(\.name) == ["Added “Tent”"] && contentUndo.undoActionName == "Added “Tent”",
    "Pasted in a new empty line, the line goes as the caret moves on, and the paste is the only step")

// Tab counts the document's two levels with the lines under the line, as a
// drag or paste does, and showing only tasks, the depth the line has in the
// document rather than the one drawn. ⇧Tab steps a line out a level as the
// tasks draw it.
let levelList = store.createList(title: "Two levels")
let levelDocument = DocumentContext(listID: levelList.id)
let levelEditor = OutlineEditor(env: outlineEnv, document: levelDocument)
let levelUndo = UndoManager()
levelUndo.groupsByEvent = false
levelEditor.windowUndoManager = { levelUndo }
var levelRecorded: [OutlineEdit] = []
levelEditor.hooks.didRecordEdit = { edit, _ in levelRecorded.append(edit) }
func levelRows() -> [BlockRow] { levelEditor.visibleRows(in: store.blocks(inList: levelList.id)) }
func levelShape() -> [String] { levelRows().map { "\($0.depth) \($0.block.text)" } }
// One key's change, as the window's undo manager groups it, with the caret
// let go after it so the next one isn't that line's edit.
func levelKey(_ block: Block, backtab: Bool = false) {
    levelUndo.beginUndoGrouping()
    _ = levelEditor.actions(for: levelRows().first { $0.id == block.id }!).onTab(backtab, 0)
    levelUndo.endUndoGrouping()
    levelEditor.requestFocus(nil)
}
let levelA = store.appendBlock(kind: .task, text: "A", to: levelDocument)
let levelB = store.insertChild(kind: .task, text: "B", of: levelA, at: .last)
_ = store.insertChild(kind: .task, text: "C", of: levelB, at: .last)
let levelD = store.insertChild(kind: .task, text: "D", of: levelA, at: .last)
_ = store.insertChild(kind: .task, text: "E", of: levelD, at: .last)
store.save()
levelKey(levelD)
check(levelD.parentID == levelA.id && levelShape() == ["0 A", "1 B", "2 C", "1 D", "2 E"] && levelRecorded.isEmpty,
    "Tab leaves a line whose subtask would go past two levels where it is, and records nothing")
levelEditor.indent([levelD.id], outdent: false)
check(levelD.parentID == levelA.id && levelRecorded.isEmpty, "So does Format ▸ Indent")
store.setCollapsed(true, for: levelD)
levelKey(levelD)
check(levelD.parentID == levelA.id && levelRecorded.isEmpty, "A folded subtask counts too")
store.setCollapsed(false, for: levelD)
let levelTrip = store.appendBlock(kind: .task, text: "Trip", to: levelDocument)
let levelShops = store.insertChild(kind: .bullet, text: "Shops", of: levelTrip, at: .last)
let levelTenugui = store.insertChild(kind: .task, text: "Tenugui", of: levelShops, at: .last)
let levelFans = store.insertChild(kind: .task, text: "Fans", of: levelShops, at: .last)
let levelIdeas = store.appendBlock(kind: .bullet, text: "Ideas", to: levelDocument)
let levelOnsen = store.insertChild(kind: .task, text: "Onsen", of: levelIdeas, at: .last)
store.save()
levelEditor.tasksOnly = true
check(levelShape().suffix(4) == ["0 Trip", "1 Tenugui", "1 Fans", "0 Onsen"], "Showing only tasks, the tasks a list item holds draw a level up")
levelKey(levelFans)
check(levelFans.parentID == levelShops.id && levelRecorded.isEmpty,
    "Showing only tasks, Tab refuses a task the document holds two levels deep, however deep it's drawn")
levelKey(levelFans, backtab: true)
check(levelFans.parentID == nil && levelShape().suffix(4) == ["0 Trip", "1 Tenugui", "0 Fans", "0 Onsen"]
        && levelRecorded == [.outdented([levelFans.id])],
    "⇧Tab steps it out from under the task it's drawn under, past the list item, as one step")
levelUndo.undo()
check(levelFans.parentID == levelShops.id && levelShape().suffix(4) == ["0 Trip", "1 Tenugui", "1 Fans", "0 Onsen"],
    "Undo puts it back under the list item")
levelKey(levelTenugui, backtab: true)
check(levelShape().suffix(4) == ["0 Trip", "0 Tenugui", "1 Fans", "0 Onsen"] && levelFans.parentID == levelTenugui.id,
    "The task after it goes under it, as the design's lines after an outdented one")
levelRecorded.removeAll()
levelKey(levelOnsen, backtab: true)
check(levelOnsen.parentID == levelIdeas.id && levelRecorded.isEmpty,
    "A task no task holds is at the top level showing only tasks: ⇧Tab leaves it, and records nothing")
levelEditor.tasksOnly = false

// Move Up and Move Down go past the line beside it that shows, not a done
// task in Completed or, showing only tasks, a heading or list item between.
let moveList = store.createList(title: "Move up and down")
let moveDocument = DocumentContext(listID: moveList.id)
let moveEditor = OutlineEditor(env: outlineEnv, document: moveDocument)
let moveUndo = UndoManager()
moveUndo.groupsByEvent = false
moveEditor.windowUndoManager = { moveUndo }
var moveRecorded: [OutlineEdit] = []
moveEditor.hooks.didRecordEdit = { edit, _ in moveRecorded.append(edit) }
var moveTargets: [UUID] = []
moveEditor.hooks.commandTargets = { moveTargets }
func moveDrawn() -> [String] { moveEditor.visibleRows(in: store.blocks(inList: moveList.id)).map(\.block.text) }
func moveStored() -> [String] { BlockTree.children(of: nil, in: store.blocks(inList: moveList.id)).map(\.text) }
func moveCommand(_ command: EditorCommand, _ block: Block) {
    outlineEnv.navigator.clearSelection()
    moveTargets = [block.id]
    outlineEnv.activeDocument = moveDocument
    outlineEnv.pendingCommand = command
    moveUndo.beginUndoGrouping()
    moveEditor.receiveCommand()
    moveUndo.endUndoGrouping()
}
let moveFlights = store.appendBlock(kind: .task, text: "Book flights", to: moveDocument)
let movePack = store.appendBlock(kind: .task, text: "Pack", to: moveDocument)
let moveYen = store.appendBlock(kind: .task, text: "Buy yen", to: moveDocument)
movePack.isCompleted = true
movePack.completedAt = .now
store.save()
check(moveDrawn() == ["Book flights", "Buy yen"], "A done top-level task leaves the document for Completed")
moveCommand(.moveUp, moveYen)
check(moveDrawn() == ["Buy yen", "Book flights"] && moveStored() == ["Buy yen", "Book flights", "Pack"]
        && moveRecorded == [.moved([moveYen.id], up: true)],
    "Move Up passes the done task in Completed, so one press moves the line on screen")
moveCommand(.moveUp, moveYen)
check(moveStored() == ["Buy yen", "Book flights", "Pack"] && moveRecorded.count == 1, "At the top, Move Up does nothing and records nothing")
moveCommand(.moveDown, moveYen)
check(moveStored() == ["Book flights", "Buy yen", "Pack"] && moveRecorded.last == .moved([moveYen.id], up: false),
    "Move Down goes past the next line that shows")
moveCommand(.moveDown, moveYen)
check(moveStored() == ["Book flights", "Buy yen", "Pack"] && moveRecorded.count == 2,
    "With only a done task below, Move Down does nothing and records nothing")
moveCommand(.moveUp, movePack)
check(moveStored() == ["Book flights", "Buy yen", "Pack"] && moveRecorded.count == 2, "A line the document doesn't draw stays")
_ = store.appendBlock(kind: .heading1, text: "Later", to: moveDocument)
let moveOnsen = store.appendBlock(kind: .task, text: "Onsen", to: moveDocument)
let moveIdeas = store.appendBlock(kind: .bullet, text: "Ideas", to: moveDocument)
_ = store.insertChild(kind: .task, text: "Temple", of: moveIdeas, at: .last)
store.save()
moveEditor.tasksOnly = true
moveCommand(.moveUp, moveOnsen)
check(moveDrawn() == ["Book flights", "Onsen", "Buy yen", "Temple"] && moveStored().prefix(3) == ["Book flights", "Onsen", "Buy yen"],
    "Showing only tasks, Move Up passes the heading and the done task to go above the task drawn above")
moveCommand(.moveDown, moveOnsen)
moveCommand(.moveDown, moveOnsen)
check(moveDrawn() == ["Book flights", "Buy yen", "Temple", "Onsen"] && moveStored().last == "Onsen",
    "Move Down passes the list item whose task shows, as one step on screen")
moveEditor.tasksOnly = false

// Rows selected together, with no caret in a line, move together, as Indent
// and Outdent take them all: each past the nearest line that isn't moving,
// so they keep their order, and one held back holds back the rest.
let groupList = store.createList(title: "Move together")
let groupDocument = DocumentContext(listID: groupList.id)
let groupEditor = OutlineEditor(env: outlineEnv, document: groupDocument)
let groupUndo = UndoManager()
groupUndo.groupsByEvent = false
groupEditor.windowUndoManager = { groupUndo }
var groupRecorded: [OutlineEdit] = []
groupEditor.hooks.didRecordEdit = { edit, _ in groupRecorded.append(edit) }
var groupTargets: [UUID] = []
groupEditor.hooks.commandTargets = { groupTargets }
func groupStored() -> [String] { BlockTree.children(of: nil, in: store.blocks(inList: groupList.id)).map(\.text) }
func groupCommand(_ command: EditorCommand, _ blocks: [Block]) {
    outlineEnv.navigator.clearSelection()
    groupTargets = blocks.map(\.id)
    outlineEnv.activeDocument = groupDocument
    outlineEnv.pendingCommand = command
    groupUndo.beginUndoGrouping()
    groupEditor.receiveCommand()
    groupUndo.endUndoGrouping()
}
let groupLines = ["A", "B", "C", "D", "E"].map { store.appendBlock(kind: .task, text: $0, to: groupDocument) }
let groupSub = store.insertChild(kind: .task, text: "E1", of: groupLines[4], at: .last)
store.save()
groupCommand(.moveDown, [groupLines[1], groupLines[2]])
check(groupStored() == ["A", "D", "B", "C", "E"] && groupRecorded == [.moved([groupLines[1].id, groupLines[2].id], up: false)],
    "Move Down with two rows selected takes both past the next line, as one step")
groupUndo.undo()
check(groupStored() == ["A", "B", "C", "D", "E"], "Undo puts both back")
groupCommand(.moveUp, [groupLines[1], groupLines[3]])
check(groupStored() == ["B", "A", "D", "C", "E"] && groupRecorded.count == 2,
    "Rows apart each go up a line, keeping the line between them")
groupCommand(.moveUp, [groupLines[0], groupLines[1]])
check(groupStored() == ["B", "A", "D", "C", "E"] && groupRecorded.count == 2,
    "A row at the top holds back the one selected under it, and nothing is recorded")
groupCommand(.moveUp, [groupLines[2], groupLines[4], groupSub])
check(groupStored() == ["B", "A", "C", "E", "D"] && groupSub.parentID == groupLines[4].id
        && groupRecorded.last == .moved([groupLines[2].id, groupLines[4].id, groupSub.id], up: true),
    "A subtask selected with its task goes with it, under it")
groupCommand(.moveDown, [groupLines[3], groupLines[4]])
check(groupStored() == ["B", "A", "C", "E", "D"] && groupRecorded.count == 3,
    "At the bottom, the selected rows stay together")
// The step is named and logged for the rows that went, once they have.
groupEditor.hooks.nameEdit = { edit in
    guard case let .moved(ids, up) = edit else { return nil }
    return "Moved \(ids.count) \(up ? "up" : "down")"
}
groupCommand(.moveUp, [groupLines[1], groupLines[2]])
check(groupStored() == ["B", "C", "A", "E", "D"] && groupRecorded.last == .moved([groupLines[2].id], up: true)
        && groupUndo.undoActionName == "Moved 1 up",
    "A row held at the top holds back only the ones against it: the one apart goes, and only it is named and logged")
groupCommand(.moveUp, [groupSub, groupLines[3]])
check(groupStored() == ["B", "C", "A", "E", "D"] && groupRecorded.count == 4,
    "A row doesn't pass a task whose selected subtask is held, so the rows keep their order")
let groupSub2 = store.insertChild(kind: .task, text: "E2", of: groupLines[4], at: .last)
store.save()
groupCommand(.moveUp, [groupSub2, groupLines[3]])
check(store.orderedSiblings(of: groupSub2).map(\.text) == ["E2", "E1"] && groupStored() == ["B", "C", "A", "E", "D"]
        && groupRecorded.last == .moved([groupSub2.id], up: true),
    "A selected subtask goes up within its task, and the row after it stays rather than pass it")
groupEditor.hooks.nameEdit = { _ in nil }

// Next to a folded heading, a moved line doesn't go into the fold unseen:
// the heading whose section it, or a moved heading's lines, land in opens,
// and a heading at the folded one's level passes that section with it.
var foldTargets: [UUID] = []
func foldCase(_ title: String, _ lines: [(BlockKind, String)], folding: String) -> (OutlineEditor, UndoManager, [String: Block]) {
    let document = DocumentContext(listID: store.createList(title: title).id)
    let editor = OutlineEditor(env: outlineEnv, document: document)
    let undo = UndoManager()
    undo.groupsByEvent = false
    editor.windowUndoManager = { undo }
    editor.hooks.commandTargets = { foldTargets }
    var byText: [String: Block] = [:]
    for (kind, text) in lines { byText[text] = store.appendBlock(kind: kind, text: text, to: document) }
    store.setCollapsed(true, for: byText[folding]!)
    store.save()
    return (editor, undo, byText)
}
func foldCommand(_ command: EditorCommand, _ block: Block, in editor: OutlineEditor, undo: UndoManager) {
    outlineEnv.navigator.clearSelection()
    foldTargets = [block.id]
    outlineEnv.activeDocument = editor.document
    outlineEnv.pendingCommand = command
    undo.beginUndoGrouping()
    editor.receiveCommand()
    undo.endUndoGrouping()
}
func foldDrawn(_ editor: OutlineEditor) -> [String] {
    editor.visibleRows(in: store.blocks(inList: editor.document.listID)).map(\.block.text)
}
func foldStored(_ editor: OutlineEditor) -> [String] {
    BlockTree.children(of: nil, in: store.blocks(inList: editor.document.listID)).map(\.text)
}
let foldLines: [(BlockKind, String)] = [(.task, "A"), (.heading1, "H"), (.task, "S1"), (.paragraph, "S2"),
                                        (.heading1, "H2"), (.task, "Y")]
do {
    let (editor, undo, line) = foldCase("Fold down", foldLines, folding: "H")
    check(foldDrawn(editor) == ["A", "H", "H2", "Y"], "A folded heading draws without its section")
    foldCommand(.moveDown, line["A"]!, in: editor, undo: undo)
    check(foldDrawn(editor) == ["H", "A", "S1", "S2", "H2", "Y"] && line["H"]?.isCollapsed == false,
        "Move Down past a folded heading lands the line under it, and the heading opens so it shows")
    undo.undo()
    check(foldDrawn(editor) == ["A", "H", "H2", "Y"] && line["H"]?.isCollapsed == true,
        "Undo takes the move and the opening back as one step")
}
do {
    let (editor, undo, line) = foldCase("Fold up", foldLines, folding: "H")
    foldCommand(.moveUp, line["Y"]!, in: editor, undo: undo)
    check(foldDrawn(editor) == ["A", "H", "S1", "S2", "Y", "H2"] && line["H"]?.isCollapsed == false,
        "Move Up into the end of a folded heading's section opens it too")
}
do {
    let (editor, undo, line) = foldCase("Fold heading up", foldLines, folding: "H")
    foldCommand(.moveUp, line["H2"]!, in: editor, undo: undo)
    check(foldDrawn(editor) == ["A", "H2", "H", "S1", "S2", "Y"] && foldStored(editor) == ["A", "H2", "H", "S1", "S2", "Y"],
        "A heading moved up past a folded one opens it, as its section's lines join that heading's")
    foldCommand(.moveUp, line["H2"]!, in: editor, undo: undo)
    check(foldDrawn(editor) == ["H2", "A", "H", "S1", "S2", "Y"], "The heading still shows, so the next press moves it again")
}
do {
    let (editor, undo, line) = foldCase("Fold heading down", [(.heading1, "G"), (.heading1, "H"), (.task, "S1"),
                                                              (.heading1, "H2"), (.task, "Y")], folding: "H")
    foldCommand(.moveDown, line["G"]!, in: editor, undo: undo)
    check(foldDrawn(editor) == ["H", "G", "H2", "Y"] && foldStored(editor) == ["H", "S1", "G", "H2", "Y"]
            && line["H"]?.isCollapsed == true,
        "A heading at the folded one's level moves down past its section, which stays folded under it")
}
do {
    let (editor, undo, line) = foldCase("Fold lower heading down", [(.heading2, "G"), (.heading1, "H"), (.task, "S1"),
                                                                    (.heading1, "H2")], folding: "H")
    foldCommand(.moveDown, line["G"]!, in: editor, undo: undo)
    check(foldDrawn(editor) == ["H", "G", "S1", "H2"] && line["H"]?.isCollapsed == false,
        "A lower heading goes into the section, which opens")
}
do {
    let (editor, undo, line) = foldCase("Fold left behind", [(.heading2, "H"), (.task, "S1"), (.heading2, "G"),
                                                             (.task, "P")], folding: "H")
    foldCommand(.moveDown, line["G"]!, in: editor, undo: undo)
    check(foldDrawn(editor) == ["H", "S1", "P", "G"] && line["H"]?.isCollapsed == false,
        "A heading moved down leaves the line it passed in the folded section above, which opens")
}

// An image line's caption is written in a step of its own, named and logged.
let captionImage = store.appendBlock(kind: .image, to: moveDocument)
store.save()
moveRecorded.removeAll()
moveUndo.beginUndoGrouping()
moveEditor.setCaption(captionImage.id, to: "  Fushimi\nInari  ")
moveUndo.endUndoGrouping()
check(captionImage.mediaCaption == "Fushimi Inari" && moveRecorded == [.captioned(captionImage.id)]
        && moveUndo.undoActionName == "Edit caption",
    "A caption is kept to one trimmed line, as one named step the host logs")
moveUndo.undo()
check(captionImage.mediaCaption.isEmpty, "Undo takes the caption back")
moveUndo.redo()
check(captionImage.mediaCaption == "Fushimi Inari", "Redo writes it again")
moveEditor.setCaption(captionImage.id, to: "Fushimi Inari ")
moveEditor.setCaption(moveFlights.id, to: "Not an image")
check(moveRecorded.count == 1 && moveFlights.mediaCaption.isEmpty, "An unchanged caption, or a line that isn't an image, records nothing")
moveUndo.beginUndoGrouping()
moveEditor.setCaption(captionImage.id, to: "")
moveUndo.endUndoGrouping()
check(captionImage.mediaCaption.isEmpty && moveRecorded.count == 2, "An empty caption clears it")

// The add row's click, and the inspector's Add subtask, open a new line
// before the caption being written loses the keyboard to it: the caption
// commits as its own step, and the new line stays open with the caret.
moveEditor.appendTask()
let captionNext = moveEditor.focus.blockID
moveRecorded.removeAll()
moveUndo.beginUndoGrouping()
moveEditor.setCaption(captionImage.id, to: "Senbon torii")
moveUndo.endUndoGrouping()
check(captionNext.flatMap { store.block(id: $0) } != nil && moveEditor.focus.blockID == captionNext
        && moveEditor.isWritingLine && captionImage.mediaCaption == "Senbon torii"
        && moveRecorded == [.captioned(captionImage.id)] && moveEditor.stepUnderLine == "Edit caption",
    "A caption committed as a new line takes the caret keeps that line, open, over the caption's step")
let captionRow = moveEditor.visibleRows(in: store.blocks(inList: moveList.id)).first { $0.id == captionNext }!
moveEditor.actions(for: captionRow).onChange(NSAttributedString(string: "Buy omamori"))
moveUndo.beginUndoGrouping()
moveEditor.commitLine()
moveUndo.endUndoGrouping()
check(moveRecorded == [.captioned(captionImage.id), .added(captionRow.id)] && captionRow.block.text == "Buy omamori",
    "The new line is added as a step after the caption's")
moveUndo.undo()
check(store.block(id: captionRow.id) == nil && captionImage.mediaCaption == "Senbon torii", "Undo takes the line back first")
moveUndo.undo()
check(captionImage.mediaCaption.isEmpty, "Then the caption")

// Backspace at the start of a line right after a divider or image, with no
// kind to turn or level to lift, takes that line away, a step of its own,
// the caret staying where it is.
let ruleList = store.createList(title: "Rules")
let ruleDocument = DocumentContext(listID: ruleList.id)
let ruleEditor = OutlineEditor(env: outlineEnv, document: ruleDocument)
let ruleUndo = UndoManager()
ruleUndo.groupsByEvent = false
ruleEditor.windowUndoManager = { ruleUndo }
var ruleRecorded: [OutlineEdit] = []
ruleEditor.hooks.didRecordEdit = { edit, _ in ruleRecorded.append(edit) }
func ruleRows() -> [BlockRow] { ruleEditor.visibleRows(in: store.blocks(inList: ruleList.id)) }
func ruleBackspace(_ block: Block) -> Bool {
    ruleUndo.beginUndoGrouping()
    defer { ruleUndo.endUndoGrouping() }
    return ruleEditor.actions(for: ruleRows().first { $0.id == block.id }!).onBackspaceAtStart(store.attributedContent(of: block))
}
let rulePack = store.appendBlock(kind: .task, text: "Pack", to: ruleDocument)
let rule = store.appendBlock(kind: .divider, to: ruleDocument)
let ruleLeave = store.appendBlock(kind: .task, text: "Leave", to: ruleDocument)
let rulePhoto = store.appendBlock(kind: .image, to: ruleDocument)
let ruleHeading = store.appendBlock(kind: .heading2, text: "After", to: ruleDocument)
store.save()
check(ruleBackspace(ruleLeave) && store.block(id: rule.id) == nil && ruleLeave.text == "Leave"
        && ruleRows().map(\.id) == [rulePack.id, ruleLeave.id, rulePhoto.id, ruleHeading.id]
        && ruleRecorded == [.deleted(rule.id)] && ruleEditor.focus.blockID == ruleLeave.id && ruleEditor.focus.caret == 0,
    "Backspace at the start of a task after a divider takes the divider away, as one step, the caret staying put")
ruleUndo.undo()
check(ruleRows().map(\.id) == [rulePack.id, rule.id, ruleLeave.id, rulePhoto.id, ruleHeading.id] && ruleLeave.text == "Leave",
    "Undo puts the divider back")
check(ruleBackspace(ruleHeading) && ruleHeading.kind == .paragraph && store.block(id: rulePhoto.id) != nil,
    "A heading after an image turns into text first, as Backspace turns any heading")
check(ruleBackspace(ruleHeading) && store.block(id: rulePhoto.id) == nil && ruleHeading.text == "After",
    "Then the image above goes")
check(ruleBackspace(rulePack) && ruleRows().first?.id == rulePack.id && rulePack.text == "Pack",
    "With nothing above, the first line stays as it is")

// ← and → on a focused task fold away the lines under it and show them again.
let foldList = store.createList(title: "Folds")
let foldDocument = DocumentContext(listID: foldList.id)
let foldEditor = OutlineEditor(env: outlineEnv, document: foldDocument)
let foldParent = store.appendBlock(kind: .task, text: "Trip", to: foldDocument)
_ = store.insertChild(kind: .task, text: "Tickets", of: foldParent, at: .last)
let foldLeaf = store.appendBlock(kind: .task, text: "Water the plants", to: foldDocument)
store.save()
foldEditor.setFolded(foldParent.id, true)
check(foldParent.isCollapsed, "← folds the lines under a task away")
foldEditor.setFolded(foldParent.id, true)
check(foldParent.isCollapsed, "and again leaves it folded")
foldEditor.setFolded(foldParent.id, false)
check(!foldParent.isCollapsed, "→ shows them again")
foldEditor.setFolded(foldLeaf.id, true)
check(!foldLeaf.isCollapsed, "A task with nothing under it has nothing to fold")

// A list's composer: Return on a question is the host's, to ask Openlist,
// and the line it was typed in goes as if never typed, recording nothing.
recorded.removeAll()
nextEditor.commitLine()
recorded.removeAll()
nextEditor.hooks.willReturn = { _, text in text.hasSuffix("?") }
let linesBeforeQuestion = addedLines.count
nextEditor.appendTask()
let questionLine = store.block(id: addedLines.last!)!
let questionText = NSAttributedString(string: "what is due this week?")
nextActions(questionLine).onChange(questionText)
check(nextActions(questionLine).onReturn(questionText.length, questionText) && addedLines.count == linesBeforeQuestion + 1,
    "Return on a question is the host's: no line opens after it")
check(nextEditor.discardNewLine(questionLine.id) && store.block(id: questionLine.id) == nil && recorded.isEmpty,
    "The question's line goes as if never typed: no Added or Deleted step")
check(!nextEditor.discardNewLine(book.id) && store.block(id: book.id) != nil, "A line that was there already is never taken back")
let plainText = NSAttributedString(string: "Buy stamps")
nextEditor.appendTask()
let plainLine = store.block(id: addedLines.last!)!
check(nextEditor.isWritingNewLine(plainLine.id), "a line just added is the new line being written")
nextActions(plainLine).onChange(plainText)
check(nextActions(plainLine).onReturn(plainText.length, plainText) && addedLines.count == linesBeforeQuestion + 3,
    "Return on anything else adds the next line as before")
nextEditor.commitLine()
check(!nextEditor.isWritingNewLine(plainLine.id), "once written, it's a line like any other")
nextActions(plainLine).onFocus()
check(nextEditor.isWritingLine && !nextEditor.isWritingNewLine(plainLine.id) && !nextEditor.discardNewLine(plainLine.id),
    "clicked back into later, it's never the composer's new line again, nor taken back")
nextEditor.commitLine()
nextEditor.hooks.willReturn = { _, _ in false }

print("✅ \(checks) editor/store checks passed")
