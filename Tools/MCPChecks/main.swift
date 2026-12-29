import AppKit
import Foundation
import MCP
import OpenlistMCP
import SwiftData

var checks = 0
func check(_ condition: @autoclosure () throws -> Bool, _ message: String) {
    checks += 1
    do {
        guard try condition() else { fatalError("FAIL: \(message)") }
    } catch {
        fatalError("FAIL: \(message): \(error)")
    }
}

let storeURL = URL(fileURLWithPath: CommandLine.arguments[1])
let phase = CommandLine.arguments[3]
let schema = Schema([TaskList.self, Block.self, SidebarSection.self, TaskLabel.self, Attachment.self, ActivityEvent.self, WorkSession.self, CompletionRecord.self, SchedulePlacement.self])
let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: storeURL)])
let store = Store(context: container.mainContext)
store.context.autosaveEnabled = false
let adapter = MCPStoreAdapter(store: store)
var callingClient: String?

func call(_ tool: OpenlistMCPTool, _ args: [String: MCPValue] = [:], writes: Bool = true) throws -> [String: MCPValue] {
    let result = try adapter.call(tool.rawValue, arguments: args, allowsWrites: writes, client: callingClient)
    check(result.isError == false, "\(tool.rawValue) succeeds: \(result.content)")
    let value = result.structuredContent!.objectValue!
    if case .text(let text, _, _) = result.content.first {
        let structuredJSON = try JSONEncoder().encode(result.structuredContent!)
        let normalized = try JSONDecoder().decode(MCPValue.self, from: structuredJSON)
        check(try JSONDecoder().decode(MCPValue.self, from: Data(text.utf8)) == normalized, "\(tool.rawValue) text and structured results agree")
    } else {
        fatalError("Missing text compatibility result")
    }
    return value
}

func rejects(_ tool: OpenlistMCPTool, _ args: [String: MCPValue], code: String = "invalid_arguments", writes: Bool = true) throws {
    let result = try adapter.call(tool.rawValue, arguments: args, allowsWrites: writes, client: callingClient)
    check(result.isError == true, "\(tool.rawValue) rejects invalid input")
    check(result.structuredContent?.objectValue?["error"]?.objectValue?["code"] == .string(code), "failure has code \(code)")
}

func failureMessage(_ tool: OpenlistMCPTool, _ args: [String: MCPValue]) throws -> String {
    let result = try adapter.call(tool.rawValue, arguments: args, allowsWrites: true)
    return result.structuredContent?.objectValue?["error"]?.objectValue?["message"]?.stringValue ?? ""
}

func id(_ value: [String: MCPValue], _ key: String) -> UUID {
    UUID(uuidString: value[key]!.objectValue!["id"]!.stringValue!)!
}
func uuid(_ id: UUID) -> MCPValue { .string(id.uuidString) }

/// The app's calendar as the calendar tools see it, with busy times and a
/// free slot set by each check.
final class FixtureCalendar: MCPCalendarAccess {
    var busy: [FixedBusyTime] = []
    var slot: Date?
    func busyTimes(in span: DateInterval) -> [FixedBusyTime] { busy.filter { $0.end > span.start && $0.start < span.end } }
    func freeSlot(for task: Block, minutes: Int) -> DateInterval? {
        slot.map { DateInterval(start: $0, duration: TimeInterval(minutes * 60)) }
    }
}

final class FixtureTokenStore: MCPTokenStorage {
    var token: String
    var reads = 0
    var rotations = 0
    var fails = false
    var rotationFails = false
    init(token: String) { self.token = token }
    func loadOrCreate() throws -> String {
        reads += 1
        if fails { throw MCPCredentialError(message: "Fixture credential unavailable") }
        return token
    }
    func rotate() throws -> String {
        rotations += 1
        if rotationFails { throw MCPCredentialError(message: "Fixture token rotation unavailable") }
        token = try MCPKeychainTokenStore.generateToken()
        return token
    }
}

