// Checks the on-device intelligence's plumbing without asking a model:
// `StepSuggester.cleaned` and `suggestsSteps(forTask:)`, `MeetingSummarizer`'s
// parts, action items and titles, `MeetingNotes.eyebrow`, `FindTasksTool`,
// how `OnDeviceModel` gives up and cancels, and a meeting
// recorded from a fixture by `MeetingRecorder`, in a language the model
// doesn't speak so its notes are the transcript alone.

import Foundation

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    precondition(condition(), message)
    checks += 1
}

// MARK: Suggested steps

do {
    let steps = StepSuggester.cleaned(
        ["1. Book flights.", "- book flights", "Step 2: Find a place in Neubau", "  check passport validity ",
         "", "Vienna trip", "Plan day trip to Krems;", "Pack", "Buy a guidebook", "Exchange money",
         String(repeating: "x", count: 81)],
        title: "Vienna trip", existing: ["Pack"])
    check(steps == ["Book flights", "Find a place in Neubau", "Check passport validity", "Plan day trip to Krems",
                    "Buy a guidebook", "Exchange money"],
          "steps lose numbering, bullets and full stops, repeats, the title, existing steps and overlong ones: \(steps)")
    let many = StepSuggester.cleaned((1...10).map { "Do thing \($0)" }, title: "Things")
    check(many.count == StepSuggester.most, "at most \(StepSuggester.most) steps are offered")
    check(StepSuggester.cleaned(["éclairs for the party"], title: "Party").first == "Éclairs for the party",
          "a step starts with a capital, accents kept")
    check(StepSuggester.cleaned(["Book flights", "BOOK FLIGHTS!"], title: "Trip") == ["Book flights"],
          "repeats differing in case and punctuation are kept once")
}

do {
    check(StepSuggester.suggestsSteps(forTask: "Plan the Vienna trip"), "a trip has steps")
    check(StepSuggester.suggestsSteps(forTask: "Prepare the release notes for Lantern"), "a release has steps")
    check(StepSuggester.suggestsSteps(forTask: "Garden"), "one project word is enough")
    check(!StepSuggester.suggestsSteps(forTask: "Call the bakery about the lemon cake"), "a call has no steps")
    check(!StepSuggester.suggestsSteps(forTask: "Buy milk"), "an errand has no steps")
    check(!StepSuggester.suggestsSteps(forTask: ""), "nothing has no steps")
}

// MARK: Meeting notes

do {
    let sentence = "We agreed to try the workshop with two groups."
    let transcript = Array(repeating: sentence, count: 400).joined(separator: " ")
    let parts = MeetingSummarizer.parts(of: transcript)
    let words = transcript.split(whereSeparator: \.isWhitespace).count
    check(parts.count == Int((Double(words) / Double(MeetingSummarizer.partWords)).rounded(.up)),
          "a long transcript is cut into parts of about \(MeetingSummarizer.partWords) words: \(parts.count)")
    check(parts.allSatisfy { $0.split(whereSeparator: \.isWhitespace).count <= MeetingSummarizer.partWords },
          "no part is over the limit")
    check(parts.allSatisfy { $0.hasSuffix(".") }, "parts end at the end of a sentence")
    check(parts.joined(separator: " ") == transcript, "the parts together are the whole transcript, in order")

    let runOn = Array(repeating: "word", count: 2_500).joined(separator: " ")
    let cut = MeetingSummarizer.parts(of: runOn)
    check(cut.count == 3 && cut.allSatisfy { $0.split(separator: " ").count <= MeetingSummarizer.partWords },
          "a run-on longer than a part is cut by words")
    check(MeetingSummarizer.parts(of: "Short meeting.") == ["Short meeting."], "a short transcript is one part")
    check(MeetingSummarizer.parts(of: "").isEmpty, "an empty transcript has no parts")
}

