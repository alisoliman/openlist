import AppKit
import SwiftData

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    precondition(condition(), message)
    checks += 1
}

let schema = Schema([TaskList.self, Block.self, SidebarSection.self, TaskLabel.self, Attachment.self, ActivityEvent.self, SchedulePlacement.self, WorkSession.self, CompletionRecord.self])
let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
let store = Store(context: container.mainContext)
store.context.autosaveEnabled = false
store.bootstrap()
let inbox = store.inboxList()!
let list = store.createList(title: "Work")
let preview = CaptureParse("Call mum tomorrow at 6pm #home every week").snapshot()
check(preview.title == "Call mum", "The snapshot strips the date, time, label and repeat tokens")
check(preview.date != nil && preview.includesTime && preview.recurrence != nil, "The snapshot keeps the full parsed schedule")
check(preview.labels == ["home"], "The snapshot names labels without creating them")
check(store.allLabels().isEmpty && store.blocks(inList: inbox.id).isEmpty, "A snapshot never persists tasks or labels")
let task = try store.saveCapture(CaptureSnapshot(title: "Call mum"), destinationID: list.id)
check(task.listID == list.id && task.text == "Call mum", "Capture saves to explicitly chosen destination")
let heading = store.appendBlock(kind: .heading1, text: "Notes at the end", to: .init(listID: list.id))
let nested = store.appendBlock(kind: .task, text: "Original nested task", to: .init(listID: list.id, rootBlockID: task.id))
let storedOrder = [task, heading, nested].map { ($0.id, $0.parentID, $0.sortIndex) }
let appended = try store.saveCapture(CaptureSnapshot(title: "Alphabetically first"), destinationID: list.id)
check(appended.listID == list.id && appended.parentID == nil && appended.sortIndex > heading.sortIndex,
      "A capture goes at the end of its list's document, whatever the list's sort, as the design's does")
check(zip([task, heading, nested], storedOrder).allSatisfy { block, snapshot in
    block.id == snapshot.0 && block.parentID == snapshot.1 && block.sortIndex == snapshot.2
}, "Appending leaves the document's hierarchy and indices untouched")
let later = try store.saveCapture(CaptureSnapshot(title: "Later capture"), destinationID: list.id)
check(later.parentID == nil && later.sortIndex > appended.sortIndex,
      "Captures follow each other in the order they were made")
check(task.dueDate == nil && task.recurrence == nil && task.labelIDs.isEmpty, "Capture saves only what its snapshot holds")
let foldedList = store.createList(title: "Folded end")
let foldedDocument = DocumentContext(listID: foldedList.id)
let chapter = store.appendBlock(kind: .heading1, text: "Chapter", to: foldedDocument)
let earlier = store.appendBlock(kind: .heading2, text: "Earlier", to: foldedDocument)
let lastSection = store.appendBlock(kind: .heading2, text: "Last", to: foldedDocument)
_ = store.appendBlock(kind: .task, text: "Inside", to: foldedDocument)
for heading in [chapter, earlier, lastSection] { heading.isCollapsed = true }
store.save()
check(Set(store.foldedSections(atEndOf: foldedList.id).map(\.id)) == [chapter.id, lastSection.id],
      "The folded headings a capture goes under are the last one's and those of a higher level above it")
let unfolded = try store.saveCapture(CaptureSnapshot(title: "Shows"), destinationID: foldedList.id)
check(unfolded.parentID == nil && !chapter.isCollapsed && !lastSection.isCollapsed && earlier.isCollapsed
      && store.foldedSections(atEndOf: foldedList.id).isEmpty,
      "A capture under folded headings opens them, so it shows wherever the list is opened, and leaves the others folded")

do {
    let sectionList = store.createList(title: "Section capture")
    let document = DocumentContext(listID: sectionList.id)
    let heading = store.appendBlock(kind: .heading1, text: "Before we go", to: document)
    let existing = store.appendBlock(kind: .task, text: "Book a room", to: document)
    let note = store.appendBlock(kind: .paragraph, text: "Bring the confirmation.", to: document)
    let subheading = store.appendBlock(kind: .heading2, text: "Packing", to: document)
    let packingTask = store.appendBlock(kind: .task, text: "Pack a charger", to: document)
    let nextHeading = store.appendBlock(kind: .heading1, text: "At the hotel", to: document)
    let first = try store.saveCapture(.init(title: "Print the confirmation"), destinationID: sectionList.id, headingID: heading.id)
    let second = try store.saveCapture(.init(title: "Check in online"), destinationID: sectionList.id, headingID: heading.id)
    let expected = [heading, existing, note, first, second, subheading, packingTask, nextHeading].map(\.id)
    check(BlockTree.children(of: nil, in: store.blocks(inList: sectionList.id)).map(\.id) == expected,
          "Successive section captures go after its direct rows and before the next heading, including a subheading")
    check([first, second].allSatisfy { $0.parentID == nil && $0.listID == sectionList.id },
          "A section capture is a root task in its list")

    let otherRows = store.blocks(inList: list.id).map(\.id)
    do {
        _ = try store.saveCapture(.init(title: "Wrong section"), destinationID: list.id, headingID: heading.id)
        preconditionFailure("A heading from another list should reject section capture")
    } catch {
        check(store.blocks(inList: list.id).map(\.id) == otherRows
              && BlockTree.children(of: nil, in: store.blocks(inList: sectionList.id)).map(\.id) == expected
              && store.blocks(inList: inbox.id).isEmpty,
              "A rejected section capture leaves both lists and Inbox alone")
    }
}

