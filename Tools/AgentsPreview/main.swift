import AppKit
import SwiftData
import SwiftUI
import Observation
import Darwin
@testable import OpenlistWorkbench

// Local-only fixture for the combined beta. Running as an app gives the
// same workbench a normal Dock tile. No network or file grants.
func startSession(firstUse: Bool = false) -> Never {
    let path = Bundle.main.executableURL!.path
    let base = (NSTemporaryDirectory() as NSString).appendingPathComponent("OpenlistOfflineTour")
    let id = UUID().uuidString
    let folder = (base as NSString).appendingPathComponent(id)
    setenv("OpenlistReviewHandoff", "off", 1)
    setenv("OpenlistOfflineFirstUse", firstUse ? "1" : "0", 1)
    setenv("OpenlistOfflineRun", id, 1)
    let words: [UnsafeMutablePointer<CChar>?] = [strdup(path), strdup(folder), strdup(id), nil]
    words.withUnsafeBufferPointer { buffer in
        _ = execv(path, buffer.baseAddress!)
    }
    exit(70)
}

final class Memory: T3CredentialStorage {
    func load() -> T3Credential? { nil }
    func save(_ credential: T3Credential?) throws {}
}

@Observable final class Tour {
    let firstUse = ProcessInfo.processInfo.environment["OpenlistOfflineFirstUse"] == "1"
    let workspace: AppEnvironment
    let model: ModelContainer
    let welcome: Block
    let project: Block
    let lunch: Block
    let root: URL
    private var scheduled = Set<UUID>()
    var dotPaused = false {
        didSet {
            chat.dotSubscribed = !dotPaused
            if !dotPaused { scheduleDots(resuming: true) }
        }
    }
    var failed = false
    var lastSteer: String?
    var chat: ChatGPTConnection { workspace.chatGPT }
    var desk: HandoffCenter { workspace.handoffs }
    var inbox: DotInbox { DotInbox(connection: chat) }

