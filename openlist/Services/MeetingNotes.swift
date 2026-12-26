//
//  MeetingNotes.swift
//  openlist
//

import Foundation
import FoundationModels
import Observation

/// What a recorded meeting comes to (`MacMeeting`): its title, a short
/// summary, the action items with any day said for them, the transcript, and
/// how long it ran. Made on this device; nothing is sent anywhere.
nonisolated struct MeetingNotes: Equatable, Sendable {
    struct ActionItem: Equatable, Sendable {
        var title: String
        /// The day said for it, if any ("by Friday").
        var day: Date?
    }

    var title: String
    var summary: String
    var actionItems: [ActionItem]
    var transcript: String
    var startedAt: Date
    var duration: TimeInterval
    /// Whether Apple Intelligence wrote the title, summary and action items;
    /// without it they're empty and the transcript is the notes.
    var usedIntelligence: Bool

    /// "Meeting · 32 min · recorded on this Mac".
    func eyebrow(device: String) -> String {
        let minutes = max(1, Int((duration / 60).rounded()))
        let length = minutes < 60 ? "\(minutes) min"
            : minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
        return "Meeting · \(length) · recorded on this \(device)"
    }
}

/// The notes Apple Intelligence made from part of a meeting's transcript.
@Generable(description: "Notes from part of a meeting's transcript")
nonisolated struct HeardMeetingPart {
    @Guide(description: "One to three plain sentences saying what was agreed, decided or reported, in the transcript's language, without who said what")
    var summary: String
    @Guide(description: "Each concrete thing someone said they or the team will do, starting with a verb, in the transcript's words", .maximumCount(8))
    var actionItems: [HeardActionItem]
}

@Generable
nonisolated struct HeardActionItem {
    @Guide(description: "The thing to do as it would read on a to-do list: starting with a verb and naming what it is about, never 'it', 'them' or 'that', without who does it or its day")
    var title: String
    @Guide(description: "The day it's due if one was said for it, in short English such as 'friday', 'monday' or 'dec 14'")
    var when: String?
}

/// A meeting's title and summary, from the notes on its parts.
@Generable(description: "A meeting's title and summary")
nonisolated struct HeardMeetingSummary {
    @Guide(description: "A short title naming what the meeting was about, two to six words, no date")
    var title: String
    @Guide(description: "Two or three plain sentences: what was agreed and decided, and who will do the main things")
    var summary: String
}

/// Turns a transcript into `MeetingNotes`. The on-device model reads it in
/// parts that fit its context, then titles and summarises the whole from the
/// parts' notes. Action items are kept only when grounded in what was said.
@MainActor
final class MeetingSummarizer {
    /// Words per part: well inside the on-device model's context with its
    /// instructions and reply.
    nonisolated static let partWords = 1_100

    let locale: Locale

    init(locale: Locale = .current) {
        self.locale = locale
    }

    /// The transcript as notes with no summary, named `knownTitle` or after
    /// when it was.
    nonisolated static func unsummarised(_ transcript: String, startedAt: Date, duration: TimeInterval, knownTitle: String?) -> MeetingNotes {
        MeetingNotes(title: knownTitle.flatMap(cleanTitle) ?? fallbackTitle(startedAt: startedAt), summary: "", actionItems: [],
                     transcript: transcript.trimmingCharacters(in: .whitespacesAndNewlines), startedAt: startedAt, duration: duration,
                     usedIntelligence: false)
    }

