//
//  VoiceCapture.swift
//  openlist
//

import Foundation
import Observation

/// Voice capture from start to finish, for the Mac's voice card
/// (`NXVoiceDraft`) and the phone's voice screen alike: listen
/// (`VoiceListener`), then read what was said into tasks
/// (`VoiceTaskInterpreter`) and hand them over (`onHeard`), to show before
/// Add saves them with `Store.saveSpokenTasks`, or save at once.
@Observable
@MainActor
final class VoiceCapture {
    enum Phase: Equatable {
        case idle
        case preparing(progress: Double?)
        case listening
        /// Reading what was said into tasks.
        case understanding
        case failed(VoiceCaptureFailure)
    }

    let listener: VoiceListener = {
        let listener = VoiceListener()
        listener.onActiveChange = { VoiceCapture.listeningChanged?($0) }
        return listener
    }()
    /// Told when a capture starts listening, at each step of it, and when it
    /// stops: the apps tell the Say tasks control (`SayTasksState`), which
    /// shows it.
    static var listeningChanged: ((Bool) -> Void)?
    /// What Apple Intelligence could do when listening started.
    private(set) var intelligence = VoiceIntelligence.unsupported
    /// Whether Apple Intelligence read the last tasks heard.
    private(set) var usedIntelligence = false
    private(set) var completionMode = AppSettings.AfterVoiceCapture.reviewBeforeSaving
    /// Gets the tasks heard, in the order said, once they're read.
    @ObservationIgnored var onHeard: (([SpokenTask]) -> Void)?

    private var isUnderstanding = false
    private var failure: VoiceCaptureFailure?
    @ObservationIgnored private var interpreter: VoiceTaskInterpreter?
    @ObservationIgnored private var session = VoiceCaptureSession()
    /// What's being read, so Skip can take it the plain way instead.
    @ObservationIgnored private var reading: Reading?

    private struct Reading {
        var run: Int
        var transcript: String
        var vocabulary: SpokenCapture.Vocabulary
        var now: Date
    }

    /// Which run of listening this is: a new one each start and cancel.
    var generation: Int { session.generation }

    var phase: Phase {
        if let failure { return .failed(failure) }
        if isUnderstanding { return .understanding }
        switch listener.state {
        case let .preparing(progress): return .preparing(progress: progress)
        case .listening, .stopping: return .listening
        case let .failed(failure): return .failed(failure)
        case .idle, .stopped: return .idle
        }
    }

    /// Whether it's listening or reading, when the capture shows it instead of its field.
    var isActive: Bool {
        switch phase {
        case .preparing, .listening, .understanding: true
        case .idle, .failed: false
        }
    }

    /// Listens, then reads what was said against `vocabulary` with dates
    /// relative to `now` at the time the speaker stops.
    /// `length` says how listening ends (a pause, or with `.held` only
    /// `stop()`); `splitsSentences` reads a sentence a task where Apple
    /// Intelligence can't split what was said.
    func start(_ source: VoiceListener.Source = .capture, vocabulary: SpokenCapture.Vocabulary,
               afterCapture: AppSettings.AfterVoiceCapture = .reviewBeforeSaving, hasDraft: Bool = false,
               length: VoiceListener.Length = .capture, splitsSentences: Bool = false,
               now: @escaping () -> Date = { .now }) {
        guard !isActive else { return }
        let run = session.begin(afterCapture: afterCapture, hasDraft: hasDraft)
        failure = nil
        usedIntelligence = false
        intelligence = source.isFixture ? .unsupported : VoiceIntelligence.current()
        if !source.isFixture {
            let interpreter = VoiceTaskInterpreter()
            interpreter.prepare()
            self.interpreter = interpreter
        }
        listener.onStop = { [weak self] transcript in
            guard let self else { return }
            if case .failed = self.listener.state { return }
            guard self.session.beginUnderstanding(run: run) else { return }
            self.isUnderstanding = true
            Task { [weak self] in
                await self?.understand(transcript, vocabulary: vocabulary, now: now(), run: run, usesFixture: source.isFixture,
                                       splitsSentences: splitsSentences)
            }
        }
        listener.start(source, contextualStrings: vocabulary.contextualStrings, length: length)
    }

    /// Stops listening now and reads what was said so far.
    func stop() {
        listener.stop()
    }

    /// Takes what was said now, read the way it is without Apple Intelligence
    /// (one task, with the list, labels, priority, duration and date said),
    /// rather than waiting for the model. What it then makes of it is dropped.
    /// The tasks wait for review, even where they'd be saved at once: Skip
    /// isn't an Add.
    func skipReading() {
        guard isUnderstanding, let reading else { return }
        session.requireReview()
        finish(VoiceTaskInterpreter.Result(tasks: SpokenCapture.fallback(reading.transcript, vocabulary: reading.vocabulary,
                                                                         reference: reading.now),
                                           usedIntelligence: false),
               run: reading.run)
    }

    func preserveForReview() {
        session.requireReview()
    }

    func sceneDepartedActive(isBackground: Bool) {
        if isActive, case .preparing = phase {
            if isBackground { cancel() }
            return
        }
        if isActive { preserveForReview() }
        if phase == .listening { stop() }
    }

    /// Stops and forgets what was heard.
    func cancel() {
        session.cancel()
        listener.cancel()
        listener.onStop = nil
        onHeard = nil
        interpreter = nil
        reading = nil
        isUnderstanding = false
        failure = nil
    }

    /// Puts a failure away, as the capture does once its text changes.
    func dismissFailure() {
        failure = nil
        if case .failed = listener.state { cancel() }
    }

    private func understand(_ transcript: String, vocabulary: SpokenCapture.Vocabulary, now: Date, run: Int, usesFixture: Bool,
                            splitsSentences: Bool) async {
        guard session.isCurrent(run: run) else { return }
        guard !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            _ = session.complete(run: run, hasTasks: false)
            isUnderstanding = false
            failure = .nothingHeard
            return
        }
        let result: VoiceTaskInterpreter.Result
        #if DEBUG
        if usesFixture {
            // A line a task, corrections and all, as said.
            result = await VoiceTaskInterpreter.reading(SpokenCorrection.parts(of: transcript, vocabulary: vocabulary, reference: now)) { said in
                VoiceTaskInterpreter.Result(tasks: said.components(separatedBy: .newlines).flatMap {
                    SpokenCapture.fallback($0, vocabulary: vocabulary, reference: now)
                }, usedIntelligence: false)
            }
        } else {
            reading = Reading(run: run, transcript: transcript, vocabulary: vocabulary, now: now)
            result = await (interpreter ?? VoiceTaskInterpreter()).interpret(transcript, vocabulary: vocabulary, reference: now,
                                                                             splitsSentences: splitsSentences)
        }
        #else
        reading = Reading(run: run, transcript: transcript, vocabulary: vocabulary, now: now)
        result = await (interpreter ?? VoiceTaskInterpreter()).interpret(transcript, vocabulary: vocabulary, reference: now,
                                                                         splitsSentences: splitsSentences)
        #endif
        // Skipped meanwhile: the run is over and this reading is dropped.
        finish(result, run: run)
    }

    private func finish(_ result: VoiceTaskInterpreter.Result, run: Int) {
        guard session.isCurrent(run: run) else { return }
        reading = nil
        isUnderstanding = false
        usedIntelligence = result.usedIntelligence
        guard let mode = session.complete(run: run, hasTasks: !result.tasks.isEmpty) else {
            failure = .nothingHeard
            return
        }
        completionMode = mode
        onHeard?(result.tasks)
    }
}