    init() throws {
        let path = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        self.root = path
        let folder = path.appendingPathComponent("lantern", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let schema = AppPersistence.schema
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let model = try ModelContainer(for: schema, configurations: [config])
        self.model = model
        let env = AppEnvironment(context: model.mainContext, sync: ICloudSyncMonitor(unavailableReason: "Offline tour"), makeHandoffs: { store, settings, workbench in
            var system = HandoffCenter.System()
            system.open = { _ in true }
            system.appFor = { url in ["claude-cli", "codex", "t3code"].contains(url.scheme ?? "") ? folder : nil }
            system.bringForward = { _ in true }
            system.copy = { _ in }
            system.chooseFolder = { _ in folder }
            system.notify = { _ in }
            system.withdraw = { _ in }
            system.isInFront = { true }
            return HandoffCenter(store: store, settings: settings, workbench: workbench,
                shared: HandoffFolder(root: path.appendingPathComponent("local")), fileURL: nil,
                t3: T3Client(storage: Memory(), ports: []), system: system)
        })
        self.workspace = env
        guard let sample = env.chatGPT.storage as? HandoffSample else { throw CocoaError(.featureUnsupported) }
        let store = env.store
        store.bootstrap()
        let lantern = store.createList(title: "Lantern", icon: "🏮", accent: .orange, in: store.defaultSection())
        let home = store.createList(title: "Home", icon: "🏡", accent: .green, in: store.defaultSection())
        func task(_ title: String, _ list: TaskList) -> Block {
            let block = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: list.id))
            store.setDueDate(Calendar.current.startOfDay(for: Date()), for: block)
            store.save()
            return block
        }
        project = task("Add a filter for labels", lantern)
        welcome = task("Plan the team welcome", lantern)
        lunch = task("Organise a team lunch", home)
        let notes = task("Write the release notes", lantern)
        _ = task("Take the film in for developing", home)
        _ = task("Check the new app icon in dark mode", lantern)
        _ = task("Pick up oat milk", home)
        env.bootstrap()
        sample.stepDot = { [weak self] id in
            guard let self, dotPaused else { return }
            do { try advanceDot(id); failed = false }
            catch { failed = true }
        }
        if firstUse {
            let trip = task("Find hotels in Auckland", home)
            env.workbench.go(.list(home.id))
            env.workbench.inspect(trip.id)
            return
        }
        env.workbench.go(.today)
        env.settings.handsOffTasks = true
        env.settings.disabledProjectAgents = []
        env.settings.defaultHarness = .draft(.chatGPT)
        desk.activate()
        desk.rememberForChecks(.init(agent: .claude, background: false, place: HandoffPlace(path: folder.path)), for: lantern.id)
        desk.handOff([project.id])
        desk.live[project.id]?.canReport = true
        desk.live[project.id]?.background = true
        desk.live[project.id]?.thread = Handoff.Thread(id: "offline-label-filter", link: nil, runID: "preview")
        desk.system.previewReply = { [weak self] job, words in
            guard let self, job.taskID == self.project.id else { return }
            self.lastSteer = words
            self.desk.hear(.init(at: .now, agent: job.agent.rawValue, code: job.code, kind: .update,
                                 text: "Got it. “\(HandoffText.oneLine(words, 58))”"))
        }
        env.workbench.clearActivityHistory()
        env.workbench.dismissTray()
        env.workbench.clearSelection()
        chat.setEnabled(true)
        chat.signIn()
        chat.showWelcome = false
        guard chat.connected else { throw CocoaError(.featureUnsupported) }
        chat.dotAvailable = true
        chat.dotSubscribed = true
        // Seed one working request, one question and one review through the same
        // queue operations a connected dot uses. No listener or credentials.
        try seed(welcome, action: .checklist, request: "Prepare a short checklist for our first team welcome.")
        try seed(lunch, action: .checklist, request: "Plan a team lunch everyone can join.")
        try advanceDot(chat.handoffs[lunch.id]?.id)
        try seed(notes, action: .enrich, request: "Draft a short announcement about label filters.")
        try advanceDot(chat.handoffs[notes.id]?.id)
        chat.onDotChange = { [weak self] in self?.scheduleDots() }
        chat.planner.setAutomatic(true)
        // Capture through the real save observer. The account, title classifier
        // and responders are local samples in this isolated app.
        let stay = CaptureSnapshot(title: "Find hotels in Auckland", date: Calendar.current.startOfDay(for: Date()), source: .quickCapture)
        let trip = try store.saveCapture(stay, destinationID: home.id)
        env.workbench.go(.list(home.id))
        env.workbench.inspect(trip.id)
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self else { return }
            if let job = desk.live[project.id], lastSteer == nil {
                desk.hear(.init(at: .now, agent: "claude", code: job.code, kind: .prompt))
                desk.hear(.init(at: .now, agent: "claude", code: job.code, kind: .update, text: "Finding the label picker"))
            }
            try? await Task.sleep(for: .seconds(4))
            if let job = desk.live[project.id], job.isWorking, lastSteer == nil {
                desk.hear(.init(at: .now, agent: "claude", code: job.code, kind: .update, text: "Checking the filter in dark mode"))
            }
        }
    }

    private func seed(_ task: Block, action: TaskHandoff.Action, request: String) throws {
        guard let listID = task.listID,
              chat.send(TaskHandoff(taskID: task.id, listID: listID, title: task.text, note: nil,
                                    instructions: request, action: action, agent: .dot, model: "")),
              let job = chat.handoffs[task.id] else { throw CocoaError(.featureUnsupported) }
        _ = try inbox.call(.claim, arguments: ["handoff_id": job.id.uuidString])
    }

    /// Follow the current ID, including a reply to a question or a change made
    /// mid-turn. Older timers can never answer a newer assignment.
    private func scheduleDots(resuming: Bool = false) {
        guard !dotPaused else { return }
        for job in pendingDots where (resuming || job.dot == .queued) && scheduled.insert(job.id).inserted {
            Task { [weak self] in
                if job.dot == .queued { try? await Task.sleep(for: .milliseconds(1100)) }
                guard let self else { return }
                defer { scheduled.remove(job.id) }
                guard !dotPaused, let active = pendingDots.first(where: { $0.id == job.id }) else { return }
                do {
                    if active.dot == .queued { try advanceDot(job.id) }
                    try await Task.sleep(for: .seconds(2))
                    guard !dotPaused, pendingDots.contains(where: { $0.id == job.id && $0.dot == .claimed }) else { return }
                    try advanceDot(job.id)
                } catch { failed = true }
            }
        }
    }

    func asks(_ job: ChatGPTConnection.Handoff) -> Bool {
        [welcome.id, lunch.id].contains(job.request.taskID) && job.sentBrief == nil &&
            job.conversation?.submitted == nil && job.request.action == .checklist
    }

    var pendingDots: [ChatGPTConnection.Handoff] {
        chat.handoffs.values.filter { inbox.current($0) }.sorted { $0.started < $1.started }
    }
    func resumeSample() {
        guard let job = desk.live[project.id], job.isWorking, job.newest > .distantPast,
              Date.now.timeIntervalSince(job.newest) > Handoff.quietAfter else { return }
        desk.hear(.init(at: .now, agent: job.agent.rawValue, code: job.code, kind: .update,
                        text: "Rechecking the filter in dark mode"))
    }
    var pendingCode: Handoff? {
        desk.order.compactMap { desk.item($0) }.first { !$0.isYours }
    }
    func finishCoding() {
        guard let job = pendingCode else { return }
        let demo = job.taskID == project.id
        var summary = demo ? "Added a label filter beside Search. The current label stays selected when you return to the list. I checked light mode, dark mode and an empty result." : "The sample change is ready for review. No files were changed during the tour."
        if demo, let lastSteer {
            summary += "\n\nYour instruction was “\(HandoffText.oneLine(lastSteer, 180))”."
        }
        desk.hear(.init(at: .now, agent: job.agent.rawValue, code: job.code, kind: .report, text: summary, outcome: .finished, followUps: demo ? ["Try the filter with two labels", "Add a keyboard shortcut"] : nil))
    }
    func advanceDot(_ id: UUID?) throws {
        guard let job = pendingDots.first(where: { id == $0.id }) else { return }
        var args: [String: Any] = ["handoff_id": job.id.uuidString]
        if job.dot != .claimed {
            _ = try inbox.call(.claim, arguments: args)
        } else if asks(job) {
            let team = job.request.taskID == welcome.id
            args["questions"] = [["kind": "choice", "label": team ? "How will the team meet?" : "Where should we eat?",
                                  "required": true, "options": team ? ["In person", "Video call", "Hybrid"] : ["Office", "Restaurant", "Picnic"]] as [String: Any]]
            _ = try inbox.call(.ask, arguments: args)
        } else {
            let update = job.conversation?.updates.last.map { HandoffText.oneLine($0, 120) }
            switch job.request.action {
            case .checklist:
                let words = job.request.instructions.lowercased()
                let setup = words.contains("video call") ? "Send a video link with the agenda" : words.contains("hybrid") ? "Reserve a room and check the video link" : "Reserve a room and send directions"
                var tasks: [String]
                if job.request.taskID == welcome.id {
                    tasks = [setup, "Pair each new colleague with a buddy", "Leave ten minutes for questions"]
                } else if job.request.taskID == lunch.id {
                    let venue = words.contains("picnic") ? "Choose a park and a rainy-day backup" :
                        words.contains("restaurant") ? "Find a restaurant with room for everyone" : "Choose a room for lunch"
                    tasks = ["Check allergies and dietary needs", venue, "Share the time and location"]
                } else {
                    tasks = ["Confirm the scope", "Choose a first step", "Check the outcome"]
                }
                for message in (job.conversation?.updates ?? []).suffix(12 - tasks.count) {
                    let step = HandoffText.oneLine(message, 120)
                    let title = step.prefix(1).uppercased() + step.dropFirst()
                    if !tasks.contains(title) { tasks.append(title) }
                }
                args["tasks"] = tasks
            case .research:
                if job.request.title.localizedCaseInsensitiveContains("Auckland") {
                    let comparison = HandoffSample.stays(job.request, updates: job.conversation?.updates ?? [])
                    args["text"] = comparison.text
                    args["sources"] = comparison.sources.map { ["url": $0.url.absoluteString, "title": $0.title] }
                } else {
                    args["text"] = "This offline example shows how a dot returns a draft with a source. [1]"
                    args["sources"] = [["url":"https://source.example/", "title":"Sample reference"]]
                }
            case .enrich:
                let base = "Filter your list by label to focus on one kind of task. Your selection stays in place when you come back."
                args["text"] = update.map { $0.lowercased().contains("short") ? "Filter by label. Pick up where you left off." : base + "\n\n" + $0 } ?? base
            case .code: args["text"] = "let selectedLabels: Set<String> = []"
            }
            _ = try inbox.call(.submit, arguments: args)
        }
    }
    func finish() {
        desk.deactivate()
        ReviewSession.defaults.removePersistentDomain(forName: ReviewSession.suiteName)
        guard root.deletingLastPathComponent().lastPathComponent == "OpenlistOfflineTour",
              root.lastPathComponent == CommandLine.arguments[2],
              UUID(uuidString: root.lastPathComponent) != nil else { return }
        try? FileManager.default.removeItem(at: root)
    }
}