do {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    // Saturday 5 December 2026, 10:00.
    let reference = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 10))!
    let items = MeetingSummarizer.actionItems([
        HeardActionItem(title: "draft the workshop proposal.", when: "friday"),
        HeardActionItem(title: "Draft the workshop proposal", when: nil),
        HeardActionItem(title: "Pick two test groups", when: "dec 14"),
        HeardActionItem(title: "Move reviews to alternate Tuesdays", when: nil),
        HeardActionItem(title: "  ", when: "monday"),
        HeardActionItem(title: "Review the Q1 roadmap", when: nil),
        HeardActionItem(title: "Review the Q2 roadmap", when: nil),
    ], reference: reference)
    check(items.map(\.title) == ["Draft the workshop proposal", "Pick two test groups", "Move reviews to alternate Tuesdays",
                                 "Review the Q1 roadmap", "Review the Q2 roadmap"],
          "action items are capitalised, trimmed and kept once: \(items.map(\.title))")
    check(items[0].day == calendar.date(from: DateComponents(year: 2026, month: 12, day: 11)),
          "'friday' from Saturday 5 December is Friday 11 December")
    check(items[1].day == calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)), "'dec 14' is 14 December")
    check(items[2].day == nil, "an item with no day said has none")
    check(MeetingSummarizer.fallbackTitle(startedAt: reference).hasPrefix("Meeting, "), "the fallback title names it a meeting")

    let notes = MeetingNotes(title: "Product guild sync", summary: "", actionItems: [], transcript: "x",
                             startedAt: reference, duration: 32 * 60 + 10, usedIntelligence: true)
    check(notes.eyebrow(device: "Mac") == "Meeting · 32 min · recorded on this Mac", "the eyebrow: \(notes.eyebrow(device: "Mac"))")
    var long = notes
    long.duration = 95 * 60
    check(long.eyebrow(device: "Mac") == "Meeting · 1 h 35 min · recorded on this Mac", "an hour and more")
    long.duration = 60 * 60
    check(long.eyebrow(device: "Mac") == "Meeting · 1 h · recorded on this Mac", "a whole hour has no '0 min'")
    long.duration = 5
    check(long.eyebrow(device: "Mac") == "Meeting · 1 min · recorded on this Mac", "under a minute reads as one")
}

// MARK: Asking