let parsed = try store.saveCapture(preview, destinationID: nil)
check(parsed.listID == inbox.id && parsed.dueDate == preview.date && parsed.includesTime, "Inbox fallback preserves exact preview schedule")
check(parsed.recurrence != nil && store.labels(for: parsed).map(\.name) == ["home"], "Capture persists labels and recurrence")
check(store.recentActivity().filter { $0.blockID == parsed.id && $0.kind == .created }.count == 1, "Capture emits one creation event")
let labelOnly = CaptureParse("#home").snapshot()
check(labelOnly.title.isEmpty && labelOnly.labels == ["home"], "Label-only input has no title for Return to save")
let literal = CaptureParse("Call tomorrow", parsesDates: false).snapshot()
check(literal.title == "Call tomorrow" && literal.date == nil, "Disabled detection preserves literal date words")
let today = CaptureParse("Call mum").snapshot(dueToday: true)
check(today.date == Calendar.current.startOfDay(for: .now) && !today.includesTime, "A capture for today is due today when it names no date")
let named = CaptureParse("Call mum next week").snapshot(dueToday: true)
check(named.date.map { NXFormat.dayOffset($0) > 0 } == true, "A date in the text wins over today")
check(CaptureParse("Plan #Trip").snapshot(labels: ["trip", "work"]).labels == ["trip", "work"],
      "A label screen's label joins the text's without doubling")
let before = store.blocks(inList: list.id).count
list.isArchived = true
store.save()
do {
    _ = try store.saveCapture(preview, destinationID: list.id)
    preconditionFailure("Archived destination should reject capture")
} catch {
    check(store.blocks(inList: list.id).count == before, "Rejected capture does not create a task")
}
do {
    _ = try store.saveCapture(CaptureParse("   ").snapshot(), destinationID: nil)
    preconditionFailure("Whitespace capture should fail")
} catch {
    check(store.blocks(inList: inbox.id).count == 1, "Empty draft does not create a task")
}
let undo = UndoManager()
undo.groupsByEvent = false
let target = store.createList(title: "Triage")
let planningDate = Date.now
let plannedCapture = try store.saveCapture(CaptureSnapshot(title: "Review integration"),
                                         destinationID: target.id, selectedForDay: planningDate)
check(plannedCapture.selectedForDay == Calendar.current.startOfDay(for: planningDate), "Calendar capture preserves its planning day")
check(plannedCapture.dueDate == nil, "Planning a captured task does not invent a due date")
check(!store.context.hasChanges, "Calendar capture persists planning intent in the capture transaction")
check(task.selectedForDay == nil, "Ordinary capture leaves calendar selection unchanged")
undo.beginUndoGrouping()
store.undoableEditorEdit(in: Set([inbox.id, target.id]), name: "Move Inbox task", undoManager: undo) {
    store.moveToList(parsed, list: target)
}
undo.endUndoGrouping()
check(parsed.listID == target.id, "Inbox move files the task")
undo.undo()
check(parsed.listID == inbox.id, "Undo returns moved task to Inbox")
undo.beginUndoGrouping()
store.undoableEditorEdit(in: inbox.id, name: "Schedule Inbox task", undoManager: undo) {
    store.setDueDate(nil, for: parsed)
}
undo.endUndoGrouping()
undo.undo()
check(parsed.dueDate == preview.date && parsed.includesTime, "Undo restores original scheduling precision")

