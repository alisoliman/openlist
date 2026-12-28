import AppKit
import SwiftData
@testable import OpenlistWorkbench

/// The background route through the real T3 Code, with the app's own code: its
/// sign-in, which the person approves in their browser, then small tasks for
/// Claude Code in folders T3 Code makes for them, and one look at a task in
/// `project`, which only reads. Every chat it starts is put away afterwards,
/// and the approval is given back.
@MainActor
func runLiveT3(project: URL) throws {
    let schema = AppPersistence.schema
    let model = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: container.appendingPathComponent("Live.store"), cloudKitDatabase: .none)])
    let stage = Stage(model, memory: Memory(), ports: Array(3773...3782))
    let (env, store, workbench, handoffs) = (stage.env, stage.store, stage.workbench, stage.env.handoffs)
    handoffs.followEvery = 2
    handoffs.grace = 0.5
    stage.outside.isLive = true
    stage.outside.schemes = ["claude-cli", "codex", "t3code"]
    env.settings.handsOffTasks = true
    env.bootstrap()
    stage.show(model)

    print("Approve Openlist in the page that just opened, and choose Auto.")
    handoffs.connectT3()
    stage.wait("approved", 300) { handoffs.t3State != .connecting }
    if case .failed(let why) = handoffs.t3State { print("t3: \(why)"); exit(1) }
    check(handoffs.canStart(.claude), "Claude Code can start: \(handoffs.t3Providers.map(\.kind))")
    print("t3: connected, with " + handoffs.t3Providers.map { "\($0.kind) (\($0.models.first?.id ?? "no model"))" }.joined(separator: ", "))

    var chats: Set<String> = []
    func putAway() {
        var done = false
        Task {
            for chat in chats {
                _ = try? await handoffs.t3.call("t3_thread_interrupt", ["threadId": chat, "stop": true])
                _ = try? await handoffs.t3.call("t3_thread_organize", ["threadId": chat, "action": "archive"])
            }
            await handoffs.t3.disconnect()
            done = true
        }
        stage.wait("put away", 60) { done }
    }
    func lines(_ id: UUID) -> String { handoffs.live[id]?.updates.map(\.text).joined(separator: " → ") ?? "" }

    let list = store.createList(title: "Lantern 0.9", icon: "🏮", accent: .orange, in: store.defaultSection())
    func hand(_ title: String, note: String) -> UUID {
        let task = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: list.id))
        task.note = note
        store.save()
        handoffs.handOff([task.id])
        if handoffs.sheet != nil {
            // The first asks where: nowhere in particular.
            handoffs.sheet?.choices = HandoffChoices(agent: .claude, hasNoFolder: true)
            handoffs.confirmSheet()
        }
        stage.letToastGo()
        return task.id
    }

    // Done, then changed.
    let haiku = hand("Write a haiku about lanterns", note: "Put it in haiku.txt. Nothing else.")
    stage.wait("it starts", 60) { handoffs.live[haiku]?.thread != nil || handoffs.live[haiku]?.state == .stopped }
    if let chat = handoffs.live[haiku]?.thread?.id { chats.insert(chat) }
    check(handoffs.live[haiku]?.state != .stopped, "started: \(handoffs.live[haiku]?.need ?? "") \(handoffs.live[haiku]?.detail ?? "")")
    stage.wait("it comes back", 240) { handoffs.live[haiku]?.isYours == true }
    print("t3: \(lines(haiku)) → \(handoffs.live[haiku]!.line(at: Date())): \(handoffs.live[haiku]?.summary ?? "")")
    check(handoffs.live[haiku]?.state == .back && handoffs.live[haiku]?.summaryIsLastMessage == false && !lines(haiku).isEmpty, "with a report in the shape asked for, and live steps on the way")
    handoffs.reply(haiku, "Make it about the sea instead.")
    stage.wait("asked for a change, it's working", 30) { handoffs.live[haiku]?.isWorking == true }
    stage.wait("and comes back again", 240) { handoffs.live[haiku]?.isYours == true }
    print("t3: changed → \(handoffs.live[haiku]?.summary ?? "")")

    // A question, answered from here.
    let colour = hand("Write my favourite colour into colour.txt", note: "I haven't said which colour it is, so ask me, and offer me three to choose from.")
    stage.wait("it asks", 240) { handoffs.live[colour]?.isYours == true }
    if let chat = handoffs.live[colour]?.thread?.id { chats.insert(chat) }
    print("t3: asks “\(handoffs.live[colour]?.need ?? "")” \(handoffs.live[colour]?.answers ?? [])")
    check(handoffs.live[colour]?.asksQuestion == true && handoffs.live[colour]?.answers.isEmpty == false, "with answers to choose from")
    check(handoffs.answer(colour, 1), "1 answers it")
    stage.wait("and it finishes", 240) { handoffs.live[colour]?.state == .back }
    print("t3: answered → \(handoffs.live[colour]?.summary ?? "")")

    // Stopped on its way.
    let long = hand("Count to a thousand", note: "Write each number into numbers.txt with a command of its own.")
    stage.wait("it's under way", 120) { handoffs.live[long]?.updates.isEmpty == false }
    let chat = handoffs.live[long]!.thread!.id
    chats.insert(chat)
    handoffs.takeBack(long)
    var status = ""
    stage.wait("Stop stops it", 60) {
        Task { status = ((try? await handoffs.t3.call("t3_thread_read", ["threadId": chat, "limit": 1]))?["thread"] as? [String: Any])?["status"] as? String ?? status }
        stage.spin(1)
        return ["interrupted", "cancelled", "completed"].contains(status)
    }
    print("t3: stopped (\(status))")

    // One look ahead, in a real project. It only reads.
    let ideas = store.createList(title: "Ideas", icon: "💡", accent: .green, in: store.defaultSection())
    let look = store.appendBlock(kind: .task, text: "Say in the README how to run only one check suite", to: DocumentContext(listID: ideas.id))
    look.updatedAt = Date().addingTimeInterval(-120)
    store.save()
    handoffs.rememberForChecks(HandoffChoices(agent: .claude, place: HandoffPlace(path: project.path)), for: ideas.id)
    env.settings.suggestsHandoffs = true
    handoffs.lookSoon()
    stage.wait("it has read the task", 320) { handoffs.briefs[look.id] != nil || handoffs.looksAgainAt > Date() }
    if let brief = handoffs.briefs[look.id] {
        print("t3: looked ahead → suits \(brief.isSuited), plan \(brief.plan), check \(brief.check ?? "none"), asks \(brief.questions.map(\.ask))")
    } else {
        print("t3: couldn't look ahead")
    }
    let read = handoffs.briefs[look.id] != nil
    putAway()
    check(read, "an agent can look at a task ahead of time")
    print("t3: passed, and its chats are archived and the approval given back")
}