    /// `knownTitle`, such as the calendar event the meeting is, names it
    /// instead of a title made from what was said.
    func notes(from transcript: String, startedAt: Date, duration: TimeInterval, knownTitle: String? = nil) async -> MeetingNotes {
        let knownTitle = knownTitle.flatMap(Self.cleanTitle)
        var notes = Self.unsummarised(transcript, startedAt: startedAt, duration: duration, knownTitle: knownTitle)
        let transcript = notes.transcript
        guard !transcript.isEmpty, VoiceIntelligence.current(for: locale) == .available else { return notes }
        var summaries: [String] = []
        var items: [HeardActionItem] = []
        for part in Self.parts(of: transcript) {
            // Thrown away while being summarised: stop asking the model.
            if Task.isCancelled { return notes }
            guard let heard = await Self.respond(generating: HeardMeetingPart.self,
                                                 prompt: "Transcript part: \"\(part)\"",
                                                 instructions: Self.partInstructions) else { continue }
            let summary = heard.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            if !summary.isEmpty { summaries.append(summary) }
            items += heard.actionItems.filter { SpokenCapture.isGrounded($0.title, in: part) }
        }
        guard !summaries.isEmpty || !items.isEmpty else { return notes }
        notes.usedIntelligence = true
        notes.actionItems = Self.actionItems(items, reference: startedAt)
        guard !summaries.isEmpty, !Task.isCancelled else { return notes }
        if let only = summaries.first, summaries.count == 1 {
            // One part's notes are the summary; the model is asked again
            // only for a title, and not when the meeting already has one.
            notes.summary = only
            if knownTitle == nil,
               let titled = await Self.respond(generating: HeardMeetingSummary.self, prompt: "Notes: \"\(only)\"",
                                               instructions: Self.summaryInstructions) {
                notes.title = Self.cleanTitle(titled.title) ?? notes.title
            }
        } else if let whole = await Self.respond(generating: HeardMeetingSummary.self,
                                                 prompt: "Notes on each part, in order: \"\(summaries.joined(separator: " "))\"",
                                                 instructions: Self.summaryInstructions) {
            if knownTitle == nil { notes.title = Self.cleanTitle(whole.title) ?? notes.title }
            let summary = whole.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            notes.summary = summary.isEmpty ? summaries.joined(separator: " ") : summary
        } else {
            notes.summary = summaries.joined(separator: " ")
        }
        return notes
    }

    /// The transcript in parts of about `partWords` words, cut at the end of
    /// a sentence where there is one.
    nonisolated static func parts(of transcript: String, words limit: Int = partWords) -> [String] {
        var parts: [String] = []
        var current: [Substring] = []
        var count = 0
        for sentence in sentences(in: transcript) {
            let words = sentence.split(whereSeparator: \.isWhitespace)
            if count + words.count > limit, !current.isEmpty {
                parts.append(current.joined(separator: " "))
                current = []
                count = 0
            }
            // A run-on longer than a part is cut by words.
            var rest = words[...]
            while rest.count > limit {
                parts.append(rest.prefix(limit).joined(separator: " "))
                rest = rest.dropFirst(limit)
            }
            guard !rest.isEmpty else { continue }
            current.append(contentsOf: rest)
            count += rest.count
        }
        if !current.isEmpty { parts.append(current.joined(separator: " ")) }
        return parts
    }

    nonisolated private static func sentences(in text: String) -> [String] {
        var sentences: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.bySentences, .substringNotRequired]) { _, range, _, _ in
            let sentence = text[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if !sentence.isEmpty { sentences.append(sentence) }
        }
        return sentences.isEmpty ? [text] : sentences
    }

    /// The parts' action items, each once, with the day said for it read
    /// against the meeting's day.
    static func actionItems(_ heard: [HeardActionItem], reference: Date) -> [MeetingNotes.ActionItem] {
        var seen = Set<String>()
        var items: [MeetingNotes.ActionItem] = []
        for item in heard {
            var title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            while let last = title.last, last == "." || last == ";" { title.removeLast() }
            guard !title.isEmpty, title.count <= 120 else { continue }
            title = title.prefix(1).uppercased() + title.dropFirst()
            // Numbers count: "Review Q1 roadmap" and "Review Q2 roadmap" are two items.
            let key = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .filter { $0.isLetter || $0.isNumber }
            guard seen.insert(key).inserted else { continue }
            let day = item.when.flatMap { when -> Date? in
                let parsed = DateParser.parse(when, reference: reference)
                return parsed.date.map { Calendar.current.startOfDay(for: $0) }
            }
            items.append(.init(title: title, day: day))
        }
        return items
    }

    /// "Meeting, 5 December" when nothing better can be said.
    nonisolated static func fallbackTitle(startedAt: Date) -> String {
        "Meeting, " + startedAt.formatted(.dateTime.day().month(.wide))
    }

    nonisolated static func cleanTitle(_ title: String) -> String? {
        var title = title.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”.")))
        guard !title.isEmpty, title.count <= 80 else { return nil }
        title = title.prefix(1).uppercased() + title.dropFirst()
        return title
    }

    private static func respond<Content: Generable & Sendable>(generating type: Content.Type, prompt: String,
                                                    instructions: String) async -> Content? {
        let session = LanguageModelSession(instructions: instructions)
        return await OnDeviceModel.result(within: 30) {
            try await session.respond(to: prompt, generating: type, options: GenerationOptions(samplingMode: .greedy)).content
        }
    }

    private static let partInstructions = """
        You take notes from a meeting's transcript, which may be one part of a longer meeting. \
        Write what was agreed, decided or reported, and list the concrete things people said will be done. \
        Use only what the transcript says; don't invent names, dates or numbers.
        """

    private static let summaryInstructions = """
        You write a meeting's title and summary from notes on it. Keep to what the notes say.
        """
}