do {
    check(AskOpenlist.isQuestion("What's due this week?"), "a question mark asks")
    check(AskOpenlist.isQuestion("how many tasks did I finish today"), "'how many' asks")
    check(AskOpenlist.isQuestion("do I have anything for Vienna"), "'do I' asks")
    check(AskOpenlist.isQuestion("What’s flagged"), "a curly apostrophe reads the same")
    check(!AskOpenlist.isQuestion("Book Vienna flights"), "a task doesn't ask")
    check(!AskOpenlist.isQuestion("Whatsapp Robin about the documents"), "a word that starts like a question doesn't ask")
    check(!AskOpenlist.isQuestion("?"), "a bare question mark is too short to ask")

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    calendar.firstWeekday = 2
    // Saturday 5 December 2026, 10:00.
    let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 10))!
    func day(_ d: Int, _ h: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))! }
    let tasks = [
        AskableTask(title: "Book Vienna flights", list: "Travel", when: day(5), deadline: day(5), isFlagged: true),
        AskableTask(title: "Pair the motion sensor", list: "Home", when: day(5, 18), includesTime: true),
        AskableTask(title: "Pack for Vienna", list: "Travel", when: day(5), isEvening: true),
        AskableTask(title: "Reply to Robin", list: "Work", when: day(4)),
        AskableTask(title: "Renew gym card", list: "Home", deadline: day(3), inSomeday: true),
        AskableTask(title: "Call the bakery", list: "Home", when: day(7)),
        AskableTask(title: "Pick two test groups", list: "Work", when: day(14)),
        AskableTask(title: "Learn German", list: "Learning", inSomeday: true),
        AskableTask(title: "Already scheduled", list: "Home"),
        AskableTask(title: "Groceries for the weekend", list: "Home", when: day(5), completedAt: day(5, 9)),
        AskableTask(title: "Fix image export crash", list: "Side projects", completedAt: day(1, 11), note: "Lantern"),
        // Finished on Tuesday, though its deadline is today.
        AskableTask(title: "Send the invoice", list: "Work", deadline: day(5), completedAt: day(1, 9)),
        // Last night's evening task, still open: Today, but not tonight.
        AskableTask(title: "Water the plants", list: "Home", when: day(2), isEvening: true),
    ]
    func titles(_ found: [AskableTask]) -> [String] { found.map(\.title) }
    func find(_ words: String? = nil, _ state: AskedState = .open, _ when: AskedWhen = .anyTime, list: String? = nil,
              flagged: Bool = false) -> [String] {
        titles(FindTasksTool.find(in: tasks, words: words, state: state, when: when, list: list, flaggedOnly: flagged,
                                  now: now, calendar: calendar))
    }
    check(find(nil, .open, .today) == ["Water the plants", "Renew gym card", "Reply to Robin", "Book Vienna flights", "Pack for Vienna",
                                       "Pair the motion sensor"],
          "today's open tasks include earlier days' and passed deadlines, by day: \(find(nil, .open, .today))")
    check(find(nil, .open, .tonight) == ["Pack for Vienna", "Pair the motion sensor"],
          "tonight is today's evening tasks and today's from 18:00, as Today's Tonight: \(find(nil, .open, .tonight))")
    check(find(nil, .open, .overdue) == ["Renew gym card"], "overdue is a passed deadline, not an earlier plan")
    check(find(nil, .open, .nextWeek) == ["Call the bakery"], "next week starts on Monday 7: \(find(nil, .open, .nextWeek))")
    check(find(nil, .open, .someday) == ["Renew gym card", "Learn German"],
          "Someday includes unscheduled tasks with deadlines and skips tasks with a calendar slot")
    check(find(nil, .done, .today) == ["Groceries for the weekend"],
          "done today is what was finished today, not a finished task whose deadline is today: \(find(nil, .done, .today))")
    check(find(nil, .done, .thisWeek) == ["Groceries for the weekend", "Fix image export crash", "Send the invoice"],
          "done this week, newest first")
    check(!find(nil, .any, .overdue).contains("Send the invoice"), "a finished task is never overdue")
    let evening = [
        AskableTask(title: "Wash up", list: "Home", when: day(5), isEvening: true, completedAt: day(5, 9)),
        AskableTask(title: "Call Mum", list: "Home", when: day(5, 19), includesTime: true, completedAt: day(5, 19)),
    ]
    let doneTonight = FindTasksTool.find(in: evening, words: nil, state: .done, when: .tonight, list: nil, flaggedOnly: false,
                                         now: now, calendar: calendar).map(\.title)
    check(doneTonight == ["Call Mum"], "finished tonight is what was done from 18:00 today, evening or not: \(doneTonight)")
    check(find("vienna") == ["Book Vienna flights", "Pack for Vienna"], "words match titles")
    check(find("lantern", .any) == ["Fix image export crash"], "and notes")
    check(find(nil, .open, .anyTime, list: "travel") == ["Book Vienna flights", "Pack for Vienna"], "a list by name")
    check(find(nil, .open, .anyTime, flagged: true) == ["Book Vienna flights"], "flagged only")

    let described = FindTasksTool.describe(FindTasksTool.find(in: tasks, words: "Vienna", state: .open, when: .anyTime, list: nil,
                                                              flaggedOnly: false, now: now, calendar: calendar),
                                           now: now, calendar: calendar)
    check(described == "Book Vienna flights — Travel · today · deadline today · flagged\nPack for Vienna — Travel · tonight, today",
          "tasks are described one a line: \(described)")
    check(FindTasksTool.describe([], now: now) == "No tasks match.", "nothing found says so")
    let many = Array(repeating: tasks[0], count: 30)
    check(FindTasksTool.describe(many, now: now, calendar: calendar).hasSuffix("…and 5 more."), "a long answer is cut at 25")
}

// MARK: Waiting on the model