struct TourBar: View {
    let tour: Tour
    private var paused: Binding<Bool> {
        Binding(get: { tour.dotPaused }, set: { tour.dotPaused = $0 })
    }
    @State private var showHarnesses = false

    func nextStep(_ dot: ChatGPTConnection.Handoff) -> String {
        if dot.dot != .claimed { return "Dot picks up task" }
        return tour.asks(dot) ? "Dot asks a question" : "Return dot result"
    }

    func advance(_ dot: ChatGPTConnection.Handoff) {
        do { try tour.advanceDot(dot.id); tour.failed = false } catch { tour.failed = true }
    }

    var body: some View {
        HStack(spacing: 12) {
            Label(tour.failed ? "Restart the preview" : "Offline preview", systemImage: "play.circle.fill")
                .font(.callout.weight(.semibold)).help("Sample tasks and replies. Nothing leaves this preview.")
            Spacer(minLength: 6)
            Button { showHarnesses = true } label: { Label("Agent settings", systemImage: "gearshape") }
                .accessibilityIdentifier("tour.settings")
                .keyboardShortcut(",", modifiers: .command)
                .sheet(isPresented: $showHarnesses) {
                    VStack(spacing: 0) {
                        HStack {
                            Text("Offline tour · Sample connections only").foregroundStyle(NX.textSecondary)
                            Spacer()
                            Button("Done") { showHarnesses = false }
                                .keyboardShortcut(.cancelAction)
                                .accessibilityIdentifier("tour.settings.close")
                        }.padding(.horizontal, 32).padding(.vertical, 14)
                        Divider()
                        NextSettingsPane(tab: .agents)
                    }
                    .environment(tour.workspace)
                    .environment(\.nextStyle, tour.workspace.workbench.style)
                    .modelContainer(tour.model)
                    .background(NX.surface)
                    .frame(width: 720, height: min(715, (NSScreen.main?.visibleFrame.height ?? 830) - 112))
                }
            Menu("Simulate") {
                Button(tour.firstUse ? "Restart with agents" : "Restart before sign-in") {
                    tour.finish()
                    startSession(firstUse: !tour.firstUse)
                }
                .accessibilityIdentifier("tour.signIn")
                if tour.chat.dotAvailable {
                    Divider()
                    Toggle("Pause dot", isOn: paused)
                        .help("Step through pickup and replies manually.")
                        .accessibilityIdentifier("tour.pause")
                }
                let dots = tour.pendingDots
                if dots.count > 1 {
                    Menu("My dot · \(dots.count) tasks") {
                        ForEach(dots) { job in
                            Button { advance(job) } label: {
                                Text(verbatim: "\(nextStep(job)) · \(job.request.title)")
                            }
                        }
                    }.fixedSize().accessibilityIdentifier("tour.dots")
                } else if let dot = dots.first {
                    Button(nextStep(dot)) { advance(dot) }
                        .help(dot.request.title).accessibilityIdentifier("tour.dot")
                } else if let job = tour.chat.handoffs[tour.welcome.id], case .questions = job.state {
                    Button("Answer dot") { tour.workspace.showAgentTask(tour.welcome.id) }
                }
                if tour.pendingCode != nil {
                    Button("Return project result") { tour.finishCoding() }.accessibilityIdentifier("tour.project")
                }
            }
            .fixedSize()
            .accessibilityIdentifier("tour.simulate")
            Button { tour.finish(); startSession() } label: { Image(systemName: "arrow.counterclockwise") }
                .accessibilityLabel("Restart offline tour").help("Start over with fresh sample data").accessibilityIdentifier("tour.reset")
        }
        .controlSize(.regular)
        .padding(.horizontal, 20).frame(height: 48)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }
}

