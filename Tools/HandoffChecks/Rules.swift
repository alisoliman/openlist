import Foundation
@testable import OpenlistWorkbench

/// `text` with a made-up password or key where it has a ¤, so that no scanner takes these for real ones.
func made(_ text: String) -> String { text.replacingOccurrences(of: "¤", with: "abc" + "123") }

/// A handoff's states: every signal in turn, what the task says and whose turn it is.
private struct Run {
    var handoff = Handoff(taskID: UUID(), occurrenceID: UUID(), agent: .claude, background: false, at: Date(timeIntervalSince1970: 1_800_000_000))
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    mutating func at(_ seconds: Double, _ kind: HandoffSignal.Kind, _ text: String? = nil, from chat: String? = "A",
                     _ change: (inout HandoffSignal) -> Void = { _ in }) {
        var signal = HandoffSignal(at: start.addingTimeInterval(seconds), agent: "claude", code: handoff.code, chat: chat, kind: kind, text: text)
        change(&signal)
        handoff.apply(signal)
    }
    mutating func report(_ seconds: Double, _ outcome: HandoffSignal.Outcome, _ text: String, links: [String] = [], answers: [String] = [], from chat: String? = "A") {
        at(seconds, .report, text, from: chat) { ($0.outcome, $0.links, $0.answers) = (outcome, links, answers) }
    }
    func shows(_ seconds: Double) -> String { handoff.ending.map { $0.rawValue } ?? handoff.line(at: start.addingTimeInterval(seconds)) }
}

private func scenario(_ name: String, _ run: (inout Run) -> Void) {
    var it = Run()
    run(&it)
}