// Capture tints exactly what it saves: the date parser's phrases, with the
// design's label, priority and estimate tokens kept out of its reach.
let captureReference = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 3, hour: 10))!
func kinds(_ parse: CaptureParse) -> [String] { parse.marks.map { "\($0.kind.rawValue):\($0.raw)" } }
let design = CaptureParse("Pay deposit friday 6pm #travel ~15m", reference: captureReference)
check(kinds(design) == ["date:friday", "time:6pm", "label:#travel", "estimate:~15m"], "Design example tints each token")
check(design.title == "Pay deposit" && design.schedule?.includesTime == true, "Design example saves its title and time")
let wider = CaptureParse("Plan trip next weekend !high", reference: captureReference)
check(kinds(wider) == ["date:next weekend", "priority:!high"], "Phrases only the date parser knows are tinted too")
check(wider.schedule?.date == DateParser.parse("Plan trip next weekend", reference: captureReference).date,
      "The tinted phrase is the date that saves")
check(kinds(CaptureParse("Renew passports in two weeks", reference: captureReference)) == ["date:in two weeks"],
      "Spelled-out offsets are tinted")
check(kinds(CaptureParse("pay rent friday", reference: captureReference)) == ["date:friday"],
      "A space the phrase took with it stays plain")
let literalParse = CaptureParse("Call friday 6pm #home", parsesDates: false, reference: captureReference)
check(kinds(literalParse) == ["label:#home"] && literalParse.schedule == nil && literalParse.title == "Call friday 6pm",
      "With dates off, date words are neither tinted nor saved")
let labelWord = CaptureParse("Plan #friday", reference: captureReference)
check(kinds(labelWord) == ["label:#friday"] && labelWord.schedule == nil, "A label is never read as a date")
check(CaptureParse("meet by friday #work", reference: captureReference).title == "meet", "Dangling joiners go with the date")
for (text, title) in [("buy milk tomorrow", "buy milk"), ("call mum tomorrow at 6pm", "call mum"), ("standup at 9:30am", "standup"),
                      ("pay rent in 3 days", "pay rent"), ("submit report on friday", "submit report"),
                      ("water plants every 2 days", "water plants"), ("call at 9 p.m.", "call"), ("dinner tonight", "dinner"),
                      ("plan the offsite next week", "plan the offsite"), ("upgrade to swift 6.2", "upgrade to swift 6.2"),
                      ("plain task with no date", "plain task with no date")] {
    let parsed = CaptureParse(text, reference: captureReference).title
    check(parsed == title, "“\(text)” saves as “\(title)”, got “\(parsed)”")
}
let dateOnly = CaptureParse("tomorrow", reference: captureReference)
check(dateOnly.title.isEmpty && dateOnly.schedule?.date != nil, "A date typed before any title already previews")
let designWeek = CaptureParse("Offsite next week", reference: captureReference)
check(designWeek.title == "Offsite" && Calendar.current.component(.day, from: designWeek.schedule!.date!) == 8,
      "next week is next Monday")
check(!(CaptureParse("Dinner tonight", reference: captureReference).schedule?.includesTime ?? true), "tonight has no time")

// The card's chips follow the typed tokens, as the design's capChips.
func chipLabels(_ text: String, forToday: Bool = false) -> [String] {
    let parse = CaptureParse(text, reference: captureReference)
    // As `snapshot(dueToday:)` makes it, on the reference day.
    var preview = parse.snapshot()
    if forToday, preview.date == nil { preview.date = NXFormat.day(offset: 0, now: captureReference) }
    return parse.chips(for: preview, forToday: forToday, now: captureReference).map(\.label)
}
func captureDate(_ offset: Int) -> String {
    NXFormat.day(offset: offset, now: captureReference).formatted(.dateTime.weekday(.abbreviated).day())
}
/// A day's chip: its label, then its distance, or its date where the label
/// already names the distance.
func captureDay(_ offset: Int) -> String {
    let date = NXFormat.day(offset: offset, now: captureReference)
    let context = (-1...1).contains(offset) ? captureDate(offset) : NXFormat.relativeDay(date, now: captureReference)
    return "\(NXFormat.dueLabel(date, now: captureReference)) · \(context)"
}
check(chipLabels("Pay deposit friday 6pm #travel ~15m") == [captureDay(2), "18:00", "travel", "15m estimate"],
      "The design's example chips its tokens with the day's distance")
check(chipLabels("#travel !high pay deposit friday 6pm") == ["travel", "High", captureDay(2), "18:00"],
      "Chips come in the order the tokens were typed")
check(chipLabels("Call mum today") == ["Today · \(captureDate(0))"]
      && chipLabels("Call mum tomorrow") == ["Tomorrow · \(captureDate(1))"],
      "A typed today or tomorrow gives its date, rather than naming its distance twice")
check(NXFormat.typedDay(NXFormat.day(offset: -1, now: captureReference), now: captureReference)
      == "Yesterday · \(captureDate(-1))", "A typed yesterday gives its date too")