@MainActor
func waitingOnTheModel() async {
    let quick = await OnDeviceModel.result(within: 5) { 42 }
    check(quick == 42, "an answer in time comes back")
    var started = ContinuousClock.now
    let slow = await OnDeviceModel.result(within: 0.1) { () async throws -> Int in
        try await Task.sleep(for: .seconds(5))
        return 1
    }
    check(slow == nil && ContinuousClock.now - started < .seconds(1), "an answer that takes too long is given up on")
    let failing = await OnDeviceModel.result(within: 5) { () async throws -> Int in throw CancellationError() }
    check(failing == nil, "a failed answer is none")
    var asked = false
    let already = Task { @MainActor in
        withUnsafeCurrentTask { $0?.cancel() }
        return await OnDeviceModel.result(within: 5) { () async throws -> Int in
            asked = true
            return 1
        }
    }
    let afterMovingOn = await already.value
    check(afterMovingOn == nil && !asked, "a request made after the person moved on never asks the model")
    started = ContinuousClock.now
    let waiting = Task { @MainActor in
        await OnDeviceModel.result(within: 10) { () async throws -> Int in
            try await Task.sleep(for: .seconds(5))
            return 1
        }
    }
    try? await Task.sleep(for: .milliseconds(50))
    waiting.cancel()
    let cancelled = await waiting.value
    check(cancelled == nil && ContinuousClock.now - started < .seconds(1),
          "when the person moves on, the model's work stops at once")
}

await waitingOnTheModel()

// MARK: Recording