if phase == "prepare" {
    store.bootstrap()
    let inbox = store.inboxList()!
    var saved = 0
    store.onDidSave = { saved += 1 }
    let readOnly = OpenlistMCPTool.catalog(allowsWrites: false)
    check(readOnly.count == 6 && readOnly.allSatisfy { $0.annotations.readOnlyHint == true }, "default catalog contains only reads")
    check(OpenlistMCPTool.catalog(allowsWrites: true).count == 18, "write catalog includes every supported tool")
    check(OpenlistMCPTool.trashBlock.definition.annotations.destructiveHint == true, "moving content to Trash is marked destructive")
    check(OpenlistMCPTool.setTaskCompleted.definition.annotations.idempotentHint == false, "recurring completion does not claim idempotency")
    check(OpenlistMCPTool.allCases.allSatisfy { $0.definition.annotations.openWorldHint == false }, "tools stay within Openlist")
    for tool in OpenlistMCPTool.allCases where !tool.isReadOnly {
        try rejects(tool, [:], code: "read_only", writes: false)
    }
    try rejects(.listLists, ["include_archived": "true"])
    try rejects(.listTasks, ["status": "done"])
    try rejects(.listTasks, ["limit": 0])
    try rejects(.listTasks, ["limit": 201])
    try rejects(.listTasks, ["offset": -1])
    try rejects(.listTasks, ["offset": 0.5])
    try rejects(.listTasks, ["unknown_field": true])
    try rejects(.getTask, ["task_id": "not-a-uuid"])
    try rejects(.getList, ["list_id": uuid(UUID())], code: "not_found")
    try rejects(.createList, ["title": " \n "])
    try rejects(.createTask, ["title": "Task", "label_ids": [uuid(UUID())]], code: "not_found")
    try rejects(.createTask, ["title": "Task", "due_date": "2026-02-30"])
    try rejects(.createTask, ["title": "Task", "due_date": "2026-02-30T13:00:00Z"])
    try rejects(.createTask, ["title": "Task", "due_date": "2026-09-12T13:00:00"])
    try rejects(.createTask, ["title": "Task", "reminder_at": "2026-09-12"])
    try rejects(.createTask, ["title": "Task", "priority": 4])
    try rejects(.createTask, ["title": "Task", "title_typo": "Wrong"])
    check(store.blocks(inList: inbox.id).isEmpty, "invalid writes leave no partial tasks")

    let workID = id(try call(.createList, ["title": "MCP work", "summary": "A document"]), "list")
    let otherID = id(try call(.createList, ["title": "Other destination"]), "list")
    let work = store.list(id: workID)!
    let labelID = id(try call(.createLabel, ["name": "#Focus"]), "label")
    check(try call(.listLabels)["labels"]!.arrayValue!.count == 1, "label discovery returns created labels")
    check(try call(.listLists, ["query": "mcp work"])["lists"]!.arrayValue!.count == 1, "list discovery searches titles")
    let sameLabel = id(try call(.createLabel, ["name": "focus"]), "label")
    check(labelID == sameLabel, "label creation is case-insensitive and idempotent")
    let literalID = id(try call(.createTask, ["title": "Read tomorrow #literal"]), "task")
    check(store.block(id: literalID)!.text == "Read tomorrow #literal" && store.block(id: literalID)!.dueDate == nil, "structured capture never parses literal titles")
    check(store.block(id: literalID)!.listID == inbox.id, "omitted list defaults to Inbox")
    _ = try call(.setTaskCompleted, ["task_id": uuid(literalID), "completed": true])
    check(try call(.listTasks, ["view": "today", "status": "completed"])["tasks"]!.arrayValue!.count == 1, "Today includes tasks completed today even without a due date")
    let plannedID = id(try call(.createTask, ["title": "Planned for today"]), "task")
    let laterID = id(try call(.createTask, ["title": "Planned for tomorrow"]), "task")
    let startOfToday = Calendar.current.startOfDay(for: .now)
    store.block(id: plannedID)!.selectedForDay = startOfToday
    store.block(id: laterID)!.selectedForDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfToday)
    let todayTasks = try call(.listTasks, ["view": "today"])["tasks"]!.arrayValue!
    check(todayTasks.contains { $0.objectValue?["id"] == uuid(plannedID) && $0.objectValue?["planned_for"] == .string(MCPDates.day(startOfToday)) }
          && !todayTasks.contains { $0.objectValue?["id"] == uuid(laterID) },
          "Today includes open tasks planned for today, as the app's does, and says the day they're planned for")
    let rootID = id(try call(.createTask, [
        "title": "Build prototype", "list_id": uuid(workID),
        "due_date": "2030-03-10", "note": "Fixture note",
        "priority": 3, "starred": true, "label_ids": [uuid(labelID)],
    ]), "task")
    let root = store.block(id: rootID)!
    check(root.isFlagged && root.isStarred && root.labelIDs == [labelID], "metadata is applied through the app Store, a priority as the flag")
    check(!root.includesTime && MCPDates.day(root.dueDate!) == "2030-03-10", "date-only scheduling preserves local calendar day")
    let childID = id(try call(.createTask, ["title": "Child", "parent_id": uuid(rootID)]), "task")
    check(store.block(id: childID)!.listID == workID && store.block(id: childID)!.parentID == rootID, "parent-only capture inherits the parent's list")
    let noteID = id(try call(.appendBlock, [
        "list_id": uuid(workID), "parent_id": uuid(childID), "text": "Nested context", "kind": "bullet",
    ]), "block")
    check(try store.taskActivity(for: noteID).contains { $0.kind == .noteAdded && $0.title == "Nested context" }, "MCP standalone text block preserves its existing noteAdded activity")
    root.isCollapsed = true
    store.save()
    let detail = try call(.getTask, ["task_id": uuid(rootID), "limit": 1])
    check(detail["blocks"]!.arrayValue!.count == 1 && detail["total"] == 2 && detail["next_offset"] == 1, "collapsed task details paginate all descendants")
    let listPage = try call(.getList, ["list_id": uuid(workID)])
    check(listPage["blocks"]!.arrayValue!.map { $0.objectValue!["depth"]! } == [0, 1, 2], "list reading preserves complete outline depth")
    // Lines go where the list document puts them: only tasks and list items
    // nest, under a task or list item, two levels deep at most.
    try rejects(.appendBlock, ["list_id": uuid(workID), "parent_id": uuid(childID), "text": "Nested heading", "kind": "heading2"])
    try rejects(.appendBlock, ["list_id": uuid(workID), "parent_id": uuid(rootID), "text": "Nested text"])
    try rejects(.appendBlock, ["list_id": uuid(workID), "parent_id": uuid(rootID), "kind": "divider", "text": ""])
    try rejects(.appendBlock, ["list_id": uuid(workID), "parent_id": uuid(noteID), "text": "Third level", "kind": "numbered"])
    try rejects(.createTask, ["title": "Third level", "parent_id": uuid(noteID)])
    let sectionID = id(try call(.appendBlock, ["list_id": uuid(workID), "text": "Section", "kind": "heading1"]), "block")
    let proseID = id(try call(.appendBlock, ["list_id": uuid(workID), "text": "Prose"]), "block")
    try rejects(.createTask, ["title": "Under a heading", "parent_id": uuid(sectionID)])
    try rejects(.appendBlock, ["list_id": uuid(workID), "parent_id": uuid(proseID), "text": "Under text", "kind": "bullet"])
    let spareID = id(try call(.createTask, ["title": "Spare", "list_id": uuid(workID)]), "task")
    let spareChildID = id(try call(.createTask, ["title": "Spare child", "parent_id": uuid(spareID)]), "task")
    try rejects(.moveTask, ["task_id": uuid(rootID), "list_id": uuid(workID), "parent_id": uuid(spareID)])
    try rejects(.moveTask, ["task_id": uuid(spareID), "list_id": uuid(workID), "parent_id": uuid(childID)])
    try rejects(.moveTask, ["task_id": uuid(spareChildID), "list_id": uuid(workID), "parent_id": uuid(noteID)])
    let tooDeep = try failureMessage(.appendBlock, ["list_id": uuid(workID), "parent_id": uuid(noteID), "text": "Third level", "kind": "numbered"])
    let movedTooDeep = try failureMessage(.moveTask, ["task_id": uuid(spareID), "list_id": uuid(workID), "parent_id": uuid(childID)])
    check(tooDeep.hasPrefix("Lines nest two levels deep at most.") && !tooDeep.contains("moved")
          && movedTooDeep.contains("counting the lines under the task being moved"),
          "the depth failure names a moved task's lines only when a task with lines is moved")
    let looseID = id(try call(.createTask, ["title": "Loose", "list_id": uuid(workID)]), "task")
    _ = try call(.moveTask, ["task_id": uuid(looseID), "list_id": uuid(workID), "parent_id": uuid(spareChildID)])
    check(store.block(id: looseID)!.parentID == spareChildID, "a move under a subtask still lands two levels deep")
    let itemID = id(try call(.appendBlock, ["list_id": uuid(workID), "parent_id": uuid(spareID), "text": "Packing", "kind": "numbered"]), "block")
    _ = try call(.createTask, ["title": "Under a list item", "parent_id": uuid(itemID)])
    check(try call(.getTask, ["task_id": uuid(spareID)])["blocks"]!.arrayValue!.map { $0.objectValue!["depth"]! } == [0, 1, 0, 1],
          "tasks and list items nest under a task or list item, as in the list document")
    check(try call(.listTasks, ["label_id": uuid(labelID)])["tasks"]!.arrayValue!.count == 1, "label filter finds the task")
    check(try call(.listTasks, ["query": "FIXTURE NOTE"])["tasks"]!.arrayValue!.count == 1, "search includes task notes case-insensitively")
    check(try call(.listTasks, ["offset": .int(Int.max)])["tasks"]!.arrayValue!.isEmpty, "extreme offsets neither overflow nor repeat results")
    try rejects(.getTask, ["task_id": uuid(noteID)])
    try rejects(.updateTask, ["task_id": uuid(rootID)])
    try rejects(.updateTask, ["task_id": uuid(rootID), "expected_updated_at": "stale", "title": "Wrong"], code: "conflict")
    try rejects(.updateTask, ["task_id": uuid(rootID), "title": "Wrong", "due_date": "invalid"])
    check(root.text == "Build prototype", "invalid combined update does not apply a partial title")

    let rich = NSMutableAttributedString(string: root.text)
    RichTextCodec.toggleTrait(.boldFontMask, in: rich, range: NSRange(location: 0, length: 5), kind: .task)
    store.setContent(root, attributed: rich)
    store.save()
    let version = MCPDates.timestamp(root.updatedAt)
    _ = try call(.updateTask, [
        "task_id": uuid(rootID), "title": "Build working prototype", "expected_updated_at": .string(version),
        "due_date": "2030-03-10T16:00:00+02:00", "reminder_at": "2030-03-10T13:45:00Z",
    ])
    let font = store.attributedContent(of: root).attribute(.font, at: 0, effectiveRange: nil) as! NSFont
    check(NSFontManager.shared.traits(of: font).contains(.boldFontMask), "remote retitling preserves inline styling")
    check(root.includesTime && MCPDates.timestamp(root.dueDate!) == "2030-03-10T14:00:00.000000000Z", "zoned timestamp resolves to the correct instant")
    let remoteHistory = try store.taskActivity(for: rootID)
    check(remoteHistory.contains { $0.kind == .renamed && $0.change?.before?.title == "Build prototype" && $0.change?.after?.title == "Build working prototype" }, "MCP title patch records committed old and new title")
    check(remoteHistory.contains { $0.kind == .scheduled && $0.change?.after?.includesTime == true }, "MCP schedule patch records explicit time precision")
    _ = try call(.updateTask, ["task_id": uuid(rootID), "due_date": "2030-03-11T14:00:00Z"])
    check(MCPDates.timestamp(root.reminderAt!) == "2030-03-11T13:45:00.000000000Z", "rescheduling shifts the existing reminder")
    _ = try call(.updateTask, ["task_id": uuid(rootID), "due_date": .null, "label_ids": [], "starred": false, "priority": 0])
    check(root.dueDate == nil && root.reminderAt == nil && root.labelIDs.isEmpty && !root.isStarred && root.priority == .none, "explicit clearing preserves false, zero, [] and null semantics")
    _ = try call(.updateTask, ["task_id": uuid(rootID), "reminder_at": "2030-03-11T13:45:00Z"])
    check(root.dueDate == nil && NotificationService.shared.scheduled.contains(rootID), "an undated task can have an independent reminder")
    _ = try call(.updateTask, ["task_id": uuid(rootID), "priority": 0])
    check(root.reminderAt != nil, "omitting due_date preserves an independent reminder")
    _ = try call(.updateTask, ["task_id": uuid(rootID), "due_date": .null])
    check(root.reminderAt == nil && !NotificationService.shared.scheduled.contains(rootID), "clearing an already-empty due date also cancels an independent reminder")
    let unchanged = root.updatedAt
    let unchangedHistory = try store.taskActivity(for: rootID).map(\.id)
    _ = try call(.updateTask, ["task_id": uuid(rootID), "due_date": .null, "priority": 0, "label_ids": []])
    check(root.updatedAt == unchanged, "repeating an identical patch does not alter the task")
    check(try store.taskActivity(for: rootID).map(\.id) == unchangedHistory, "MCP no-op retry adds no history")
    _ = try call(.updateTask, [
        "task_id": uuid(rootID), "due_date": .null, "reminder_at": "2030-03-12T13:45:00Z",
    ])
    check(root.dueDate == nil && MCPDates.timestamp(root.reminderAt!) == "2030-03-12T13:45:00.000000000Z", "an explicit reminder overrides due-date clearing in the same patch")
    let versionWithIndependentReminder = root.updatedAt
    _ = try call(.updateTask, [
        "task_id": uuid(rootID), "due_date": .null, "reminder_at": "2030-03-12T13:45:00Z",
    ])
    check(root.updatedAt == versionWithIndependentReminder, "repeating an explicit independent reminder does not clear and recreate it")
    _ = try call(.updateTask, ["task_id": uuid(rootID), "due_date": .null, "reminder_at": .null])
    try rejects(.moveTask, ["task_id": uuid(rootID), "list_id": uuid(workID), "parent_id": uuid(childID)])
    try rejects(.createTask, ["title": "Wrong list", "list_id": uuid(otherID), "parent_id": uuid(rootID)])
    let childVersionBeforeMove = MCPDates.timestamp(store.block(id: childID)!.updatedAt)
    let noteVersionBeforeMove = MCPDates.timestamp(store.block(id: noteID)!.updatedAt)
    _ = try call(.moveTask, ["task_id": uuid(rootID), "list_id": uuid(otherID)])
    check([rootID, childID, noteID].allSatisfy { store.block(id: $0)!.listID == otherID }, "cross-list move carries the entire mixed subtree")
    check(try store.taskActivity(for: childID).first?.change?.before?.listID == workID && store.taskActivity(for: childID).first?.change?.after?.listID == otherID, "MCP parent move records each task's actual destination")
    check(MCPDates.timestamp(store.block(id: childID)!.updatedAt) != childVersionBeforeMove, "moving a parent across lists updates its child's optimistic version")
    check(MCPDates.timestamp(store.block(id: noteID)!.updatedAt) != noteVersionBeforeMove, "moving a parent across lists also versions note descendants")
    try rejects(.updateTask, [
        "task_id": uuid(childID), "note": "Stale destination edit",
        "expected_updated_at": .string(childVersionBeforeMove),
    ], code: "conflict")
    let childVersionAfterMove = store.block(id: childID)!.updatedAt
    _ = try call(.moveTask, ["task_id": uuid(rootID), "list_id": uuid(otherID)])
    check(store.block(id: childID)!.updatedAt == childVersionAfterMove, "an unchanged destination does not invalidate descendant versions")
    _ = try call(.setTaskCompleted, ["task_id": uuid(rootID), "completed": true])
    check(root.isCompleted && store.block(id: childID)!.isCompleted, "parent completion follows the app's subtree rules")
    try rejects(.createTask, ["title": "Hidden child", "parent_id": uuid(childID)])
    _ = try call(.setTaskCompleted, ["task_id": uuid(rootID), "completed": false])
    check(!root.isCompleted, "completed task can be reopened")
    store.setDueDate(try MCPDates.parse("2030-03-10").date, for: root)
    store.setRecurrence(.daily, for: root)
    let repeatVersion = MCPDates.timestamp(root.updatedAt)
    let repeated = try call(.setTaskCompleted, [
        "task_id": uuid(rootID), "completed": true, "expected_updated_at": .string(repeatVersion),
    ])
    check(repeated["recurrence_advanced"] == true && !root.isCompleted && !store.block(id: childID)!.isCompleted, "recurrence advances and resets subtasks instead of becoming completed")
    check(try store.taskActivity(for: rootID).first?.change?.advancesOccurrence == true, "MCP recurring completion explains the next occurrence")
    try rejects(.setTaskCompleted, ["task_id": uuid(rootID), "completed": true, "expected_updated_at": .string(repeatVersion)], code: "conflict")
    _ = try call(.updateList, ["list_id": uuid(otherID), "is_archived": true])
    check(try call(.listTasks, ["list_id": uuid(otherID)])["tasks"]!.arrayValue!.isEmpty, "archived tasks disappear from active task results")
    check(try call(.listTasks, ["list_id": uuid(otherID), "include_archived": true])["tasks"]!.arrayValue!.count == 2, "archived content remains explicitly readable")
    try rejects(.updateTask, ["task_id": uuid(rootID), "note": "Wrong"])
    try rejects(.createTask, ["list_id": uuid(otherID), "title": "Wrong"])
    _ = try call(.updateList, ["list_id": uuid(otherID), "is_archived": false])
    try rejects(.updateList, ["list_id": uuid(inbox.id), "is_archived": true])
    try rejects(.updateList, ["list_id": uuid(inbox.id), "title": "Renamed"])
    check(work.title == "MCP work" && saved > 0, "mutations preserve unrelated content and publish successful saves")

    // Planning: duration, repeat rules, picking for today, deferral, sessions.
    let planID = id(try call(.createTask, [
        "title": "Plan over MCP", "list_id": uuid(workID), "duration_minutes": 50,
        "repeat": ["frequency": "weekly", "weekdays": [2, 4]], "track_away": true,
        "planned_for_today": true,
    ]), "task")
    let plan = store.block(id: planID)!
    check(plan.schedulingEstimateMinutes == 50 && plan.tracksAwayFromMac, "planning fields apply on capture")
    check(plan.recurrence?.frequency == .weekly && plan.recurrence?.weekdays == [2, 4] && plan.dueDate != nil,
          "a repeat rule applies, with today's date to repeat from")
    check(plan.selectedForDay.map(Calendar.current.isDateInToday) == true, "a task can be picked for today on capture")
    try rejects(.updateTask, ["task_id": uuid(planID), "repeat": ["frequency": "daily", "weekdays": [2]]])
    try rejects(.updateTask, ["task_id": uuid(planID), "repeat": ["frequency": "weekly", "day_of_month": 3]])
    try rejects(.updateTask, ["task_id": uuid(planID), "repeat": ["interval": 2]])
    try rejects(.updateTask, ["task_id": uuid(planID), "repeat": ["frequency": "weekly", "every": 2]])
    try rejects(.updateTask, ["task_id": uuid(planID), "repeat": ["frequency": "weekly", "weekdays": [8]]])
    try rejects(.updateTask, ["task_id": uuid(planID), "deferred_until": "2020-01-01"])
    try rejects(.updateTask, ["task_id": uuid(planID), "deferred_until": "2030-01-01T10:00:00Z"])
    try rejects(.updateTask, ["task_id": uuid(planID), "planned_for_today": false, "deferred_until": .null])
    try rejects(.updateTask, ["task_id": uuid(planID), "duration_minutes": 0])
    let planVersion = plan.updatedAt
    _ = try call(.updateTask, [
        "task_id": uuid(planID), "duration_minutes": 50, "planned_for_today": true,
        "repeat": ["frequency": "weekly", "weekdays": [2, 4]],
    ])
    check(plan.updatedAt == planVersion, "repeating identical planning fields changes nothing")
    let monthly = try call(.updateTask, [
        "task_id": uuid(planID), "duration_minutes": .null,
        "repeat": ["frequency": "monthly", "interval": 2, "day_of_month": 15, "anchor": "completionDate",
                   "occurrence_limit": 6, "end_date": "2031-12-31"],
    ])["task"]!.objectValue!
    let rule = plan.recurrence
    check(rule?.dayOfMonth == 15 && rule?.interval == 2 && rule?.anchor == .completionDate && rule?.occurrenceLimit == 6
          && rule?.endDate.map { MCPDates.day($0) } == "2031-12-31", "a structured rule sets every field")
    check(monthly["recurrence"]?.objectValue?["day_of_month"] == 15, "the task's result reads the rule back")
    check(plan.schedulingEstimateMinutes == 0 && monthly["duration_minutes"] == .int(store.calendarDefaultEstimateMinutes)
          && monthly["duration_is_default"] == true, "a null duration returns to the default")
    _ = try call(.updateTask, ["task_id": uuid(planID), "repeat": .null, "track_away": false])
    check(plan.recurrence == nil && !plan.tracksAwayFromMac, "a null rule stops repeating, and sessions settings clear")

    // The calendar: slots at a time, in a free slot, read back and taken off.
    try rejects(.scheduleTask, ["task_id": uuid(planID)], code: "unavailable")
    try rejects(.scheduleTask, ["task_id": uuid(planID), "start": "2020-01-01T10:00:00Z"])
    let slotStart = Calendar.current.date(byAdding: .day, value: 2, to: startOfToday)!.addingTimeInterval(10 * 3600)
    let scheduled = try call(.scheduleTask, ["task_id": uuid(planID), "start": .string(MCPDates.timestamp(slotStart))])
    var slots = store.placements(taskID: planID)
    check(slots.count == 1 && slots[0].isPinned && slots[0].start == slotStart
          && slots[0].end == slotStart.addingTimeInterval(TimeInterval(store.calendarDefaultEstimateMinutes * 60)),
          "a slot at start is pinned and as long as the task's duration")
    check(scheduled["task"]?.objectValue?["calendar_slots"]?.arrayValue?.count == 1, "the task's result lists its slot")
    _ = try call(.scheduleTask, ["task_id": uuid(planID), "start": .string(MCPDates.timestamp(slotStart)), "duration_minutes": 90])
    slots = store.placements(taskID: planID)
    check(slots.count == 1 && slots[0].end == slotStart.addingTimeInterval(90 * 60), "scheduling again replaces the slot, at the length given")
    let fixtureCalendar = FixtureCalendar()
    adapter.calendar = fixtureCalendar
    fixtureCalendar.busy = [FixedBusyTime(id: "standup", title: "Standup", start: slotStart.addingTimeInterval(-3600), end: slotStart.addingTimeInterval(-1800))]
    fixtureCalendar.slot = slotStart.addingTimeInterval(7200)
    let found = try call(.scheduleTask, ["task_id": uuid(planID)])
    check(found["slot"]?.objectValue?["start"] == .string(MCPDates.timestamp(slotStart.addingTimeInterval(7200)))
          && store.placements(taskID: planID).count == 1, "without a start, the calendar's free slot is taken")
    let week = try call(.listCalendar, ["start_date": .string(MCPDates.day(startOfToday)), "days": 7])
    check(week["slots"]?.arrayValue?.contains { $0.objectValue?["task_id"] == uuid(planID) && $0.objectValue?["title"] == "Plan over MCP" } == true,
          "the calendar lists planned slots with their tasks")
    check(week["busy"]?.arrayValue?.first?.objectValue?["title"] == "Standup", "busy times come from the app's calendar")
    check(try call(.listCalendar, ["start_date": .string(MCPDates.day(Calendar.current.date(byAdding: .day, value: 20, to: startOfToday)!)), "days": 1])["slots"]?.arrayValue?.isEmpty == true,
          "slots outside the range are left out")
    try rejects(.listCalendar, ["start_date": "tomorrow"])
    fixtureCalendar.slot = nil
    try rejects(.scheduleTask, ["task_id": uuid(planID)], code: "no_free_slot")
    adapter.calendar = nil
    check(try call(.listCalendar)["busy"] == .null, "without the app's calendar, busy times read as unknown rather than free")
    try rejects(.unscheduleTask, ["task_id": uuid(planID), "slot_id": uuid(UUID())], code: "not_found")
    let removed = try call(.unscheduleTask, ["task_id": uuid(planID), "slot_id": uuid(store.placements(taskID: planID)[0].id)])
    check(removed["removed"] == 1 && store.placements(taskID: planID).isEmpty, "a slot comes off the calendar")
    _ = try call(.scheduleTask, ["task_id": uuid(planID), "start": .string(MCPDates.timestamp(slotStart))])
    let deferDay = Calendar.current.date(byAdding: .day, value: 3, to: startOfToday)!
    _ = try call(.updateTask, ["task_id": uuid(planID), "deferred_until": .string(MCPDates.day(deferDay))])
    check(plan.deferredUntil == deferDay && plan.selectedForDay.map { Calendar.current.isDate($0, inSameDayAs: deferDay) } == true
          && store.placements(taskID: planID).isEmpty, "deferring picks the day and takes the task's slots off")
    _ = try call(.updateTask, ["task_id": uuid(planID), "deferred_until": .null])
    check(plan.deferredUntil == nil && plan.selectedForDay == nil, "ending a deferral before its day unpicks the task")
    _ = try call(.setTaskCompleted, ["task_id": uuid(planID), "completed": true])
    try rejects(.updateTask, ["task_id": uuid(planID), "planned_for_today": true])
    try rejects(.scheduleTask, ["task_id": uuid(planID), "start": .string(MCPDates.timestamp(slotStart))])
    _ = try call(.setTaskCompleted, ["task_id": uuid(planID), "completed": false])
    _ = try call(.updateTask, ["task_id": uuid(planID), "duration_minutes": 45])
    _ = try call(.scheduleTask, ["task_id": uuid(planID), "start": .string(MCPDates.timestamp(slotStart))])

    // A list's hours.
    _ = try call(.updateList, ["list_id": uuid(workID), "hours": "personal"])
    check(work.availabilityCategoryRaw == "personal", "a list's hours change")
    check(try call(.getList, ["list_id": uuid(workID), "limit": 1])["list"]?.objectValue?["hours"] == "personal", "a list reads its hours")
    try rejects(.updateList, ["list_id": uuid(workID), "hours": "evenings"])
    _ = try call(.updateList, ["list_id": uuid(workID), "hours": "work"])

    // Document lines: edited, turned into tasks, and moved to Trash.
    let lineID = id(try call(.appendBlock, ["list_id": uuid(workID), "text": "Draft line"]), "block")
    _ = try call(.updateBlock, ["block_id": uuid(lineID), "text": "Edited line", "kind": "heading2"])
    check(store.block(id: lineID)!.text == "Edited line" && store.block(id: lineID)!.kind == .heading2, "a document line's text and kind change")
    try rejects(.updateBlock, ["block_id": uuid(lineID)])
    try rejects(.updateBlock, ["block_id": uuid(lineID), "text": " "])
    try rejects(.updateBlock, ["block_id": uuid(planID), "text": "Wrong"])
    try rejects(.updateBlock, ["block_id": uuid(noteID), "kind": "heading1"])
    _ = try call(.updateBlock, ["block_id": uuid(lineID), "kind": "task"])
    check(store.block(id: lineID)!.isTask && !store.block(id: lineID)!.isCompleted, "a line turns into an open task")
    _ = try call(.trashBlock, ["block_id": uuid(lineID)])
    check(store.block(id: lineID) == nil && store.blockIncludingTrash(id: lineID)?.trashID != nil, "trashing keeps the line in Trash, restorable")
    try rejects(.trashBlock, ["block_id": uuid(lineID)], code: "not_found")

    // An oversized result must roll back only the agent's edit, not pending UI typing.
    root.note = String(repeating: "x", count: 1_600_000)
    root.text = "User's pending title"
    try rejects(.updateTask, ["task_id": uuid(rootID), "title": "Agent title"], code: "result_too_large")
    check(store.block(id: rootID)!.text == "User's pending title", "rollback retains the UI edits committed before the agent operation")
    let restored = store.block(id: rootID)!
    restored.note = String(repeating: "\"", count: 700_000)
    try rejects(.updateTask, ["task_id": uuid(rootID), "title": "Escaped oversized result"], code: "result_too_large")
    check(store.block(id: rootID)!.text == "User's pending title", "the exact encoded response limit is checked before committing")
    store.block(id: rootID)!.note = "Persistent fixture note"
    store.save()

    let token = try MCPKeychainTokenStore.generateToken()
    let anotherToken = try MCPKeychainTokenStore.generateToken()
    check(token.count == 64 && token != anotherToken, "tokens contain 256 bits of fresh secure randomness")
    check(MCPDates.timestamp(Date(timeIntervalSinceReferenceDate: 800_000_000.0001)) != MCPDates.timestamp(Date(timeIntervalSinceReferenceDate: 800_000_000.0002)), "optimistic versions distinguish sub-millisecond edits")
    let server = LocalMCPServer(port: 0, token: token, tools: OpenlistMCPTool.catalog(allowsWrites: true), version: "checks") { name, arguments in
        let client = MCPClient.name
        return try await adapter.call(name, arguments: arguments, allowsWrites: true, client: client)
    }
    let port = try await server.start()
    var sessions: [String: String] = [:]
    func request(_ payload: MCPValue, bearer: String? = nil, as client: String? = nil) async throws -> MCPValue {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/mcp")!)
        if let client, let session = sessions[client] { request.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }
        request.httpMethod = "POST"
        request.setValue("Bearer \(bearer ?? token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("2025-11-25", forHTTPHeaderField: "MCP-Protocol-Version")
        request.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await URLSession.shared.data(for: request)
        check((response as! HTTPURLResponse).statusCode == 200, "real MCP HTTP request succeeds")
        if let client, let session = (response as! HTTPURLResponse).value(forHTTPHeaderField: "Mcp-Session-Id") { sessions[client] = session }
        return try JSONDecoder().decode(MCPValue.self, from: data)
    }
    func initialize(_ client: String) async throws -> MCPValue {
        try await request(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": [
            "protocolVersion": "2025-11-25", "capabilities": [:], "clientInfo": ["name": .string(client), "version": "1"],
        ]], as: client)
    }
    let initialized = try await initialize("store-checks")
    _ = try await initialize("second-agent")
    check(sessions["store-checks"] != nil && sessions["second-agent"] != nil && sessions["store-checks"] != sessions["second-agent"],
          "each client is given a session of its own when it initializes")
    check(initialized.objectValue?["result"]?.objectValue?["serverInfo"]?.objectValue?["name"] == "Openlist", "real MCP handshake identifies the packaged app server")
    let wire = try await request(["jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": [
        "name": .string(OpenlistMCPTool.createTask.rawValue), "arguments": ["title": "Created over MCP HTTP", "list_id": uuid(workID)],
    ]], as: "store-checks")
    func createdTask(_ reply: MCPValue?, named title: String) -> Bool {
        guard let result = reply?.objectValue?["result"]?.objectValue,
              result["isError"] == nil || result["isError"] == false else { return false }
        return result["structuredContent"]?.objectValue?["task"]?.objectValue?["text"]?.stringValue == title
    }
    check(createdTask(wire, named: "Created over MCP HTTP"), "wire-level tool call succeeds")
    // Two agents connected at once each keep their own name.
    _ = try await request(["jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": [
        "name": .string(OpenlistMCPTool.createTask.rawValue), "arguments": ["title": "Created by the second agent", "list_id": uuid(workID)],
    ]], as: "second-agent")
    _ = try await request(["jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": [
        "name": .string(OpenlistMCPTool.createTask.rawValue), "arguments": ["title": "Created by the first agent again", "list_id": uuid(workID)],
    ]], as: "store-checks")
    _ = try await request(["jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": [
        "name": .string(OpenlistMCPTool.createTask.rawValue), "arguments": ["title": "Created without a session", "list_id": uuid(workID)],
    ]])
    func agent(of title: String) -> String? { store.blocks(inList: workID).first { $0.text == title }?.source?.agentName }
    check(agent(of: "Created over MCP HTTP") == "store-checks" && agent(of: "Created by the second agent") == "second-agent"
          && agent(of: "Created by the first agent again") == "store-checks",
          "each task names the agent that called, however their calls interleave")
    check(agent(of: "Created without a session") == "Agent", "a call without a session is served, by an unnamed agent")
    check(store.blocks(inList: workID).contains { $0.text == "Created over MCP HTTP" }, "HTTP mutations immediately reach the UI's main context")
    let helperReplies = try await helperRoundTrip(
        executable: URL(fileURLWithPath: CommandLine.arguments[4]),
        endpoint: "http://127.0.0.1:\(port)/mcp", token: token,
        listID: workID, directory: storeURL.deletingLastPathComponent()
    )
    check(helperReplies.count == 3 && helperReplies.compactMap { $0.objectValue?["id"]?.intValue } == [10, 11, 12], "native stdio replies are only JSON-RPC responses; notifications stay silent")
    check(createdTask(helperReplies.last, named: "Created through packaged stdio"), "native stdio tool call succeeds end to end")
    check(store.blocks(inList: workID).contains { $0.text == "Created through packaged stdio" }, "bundled launcher writes immediately reach the UI's context")
    check(agent(of: "Created through packaged stdio") == "packaged-stdio-check", "the stdio helper carries its client's session, so its tasks name it")
    await server.stop()

    let defaultsName = "solimanali.openlist.mcp-check.\(CommandLine.arguments[2])"
    let defaults = UserDefaults(suiteName: defaultsName)!
    defer { defaults.removePersistentDomain(forName: defaultsName) }
    let settings = AppSettings(defaults: defaults)
    #if OPENLIST_DEV
    let expectedPort = 45874
    let expectedServerName = "openlist-dev"
    #else
    let expectedPort = 45873
    let expectedServerName = "openlist"
    #endif
    check(!settings.mcpEnabled && !settings.mcpAllowsWrites && settings.mcpPort == expectedPort, "MCP is opt-in and uses the correct production or development port")
    settings.mcpPort = Int(port)
    let credential = FixtureTokenStore(token: token)
    let integration = MCPIntegration(store: store, settings: settings, tokenStore: credential, agentChangesURL: nil)
    integration.start(storageAvailable: true)
    await integration.waitForTransition()
    check(integration.status == .off && credential.reads == 0, "disabled startup never reads or creates a credential")
    integration.setEnabled(true)
    await integration.waitForTransition()
    check(integration.isRunning && credential.reads == 1, "enabling access starts the actual listener")
    let catalog = try await request(["jsonrpc": "2.0", "id": 3, "method": "tools/list"])
    check(catalog.objectValue!["result"]!.objectValue!["tools"]!.arrayValue!.count == 6, "read-only permission controls the real wire catalog")
    let config = try integration.configuration(for: .stdio, bundleURL: URL(fileURLWithPath: "/Applications/Openlist with spaces.app"))
    let configServers = try JSONDecoder().decode(MCPValue.self, from: Data(config.utf8)).objectValue!["mcpServers"]!.objectValue!
    check(Set(configServers.keys) == Set([expectedServerName]), "stdio configuration has a distinct production or development entry")
    let fields = configServers[expectedServerName]!.objectValue!
    check(fields["command"] == "/Applications/Openlist with spaces.app/Contents/MacOS/openlist-mcp", "stdio configuration quotes paths safely, including spaces")
    check(fields["env"]!.objectValue!["OPENLIST_MCP_TOKEN"] == .string(token), "generated configuration uses the active credential")
    let httpConfig = try integration.configuration(for: .vscode)
    let httpServers = try JSONDecoder().decode(MCPValue.self, from: Data(httpConfig.utf8)).objectValue!["servers"]!.objectValue!
    check(Set(httpServers.keys) == Set([expectedServerName]), "HTTP configuration has a distinct production or development entry")
    let httpFields = httpServers[expectedServerName]!.objectValue!
    check(httpFields["type"] == "http" && httpFields["url"] == .string(integration.url), "VS Code configuration has the correct HTTP shape")
    integration.setAllowsWrites(true)
    await integration.waitForTransition()
    let writeCatalog = try await request(["jsonrpc": "2.0", "id": 4, "method": "tools/list"])
    check(writeCatalog.objectValue!["result"]!.objectValue!["tools"]!.arrayValue!.count == 18, "write permission restarts with the expanded catalog")
    integration.restart(rotatingToken: true)
    await integration.waitForTransition()
    check(integration.isRunning && credential.rotations == 1 && credential.token != token, "reset rotates the token and restarts the listener")
    var stale = URLRequest(url: URL(string: integration.url)!)
    stale.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    let (_, unauthorized) = try await URLSession.shared.data(for: stale)
    check((unauthorized as! HTTPURLResponse).statusCode == 401, "old client credentials are revoked after reset")
    _ = try await request(["jsonrpc": "2.0", "id": 5, "method": "ping"], bearer: credential.token)
    let tokenBeforeQueuedReset = credential.token
    integration.restart(rotatingToken: true)
    integration.setAllowsWrites(false)
    await integration.waitForTransition()
    check(integration.isRunning && credential.rotations == 2 && credential.token != tokenBeforeQueuedReset, "a permission change cannot cancel a queued token reset")
    stale.setValue("Bearer \(tokenBeforeQueuedReset)", forHTTPHeaderField: "Authorization")
    let (_, rejectedQueuedToken) = try await URLSession.shared.data(for: stale)
    check((rejectedQueuedToken as! HTTPURLResponse).statusCode == 401, "a superseded reset still revokes the previous credential")

    let tokenBeforeFailedReset = credential.token
    let rotationsBeforeFailure = credential.rotations
    credential.rotationFails = true
    integration.restart(rotatingToken: true)
    await integration.waitForTransition()
    if case .failed(let message) = integration.status {
        check(message.contains("Fixture token rotation unavailable"), "token reset failures surface explicitly")
    } else {
        fatalError("Token reset failure reported success")
    }
    credential.rotationFails = false
    integration.restart()
    await integration.waitForTransition()
    check(integration.isRunning && credential.rotations == rotationsBeforeFailure + 2 && credential.token != tokenBeforeFailedReset, "Retry completes a failed reset instead of reusing the old credential")
    stale.setValue("Bearer \(tokenBeforeFailedReset)", forHTTPHeaderField: "Authorization")
    let (_, rejectedRetriedToken) = try await URLSession.shared.data(for: stale)
    check((rejectedRetriedToken as! HTTPURLResponse).statusCode == 401, "retrying a reset revokes the credential that could not initially be replaced")

    let tokenBeforeDisabledReset = credential.token
    integration.restart(rotatingToken: true)
    integration.setEnabled(false)
    await integration.waitForTransition()
    check(integration.status == .off && credential.token == tokenBeforeDisabledReset, "disabling access defers a queued reset without creating a credential")
    integration.setEnabled(true)
    await integration.waitForTransition()
    check(integration.isRunning && credential.token != tokenBeforeDisabledReset, "reenabling access completes a previously requested token reset")
    integration.setAllowsWrites(true)
    await integration.waitForTransition()
    integration.setEnabled(false)
    integration.setEnabled(true)
    integration.setEnabled(false)
    await integration.waitForTransition()
    check(integration.status == .off && !settings.mcpEnabled, "rapid enable/disable changes leave no orphaned enabled state")
    do {
        _ = try await URLSession.shared.data(from: URL(string: integration.url)!)
        fatalError("Disabled endpoint remained responsive")
    } catch let error as URLError where error.code == .cannotConnectToHost || error.code == .networkConnectionLost {}
    let readsBeforeFallback = credential.reads
    integration.start(storageAvailable: false)
    integration.setEnabled(true)
    await integration.waitForTransition()
    if case .failed = integration.status {
        check(credential.reads == readsBeforeFallback, "a temporary store never opens agent access or reads a credential")
    } else {
        fatalError("Temporary store was exposed")
    }
    credential.fails = true
    integration.start(storageAvailable: true)
    await integration.waitForTransition()
    if case .failed(let message) = integration.status {
        check(message.contains("Fixture credential unavailable"), "credential failures surface explicitly in settings")
    } else {
        fatalError("Credential failure reported success")
    }
    integration.setEnabled(false)
    await integration.waitForTransition()
    try await checkTaskEvents(port: port, schema: schema)
    let reloaded = AppSettings(defaults: defaults)
    check(!reloaded.mcpEnabled && reloaded.mcpAllowsWrites && reloaded.mcpPort == Int(port), "connection preferences persist across settings instances")
    let alias = TaskList(title: "Another Mac's Inbox", isSystemInbox: true)
    alias.createdAt = inbox.createdAt.addingTimeInterval(1000)
    store.context.insert(alias)
    try store.reconcileSystemRecords()
    store.save()
    let chainedAlias = TaskList(title: "Late Inbox alias", isSystemInbox: true)
    chainedAlias.mergedIntoID = alias.id
    store.context.insert(chainedAlias)
    store.save()
    let visibleLists = try call(.listLists, ["include_archived": true])["lists"]!.arrayValue!
    check(visibleLists.filter { $0.objectValue?["is_inbox"] == true }.count == 1, "MCP discovery hides retained iCloud Inbox aliases")
    check(id(try call(.getList, ["list_id": uuid(chainedAlias.id)]), "list") == inbox.id, "A cached MCP list ID resolves through chained Inbox aliases")
    let aliasedCaptureID = id(try call(.createTask, [
        "title": "Aliased Inbox capture", "list_id": uuid(chainedAlias.id),
    ]), "task")
    check(store.block(id: aliasedCaptureID)?.listID == inbox.id, "MCP writes through a stale Inbox ID use canonical ownership")
    let aliasedTasks = try call(.listTasks, ["list_id": uuid(chainedAlias.id)])["tasks"]!.arrayValue!
    check(aliasedTasks.contains { $0.objectValue?["id"] == uuid(aliasedCaptureID) }, "MCP task filtering resolves stale Inbox IDs before matching canonical tasks")

    // Planning: deadline, Someday, Tonight, one flag, source, paused repeats.
    let proposalID = id(try call(.createTask, [
        "title": "Draft the workshop proposal", "list_id": uuid(workID), "due_date": "2030-04-01",
        "deadline": "2030-04-03", "tonight": true, "flagged": true,
    ]), "task")
    let proposal = store.block(id: proposalID)!
    check(proposal.isEvening && MCPDates.day(proposal.dueDate!) == "2030-04-01" && MCPDates.day(proposal.deadline!) == "2030-04-03" && proposal.isFlagged,
          "create_task takes a deadline, tonight and the flag")
    check(proposal.source?.kind == .agent && proposal.source?.agentName == "Agent", "an agent's task keeps it as its source")
    let proposalValue = try call(.getTask, ["task_id": uuid(proposalID)])["task"]!.objectValue!
    check(proposalValue["deadline"] == .string("2030-04-03") && proposalValue["tonight"] == .bool(true) && proposalValue["flagged"] == .bool(true)
          && proposalValue["someday"] == .bool(false) && proposalValue["source"]?.objectValue?["kind"] == .string("agent"),
          "get_task returns the deadline, tonight, flag and source")
    _ = try call(.updateTask, ["task_id": uuid(proposalID), "someday": true, "deadline": .null, "priority": 0])
    check(proposal.isSomeday && proposal.dueDate == nil && !proposal.isEvening && proposal.deadline == nil && !proposal.isFlagged,
          "Someday clears the day and evening; null clears the deadline; priority 0 clears the flag")
    let somedayTasks = try call(.listTasks, ["view": "someday"])["tasks"]!.arrayValue!
    check(somedayTasks.contains { $0.objectValue?["id"] == uuid(proposalID) && $0.objectValue?["someday"] == true }
          && somedayTasks.contains { $0.objectValue?["id"] == uuid(aliasedCaptureID) && $0.objectValue?["someday"] == false }
          && !somedayTasks.contains { $0.objectValue?["id"] == uuid(planID) },
          "Someday includes ordinary undated captures without changing the explicit choice")
    _ = try call(.scheduleTask, ["task_id": uuid(proposalID), "start": .string(MCPDates.timestamp(slotStart))])
    check(try call(.listTasks, ["view": "someday", "query": "excellence proposal"])["tasks"]!.arrayValue!.isEmpty,
          "A calendar slot schedules even a task explicitly set aside")
    _ = try call(.unscheduleTask, ["task_id": uuid(proposalID)])
    try rejects(.updateTask, ["task_id": uuid(proposalID), "someday": true, "due_date": "2030-04-02"])
    try rejects(.updateTask, ["task_id": uuid(proposalID), "flagged": true, "priority": 0])
    _ = try call(.updateTask, ["task_id": uuid(proposalID), "priority": 2])
    check(proposal.isFlagged && proposal.isStarred, "an older client's priority flags the task")
    check(try call(.listTasks, ["view": "flagged"])["tasks"]!.arrayValue!.contains { $0.objectValue?["id"] == uuid(proposalID) },
          "list_tasks lists flagged tasks")
    _ = try call(.updateTask, ["task_id": uuid(proposalID), "someday": false, "tonight": true])
    check(!proposal.isSomeday && proposal.isEvening && proposal.dueDate.map { Calendar.current.isDateInToday($0) } == true,
          "tonight with no day is this evening")
    // Tonight keeps a timed task's time, on create and update.
    let timedTonightID = id(try call(.createTask, [
        "title": "Call the plumber", "list_id": uuid(workID), "due_date": "2030-04-01T19:00:00Z", "tonight": true,
    ]), "task")
    let timedTonight = store.block(id: timedTonightID)!
    check(timedTonight.isEvening && timedTonight.includesTime && MCPDates.timestamp(timedTonight.dueDate!) == "2030-04-01T19:00:00.000000000Z",
          "create_task keeps a 19:00 due time with tonight")
    let catID = id(try call(.createTask, ["title": "Feed the cat", "list_id": uuid(workID), "due_date": "2030-04-02T20:30:00Z"]), "task")
    _ = try call(.updateTask, ["task_id": uuid(catID), "tonight": true])
    let cat = store.block(id: catID)!
    check(cat.isEvening && cat.includesTime && MCPDates.timestamp(cat.dueDate!) == "2030-04-02T20:30:00.000000000Z",
          "update_task's tonight keeps the task's time")
    _ = try call(.updateTask, ["task_id": uuid(catID), "tonight": false])
    check(!cat.isEvening && cat.includesTime && MCPDates.timestamp(cat.dueDate!) == "2030-04-02T20:30:00.000000000Z",
          "tonight false keeps the day and time")
    try rejects(.updateTask, ["task_id": uuid(catID), "due_date": .null, "tonight": true])
    _ = try call(.updateTask, ["task_id": uuid(proposalID), "repeat": ["frequency": "weekly", "paused": true]])
    check(proposal.recurrence?.isPaused == true, "a repeat can be paused")
    let repeatValue = try call(.getTask, ["task_id": uuid(proposalID)])["task"]!.objectValue!["recurrence"]!.objectValue!
    check(repeatValue["paused"] == .bool(true), "get_task says a repeat is paused")
    _ = try call(.updateTask, ["task_id": uuid(proposalID), "repeat": ["frequency": "weekly", "interval": 2]])
    check(proposal.recurrence?.isPaused == true && proposal.recurrence?.interval == 2, "a new rule keeps the pause unless it says otherwise")

    // The agent change log: Today's review of what an agent did, and its Undo.
    let logURL = storeURL.deletingLastPathComponent().appendingPathComponent("AgentChanges-\(UUID().uuidString).json")
    let log = AgentChangeLog(store: store, fileURL: logURL)
    adapter.changeLog = log
    callingClient = "Claude"
    let added = try ["Pick two test groups", "Book a room for the spring kickoff", "Outline the proposal"].map { title in
        id(try call(.createTask, ["title": .string(title), "list_id": uuid(workID), "due_date": "2030-05-06"]), "task")
    }
    check(store.block(id: added[0])?.source?.agentName == "Claude", "the connected client's name is the source")
    let flights = store.appendBlock(kind: .task, text: "Book Vienna flights", to: DocumentContext(listID: workID))
    flights.dueDate = Calendar.current.startOfDay(for: .now)
    store.save()
    _ = try call(.updateTask, ["task_id": uuid(flights.id), "due_date": "2030-05-08"])
    check(log.review?.summary == "Claude added 3 tasks and moved 1", "the review sums up what the agent did: \(log.review?.summary ?? "none")")
    let moved = log.change(for: flights.id)!
    check(moved.kind == .moved && moved.before?.when == .today() && MCPDates.day(moved.after!.dueDate!) == "2030-05-08",
          "a re-dated task is a move, with its day before and after")
    _ = try call(.updateTask, ["task_id": uuid(flights.id), "title": "Book Vienna flights for May"])
    check(log.change(for: flights.id)?.kind == .moved && log.changes.count == 4, "another change to the same task folds into its entry, the move")
    _ = try call(.updateTask, ["task_id": uuid(added[2]), "due_date": "2030-05-09"])
    check(log.change(for: added[2])?.kind == .added, "an added task stays added when the agent then moves it")
    check(AgentChangeLog(store: store, fileURL: logURL).changes == log.changes, "the review is kept on this Mac across launches")
    check(log.undo(log.change(for: flights.id)!.id), "one change can be undone")
    check(flights.text == "Book Vienna flights" && flights.dueDate == Calendar.current.startOfDay(for: .now) && log.changes.count == 3,
          "undoing it puts back its title and day")
    _ = try call(.setTaskCompleted, ["task_id": uuid(added[1]), "completed": true])
    check(log.change(for: added[1])?.kind == .added, "completing an added task keeps it added")
    let doneID = id(try call(.createTask, ["title": "Send the agenda", "list_id": uuid(workID)]), "task")
    let trashedID = id(try call(.createTask, ["title": "Old idea", "list_id": uuid(workID)]), "task")
    log.keep()
    check(log.review == nil, "Keep ends the review")
    _ = try call(.setTaskCompleted, ["task_id": uuid(doneID), "completed": true])
    check(log.review?.summary == "Claude completed 1 task" && store.block(id: doneID)?.isCompleted == true, "a completion is reviewed")
    _ = try call(.trashBlock, ["block_id": uuid(trashedID)])
    check(log.change(for: trashedID)?.kind == .trashed && store.block(id: trashedID) == nil, "a task moved to Trash is reviewed")
    _ = try call(.createTask, ["title": "Short-lived", "list_id": uuid(workID)])
    check(log.undoAll() == 3 && log.review == nil, "Undo all takes back every change")
    let shortLived = try store.context.fetchCount(FetchDescriptor<Block>(predicate: #Predicate { $0.text == "Short-lived" }))
    check(store.block(id: doneID)?.isCompleted == false && store.block(id: trashedID) != nil && shortLived == 0,
          "the completion is reopened, the trashed task restored and the added one gone")
    check(!FileManager.default.fileExists(atPath: logURL.path), "a finished review leaves nothing on disk")

    // Changed and changed back is nothing to review.
    let roundTrip = store.appendBlock(kind: .task, text: "Water the ferns", to: DocumentContext(listID: workID))
    roundTrip.dueDate = Calendar.current.startOfDay(for: .now)
    store.save()
    _ = try call(.updateTask, ["task_id": uuid(roundTrip.id), "due_date": "2030-05-08"])
    _ = try call(.updateTask, ["task_id": uuid(roundTrip.id), "due_date": .string(MCPDates.day(Calendar.current.startOfDay(for: .now)))])
    check(log.change(for: roundTrip.id) == nil, "Today → Tue → Today leaves nothing to review")

    // Undoing an agent's reopen puts the completion back exactly: when it
    // was done, with no new record, history or rolled repeat.
    let finished = store.appendBlock(kind: .task, text: "File the receipts", to: DocumentContext(listID: workID))
    store.save()
    let finishedAt = Date(timeIntervalSinceReferenceDate: 790_000_000)
    store.toggleCompletion(finished, now: finishedAt)
    let recordsBeforeReopen = store.completionRecords(taskID: finished.id).map(\.id)
    _ = try call(.setTaskCompleted, ["task_id": uuid(finished.id), "completed": false])
    check(!finished.isCompleted && log.change(for: finished.id)?.kind == .edited && log.change(for: finished.id)?.before?.completedAt == finishedAt,
          "an agent's reopen is reviewed, with when the task was done")
    let eventsAfterReopen = try store.taskActivity(for: finished.id).count
    check(log.undo(log.change(for: finished.id)!.id), "the reopen can be undone")
    check(finished.isCompleted && finished.completedAt == finishedAt && store.completionRecords(taskID: finished.id).map(\.id) == recordsBeforeReopen,
          "Undo restores the completion and when it was done, making no new record")
    check(try store.taskActivity(for: finished.id).count == eventsAfterReopen - 1, "and takes away the reopen's history")

    // Undoing an agent's completion of a repeat goes back to that occurrence,
    // removing the record and history the completion made.
    let watering = store.appendBlock(kind: .task, text: "Water the plants", to: DocumentContext(listID: workID))
    let wateringStep = store.appendBlock(kind: .task, text: "Fill the can", to: DocumentContext(listID: workID, rootBlockID: watering.id))
    watering.dueDate = Calendar.current.startOfDay(for: .now)
    watering.recurrence = .weekly
    store.save()
    wateringStep.isCompleted = true
    wateringStep.completedAt = finishedAt
    store.save()
    let due = watering.dueDate, occurrence = watering.occurrenceID, wateringRule = watering.recurrenceData
    let wateringEvents = try store.taskActivity(for: watering.id).map(\.id)
    _ = try call(.setTaskCompleted, ["task_id": uuid(watering.id), "completed": true])
    let made = log.change(for: watering.id)
    check(made?.kind == .completed && watering.dueDate != due && !(made?.completionRecordIDs ?? []).isEmpty && !(made?.eventIDs ?? []).isEmpty,
          "the repeat rolled on, its record and history kept on the change")
    check(wateringStep.isCompleted == false && made?.subtasksBefore?[wateringStep.id]?.isCompleted == true, "its done step was reset, as it was kept")
    check(made?.subtasksAfter?[wateringStep.id]?.isCompleted == false, "and as the agent left it")
    // The person renames the step before reviewing: Undo keeps their name.
    wateringStep.text = "Fill the blue can"
    store.save()
    check(log.undo(made!.id), "the repeat's completion can be undone")
    check(wateringStep.text == "Fill the blue can", "Undo takes back only the agent's change to a step, not the person's since")
    check(watering.dueDate == due && watering.occurrenceID == occurrence && watering.recurrenceData == wateringRule && !watering.isCompleted,
          "Undo puts the task back on the occurrence the agent completed")
    let wateringEventsAfter = try store.taskActivity(for: watering.id).map(\.id)
    check(store.completionRecords(taskID: watering.id).isEmpty && wateringEventsAfter == wateringEvents,
          "and removes the completion record and history it made, recording none of its own")
    check(wateringStep.isCompleted && wateringStep.completedAt == finishedAt, "and puts the step back as it was")

    // Changed, then trashed: Undo takes back both.
    let errand = store.appendBlock(kind: .task, text: "Return the parcel", to: DocumentContext(listID: workID))
    errand.dueDate = Calendar.current.startOfDay(for: .now)
    store.save()
    let errandDue = errand.dueDate
    _ = try call(.updateTask, ["task_id": uuid(errand.id), "title": "Return the parcel to the depot", "due_date": "2030-05-08"])
    _ = try call(.trashBlock, ["block_id": uuid(errand.id)])
    check(log.change(for: errand.id)?.kind == .trashed && log.undo(log.change(for: errand.id)!.id), "a changed task then trashed can be undone")
    let returned = store.block(id: errand.id)
    check(returned?.text == "Return the parcel" && returned?.dueDate == errandDue, "and comes back as it was before the agent's first change")

    // The calendar slots an agent's completion or deferral removes come back with Undo.
    let slotted = store.appendBlock(kind: .task, text: "Draft the budget", to: DocumentContext(listID: workID))
    store.save()
    let freedStart = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now))!.addingTimeInterval(36_000)
    let slotID = store.setPlacement(for: slotted, start: freedStart, end: freedStart.addingTimeInterval(3_600), isPinned: true)!.id
    let removals: [(OpenlistMCPTool, [String: MCPValue])] = [
        (.setTaskCompleted, ["task_id": uuid(slotted.id), "completed": true]),
        (.updateTask, ["task_id": uuid(slotted.id), "deferred_until": "2030-05-08"]),
    ]
    for (tool, arguments) in removals {
        _ = try call(tool, arguments)
        check(store.placements(taskID: slotted.id).isEmpty, "\(tool.rawValue) clears the task's slot")
        check(log.undo(log.change(for: slotted.id)!.id), "\(tool.rawValue) can be undone")
        let slot = store.placements(taskID: slotted.id)
        check(slot.map(\.id) == [slotID] && slot[0].start == freedStart && slot[0].isPinned && !slotted.isCompleted && slotted.deferredUntil == nil,
              "Undo puts the slot back where it was")
    }

    // A label deleted before the Undo doesn't return as an id nothing knows.
    let retired = store.findOrCreateLabel(named: "Retired")!
    let tagged = store.appendBlock(kind: .task, text: "Sort the samples", to: DocumentContext(listID: workID))
    tagged.labelIDs = [retired.id]
    store.save()
    _ = try call(.updateTask, ["task_id": uuid(tagged.id), "label_ids": .array([])])
    check(tagged.labelIDs.isEmpty, "the agent takes the label off")
    _ = store.deleteLabel(retired)
    check(log.undo(log.change(for: tagged.id)!.id) && tagged.labelIDs.isEmpty, "Undo leaves out a label deleted since")
    adapter.changeLog = nil
    callingClient = nil
} else if phase == "reopen" {
    let all = try store.context.fetch(FetchDescriptor<Block>())
    check(all.contains { $0.text == "Created over MCP HTTP" }, "a separate process reopens HTTP-created data")
    check(all.contains { $0.text == "Created through packaged stdio" }, "a separate process reopens data created through the native launcher")
    let task = all.first { $0.note == "Persistent fixture note" }!
    check(task.text == "User's pending title" && task.recurrence?.frequency == .daily, "rollback and recurrence remain durable")
    check(all.contains { $0.text == "Nested context" && $0.listID == task.listID }, "subtree move remains durable")
    check(all.contains { $0.text == "Aliased Inbox capture" && $0.listID == store.inboxList()?.id }, "MCP captures through iCloud aliases remain canonical after reopening")
    check(store.allLabels().count == 1, "label creation remains durable")
    let plan = all.first { $0.text == "Plan over MCP" }!
    check(plan.schedulingEstimateMinutes == 45 && store.placements(taskID: plan.id).count == 1, "a duration and a calendar slot remain durable")
    check(!all.contains { $0.text == "Edited line" && $0.trashID == nil }, "trashed content stays in Trash")

    let readonly = try ModelContainer(for: schema, configurations: [
        ModelConfiguration(schema: schema, url: storeURL, allowsSave: false),
    ])
    let failingStore = Store(context: readonly.mainContext)
    let failingAdapter = MCPStoreAdapter(store: failingStore)
    let before = failingStore.blocks(inList: store.inboxList()!.id).count
    let failed = try failingAdapter.call(OpenlistMCPTool.createTask.rawValue, arguments: ["title": "Cannot be saved"], allowsWrites: true)
    check(failed.isError == true && failingStore.persistenceError != nil, "a real disk-save failure is never acknowledged as success")
    check(!failingStore.context.hasChanges && failingStore.blocks(inList: store.inboxList()!.id).count == before, "failed persistence rolls back the agent insertion")
}

print("\(checks) MCP store/protocol checks passed (\(phase))")