check(NXFormat.relativeDay(NXFormat.day(offset: -1, now: captureReference), now: captureReference) == "yesterday"
      && NXFormat.relativeDay(NXFormat.day(offset: -3, now: captureReference), now: captureReference) == "3 days ago",
      "A past day reads as people say it, never \"1 days ago\"")
let yesterdayMorning = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0,
                                             of: NXFormat.day(offset: -1, now: captureReference))!
let thisEvening = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: captureReference)!
check(NXFormat.relative(yesterdayMorning, now: thisEvening) == "yesterday",
      "Done yesterday morning is yesterday this evening, not 2 days ago")
check(NXFormat.relative(thisEvening.addingTimeInterval(-3590), now: thisEvening) == "1 h ago"
      && NXFormat.relative(thisEvening.addingTimeInterval(-600), now: thisEvening) == "10 min ago",
      "Never \"60 min ago\"")
check(chipLabels("Call mum 6pm") == ["18:00"], "A time alone shows only its time")
check(chipLabels("Call mum 6pm", forToday: true) == ["Today", "18:00"], "Capture for Today leads with Today")
check(chipLabels("Call mum", forToday: true) == ["Today"] && chipLabels("Call mum").isEmpty,
      "Only capture for Today shows a day nobody typed")
check(chipLabels("Call mum 9am") == [captureDay(1), "09:00"], "A time already past shows the day it saves")
check(chipLabels("Stretch every day") == ["every day"], "A repeat starting today shows only the repeat")
check(chipLabels("Standup every monday") == [captureDay(5), "every monday"],
      "A repeat whose first day isn't today shows the day it saves")
check(chipLabels("Plan friday #work", forToday: true) == [captureDay(2), "work"], "A typed day stands in for Today")
// Only chips of typed tokens pop in, as the design's `fresh` capture chips: its Today is simply there.
func chipsTyped(_ text: String, forToday: Bool = false) -> [Bool] {
    let parse = CaptureParse(text, reference: captureReference)
    var preview = parse.snapshot()
    if forToday, preview.date == nil { preview.date = NXFormat.day(offset: 0, now: captureReference) }
    return parse.chips(for: preview, forToday: forToday, now: captureReference).map(\.typed)
}
check(chipsTyped("Call mum 6pm", forToday: true) == [false, true], "Capture for Today's own Today chip isn't typed")
check(chipsTyped("Call mum today", forToday: true) == [true] && chipsTyped("Call mum 9am") == [true, true],
      "A typed day, and the day a typed time saves, come from typing")

// An `@` names a list, the longest name it can be: it's tinted, filed into
// and left out of the title. A name nobody has, or an address, stays text.
let japanID = UUID(), japanTripID = UUID(), homeID = UUID(), todayListID = UUID()
let namedLists = [(id: japanID, name: "Japan"), (id: japanTripID, name: "Japan trip"), (id: homeID, name: "Home")]
func listed(_ text: String, literals: Set<String> = []) -> CaptureParse {
    CaptureParse(text, reference: captureReference, lists: namedLists, literals: literals)
}
let flights = listed("Book flights @Japan trip friday")
check(flights.listID == japanTripID && flights.listName == "Japan trip" && flights.title == "Book flights"
      && kinds(flights) == ["list:@Japan trip", "date:friday"], "An @ token names the longest list it can")
check(listed("Book flights @japan").listID == japanID && listed("Book flights @JAPAN TRIP").listID == japanTripID,
      "A list's name is matched whatever its case")
check(listed("Email bob@home.com").listID == nil && listed("Email bob@home.com").title == "Email bob@home.com",
      "An address isn't a list")
check(listed("Tidy @Homework").listID == nil && listed("Tidy @Homework").title == "Tidy @Homework",
      "A name runs to a space, the end or punctuation")
check(listed("Fix the tap @Home, first thing").listID == homeID && listed("Fix the tap @Home, first thing").title == "Fix the tap, first thing",
      "Punctuation ends a name, and keeps its place in the title")
check(listed("Buy milk to @Home").title == "Buy milk" && listed("Buy milk to @Home #errands").title == "Buy milk",
      "A dangling to before a list ending the line goes with it")
check(listed("Log in @Home").title == "Log in" && listed("Go to @Home depot").title == "Go to depot",
      "Words that aren't a joiner before the list stay")