/// Records a meeting on this device: listens with the system's on-device
/// speech model until stopped, then makes `MeetingNotes` from what was said.
@Observable
@MainActor
final class MeetingRecorder {
    enum State: Equatable {
        case idle
        case preparing
        case recording
        /// Stopped; the notes are being made.
        case summarising
        case finished(MeetingNotes)
        case failed(VoiceCaptureFailure)
    }

    private(set) var state: State = .idle
    let listener = VoiceListener()
    @ObservationIgnored private let summarizer: MeetingSummarizer
    @ObservationIgnored private var startedAt = Date.now
    @ObservationIgnored private var endedAt: Date?
    @ObservationIgnored private var knownTitle: String?
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var summarising: Task<Void, Never>?
    /// Which recording is current: a summary finishing for one that was
    /// cancelled or replaced never lands.
    @ObservationIgnored private var run = 0

    init(locale: Locale = .current) {
        summarizer = MeetingSummarizer(locale: locale)
    }

    var isRecording: Bool {
        switch state {
        case .preparing, .recording, .summarising: true
        case .idle, .finished, .failed: false
        }
    }

    /// Starts recording. `title` names the meeting when it's known, such as
    /// the calendar event happening now.
    func start(_ source: VoiceListener.Source = .microphone, title: String? = nil, contextualStrings: [String] = []) {
        guard !isRecording else { return }
        run &+= 1
        startedAt = .now
        endedAt = nil
        knownTitle = title
        state = .preparing
        listener.onStop = { [weak self] transcript in
            self?.summarise(transcript)
        }
        listener.start(source, contextualStrings: contextualStrings, length: .meeting)
        watcher?.cancel()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                switch listener.state {
                case .listening:
                    if state == .preparing { state = .recording }
                case let .failed(failure):
                    state = .failed(failure)
                    return
                case .stopped, .idle:
                    return
                default: break
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    /// Stops recording and makes the notes.
    func stop() {
        guard case .recording = state else {
            if state == .preparing { cancel() }
            return
        }
        listener.stop()
    }

    /// Stops at once, with no time to summarise: the words so far as notes,
    /// or nil when nothing was heard.
    func stopNow() -> MeetingNotes? {
        defer { cancel() }
        if case let .finished(notes) = state { return notes }
        let startedAt = listener.listeningSince ?? startedAt
        let notes = MeetingSummarizer.unsummarised(listener.transcript, startedAt: startedAt,
                                                   duration: (endedAt ?? .now).timeIntervalSince(startedAt), knownTitle: knownTitle)
        return notes.transcript.isEmpty ? nil : notes
    }

    /// Stops and forgets the recording.
    func cancel() {
        run &+= 1
        watcher?.cancel()
        summarising?.cancel()
        summarising = nil
        listener.onStop = nil
        listener.cancel()
        state = .idle
    }

    private func summarise(_ transcript: String) {
        watcher?.cancel()
        let endedAt = Date.now
        self.endedAt = endedAt
        guard !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            state = .failed(.nothingHeard)
            return
        }
        state = .summarising
        let startedAt = listener.listeningSince ?? startedAt
        let duration = endedAt.timeIntervalSince(startedAt)
        let run = run, knownTitle = knownTitle, summarizer = summarizer
        summarising = Task { [weak self] in
            let notes = await summarizer.notes(from: transcript, startedAt: startedAt, duration: duration,
                                               knownTitle: knownTitle)
            guard let self, !Task.isCancelled, self.run == run else { return }
            state = .finished(notes)
            summarising = nil
        }
    }
}
