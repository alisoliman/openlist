//
//  ReviewTaskDetails.swift
//  openlist
//
//  A review session's `OpenlistOpenRoute=details`: MacTask's page, made in
//  the review copy, with "Record the demo GIF" open in its details card.
//  "details:closed" leaves the card closed, for recording it opening.
//  Debug and Dev review sessions only.
//

#if DEBUG
import AppKit
import SwiftData

@MainActor
enum ReviewTaskDetails {
    static func open(_ variant: String, env: AppEnvironment) {
        let store = env.store
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        // The coming Monday, the artboard's "Mon 7" from Saturday the 5th.
        let monday = (1...7).map(day).first { calendar.component(.weekday, from: $0) == 2 } ?? day(2)

        let list = store.createList(title: "Side projects", icon: "🛠️", accent: .green)
        let context = DocumentContext(listID: list.id)
        func task(_ title: String, due: Date? = nil) -> Block {
            let block = store.appendBlock(kind: .task, text: title, to: context)
            if let due { store.setDueDate(due, for: block) }
            return block
        }
        _ = store.appendBlock(kind: .heading2, text: "OpenRay 0.9", to: context)
        _ = task("Ship release notes", due: today)
        let demo = task("Record the demo GIF", due: day(1))
        if let label = store.findOrCreateLabel(named: "release") { demo.labelIDs = [label.id] }
        let crash = task("Fix clipboard history crash")
        _ = store.appendBlock(kind: .heading2, text: "Openlist", to: context)
        _ = task("Swap Schedule popover for the date panel", due: monday)
        _ = task("Ring icons for lists")
        store.complete(crash, now: .now)

        demo.note = "Show the launcher opening, a search, and the clipboard panel. Keep it under 10 seconds.\n\nExport at 2x, then compress below 3 MB for the forum."
        demo.source = TaskSource(.linear, title: "OPS-142", url: URL(string: "https://linear.app/openray/issue/OPS-142"))
        let cleaned = store.insertChild(kind: .task, text: "Clean the desktop", of: demo, at: .last)
        _ = store.insertChild(kind: .task, text: "Record at 2x", of: demo, at: .last)
        _ = store.insertChild(kind: .task, text: "Compress and upload", of: demo, at: .last)
        store.complete(cleaned, now: .now)
        // Its steps folded away on the page, as the artboard's list shows it.
        store.setCollapsed(true, for: demo)
        store.context.insert(Attachment(blockID: demo.id, filename: "review-demo-draft-\(UUID().uuidString).png",
                                        displayName: "demo-draft.gif", contentType: "image/png", byteCount: 4_100_000,
                                        contentData: thumbnail()))
        store.save()
        // Its deadline, set on Tuesday; made from Linear that day.
        let tuesday = (1...7).map { day(-$0) }.first { calendar.component(.weekday, from: $0) == 3 } ?? day(-2)
        _ = store.setDeadline(monday, for: [demo])
        store.save()
        for event in (try? store.taskActivity(for: demo.id)) ?? [] {
            event.timestamp = tuesday.addingTimeInterval(event.kind == .created ? 9 * 3600 : 9 * 3600 + 600)
        }
        demo.createdAt = tuesday.addingTimeInterval(9 * 3600)
        store.save()
        // Moved to tomorrow by Claude, two minutes ago.
        let before = AgentTaskState(demo)
        var moved = before
        moved.dueDate = day(1)
        var earlier = before
        earlier.dueDate = today
        env.mcp.agentChanges.record(.moved, taskID: demo.id, title: demo.text, agent: "Claude", before: earlier,
                                    after: moved, at: Date.now.addingTimeInterval(-120))
        env.workbench.go(.list(list.id))
        guard variant != "closed" else { return }
        let id = demo.id
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.8))
            env.workbench.inspect(id)
        }
    }

    /// The draft's frame: a dark gradient, as the artboard's tile.
    private static func thumbnail() -> Data? {
        let image = NSImage(size: NSSize(width: 108, height: 108), flipped: false) { rect in
            NSGradient(starting: NSColor(srgbRed: 0x2B / 255, green: 0x2D / 255, blue: 0x35 / 255, alpha: 1),
                       ending: NSColor(srgbRed: 0x6B / 255, green: 0x6E / 255, blue: 0x76 / 255, alpha: 1))?
                .draw(in: rect, angle: -45)
            return true
        }
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }
}
#endif