let twoLists = listed("Plan @Home and @Japan")
check(twoLists.listID == homeID && twoLists.title == "Plan and @Japan", "Only the first list token counts")
let todayList = CaptureParse("Standup notes @Today", reference: captureReference, lists: [(id: todayListID, name: "Today")])
check(todayList.listID == todayListID && todayList.schedule == nil, "A list's name is never read as a date")
check(CaptureParse("Book flights @Japan trip").listID == nil, "Without lists to name, @ is text")
let listChips = flights.chips(for: flights.snapshot(), forToday: false, now: captureReference)
check(listChips.map(\.kind) == [.list, .day] && listChips[0].label == "Japan trip" && listChips[0].raw == "@Japan trip",
      "The list token has its chip, in the order typed")

// A token kept as text is read as plain words wherever it's typed.
let sunCream = listed("Buy sun cream")
check(sunCream.schedule != nil && sunCream.title == "Buy cream", "A weekday's short name is read as a day")
let keptSun = listed("Buy sun cream", literals: [CaptureParse.literal("sun")])
check(keptSun.schedule == nil && keptSun.title == "Buy sun cream" && keptSun.marks.isEmpty, "Kept as text, it stays in the title")
check(listed("Buy SUN cream and sun hat", literals: ["sun"]).schedule == nil, "Every time it's typed, whatever its case")
check(listed("Order sun cream friday", literals: ["sun"]).schedule.map { NXFormat.dayOffset($0.date!, now: captureReference) } == 2,
      "Other dates are still read")
let keptTime = listed("Call at 6pm tomorrow", literals: [CaptureParse.literal("6pm")])
check(keptTime.schedule?.includesTime == false && keptTime.title == "Call at 6pm", "A time kept as text leaves the day")
let keptLabel = listed("Fix #42 crash", literals: ["#42"])
check(keptLabel.labels.isEmpty && keptLabel.title == "Fix #42 crash", "A label kept as text is words")
let keptPriority = listed("Say !high to Mika", literals: ["!high"])
check(keptPriority.priority == nil && keptPriority.title == "Say !high to Mika", "So is a priority")
let keptList = listed("Tidy @Home office", literals: [CaptureParse.literal("@Home")])
check(keptList.listID == nil && keptList.title == "Tidy @Home office", "And a list")
let designChips = design.chips(for: design.snapshot(), forToday: false, now: captureReference)
check(designChips.map(\.raw) == ["friday", "6pm", "#travel", "~15m"], "Each typed chip knows the words that brought it")
let todayChips = CaptureParse("Call mum 6pm", reference: captureReference).chips(
    for: CaptureParse("Call mum 6pm", reference: captureReference).snapshot(dueToday: true), forToday: true, now: captureReference)
check(todayChips.first?.raw == nil, "Today, which nothing typed, has no words to keep")

// A capture's note goes with it, without trailing space.
var noted = CaptureSnapshot(title: "Read the article")
noted.note = "https://example.com/story\n\n  "
let withNote = try store.saveCapture(noted, destinationID: nil)
check(withNote.note == "https://example.com/story", "A capture saves its note")

// A capture line over an existing task: a title replaces it, what it names
// joins or replaces it, and what it doesn't name stays.
let existing = try store.saveCapture(CaptureSnapshot(title: "Old title", priority: .low), destinationID: nil)
check(store.applyCapture(CaptureParse("Book the ryokan friday #travel ~30m", reference: captureReference).snapshot(), to: existing),
      "Applying a line reports a change")
check(existing.text == "Book the ryokan" && existing.dueDate.map { NXFormat.dayOffset($0, now: captureReference) } == 2
      && store.labels(for: existing).map(\.name) == ["travel"] && existing.schedulingEstimateMinutes == 30 && existing.priority == .low,
      "Title, day, label and estimate are written; the priority it didn't name stays")
check(store.applyCapture(CaptureParse("!high", reference: captureReference).snapshot(), to: existing)
      && existing.text == "Book the ryokan" && existing.priority == .high, "Tokens alone only add to the task")
check(!store.applyCapture(CaptureParse("#travel", reference: captureReference).snapshot(), to: existing),
      "A line that changes nothing says so")