@MainActor
func recordFixture() async {
    let listener = VoiceListener()
    var heard: String?
    listener.onStop = { heard = $0 }
    listener.start(.fixture("We agreed to ship on Friday."), length: .meeting)
    check(listener.length == .meeting && listener.state == .listening && listener.listeningSince != nil,
          "a meeting listens until stopped, from a known start")
    listener.stop()
    check(heard == "We agreed to ship on Friday.", "stopping a meeting hands back what was said")
    listener.start(.fixture("Buy milk"))
    check(listener.length == .capture, "a spoken capture still ends at a pause")
    listener.cancel()

    // A language the on-device model doesn't speak: the notes are the transcript.
    let recorder = MeetingRecorder(locale: Locale(identifier: "zz"))
    recorder.start(.fixture("Sam will draft the proposal before the holidays."))
    for _ in 0..<50 where recorder.state != .recording { try? await Task.sleep(for: .milliseconds(20)) }
    check(recorder.state == .recording && recorder.isRecording, "the recorder records once the listener listens")
    recorder.stop()
    for _ in 0..<100 {
        if case .finished = recorder.state { break }
        try? await Task.sleep(for: .milliseconds(20))
    }
    guard case let .finished(notes) = recorder.state else {
        preconditionFailure("the recording becomes notes: \(recorder.state)")
    }
    check(notes.transcript == "Sam will draft the proposal before the holidays." && !notes.usedIntelligence
              && notes.actionItems.isEmpty && notes.title.hasPrefix("Meeting, "),
          "without the model the notes are the transcript under a dated title")

    let titled = MeetingRecorder(locale: Locale(identifier: "zz"))
    titled.start(.fixture("We agreed to try the workshop."), title: "  Product guild sync. ")
    for _ in 0..<50 where titled.state != .recording { try? await Task.sleep(for: .milliseconds(20)) }
    titled.stop()
    for _ in 0..<100 {
        if case .finished = titled.state { break }
        try? await Task.sleep(for: .milliseconds(20))
    }
    if case let .finished(notes) = titled.state {
        check(notes.title == "Product guild sync", "a known title, such as the calendar event's, names the meeting: \(notes.title)")
    } else {
        preconditionFailure("the titled recording becomes notes: \(titled.state)")
    }

    // The microphone unplugged part-way: the words so far still become notes.
    let cutShort = MeetingRecorder(locale: Locale(identifier: "zz"))
    cutShort.start(.fixture("The venue is booked."))
    for _ in 0..<50 where cutShort.state != .recording { try? await Task.sleep(for: .milliseconds(20)) }
    cutShort.listener.giveUp("The microphone was disconnected.", run: cutShort.listener.run)
    for _ in 0..<100 {
        if case .finished = cutShort.state { break }
        try? await Task.sleep(for: .milliseconds(20))
    }
    if case let .finished(notes) = cutShort.state {
        check(notes.transcript == "The venue is booked." && cutShort.listener.endedEarly, "a lost microphone ends the recording and keeps what was said")
    } else {
        preconditionFailure("a lost microphone ends the recording: \(cutShort.state)")
    }
    cutShort.start(.fixture(""))
    for _ in 0..<50 where cutShort.state != .recording { try? await Task.sleep(for: .milliseconds(20)) }
    cutShort.listener.giveUp("The microphone was disconnected.", run: cutShort.listener.run)
    for _ in 0..<50 where cutShort.isRecording { try? await Task.sleep(for: .milliseconds(20)) }
    check(cutShort.state == .failed(.failed("The microphone was disconnected.")) && !cutShort.listener.endedEarly,
          "and with nothing said it fails, saying why")

    // Quitting: no time to summarise, but the words are kept.
    let quit = MeetingRecorder(locale: Locale(identifier: "zz"))
    quit.start(.fixture("Dana will send the contract."), title: "Contract review")
    for _ in 0..<50 where quit.state != .recording { try? await Task.sleep(for: .milliseconds(20)) }
    let kept = quit.stopNow()
    check(kept?.transcript == "Dana will send the contract." && kept?.title == "Contract review" && kept?.usedIntelligence == false && quit.state == .idle,
          "stopping at once gives the words so far as notes")
    quit.start(.fixture("Dana will send the contract."))
    for _ in 0..<50 where quit.state != .recording { try? await Task.sleep(for: .milliseconds(20)) }
    quit.stop()
    check(quit.state == .summarising && quit.stopNow()?.transcript == "Dana will send the contract.", "and while it's being summarised")
    quit.start(.fixture(""))
    for _ in 0..<50 where quit.state != .recording { try? await Task.sleep(for: .milliseconds(20)) }
    check(quit.stopNow() == nil, "nothing said leaves no notes")

    let empty = MeetingRecorder(locale: Locale(identifier: "zz"))
    empty.start(.fixture(""))
    for _ in 0..<50 where empty.state != .recording { try? await Task.sleep(for: .milliseconds(20)) }
    empty.stop()
    check(empty.state == .failed(.nothingHeard), "a meeting where nothing was said fails as nothing heard")

    // Thrown away while its notes are being made: the notes never land,
    // not on the idle recorder and not on the next recording.
    let thrown = MeetingRecorder(locale: Locale(identifier: "zz"))
    thrown.start(.fixture("We agreed to ship on Friday."))
    for _ in 0..<50 where thrown.state != .recording { try? await Task.sleep(for: .milliseconds(20)) }
    thrown.stop()
    check(thrown.state == .summarising, "stopping makes the notes: \(thrown.state)")
    thrown.cancel()
    try? await Task.sleep(for: .milliseconds(200))
    check(thrown.state == .idle, "a recording thrown away while summarising stays thrown away: \(thrown.state)")
    thrown.start(.fixture("Next meeting."))
    for _ in 0..<50 where thrown.state != .recording { try? await Task.sleep(for: .milliseconds(20)) }
    thrown.stop()
    check(thrown.state == .summarising, "the second recording is being summarised: \(thrown.state)")
    thrown.cancel()
    thrown.start(.fixture("Third meeting."))
    for _ in 0..<50 where thrown.state != .recording { try? await Task.sleep(for: .milliseconds(20)) }
    try? await Task.sleep(for: .milliseconds(200))
    check(thrown.state == .recording, "an earlier recording's notes never replace the one recording now: \(thrown.state)")
    thrown.cancel()
}

await recordFixture()
print("\(checks) on-device checks passed")