final class TourApp: NSObject, NSApplicationDelegate {
    var window: NSWindow?
    var tour: Tour?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let mainMenu = NSMenu()
        let file = NSMenuItem()
        let menu = NSMenu(title: "Openlist Agents Lab")
        menu.addItem(withTitle: "Quit Openlist Agents Lab", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        mainMenu.addItem(file)
        mainMenu.setSubmenu(menu, for: file)
        let edits = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        for (title, selector, key) in [("Undo", "undo:", "z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        mainMenu.addItem(edits)
        mainMenu.setSubmenu(edit, for: edits)
        NSApp.mainMenu = mainMenu
        do {
            let t = try Tour()
            tour = t
            let frame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: min(frame.width - 38, 1220), height: min(frame.height - 28, 850)), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window = win
            win.title = "Openlist Agents Lab"
            win.isReleasedWhenClosed = false
            win.isRestorable = false
            win.minSize = NSSize(width: 920, height: 560)
            win.contentView = NSHostingView(rootView: VStack(spacing: 0) {
                RootView().environment(t.workspace).modelContainer(t.model)
                TourBar(tour: t)
            }
            .environment(\.calendar, t.workspace.settings.calendar)
            // A sandboxed app can still ask a browser to go online. Never
            // open a real account or a fictional source from a sample.
            .environment(\.openURL, OpenURLAction { _ in
                t.workspace.workbench.showTray("Links are offline in this preview", icon: "network.slash")
                return .discarded
            }))
            win.center()
            win.makeKeyAndOrderFront(nil)
        } catch {
            let alert = NSAlert()
            alert.messageText = "The offline preview couldn’t start."
            alert.informativeText = "The sample library or account was unavailable. Reopen the preview and try again."
            alert.runModal()
            NSApp.terminate(nil)
        }
    }
    func applicationDidBecomeActive(_ notification: Notification) { tour?.resumeSample() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { tour?.finish() }
}

guard CommandLine.arguments.count == 3,
      UUID(uuidString: CommandLine.arguments[2]) != nil,
      CommandLine.arguments[2] == ProcessInfo.processInfo.environment["OpenlistOfflineRun"],
      CommandLine.arguments[1] == ((NSTemporaryDirectory() as NSString).appendingPathComponent("OpenlistOfflineTour") as NSString).appendingPathComponent(CommandLine.arguments[2]) else {
    if ProcessInfo.processInfo.environment["OpenlistOfflineRun"] != nil { exit(71) }
    startSession()
}
guard HandoffSample.current != nil else { exit(72) }
let app = NSApplication.shared
let delegate = TourApp()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