// Undoing a capture erases the task outright: no Trash entry and no history.
let undoList = store.createList(title: "Undo target")
let captured = try store.saveCapture(CaptureParse("Book ryokan tomorrow #travel").snapshot(), destinationID: undoList.id)
let capturedID = captured.id
let capturedFields = BackupBlock(captured)
let trashBefore = try store.trashEntries().count
guard let discarded = store.discardCapturedTask(id: capturedID) else { preconditionFailure("A fresh capture can be discarded") }
check(store.block(id: capturedID) == nil && store.blocks(inList: undoList.id).isEmpty, "Discarding a capture removes the task")
let trashAfterDiscard = try store.trashEntries().count
check(trashAfterDiscard == trashBefore, "Discarding a capture leaves nothing in Trash")
check(store.recentActivity().allSatisfy { $0.blockID != capturedID }, "Discarding a capture leaves no history")
check(!store.context.hasChanges, "Discarding a capture is saved")
let restored = store.restoreDiscardedTask(discarded)
check(restored?.id == capturedID && store.block(id: capturedID) != nil, "Redo brings back the same task")
check(restored.map(BackupBlock.init) == capturedFields, "Redo brings back every field")
check(store.recentActivity().filter { $0.blockID == capturedID && $0.kind == .created }.count == 1, "Redo logs the task as created again")
check(store.restoreDiscardedTask(discarded) == nil, "Redo never duplicates a task that is back")
_ = store.appendBlock(kind: .task, text: "Subtask", to: .init(listID: undoList.id, rootBlockID: capturedID))
store.save()
check(store.discardCapturedTask(id: capturedID) == nil && store.block(id: capturedID) != nil,
      "A capture that gained subtasks is left for Trash rather than erased")

// Undoing New list erases it too while it is still empty.
let newList = store.createList(title: "Untitled list")
let newListID = newList.id
guard let discardedList = store.discardCreatedList(id: newListID) else { preconditionFailure("An empty new list can be discarded") }
let trashAfterListDiscard = try store.trashEntries().count
check(store.list(id: newListID) == nil && trashAfterListDiscard == trashBefore, "Discarding a new list leaves nothing in Trash")
check(store.recentActivity().allSatisfy { $0.listID != newListID }, "Discarding a new list leaves no history")
check(store.restoreDiscardedList(discardedList)?.id == newListID && store.list(id: newListID)?.title == "Untitled list",
      "Redo brings back the same list")
check(store.discardCreatedList(id: undoList.id) == nil && store.list(id: undoList.id) != nil,
      "A list with content is left for Trash rather than erased")

// A read-only on-disk fixture exercises a real save failure after insertion.
let fixtureURL = FileManager.default.temporaryDirectory.appending(path: "capture-failure-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: fixtureURL, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: fixtureURL) }
let diskURL = fixtureURL.appending(path: "Capture.store")
let writable = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: diskURL, cloudKitDatabase: .none)])
let seedStore = Store(context: writable.mainContext)
seedStore.bootstrap()
let readonly = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: diskURL, allowsSave: false, cloudKitDatabase: .none)])
let failingStore = Store(context: readonly.mainContext)
failingStore.context.autosaveEnabled = false
let readonlyInbox = failingStore.inboxList()!
do {
    _ = try failingStore.saveCapture(CaptureParse("Preserve draft tomorrow #failure-label").snapshot(), destinationID: readonlyInbox.id)
    preconditionFailure("Read-only capture must fail")
} catch {
    check(failingStore.blocks(inList: readonlyInbox.id).isEmpty, "Failed persistence rolls back the inserted task")
    check(failingStore.allLabels().isEmpty, "Failed persistence rolls back new labels")
    check(failingStore.recentActivity().isEmpty, "Failed persistence rolls back creation events")
    check(!failingStore.context.hasChanges, "Failed capture leaves no records awaiting accidental autosave")
}

// The tray and Changes name a date change by one rule, so it reads the same after a relaunch.
let setAt = NXFormat.day(offset: 0)
let evening = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: setAt)!
let tomorrowEvening = NXFormat.day(NXFormat.day(offset: 1, now: setAt), at: evening)
check(NXFormat.dueChange(tomorrowEvening, includesTime: true, from: evening, oldIncludesTime: true, now: setAt) == "Tomorrow",
      "A timed task moved to another day keeps its time unnamed, as the design's date pills name only the day")
check(NXFormat.dueChange(evening.addingTimeInterval(3600), includesTime: true, from: evening, oldIncludesTime: true, now: setAt) == "Today 19:00",
      "A new time is named with its day")
check(NXFormat.dueChange(evening, includesTime: true, from: setAt, oldIncludesTime: false, now: setAt) == "Today 18:00",
      "A time set on a task that had none is named")
check(NXFormat.dueChange(NXFormat.day(offset: 1, now: setAt), includesTime: false, from: evening, oldIncludesTime: true, now: setAt) == "Tomorrow",
      "A day without a time is named as the day")
check(NXFormat.dueChange(tomorrowEvening, includesTime: true, from: evening, oldIncludesTime: true, now: tomorrowEvening) == "Today",
      "A date change is named as of when it was made")