func runRules() {
    // A gap needs one read, while heartbeats, duplicates and unrelated
    // events must never turn into extra requests.
    var parser = T3Event.Parser(name: .settled, id: 4, threads: ["mine"])
    func frame(_ kind: String, thread: String = "mine", id: Int = 4, end: String = "\r\n", gap: Bool = false) -> [T3Event.Signal] {
        let text = """
        event: message
        data: {"jsonrpc":"2.0","method":"notifications/events/\(kind)",
        data: "params":{"_meta":{"io.modelcontextprotocol/subscriptionId":\(id)},"truncated":\(gap),
        data: "name":"thread.run_settled","eventId":"same","data":{"threadId":"\(thread)"}}}


        """
        return try! text.replacingOccurrences(of: "\n", with: end).utf8.compactMap { try parser.read($0) }
    }
    check(frame("active") == [.active], "multi-line SSE starts one subscription")
    check(frame("heartbeat").isEmpty && frame("active").isEmpty, "heartbeats and duplicate starts are silent")
    check(frame("event", thread: "other").isEmpty && frame("event", id: 5).isEmpty, "only hear our subscription and thread")
    check(frame("event", end: "\n") == [.changed("mine")] && frame("event").isEmpty, "deduplicate by event ID")
    check(frame("active", end: "\r", gap: true) == [.resync], "catch up on a truncated stream")
    let pull = "https://github.com/sam/lantern/pull/214"

    // MARK: States
    scenario("sent, works, reports, completed") { r in
        check(r.shows(0) == "Press Return in Claude Code" && !r.handoff.isYours, "handed off to its own window, it waits for Return")
        r.at(5, .prompt); r.at(9, .update, "Reading LoginView.swift")
        check(r.handoff.isWorking && r.shows(9) == "Reading LoginView.swift", "working, it says what it's doing")
        r.report(60, .finished, "Fixed", links: [pull])
        check(r.handoff.isYours && r.shows(60) == "Ready to check" && r.handoff.summary == "Fixed" && r.handoff.links.count == 1, "reported, it's the person's turn")
        r.at(66, .ended, "All done")
        check(r.handoff.summary == "Fixed", "the turn's end doesn't replace a report")
        r.handoff.end(.completed, at: r.start.addingTimeInterval(90))
        check(r.shows(90) == "completed" && r.handoff.updates.isEmpty, "over, its updates go")
    }
    scenario("its last message stands in for a summary") { r in
        r.at(5, .prompt); r.at(20, .ended, "Which database?")
        check(r.handoff.state == .back && r.handoff.summary == "Which database?" && r.handoff.summaryIsLastMessage, "no report: its last message")
        r.at(50, .prompt)
        check(r.handoff.isWorking, "the person writes on in the same chat, and it's the agent's again")
    }
    scenario("asks for permission in its own app") { r in
        r.at(5, .prompt); r.at(10, .asks, "Wants to run a command") { $0.command = "git push" }
        check(r.handoff.asksPermission && r.handoff.command == "git push" && r.shows(10) == "Wants to run a command", "what it wants, with the exact command")
        r.at(40, .update, "Pushing its branch")
        check(r.handoff.isWorking && r.handoff.command == nil, "allowed there, it goes on")
    }
    scenario("allowed, without a new update") { r in
        r.at(5, .prompt); r.at(10, .asks, "Wants to run a command"); r.at(30, .carriesOn)
        check(r.handoff.isWorking, "it goes on")
    }
    scenario("its question outlives the turn and the chat") { r in
        r.at(5, .prompt); r.report(30, .question, "I looked at both. Postgres or SQLite?", answers: ["SQLite", "Postgres"]); r.at(31, .carriesOn); r.at(33, .ended, "Let me know")
        check(r.handoff.asksQuestion && r.shows(33) == "Postgres or SQLite?" && r.handoff.answers == ["SQLite", "Postgres"], "its question, alone, with its answers")
        r.at(1900, .closed)
        check(r.handoff.asksQuestion, "a closed chat can still be answered")
    }
    scenario("closed at a permission prompt") { r in
        r.at(5, .prompt); r.at(10, .asks, "Wants to run a command"); r.at(20, .closed)
        check(r.handoff.state == .stopped && r.shows(20) == "The chat was closed", "nobody can allow that any more")
    }
    scenario("finished, with a server left running") { r in
        r.at(5, .prompt); r.report(60, .finished, "Fixed"); r.at(62, .ended, "Done") { $0.isStillWorking = true }
        check(r.handoff.state == .back, "what's still running doesn't undo a report")
    }
    scenario("stopped by the person, then steered") { r in
        r.at(5, .prompt); r.at(20, .interrupted)
        check(r.shows(20) == "You stopped it", "it says who")
        r.at(35, .prompt)
        check(r.handoff.isWorking && r.handoff.need == nil, "and goes on")
    }
    scenario("plan used up, then it goes on by itself") { r in
        r.at(5, .prompt); r.at(20, .failed, "Its plan is used up") { $0.detail = "Resets 3 PM" }
        check(r.handoff.state == .stopped && r.handoff.detail == "Resets 3 PM", "why it stopped, in its own words too")
        r.at(9000, .update, "Editing Parser.swift")
        check(r.handoff.isWorking && r.handoff.detail == nil, "back at work")
    }
    scenario("its helpers are still at it") { r in
        r.at(5, .prompt); r.at(20, .ended, "Building") { $0.isStillWorking = true }
        check(r.handoff.isWorking && r.shows(20) == "Waiting for its helpers", "a turn that ends with helpers running isn't over")
        r.at(400, .ended, "Built")
        check(r.handoff.state == .back && r.handoff.summary == "Built", "their end is")
    }
    scenario("out of order") { r in
        r.at(5, .prompt); r.at(50, .ended, "Done"); r.at(48, .update, "Running tests")
        check(r.handoff.state == .back && r.handoff.updates.count == 1, "a late update joins the rest and moves nothing")
        var other = Run()
        other.at(6, .update, "Reading"); other.at(5, .prompt); other.at(7, .update, "Editing")
        check(other.handoff.isWorking && other.shows(7) == "Editing", "a step before its own prompt")
    }
    scenario("nothing heard for an hour") { r in
        r.at(5, .prompt); r.at(10, .update, "Running tests")
        check(r.shows(3000) == "Running tests" && r.shows(3700).hasPrefix("No word since"), "silence is said, never taken for a failure")
        r.at(8000, .update, "Editing")
        check(r.shows(8000) == "Editing", "and forgotten")
    }
    scenario("closed while working, and after") { r in
        r.at(5, .prompt); r.at(10, .closed); check(r.handoff.state == .stopped, "closed mid-turn it stopped")
        r.at(20, .prompt); r.at(30, .ended, "Done"); r.at(40, .closed); check(r.handoff.state == .back, "closed afterwards changes nothing")
    }
    scenario("the person finishes first") { r in
        r.at(5, .prompt); r.handoff.end(.completed, at: r.start.addingTimeInterval(20)); r.at(25, .update, "Editing"); r.report(60, .finished, "Fixed", links: [pull])
        check(r.handoff.ending == .completed && r.handoff.summary == "Fixed" && r.handoff.updates.isEmpty, "its summary still lands on the task, and nothing else")
        r.handoff.reopen()
        check(r.handoff.ending == nil && r.handoff.isWorking, "undone, it's where it was")
    }
    scenario("taken back") { r in
        r.at(5, .prompt); r.handoff.end(.takenBack, at: r.start.addingTimeInterval(20)); r.report(60, .finished, "Fixed")
        check(r.handoff.summary == nil && r.handoff.ending == .takenBack, "nothing gets in")
        r.handoff.reopen()
        check(r.handoff.ending == .takenBack, "and only a completion is undone")
    }
    scenario("sent in two chats") { r in
        r.at(5, .prompt, from: nil); r.at(6, .prompt, from: "A"); r.at(30, .prompt, from: "B"); r.at(40, .failed, "Closed", from: "A")
        check(r.handoff.isWorking && r.handoff.chat == "B", "the newest is followed")
        r.at(50, .ended, "Done", from: "B"); check(r.handoff.state == .back, "to its end")
    }
    scenario("waits for its plan") { r in
        r.at(5, .prompt); r.handoff.wait(at: r.start.addingTimeInterval(10)); check(r.handoff.isWorking, "only a stopped one can wait")
        let monday = r.start.addingTimeInterval(9000)
        r.at(20, .failed, "Its plan is used up") { $0.resumesAt = monday }
        check(r.handoff.isYours, "stopped, it's the person's")
        r.handoff.wait(at: r.start.addingTimeInterval(25))
        check(!r.handoff.isYours && r.shows(25).hasPrefix("Waits until"), "waiting, it's the agent's")
        r.at(9001, .prompt); check(r.handoff.isWorking && !r.handoff.waits, "and it goes on")
    }
    scenario("can't finish") { r in
        r.at(5, .prompt); r.report(60, .cannotFinish, "There's no signing key"); r.at(62, .ended, "Sorry")
        check(r.handoff.state == .stopped && r.handoff.summary == "There's no signing key" && r.shows(62) == "Couldn’t finish", "it says so, and why")
    }
    scenario("only its report arrives") { r in
        r.report(60, .finished, "Fixed", links: [pull], from: nil); check(r.handoff.state == .back, "hooks not trusted: the report alone brings it back")
    }
    scenario("reports, then goes on") { r in
        r.at(5, .prompt); r.report(60, .finished, "Fixed"); r.at(70, .update, "Running tests"); check(r.handoff.isWorking, "it's still at it")
        r.at(90, .ended, "Tests pass"); check(r.handoff.state == .back && r.handoff.summary == "Fixed", "and a closing word never replaces a report")
    }
    scenario("asked for more, it answers without a report") { r in
        r.at(5, .prompt); r.report(60, .finished, "Fixed", links: [pull]); r.at(62, .ended, "Done"); r.at(90, .prompt)
        check(r.handoff.isWorking && r.handoff.summary == "Fixed", "its first result stays meanwhile")
        r.at(120, .ended, "Also added a test"); check(r.handoff.summary == "Also added a test" && r.handoff.links.count == 1, "then the newer one, and its links stay")
    }
    scenario("the same step twice") { r in
        r.at(5, .prompt); r.at(6, .update, "Editing"); r.at(7, .update, "Editing"); check(r.handoff.updates.count == 1, "isn't news")
        for second in 0..<250 { r.at(Double(10 + second), .update, "Step \(second)") }
        check(r.handoff.updates.count == Handoff.keptUpdates && r.handoff.updates.last?.text == "Step 249", "only so many are kept, the newest")
    }
    let saved = try! JSONDecoder().decode(Handoff.self, from: JSONEncoder().encode({ var r = Run(); r.at(5, .prompt); r.at(10, .asks, "Wants to run a command"); return r.handoff }()))
    check(saved.asksPermission, "saved and read back, it's where it was")

    // MARK: Words, codes and addresses
    check(HandoffWords.question("I read it. Keep the fade when it updates?") == "Keep the fade when it updates?", "a question without its preamble")
    check(HandoffWords.question(String(repeating: "word ", count: 30) + "?") == "Has a question", "or, too long for a row, that there is one")
    let code = HandoffCode.make()
    check(HandoffCode(code.text) == code && code.text.count == 25 && HandoffCode.make() != code, "codes are in their own format, and random")
    let letters = String(repeating: "aB3", count: 7)
    check(HandoffCode("oh_" + letters + "c") != nil && ["", "oh_", "oh_../../../../etc/passwd", "oh_" + letters, "oh_" + letters + "cd", "xx_" + letters + "c", "oh_" + letters + "/", "oh_" + letters + "é"]
        .allSatisfy { HandoffCode($0) == nil }, "anything else isn't one")
    check(HandoffCode.last(in: "as in oh_aaaaaaaaaaaaaaaaaaaaaa.\n---\nFrom Openlist, handoff code \(code). When") == code, "the last in a prompt: a note may quote another")
    check(HandoffCode.last(in: "oh_" + letters + "cEXTRA") == nil, "not the start of a longer word")
    check(HandoffText.link("https://github.com/a/b/pull/1") != nil && ["http://a.com", "javascript:alert(1)", made("https://user:¤@a.com"), "file:///etc", "https://localhost", "openlist://x"].allSatisfy { HandoffText.link($0) == nil }, "only plain https addresses")
    check(HandoffText.clean("a\u{202E}b\u{200B}c\u{0007}") == "abc" && HandoffText.clean("👩‍💻 می‌خواهم") == "👩‍💻 می‌خواهم", "characters that hide text go, joiners that spell stay")
    check(HandoffText.summary(String(repeating: "x", count: 9_000)).count == HandoffText.summary, "a summary is cut to size")
    check(HandoffLink.title(URL(string: pull)!) == "Pull request 214" && HandoffLink.title(URL(string: "https://www.example.com/x")!) == "example.com", "a link by what it is, or its site")

    // MARK: Prompt
    var prompt = HandoffPrompt(title: "Fix the login redirect loop", note: "See [the report](openlist://task/123) and openlist://list/9.")
    prompt.subtasks = [.init(title: "Find it", isDone: true), .init(title: "Fix it"), .init(title: "In private windows", depth: 1)]
    prompt.link = URL(string: "https://example.com/142")
    prompt.files = ["screenshot.png"]
    let told = prompt.text(.tools(code)).text
    check(told.hasPrefix("Fix the login redirect loop\n\nSee the report and .\n\nSubtasks:\n- [x] Find it\n- [ ] Fix it\n  - [ ] In private windows\n\nLink: https://example.com/142\nFiles: screenshot.png\n\n---\nFrom Openlist, handoff code \(code)."), "the task as written, links to others as words: \(told)")
    check(HandoffPrompt.title("/login goes in circles") == "Task: /login goes in circles" && HandoffPrompt.title("!important") == "Task: !important" && HandoffPrompt.title("Fix /login") == "Fix /login", "a title never runs as a command")
    prompt.note = String(repeating: "Long note. ", count: 2_000)
    let short = prompt.text(.tools(code), limit: 5_000)
    check(short.isShortened && short.text.count <= 5_000 && short.text.contains("Fix it") && short.text.contains(code.text) && short.text.contains("openlist_read_task has all of it"), "too long, only the note is cut")
    prompt.note = ""
    check(prompt.text(.background(leaves: .branch)).text.contains("Don’t push it") && prompt.text(.background(leaves: .pullRequest)).text.contains("draft pull request") && !prompt.text(.background(leaves: .files)).text.contains(code.text), "in the background it's told how to leave its work")
    prompt.settled = .init(answers: [.init(question: "Where should the button go?", answer: "In the menu")], undecided: [.init(question: "Which icon?", answer: "A tray")],
                           plan: ["Add it", "Test it"], check: "swift test")
    check(prompt.text(.lastMessage).text.contains("Already decided:\n- Where should the button go? In the menu\n\nI haven’t decided these. Do this, unless you find a better way:\n- Which icon? A tray\n\n"
          + "The plan I’ve seen, to change if you find a better way:\n- Add it\n- Test it\n- Check it with swift test"), "and what was settled beforehand, or wasn't")

    // MARK: Links and folders
    let link = HandoffLink.url(.claudeTerminal, prompt: "Fix a+b & \"c\"\nnow", folder: "/Users/sam/My Projects/lantern")!
    let parts = URLComponents(url: link, resolvingAgainstBaseURL: false)!
    check(link.absoluteString.hasPrefix("claude-cli://open?") && parts.queryItems?.first { $0.name == "q" }?.value == "Fix a+b & \"c\"\nnow" && parts.queryItems?.first { $0.name == "cwd" }?.value == "/Users/sam/My Projects/lantern" && !link.absoluteString.contains("+"), "a prompt arrives as it was written")
    check(HandoffLink.url(.codex, prompt: "x", folder: "/a")!.absoluteString == "codex://new?path=/a&prompt=x" && HandoffLink.url(.t3, prompt: "x", folder: "/a", repository: "sam/lantern")!.absoluteString == "t3code://new?repo=sam/lantern&prompt=x", "each agent's own words for it")
    check(HandoffLink.thread("https://app.t3.codes/threads/env-1/mcp%3Alaunch%3A1", prompt: "hi")?.absoluteString == "t3code://threads/env-1/mcp%3Alaunch%3A1?prompt=hi", "T3 Code's link opens its app, not a browser")
    let config = "[core]\n\tbare = false\n[remote \"fork\"]\n\turl = git@github.com:x/y.git\n[remote \"origin\"]\n\turl = %@\n"
    check(["git@github.com:sam/lantern.git", "https://github.com/sam/lantern", "https://sam@github.com/sam/lantern.git", "ssh://git@github.com/sam/lantern.git"].allSatisfy { HandoffPlace.repository(in: config.replacingOccurrences(of: "%@", with: $0)) == "sam/lantern" } && HandoffPlace.repository(in: config.replacingOccurrences(of: "%@", with: "https://example.com/a/b")) == nil, "origin's address, on GitHub")

    // MARK: Lines
    func line(_ command: String) -> String? { HandoffLine.update(tool: "Bash", input: ["command": command]) }
    let lines = ["cd app && swift test": "Running swift test", "cat Sources/App.swift": "Reading App.swift", "sed -n 1,20p a/b.swift": "Reading b.swift", "sed -i '' s/a/b/ c.swift": "Editing c.swift",
                 "rg --files": "Looking around the project", "cat a.txt; echo ---; xxd a.txt | tail -2": "Reading a.txt", "ls -la && cat hello.py": "Looking around the project", "git status --short": "Looking at the changes", "git -c a=b commit -m x": "Committing", "git push origin x": "Pushing its branch",
                 "gh pr create --draft": "Opening a pull request", "python3 -c 'print(1)'": "Running a script", "for f in *; do cat $f; done": "Running a script", "cat > notes.md <<'EOF'\nhi\nEOF": "Editing notes.md", "npm install": "Running npm install",
                 // Only what it's known by: what comes after the first option could be a key.
                 "npm run build:web -- --watch": "Running npm run build:web", "xcodebuild -scheme App test": "Running xcodebuild", made("curl -H 'Authorization: Bearer ¤' https://api.example.com"): "Running curl",
                 made("API_KEY=¤ ./deploy.sh prod"): "Running deploy.sh prod", made("docker login example.com -p ¤"): "Running docker login example.com", made("psql postgres://sam:¤@db/app"): "Running psql"]
    for (command, said) in lines { check(line(command) == said, "\(command): \(line(command) ?? "nothing")") }
    check(HandoffLine.update(tool: "apply_patch", input: ["command": "*** Begin Patch\n*** Update File: a/B.swift\n*** Add File: C.swift\n"]) == "Editing 2 files" && HandoffLine.update(tool: "TodoWrite", input: [:]) == nil && HandoffLine.update(tool: "WebFetch", input: ["url": "https://swift.org/x"]) == "Reading swift.org", "other tools too")
    let asked = HandoffLine.ask(tool: "Bash", input: ["command": made("curl -u sam:¤ -H \"Authorization: Bearer ¤\" --token ¤ 'https://sam:¤@example.com/x?api_key=¤&page=2' && GITHUB_TOKEN=¤ git push")])
    check(asked.asked == "Asked to run curl" && asked.command == "curl -u sam:••• -H \"Authorization: •••\" --token ••• 'https://sam:•••@example.com/x?api_key=•••&page=2' && GITHUB_TOKEN=••• git push",
          "a command it asks for shows with its passwords and keys covered: \(asked.command ?? "")")
    check(["swift test --filter TokenTests", "git push origin main", "rm -rf build", "echo sk-1"].allSatisfy { HandoffLine.covered($0) == $0 } && !HandoffLine.covered("x sk-" + String(repeating: "abc", count: 8)).contains("abc"),
          "and everything else as it is")
    check(HandoffLine.plain("## Done\n**Fixed** [it](https://x.y) in `a.swift`") == "Done\nFixed it in a.swift", "Markdown's marks go")

    // MARK: Briefs
    let given = Handoff.Given(title: "t", note: "", subtasks: [])
    func brief(_ fields: [String: Any]) -> HandoffBrief? { HandoffBrief(fields, taskID: UUID(), agent: .claude, given: given, at: Date()) }
    let full = brief(["suits": true, "plan": ["One", "Two", "", "Three", "Four", "Five"], "check": "Runs swift test", "questions": [
        ["kind": "choice", "ask": "Where?", "why": "", "options": [["label": "Menu", "detail": "Tidy"], ["label": "Toolbar", "detail": ""], ["label": "Menu", "detail": "again"]], "pick": "Toolbar"],
        ["kind": "several", "ask": "Which?", "why": "x", "options": [["label": "A", "detail": ""], ["label": "B", "detail": ""], ["label": "C", "detail": ""]], "pick": "A|C"],
        ["kind": "choice", "ask": "Name?", "why": "", "options": [["label": "Only", "detail": ""]], "pick": "Quiet hours"],
        ["kind": "yes_no", "ask": "Sure?", "why": "", "options": [], "pick": "no"],
    ] as [[String: Any]]])!
    check(full.plan == ["One", "Two", "Three", "Four"] && full.questions.count == 3 && full.questions[0].options.count == 2 && full.questions[0].pick.picks == [1] && full.questions[1].pick.picks == [0, 2], "a brief is cut to size, with its own picks")
    check(full.questions[2].kind == .text && full.questions[2].pick.words == "Quiet hours", "one option isn't a choice, so it asks for words")
    check(full.foot == "Checks with swift test · 3 questions first" && brief(["suits": true, "check": "the preview."])?.foot == "Checks with the preview" && brief(["suits": true])?.foot == "", "how it checks and what it asks, in one line")
    check(full.settled.answers.isEmpty && full.settled.undecided.map(\.answer) == ["Toolbar", "A, C", "Quiet hours"], "nobody asked, it goes along with what the agent would do")
    check(brief(["plan": []]) == nil && brief(["suits": true])?.questions.isEmpty == true && brief(["suits": false])?.isOffered == false, "what isn't a brief isn't one")
    var answer = HandoffAnswer(full.questions[0])
    check(answer.said == "Toolbar", "Return says its pick")
    answer.move(-1); check(answer.said == "Menu", "the arrows choose another")
    check(answer.press(2) && answer.said == "Toolbar" && !answer.press(9), "a number answers")
    (answer.isWriting, answer.words) = (true, " In the sidebar "); check(answer.said == "In the sidebar", "or the person's own words")
    var several = HandoffAnswer(full.questions[1])
    check(!several.press(2) && !several.press(1) && several.said == "B, C", "several are ticked on and off")
    several.words = "and D"; check(several.said == "B, C, and D", "and words of one's own join them")
    var kept = full
    (kept.questions[0].reply, kept.questions[1].reply) = (answer.reply, several.reply)
    kept = try! JSONDecoder().decode(HandoffBrief.self, from: JSONEncoder().encode(kept))
    let (first, second) = (HandoffAnswer(kept.questions[0]), HandoffAnswer(kept.questions[1]))
    check(first.isWriting && first.said == "In the sidebar" && second.ticked == [1, 2] && second.words == "and D" && !second.isWriting, "asked again, each is as it was answered")
    check(kept.settled.answers.map(\.answer) == ["In the sidebar", "B, C, and D"] && kept.settled.undecided.count == 1, "and only the rest is undecided")
    (several.words, several.ticked) = ("", []); check(several.said == "None of them", "down to none")

    // MARK: The shared folder
    let place = FileManager.default.temporaryDirectory.appendingPathComponent("openlist-rules-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: place) }
    let folder = HandoffFolder(root: place.appendingPathComponent("handoffs", isDirectory: true)), files = FileManager.default
    let signal = HandoffSignal(at: Date(), agent: "claude", code: code, chat: "a", kind: .prompt)
    try! folder.post(signal)
    try! folder.write(Data("{}".utf8), to: folder.taskFile(code))
    try! Data().write(to: folder.inbox.appendingPathComponent("notes.txt"))
    check(folder.entries(folder.inbox, HandoffFolder.isSignal).count == 1 && folder.entries(folder.tasks, HandoffFolder.isTask) == [folder.taskFile(code)], "it reads only files under names of its own")
    try! files.removeItem(at: folder.inbox)
    try! files.createSymbolicLink(at: folder.inbox, withDestinationURL: folder.tasks)
    check(folder.entries(folder.inbox) { _ in true }.isEmpty && (try? folder.post(signal)) == nil, "a link to somewhere else in place of a folder isn't followed")
    folder.remove(folder.inbox.appendingPathComponent(folder.taskFile(code).lastPathComponent))
    check(files.fileExists(atPath: folder.taskFile(code).path) && !folder.holds(place), "so nothing is deleted through one")

    // MARK: The same work
    let once = Handoff.Given(title: "Fix it", note: "Now", subtasks: ["  Find it", "  Test it"])
    check(once.isSameWork(as: .init(title: "Fix it", note: "Now", subtasks: ["x Find it", "  Test it"])), "a step ticked off is the same work")
    check(!once.isSameWork(as: .init(title: "Fix it", note: "Now", subtasks: ["  Find it", "  Ship it"])) && !once.isSameWork(as: .init(title: "Fix it", note: "Later", subtasks: once.subtasks)), "another step or note isn't")
}
