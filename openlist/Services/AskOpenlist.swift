//
//  AskOpenlist.swift
//  openlist
//

import Foundation
import FoundationModels

/// A task as Ask Openlist's questions see it: a read-only copy, so the model
/// can only look. The caller makes them from the library on the main actor.
nonisolated struct AskableTask: Sendable, Equatable {
    var title: String
    var list: String
    /// The day it's planned for.
    var when: Date?
    var includesTime = false
    var deadline: Date?
    var isEvening = false
    /// Membership in the unscheduled view, including ordinary undated tasks.
    var inSomeday = false
    var isFlagged = false
    var completedAt: Date?
    var note = ""

    var isDone: Bool { completedAt != nil }
}

/// Answers questions asked in ⌘K ("Ask Openlist"), such as "what's due this
/// week?", with the on-device model reading the library through one
/// read-only tool. Nothing leaves the device and nothing is changed; without
/// Apple Intelligence ⌘K doesn't offer to ask, and an answer can still be
/// added as a task instead.
@MainActor
final class AskOpenlist {
    let locale: Locale

    init(locale: Locale = .current) {
        self.locale = locale
    }

    static func isAvailable(for locale: Locale = .current) -> Bool {
        VoiceIntelligence.current(for: locale) == .available
    }

    /// Whether what was typed asks something rather than naming a task: it
    /// ends with a question mark, or opens the way questions about one's
    /// tasks do ("what's due", "how many", "do I have").
    nonisolated static func isQuestion(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 4 else { return false }
        if text.hasSuffix("?") { return true }
        let lowered = text.lowercased().replacingOccurrences(of: "’", with: "'")
        return questionOpenings.contains { lowered.hasPrefix($0 + " ") }
    }

    /// The model's answer, or nil when it isn't available, fails or takes
    /// too long.
    func answer(_ question: String, tasks: [AskableTask], now: Date = .now) async -> String? {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, Self.isAvailable(for: locale) else { return nil }
        let tool = FindTasksTool(tasks: tasks, now: now)
        let today = now.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        let session = LanguageModelSession(tools: [tool], instructions: Self.instructions + "\nToday is \(today).")
        let prompt = String(question.prefix(500))
        guard let text = await OnDeviceModel.result(within: 25, { try await session.respond(to: prompt).content })
        else { return nil }
        let answer = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return answer.isEmpty ? nil : answer
    }

    nonisolated private static let questionOpenings = [
        "what's", "whats", "what is", "what are", "what do", "what did", "what should", "what can",
        "which", "how many", "how much", "when is", "when's", "when do", "do i", "did i", "have i", "am i",
        "is there", "is anything", "are there", "anything", "show me", "list my", "tell me", "remind me what",
    ]

    private static let instructions = """
        You answer questions about the person's own to-do list. Look tasks up with the findTasks tool, \
        as many times as you need, and answer only from what it returns: never invent tasks, dates or lists. \
        Answer in one to three short sentences, or a short list of task titles with their days. \
        If nothing matches, say so plainly.
        """
}

/// Which tasks the model asks for.
@Generable
nonisolated enum AskedState: String, Sendable {
    case open, done, any
}

/// The span of days the model asks about.
@Generable
nonisolated enum AskedWhen: String, Sendable {
    case today, tonight, tomorrow, thisWeek, nextWeek, overdue, someday, anyTime
}