// The Schedule popover writes days and times as the app does: its Reminder
// header as the pill that opens it, in the Due row's words, a typed phrase as
// capture's chips, and a far day with its year, so a yearly repeat's next
// days tell apart.
let morning = Calendar.current.date(bySettingHour: 9, minute: 5, second: 0, of: NXFormat.day(offset: 2, now: setAt))!
check(NXFormat.dueAndClock(morning, now: setAt) == "\(NXFormat.dueLabel(morning, now: setAt)) 09:05",
      "A reminder reads as the details' reminder chip, its day and a 24-hour time")
check(NXFormat.typedSchedule(morning, includesTime: true, repeat: "Every week", now: setAt)
      == "\(NXFormat.typedDay(morning, now: setAt)) · 09:05 · Every week"
      && NXFormat.typedDay(morning, now: setAt) == "\(NXFormat.dueLabel(morning, now: setAt)) · in 2 days",
      "A typed phrase previews as capture's day, time and repeat chips")
check(NXFormat.typedSchedule(morning, includesTime: false, now: setAt) == NXFormat.typedDay(morning, now: setAt),
      "A phrase with no time or repeat previews its day alone")
let nextYear = Calendar.current.date(byAdding: .year, value: 1, to: morning)!
check(NXFormat.dayLabel(nextYear, now: setAt) == nextYear.formatted(.dateTime.day().month(.abbreviated).year())
      && NXFormat.dayLabel(nextYear, now: setAt) != NXFormat.dueLabel(nextYear, now: setAt),
      "A day in another year past the week names its year")
check(NXFormat.dueAndClock(nextYear, now: setAt) == "\(NXFormat.dueLabel(nextYear, now: setAt)) 09:05"
      && NXFormat.moment(nextYear, now: setAt) == "\(NXFormat.dayLabel(nextYear, now: setAt)) 09:05",
      "The Reminder pill reads a far reminder as the Due row does, with no year; history names it")
let todayMorning = Calendar.current.date(bySettingHour: 9, minute: 5, second: 0, of: setAt)!
check(NXFormat.dueAndClock(todayMorning, now: setAt) == "Today 09:05"
      && NXFormat.dueAndClock(todayMorning, inSentence: true, now: setAt) == "today 09:05"
      && NXFormat.dueAndClock(morning, inSentence: true, now: setAt) == NXFormat.dueAndClock(morning, now: setAt),
      "In a sentence only the relative days of a reminder go lower case")
check(NXFormat.reminds(at: todayMorning, atDueTime: false, now: setAt) == "Reminds you today 09:05"
      && NXFormat.reminds(at: morning, atDueTime: true, now: setAt)
          == "Reminds you at the due time, \(NXFormat.dueAndClock(morning, now: setAt))",
      "The Reminder tab says when it reminds you, and that it's the due time for a timed task with no reminder of its own")
check(NXFormat.atDueTime(morning, now: setAt) == "At the due time · \(NXFormat.dueAndClock(morning, now: setAt))"
      && NXFormat.atDueTime(todayMorning, now: setAt) == "At the due time · Today 09:05",
      "The Reminder tab's header names the due time a timed task with no reminder of its own reminds you at")
check(NXFormat.dayLabel(morning, now: setAt) == NXFormat.dueLabel(morning, now: setAt)
      && NXFormat.dayLabel(NXFormat.day(offset: 1, now: setAt), now: setAt) == "Tomorrow",
      "A day this year, or within the week, reads as its due chip")
// Mid-year, so no day checked falls in another year whenever this runs.
func noon(_ year: Int, _ month: Int, _ day: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}
let midYear = noon(2026, 6, 15)
for (date, offset) in [(noon(2026, 6, 22), 7), (noon(2026, 6, 30), 15), (noon(2026, 12, 20), 188), (noon(2026, 1, 10), -156)] {
    check(NXFormat.dayOffset(date, now: midYear) == offset
          && NXFormat.dayLabel(date, now: midYear) == date.formatted(.dateTime.day().month(.abbreviated))
          && NXFormat.dayLabel(date, now: midYear) == NXFormat.dueLabel(date, now: midYear),
          "A day this year past the week, ahead or gone, reads as its due chip, with no year")
}
for date in [noon(2027, 6, 30), noon(2025, 12, 20)] {
    check(NXFormat.dayLabel(date, now: midYear) == date.formatted(.dateTime.day().month(.abbreviated).year()),
          "A day in the next year or the last names its year")
}
let newYearsEve = noon(2026, 12, 31)
check(NXFormat.dayLabel(noon(2027, 1, 1), now: newYearsEve) == "Tomorrow", "Tomorrow in the next year is still Tomorrow")
check(NXFormat.dayLabel(noon(2027, 1, 3), now: newYearsEve) == NXFormat.dueLabel(noon(2027, 1, 3), now: newYearsEve)
      && NXFormat.dayLabel(noon(2026, 12, 31), now: noon(2027, 1, 1)) == "Yesterday",
      "A day within the week across the new year reads as its due chip")
