import Foundation

/// Spoken corrections ("make that Friday", "move that to Home", "actually
/// Friday", "scratch that", "delete that"), spoken deadlines ("due Sunday"),
/// and the Mac's live reading of what's said a sentence at a time
/// (`SpokenCorrection`, `SpokenReading`), without a microphone or a model.
@MainActor
func runSpokenCorrectionChecks() async throws {
    let store = try makeStore()
    let inbox = store.inboxList()!
    let home = store.createList(title: "Home")
    let travel = store.createList(title: "Travel")
    let vocabulary = SpokenCapture.Vocabulary(lists: [inbox, home, travel], labels: [])
    // Wednesday 23 September 2026: Friday is the 25th, tomorrow the 24th.
    func read(_ said: String) -> SpokenCorrection? { SpokenCorrection.read(said, vocabulary: vocabulary, reference: now) }
    func amendment(_ said: String) -> SpokenAmendment? {
        if case let .amend(amendment)? = read(said) { return amendment }
        return nil
    }
    func tasks(_ said: String) -> [SpokenTask] {
        SpokenReading.read(said, final: true, vocabulary: vocabulary, reference: now).tasks.map(\.task)
    }

    // What each correction says.
    check(day(amendment("Make that Friday.")?.schedule?.date)?.day == 25, "“Make that Friday” moves the last task to Friday")
    check(day(amendment("make that tomorrow")?.schedule?.date)?.day == 24, "“make that tomorrow” moves it to tomorrow")
    check(amendment("Move that to Home.")?.listID == home.id && amendment("Move that to Home.")?.schedule == nil,
          "“Move that to Home” files it into Home, keeping its day")
    check(amendment("Move it to the Travel list")?.listID == travel.id, "“to the Travel list” names the list")
    check(day(amendment("Actually, Friday.")?.schedule?.date)?.day == 25, "“Actually Friday” moves it to Friday")
    check(day(amendment("No, actually make that Friday at 3")?.schedule?.date)?.hour == 15,
          "A time said with the day is its time, an afternoon one as spoken times are")
    check(amendment("make it urgent")?.priority == .high, "“make it urgent” flags it")
    // Said after a task, "not urgent" or "no rush" takes the flag away rather
    // than raising it.
    var urgent = SpokenTask(snapshot: CaptureSnapshot(title: "Call the plumber"), listID: nil)
    urgent.snapshot.isFlagged = true
    urgent.snapshot.priority = .high
    for said in ["Actually, it's not urgent.", "Actually, no rush.", "make it low priority"] {
        let unflagged = amendment(said).map { $0.applied(to: urgent) }
        check(unflagged.map { !$0.snapshot.isFlagged && $0.snapshot.priority == .none } == true, "“\(said)” unflags it")
    }
    let plain = SpokenTask(snapshot: CaptureSnapshot(title: "Call the plumber"), listID: nil)
    check(amendment("make it urgent").map { $0.applied(to: plain).snapshot.isFlagged } == true, "and “make it urgent” flags it")
    check(day(amendment("make that due Friday")?.deadline)?.day == 25 && amendment("make that due Friday")?.schedule == nil,
          "“make that due Friday” sets its deadline, not its day")
    for drop in ["Scratch that.", "delete that", "Oh, scratch that", "Delete the last one.", "Never mind."] {
        check(read(drop) == .drop, "“\(drop)” drops the last task")
    }
    for task in ["Make that cake for Friday", "Move the car tomorrow", "Actually call the bank", "Delete the old photos",
                 "Make that appointment with the dentist"] {
        check(read(task) == nil, "“\(task)” is a task, not a correction")
    }

    // Read in what was said, they change or drop the task before them.
    let friday = tasks("Call Robin about the boat tomorrow. Make that Friday.")
    check(friday.count == 1 && friday[0].snapshot.title == "Call Robin about the boat" && day(friday[0].snapshot.date)?.day == 25,
          "A correction amends the task said before it")
    for said in ["Call the dentist tomorrow at 3:30. Make that Friday.",
                 "Call the dentist on Friday. Make that 3:30 PM.",
                 "Call the dentist tomorrow at 9. Make that Friday at 3:30 PM."] {
        let result = tasks(said)
        let date = day(result.first?.snapshot.date)
        check(result.count == 1 && result.first?.snapshot.includesTime == true
              && date?.day == 25 && date?.hour == 15 && date?.minute == 30, "“\(said)” changes only the parts said")
    }
    let soon = tasks("Call the dentist Friday. Make that in 30 minutes.").first?.snapshot
    check(soon?.date == now.addingTimeInterval(1800), "A relative time counts from now, even with a previous day")
    let weekly = tasks("Call Sam Friday at 3. Make that weekly.").first?.snapshot
    check(day(weekly?.date)?.day == 25 && day(weekly?.date)?.hour == 15 && weekly?.includesTime == true
          && weekly?.recurrence?.weekdays == [6], "A weekly correction anchors to the existing Friday at 15:00")
    let monday = tasks("Call Sam Friday at 3. Make that every Monday.").first?.snapshot
    check(day(monday?.date)?.weekday == 2 && day(monday?.date)?.hour == 15, "An explicit weekday replaces Friday")
    let someday = tasks("Call the dentist at 3. Make that someday.").first?.snapshot
    check(someday?.isSomeday == true && someday?.date == nil && someday?.includesTime == false, "Someday clears the clock too")
    let comma = tasks("Call Robin about the boat tomorrow, make that Friday.")
    check(comma.count == 1 && day(comma[0].snapshot.date)?.day == 25, "A correction after a comma amends the same sentence's task")
    let moved = tasks("Call Robin about the boat tomorrow. Move that to Home.")
    check(moved.count == 1 && moved[0].listID == home.id && day(moved[0].snapshot.date)?.day == 24,
          "“Move that to Home” keeps the day said")
    for words in ["Find my gym membership, and cancel it", "Find the old invoice, and delete it"] {
        check(tasks(words).map(\.snapshot.title) == [words], "A second action stays with the task in “\(words)”")
    }
    check(tasks("Find the invoice. Delete it.").isEmpty, "A separate delete command still corrects the task")
    let scratched = tasks("Buy oat milk. Pay the rent. Scratch that.")
    check(scratched.map(\.snapshot.title) == ["Buy oat milk"], "“Scratch that” drops the last task only")
    check(tasks("Scratch that. Buy oat milk.").map(\.snapshot.title) == ["Buy oat milk"],
          "A correction with nothing before it corrects nothing")

    // The artboard's tasks, with what's said after each applied to it.
    let said = "Renew my passport. It's for the Travel list, due Sunday the 28th of February. "
        + "Call Robin about the boat tomorrow, put it in Home. Buy filters for the"
    let live = SpokenReading.read(said, final: false, vocabulary: vocabulary, reference: now)
    check(live.tasks.map(\.task.snapshot.title) == ["Renew my passport", "Call Robin about the boat"],
          "While listening, each finished sentence is a task: \(live.tasks.map(\.task.snapshot.title))")
    let passport = live.tasks[0].task.snapshot
    check(live.tasks[0].task.listID == travel.id && passport.date == nil
          && day(passport.deadline)?.month == 2 && day(passport.deadline)?.day == 28 && day(passport.deadline)?.year == 2027,
          "A sentence that only says more (its list and deadline) is the task before it's")
    check(live.tasks[1].task.listID == home.id && day(live.tasks[1].task.snapshot.date)?.day == 24, "“put it in Home” files it")
    check(live.pending == "Buy filters for the", "The sentence still being said waits, unread")
    let more = SpokenReading.read(said + " air purifier. Make that Friday.", final: false, vocabulary: vocabulary, reference: now)
    check(more.tasks.map(\.key).prefix(2) == live.tasks.map(\.key).prefix(2) && more.tasks.count == 3
          && day(more.tasks[2].task.snapshot.date)?.day == 25 && more.pending.isEmpty,
          "Saying more keeps the rows already heard, and corrects the newest")
    let final = SpokenReading.read(said, final: true, vocabulary: vocabulary, reference: now)
    check(final.tasks.count == 3 && final.tasks[2].task.snapshot.title == "Buy filters for the" && final.pending.isEmpty,
          "Once listening ends, the last sentence is read too")
    let morning = tasks("Call the bank at 9 a.m. Buy milk.")
    check(morning.map(\.snapshot.title) == ["Call the bank", "Buy milk"] && day(morning.first?.snapshot.date)?.hour == 9,
          "A new task can follow a spoken clock")
    check(tasks("Call the bank at 9 a.m. Scratch that.").isEmpty, "A correction can follow a spoken clock")
    check(SpokenReading.sentences(in: "Call Dr. Jones at 9 a.m. Friday. Buy pens, tape, etc. Go home.").complete.count == 3,
          "Initials, time and weekday stay together, and a new sentence can follow etc.")
    check(SpokenReading.sentences(in: "Call the bank at 9 a.m. tomorrow. Buy milk").complete == ["Call the bank at 9 a.m. tomorrow."],
          "“a.m.” doesn't end a sentence")
    check(SpokenReading.read("Water the ferns\nBuy compost\n", final: false, vocabulary: vocabulary, reference: now).tasks.count == 2,
          "A new line ends a sentence, as the fixture's lines do")

    // Deadlines said with a task.
    let rent = SpokenCapture.task(from: "Pay the rent, it's due tomorrow", vocabulary: vocabulary, reference: now)!
    check(rent.snapshot.title == "Pay the rent" && day(rent.snapshot.deadline)?.day == 24 && rent.snapshot.date == nil,
          "“it's due tomorrow” is a deadline, not a day")
    let due = SpokenCapture.task(from: "Ask why the invoice is due so soon", vocabulary: vocabulary, reference: now)!
    check(due.snapshot.title == "Ask why the invoice is due so soon" && due.snapshot.deadline == nil, "A “due” with no day after it stays a word")
    let report = tasks("Finish report due Friday, start September 24.").first?.snapshot
    check(day(report?.deadline)?.day == 25 && day(report?.date)?.day == 24, "The planned date cannot displace an earlier deadline")
    let call = tasks("Call Sam at 5, due Friday morning.").first?.snapshot
    check(day(call?.deadline)?.day == 25 && day(call?.date)?.hour == 17 && call?.title == "Call Sam",
          "A deadline's morning doesn't change the plan's afternoon")

    // The interpreter takes corrections out before reading, and makes each
    // to the last task read before it, whatever reads the words.
    let parts = SpokenCorrection.parts(of: "Call Robin tomorrow and email Sam. Make that Friday. Buy milk. Scratch that.",
                                       vocabulary: vocabulary, reference: now)
    check(parts.count == 4, "Corrections part what was said: \(parts.count)")
    var asked: [String] = []
    let result = await VoiceTaskInterpreter.reading(parts) { words in
        asked.append(words)
        // A stand-in for the model: a task for each "and".
        let tasks = words.components(separatedBy: " and ").compactMap {
            SpokenCapture.task(from: $0, vocabulary: vocabulary, reference: now)
        }
        return VoiceTaskInterpreter.Result(tasks: tasks, usedIntelligence: true)
    }
    check(asked == ["Call Robin tomorrow and email Sam.", "Buy milk."], "Only the tasks are read, never a correction: \(asked)")
    check(result.tasks.map(\.snapshot.title) == ["Call Robin", "Email Sam"] && day(result.tasks[1].snapshot.date)?.day == 25
          && day(result.tasks[0].snapshot.date)?.day == 24 && result.usedIntelligence,
          "Each correction applies to the last task read before it")

    // A sentence that only says more, after a correction, still says it of
    // the task: never a task of its own, and never read by the model alone.
    let afterCorrection = "Renew my passport. Make that tomorrow. It's for the Travel list, due Sunday the 28th of February."
    let moreParts = SpokenCorrection.parts(of: afterCorrection, vocabulary: vocabulary, reference: now)
    var moreAsked: [String] = []
    let moreRead = await VoiceTaskInterpreter.reading(moreParts) { words in
        moreAsked.append(words)
        return VoiceTaskInterpreter.Result(tasks: SpokenCapture.fallback(words, vocabulary: vocabulary, reference: now),
                                           usedIntelligence: true)
    }
    let titles: [String] = moreRead.tasks.map { $0.snapshot.title }
    check(moreAsked == ["Renew my passport."] && titles == ["Renew my passport"],
          "After a correction, “It's for the Travel list, due …” amends the task: \(moreAsked) \(titles)")
    let renewed: SpokenTask = moreRead.tasks[0]
    let renewedDay: DateComponents? = day(renewed.snapshot.date)
    let renewedDeadline: DateComponents? = day(renewed.snapshot.deadline)
    check(renewed.listID == travel.id && renewedDay?.day == 24 && renewedDeadline?.month == 2,
          "with the day the correction set, and the list and deadline said after it")
    let moreLive = tasks(afterCorrection)
    check(moreLive.count == 1 && moreLive[0].listID == travel.id && day(moreLive[0].snapshot.date)?.day == 24
          && day(moreLive[0].snapshot.deadline)?.day == 28, "and the card reads it the same")

    // Corrections one after another after commas each apply, in order, and
    // none stays in the title.
    let chained = "Call Robin tomorrow, make that Friday, move that to Home"
    let chainedLive = tasks(chained)
    check(chainedLive.count == 1 && chainedLive[0].snapshot.title == "Call Robin" && day(chainedLive[0].snapshot.date)?.day == 25
          && chainedLive[0].listID == home.id, "Chained corrections each apply: \(chainedLive.map { $0.snapshot.title })")
    let chainedParts = SpokenCorrection.parts(of: chained, vocabulary: vocabulary, reference: now)
    check(chainedParts.first == .said("Call Robin tomorrow") && chainedParts.count >= 2,
          "and the model reads only the task: \(chainedParts)")
    let twice = "Buy milk, make that Friday, actually make that Saturday"
    let twiceParts = SpokenCorrection.parts(of: twice, vocabulary: vocabulary, reference: now)
    let twiceLive = tasks(twice)
    check(twiceParts.count == 3 && twiceParts.first == .said("Buy milk"), "Each correction after a comma is its own: \(twiceParts.count)")
    check(twiceLive.map { $0.snapshot.title } == ["Buy milk"] && day(twiceLive.first?.snapshot.date)?.day == 26,
          "and the last one said wins")

    // A list named alone amends the task; a sentence that only mentions a
    // list among other words is a task of its own.
    let plumber = tasks("Renew my passport. Make that tomorrow. Home: call the plumber.")
    check(plumber.count == 2 && plumber[1].snapshot.title.hasSuffix("call the plumber") && plumber[0].listID == nil,
          "“Home: call the plumber” is a task, not a list change: \(plumber.map { $0.snapshot.title })")
    let mom = tasks("Buy milk. Call mom at home.")
    check(mom.map { $0.snapshot.title } == ["Buy milk", "Call mom at home"] && mom[0].listID == nil,
          "“Call mom at home” is a task: \(mom.map { $0.snapshot.title })")
    let plumberParts = SpokenCorrection.parts(of: "Renew my passport. Make that tomorrow. Home: call the plumber.",
                                              vocabulary: vocabulary, reference: now)
    check(plumberParts.count == 3 && plumberParts.last == .said("Home: call the plumber."),
          "and the model reads it as a task")
    let homed = tasks("Renew my passport. Home.")
    check(homed.count == 1 && homed[0].listID == home.id, "“Home.” alone files the task into Home")
    let travelled = tasks("Renew my passport. For the Travel list.")
    check(travelled.count == 1 && travelled[0].listID == travel.id, "“For the Travel list.” files it into Travel")

    // Skipping Apple Intelligence reads a sentence a task on the Mac, as
    // its card showed them, and everything said as one task on the iPhone.
    let skipped = VoiceCapture.plainReading("Buy oat milk. Pay the rent. Make that Friday", vocabulary: vocabulary,
                                            reference: now, splitsSentences: true)
    check(skipped.map(\.snapshot.title) == ["Buy oat milk", "Pay the rent"] && day(skipped[1].snapshot.date)?.day == 25,
          "Skipped reading keeps every sentence, the last one and its correction included")
    check(VoiceCapture.plainReading("Buy oat milk. Pay the rent.", vocabulary: vocabulary, reference: now,
                                    splitsSentences: false).count == 1, "without splitting, it's one task as before")
}