/// The one tool the model reads the library through.
nonisolated struct FindTasksTool: Tool {
    let name = "findTasks"
    let description = "Finds the person's tasks by words, state, day and list. Returns one line per task."

    @Generable
    struct Arguments {
        @Guide(description: "Words the task's title or note contains; empty for any task")
        var words: String?
        @Guide(description: "open for tasks still to do, done for finished ones, any for both")
        var state: AskedState?
        @Guide(description: "Which days: today, tonight, tomorrow, thisWeek, nextWeek, overdue (deadline passed), someday (unscheduled), or anyTime")
        var when: AskedWhen?
        @Guide(description: "A list's name to look in; empty for all lists")
        var list: String?
        @Guide(description: "True to find only flagged tasks")
        var flaggedOnly: Bool?
    }

    let tasks: [AskableTask]
    let now: Date
    var calendar = Calendar.current

    @concurrent func call(arguments: Arguments) async throws -> String {
        let found = Self.find(in: tasks, words: arguments.words, state: arguments.state ?? .open,
                              when: arguments.when ?? .anyTime, list: arguments.list,
                              flaggedOnly: arguments.flaggedOnly ?? false, now: now, calendar: calendar)
        return Self.describe(found, now: now, calendar: calendar)
    }

    /// The tasks that match, open ones by day and done ones newest first.
    static func find(in tasks: [AskableTask], words: String?, state: AskedState, when: AskedWhen, list: String?,
                     flaggedOnly: Bool, now: Date, calendar: Calendar = .current) -> [AskableTask] {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let weekEnd = calendar.dateInterval(of: .weekOfYear, for: now)?.end ?? calendar.date(byAdding: .day, value: 7, to: today)!
        let nextWeekEnd = calendar.date(byAdding: .day, value: 7, to: weekEnd)!
        let wanted = (words ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count >= 2 }
        let listName = (list ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        func day(_ date: Date?) -> Date? { date.map { calendar.startOfDay(for: $0) } }
        let matches = tasks.filter { task in
            switch state {
            case .open: if task.isDone { return false }
            case .done: if !task.isDone { return false }
            case .any: break
            }
            if flaggedOnly, !task.isFlagged { return false }
            if !listName.isEmpty, !task.list.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .contains(listName) { return false }
            if !wanted.isEmpty {
                let text = (task.title + " " + task.note).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                guard wanted.allSatisfy(text.contains) else { return false }
            }
            let planned = task.isDone ? day(task.completedAt) : day(task.when)
            // A finished task is found by the day it was done, never by a
            // deadline it no longer has to meet.
            let due = task.isDone ? nil : day(task.deadline)
            func within(_ start: Date, _ end: Date) -> Bool {
                [planned, due].contains { $0.map { $0 >= start && $0 < end } ?? false }
            }
            switch when {
            case .anyTime: return true
            case .today: return within(task.isDone ? today : .distantPast, tomorrow)
            case .tonight:
                guard planned == today else { return false }
                // Finished tonight: done today from 18:00.
                if let done = task.completedAt { return calendar.component(.hour, from: done) >= 18 }
                // To do tonight, as Today's Tonight: this evening's, or timed from 18:00 today.
                if task.isEvening { return true }
                guard task.includesTime, let when = task.when else { return false }
                return calendar.component(.hour, from: when) >= 18
            case .tomorrow: return within(tomorrow, calendar.date(byAdding: .day, value: 1, to: tomorrow)!)
            case .thisWeek: return within(task.isDone ? (calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? today) : .distantPast, weekEnd)
            case .nextWeek: return within(weekEnd, nextWeekEnd)
            case .overdue: return !task.isDone && (due.map { $0 < today } ?? false)
            case .someday: return task.inSomeday
            }
        }
        return matches.sorted { left, right in
            if left.isDone != right.isDone { return !left.isDone }
            if left.isDone { return (left.completedAt ?? .distantPast) > (right.completedAt ?? .distantPast) }
            let l = left.when ?? left.deadline ?? .distantFuture, r = right.when ?? right.deadline ?? .distantFuture
            return l < r
        }
    }

    /// "Book Vienna flights — Travel · Sat 5 · deadline Sat 5 · flagged",
    /// at most 25, then how many more.
    static func describe(_ tasks: [AskableTask], now: Date, calendar: Calendar = .current, limit: Int = 25) -> String {
        guard !tasks.isEmpty else { return "No tasks match." }
        func dayText(_ date: Date, time: Bool) -> String {
            let start = calendar.startOfDay(for: date), today = calendar.startOfDay(for: now)
            let offset = calendar.dateComponents([.day], from: today, to: start).day ?? 0
            var text = switch offset {
            case 0: "today"
            case 1: "tomorrow"
            case -1: "yesterday"
            default: date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            }
            if time { text += " " + date.formatted(.dateTime.hour().minute()) }
            return text
        }
        var lines = tasks.prefix(limit).map { task -> String in
            var parts = [task.list]
            if let done = task.completedAt { parts.append("done " + dayText(done, time: false)) }
            else if task.inSomeday { parts.append("someday") }
            else if let when = task.when { parts.append((task.isEvening ? "tonight, " : "") + dayText(when, time: task.includesTime)) }
            if let deadline = task.deadline { parts.append("deadline " + dayText(deadline, time: false)) }
            if task.isFlagged { parts.append("flagged") }
            return "\(task.title) — \(parts.joined(separator: " · "))"
        }
        if tasks.count > limit { lines.append("…and \(tasks.count - limit) more.") }
        return lines.joined(separator: "\n")
    }
}