// One way to write a moment: the day pills', the Reminder pill's and
// history's words are MomentText's, with or without the year and time.
for (date, now) in [(noon(2026, 6, 16), midYear), (noon(2026, 6, 22), midYear), (noon(2027, 6, 30), midYear),
                    (noon(2025, 12, 20), midYear), (noon(2027, 1, 3), newYearsEve), (nextYear, setAt)] {
    check(NXFormat.dayLabel(date, now: now) == NXFormat.moment(date, includesTime: false, now: now)
          && NXFormat.dayLabel(date, now: now) == MomentText.day(date, now: now, year: true)
          && NXFormat.moment(date, now: now) == "\(NXFormat.dayLabel(date, now: now)) \(NXFormat.clock(date))"
          && NXFormat.dueAndClock(date, now: now) == "\(NXFormat.dueLabel(date, now: now)) \(NXFormat.clock(date))",
          "A day and a moment read the same wherever the app writes them")
}

// Saved history writes its due dates in the app's words, as of today unless
// the screen passes its own, as Changes names them as of the change.
func state(_ due: Date?, timed: Bool) -> TaskActivityState {
    TaskActivityState(title: "Pay rent", dueDate: due, includesTime: timed, isCompleted: false, listID: nil,
                      listTitle: "Home", listIcon: "", occurrenceID: UUID())
}
let appWords: (Date, Bool) -> String = { NXFormat.moment($0, includesTime: $1, now: midYear) }
let rescheduled = TaskActivityChange(before: state(noon(2026, 6, 16), timed: false),
                                     after: state(Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: noon(2026, 6, 30))!, timed: true))
check(ActivityEvent.recordedDetail(.scheduled, detail: "", change: rescheduled, dateText: appWords)
      == "Tomorrow → \(NXFormat.dueLabel(noon(2026, 6, 30), now: midYear)) 09:00",
      "A rescheduled day reads as the row's due chips, its time 24-hour")
check(ActivityEvent.recordedDetail(.scheduled, detail: "", change: rescheduled)
      == "\(NXFormat.moment(noon(2026, 6, 16), includesTime: false)) → \(NXFormat.moment(rescheduled.after!.dueDate!))",
      "Without words of its own, history writes the app's moment, as of today")
var completion = TaskActivityChange(before: state(noon(2025, 12, 20), timed: false), after: state(noon(2027, 6, 30), timed: false))
completion.completionID = UUID()
completion.completedDueDate = noon(2025, 12, 20)
completion.advancesOccurrence = true
check(ActivityEvent.recordedDetail(.completed, detail: "", change: completion, dateText: appWords)
      == "Completed occurrence: \(NXFormat.dayLabel(noon(2025, 12, 20), now: midYear)). Next occurrence: \(NXFormat.dayLabel(noon(2027, 6, 30), now: midYear)).",
      "A completed occurrence and the next one name their year in another year")

// Files attached in a task's details are named as the tray names them, counting
// only those kept, and those that can't be read in one notice.
check(NXFormat.attached(["Lease.pdf"], to: "“Sign the lease”") == "Attached “Lease.pdf” to “Sign the lease”"
      && NXFormat.attached(["Lease.pdf", "Deposit.pdf"], to: "“Sign the lease”") == "Attached 2 files to “Sign the lease”",
      "An attach names its one file, or how many were kept")
let unreadable = NSError(domain: "Capture", code: 1, userInfo: [NSLocalizedDescriptionKey: "The file couldn’t be opened."])
check(NXFormat.attachFailures([]) == nil, "No failures, no notice")
check(NXFormat.attachFailures([("a.pdf", unreadable)]) == "“a.pdf” could not be attached. The file couldn’t be opened.",
      "One file that can't be read is named with its reason")
check(NXFormat.attachFailures(["a", "b", "c"].map { ($0, unreadable) })
      == "\(ListFormatter.localizedString(byJoining: ["“a”", "“b”", "“c”"])) could not be attached. The file couldn’t be opened.",
      "Up to three files are named")
check(NXFormat.attachFailures(["a", "b", "c", "d"].map { ($0, unreadable) })
      == "\(ListFormatter.localizedString(byJoining: ["“a”", "“b”", "2 other files"])) could not be attached. The file couldn’t be opened.",
      "Past three, two are named and the rest counted")
print("Passed \(checks) capture and triage checks")
