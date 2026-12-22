import CoreData
import Foundation
import SwiftData

// Built with the Block model as it was before the planning fields, so the
// SQLite store it writes is a real older library. The check executable then
// reads it closed (as restore does) and opens it with the current schema.
@main struct PrePlanningFixture {
    static func main() throws {
        let schema = Schema([TaskList.self, Block.self, SidebarSection.self, TaskLabel.self, Attachment.self,
                             ActivityEvent.self, WorkSession.self, CompletionRecord.self, SchedulePlacement.self])
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
        let context = container.mainContext
        context.autosaveEnabled = false
        let inbox = TaskList(title: "Inbox", isSystemInbox: true)
        inbox.id = UUID(uuidString: "20300000-0000-0000-0000-000000000001")!
        context.insert(inbox)
        let task = Block(kind: .task, text: "Planned in an older version", listID: inbox.id, sortIndex: 1)
        task.id = UUID(uuidString: "20300000-0000-0000-0000-000000000002")!
        task.dueDate = Date(timeIntervalSinceReferenceDate: 700_000_000)
        task.includesTime = true
        task.priorityRaw = 2
        task.recurrenceData = Data(#"{"frequency":"weekly","interval":1,"weekdays":[2],"anchor":"dueDate","completedOccurrences":1}"#.utf8)
        context.insert(task)
        let plain = Block(kind: .task, text: "Undated in an older version", listID: inbox.id, sortIndex: 2)
        plain.id = UUID(uuidString: "20300000-0000-0000-0000-000000000003")!
        context.insert(plain)
        context.insert(SidebarSection(title: "My lists", sortIndex: 0, isDefault: true))
        try context.save()
    }
}
