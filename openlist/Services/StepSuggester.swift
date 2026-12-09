//
//  StepSuggester.swift
//  openlist
//

import Foundation
import FoundationModels

/// The steps Apple Intelligence suggests for a title.
@Generable(description: "The steps that get something done")
nonisolated struct SuggestedSteps {
    @Guide(description: "Four to six short, concrete steps someone would put on their to-do list for it, each starting with a verb, in the order they'd be done, in the title's language, without numbering", .maximumCount(7))
    var steps: [String]
}

/// Suggests steps for a new list or task from its title, on this device
/// (`PhoneDraft`: "Suggested from the title · on this iPhone"). Nothing leaves
/// the device: without Apple Intelligence there are no suggestions, never a
/// network fallback.
@MainActor
final class StepSuggester {
    /// The most steps offered; more is a plan, not a suggestion.
    nonisolated static let most = 6

    let locale: Locale
    private var session: LanguageModelSession?

    init(locale: Locale = .current) {
        self.locale = locale
    }

    /// Whether suggestions can be made here and now.
    static func isAvailable(for locale: Locale = .current) -> Bool {
        VoiceIntelligence.current(for: locale) == .available
    }

    /// Whether a task's title reads like something with steps, rather than a
    /// single action ("Call the notary"). Lists always qualify: a new list is
    /// a project by being one.
    static func suggestsSteps(forTask title: String) -> Bool {
        NextLibrary.filingWords(in: title).contains(where: projectWords.contains)
    }

    /// Loads the model while the title is still being typed.
    func prepare() {
        guard Self.isAvailable(for: locale), session == nil else { return }
        let session = LanguageModelSession(instructions: Self.instructions)
        session.prewarm()
        self.session = session
    }

    /// Up to `most` steps for `title`, without any already there, or none
    /// when Apple Intelligence isn't available, takes too long or fails.
    func suggest(for title: String, note: String = "", existing: [String] = []) async -> [String] {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, Self.isAvailable(for: locale) else { return [] }
        let session = self.session ?? LanguageModelSession(instructions: Self.instructions)
        // One title per session: a session remembers its turns.
        self.session = nil
        var prompt = "Title: \"\(title.prefix(200))\""
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { prompt += "\nNote: \"\(note.prefix(600))\"" }
        let work = Task { @MainActor in
            try await session.respond(to: prompt, generating: SuggestedSteps.self,
                                      options: GenerationOptions(samplingMode: .greedy)).content.steps
        }
        let deadline = Task { @MainActor in
            try await Task.sleep(for: .seconds(12))
            work.cancel()
        }
        defer { deadline.cancel() }
        guard let steps = try? await work.value else { return [] }
        return Self.cleaned(steps, title: title, existing: existing)
    }

    /// The model's steps made fit to add: trimmed of numbering, bullets and a
    /// closing full stop, capitalised, short, and without empty ones, the
    /// title itself, repeats, or steps the task already has.
    nonisolated static func cleaned(_ steps: [String], title: String, existing: [String] = []) -> [String] {
        var seen = Set(existing.map(key))
        seen.insert(key(title))
        var kept: [String] = []
        for step in steps {
            var text = step.trimmingCharacters(in: .whitespacesAndNewlines)
            if let range = text.range(of: #"^(?:[-–—•*·]+|\d{1,2}[.)]|step\s+\d{1,2}[:.)]?)\s*"#,
                                      options: [.regularExpression, .caseInsensitive]) {
                text.removeSubrange(range)
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            while let last = text.last, last == "." || last == ";" || last == "," { text.removeLast() }
            guard !text.isEmpty, text.count <= 80 else { continue }
            text = text.prefix(1).uppercased() + text.dropFirst()
            guard seen.insert(key(text)).inserted else { continue }
            kept.append(text)
            if kept.count == most { break }
        }
        return kept
    }

    nonisolated private static func key(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    /// Words that make a task's title a small project worth steps.
    nonisolated private static let projectWords: Set<String> = [
        "trip", "holiday", "vacation", "travel", "move", "moving", "plan", "planning", "launch", "release", "party",
        "wedding", "birthday", "renovate", "renovation", "prepare", "prep", "organise", "organize", "setup", "research",
        "write", "build", "migrate", "migration", "proposal", "presentation", "talk", "event", "conference", "onboard",
        "onboarding", "hire", "hiring", "garden", "kitchen", "redesign", "project", "course", "application", "apply",
    ]

    private static let instructions = """
        You suggest the steps for a to-do list. Given a title, and sometimes a note, \
        reply with the four to six concrete steps a person would actually do, from the first to the last, \
        each a short imperative phrase of two to six words that says what it's about. \
        Use only what the title and note say or clearly imply; don't invent names, dates, places or numbers.
        """
}
