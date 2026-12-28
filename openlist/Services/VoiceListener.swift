//
//  VoiceListener.swift
//  openlist
//

import AVFoundation
import Foundation
import Observation
import Speech

/// Why voice capture couldn't listen, or heard nothing to add.
enum VoiceCaptureFailure: Equatable {
    case microphoneDenied
    case noMicrophone
    case unsupportedLanguage
    case nothingHeard
    case failed(String)

    var message: String {
        switch self {
        case .microphoneDenied: "Openlist can’t use the microphone. Allow it in Privacy & Security ▸ Microphone."
        case .noMicrophone: "There’s no microphone to listen with."
        case .unsupportedLanguage: "Voice capture doesn’t support your language yet."
        case .nothingHeard: "Didn’t catch that. Try again, a little closer to the microphone."
        case let .failed(reason): "Voice capture stopped. \(reason)"
        }
    }
}

/// Whether Openlist may use the microphone, before voice opens: turned down
/// or restricted, it can't listen until Settings allows it ("Openlist can't
/// hear you"). A review session's `OpenlistMicrophone=off` stands in for a
/// microphone turned down.
enum MicrophoneAccess {
    static var isOff: Bool {
        #if DEBUG
        if ReviewSession.identifier != nil, ProcessInfo.processInfo.environment["OpenlistMicrophone"] == "off" { return true }
        #endif
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .denied, .restricted: return true
        default: return false
        }
    }
}

/// Listens for a spoken capture with the system's on-device speech model:
/// the words confirmed so far and the ones still being made out, until the
/// speaker pauses or `stop()` is called. The words come from the microphone,
/// or from a recording, which reads the same way.
@Observable
@MainActor
final class VoiceListener {
    enum State: Equatable {
        case idle
        /// Asking for the microphone, or fetching the language's speech
        /// model, with its progress once the download has one.
        case preparing(progress: Double?)
        case listening
        /// Stopped; the last words are being confirmed.
        case stopping
        case stopped
        case failed(VoiceCaptureFailure)
    }

    enum Source {
        case microphone
        case file(URL)
        #if DEBUG
        case fixture(String, preparing: Bool = false)
        case fixtureFailure(VoiceCaptureFailure)
        #endif

        var isFixture: Bool {
            #if DEBUG
            switch self {
            case .fixture, .fixtureFailure: return true
            default: break
            }
            #endif
            return false
        }

        /// What the capture listens to: the microphone, or in a Debug review
        /// session the recording `OpenlistVoiceRecording` names, so the
        /// simulator, UI tests and screenshots can say tasks.
        static var capture: Source {
            #if DEBUG
            // From the launch environment (UI tests), or a review copy's
            // Info.plist (a review build installed by hand).
            if ReviewSession.identifier != nil,
               let text = ProcessInfo.processInfo.environment["OpenlistVoiceFixture"]
                ?? Bundle.main.object(forInfoDictionaryKey: "OpenlistVoiceFixture") as? String {
                return .fixture(text)
            }
            if ReviewSession.identifier != nil, let path = ProcessInfo.processInfo.environment["OpenlistVoiceRecording"] {
                return .file(URL(fileURLWithPath: path))
            }
            #endif
            return .microphone
        }
    }

    private(set) var state: State = .idle {
        didSet {
            // Every step while it listens (preparing, listening) says so
            // again, which keeps the Say tasks control's listening fresh;
            // stopping, the words are only being confirmed, so it says once
            // that listening is over.
            let listening = isListening
            if listening || listening != wasListening { onActiveChange?(listening) }
            wasListening = listening
        }
    }
    @ObservationIgnored private var wasListening = false
    /// Told as listening starts (preparing included) and at each step of it,
    /// and once when it stops.
    @ObservationIgnored var onActiveChange: ((Bool) -> Void)?

    /// Preparing or listening: taking words in, not yet stopping.
    var isListening: Bool { Self.takesWordsIn(state) }

    /// Whether `state` is taking words in, as the Say tasks control shows
    /// listening: stopping only confirms the last words, and a capture
    /// stopped as the iPhone goes to the background can sit there.
    nonisolated static func takesWordsIn(_ state: State) -> Bool {
        switch state {
        case .preparing, .listening: true
        case .idle, .stopping, .stopped, .failed: false
        }
    }
    /// Words the speech model has settled on.
    private(set) var confirmed = ""
    /// Words it's still making out, which may change.
    private(set) var tentative = ""
    /// The microphone's loudness, 0 to 1, for a level meter.
    private(set) var level: Double = 0
    /// The locale the words are read in, once listening.
    private(set) var locale: Locale?

    /// What was heard, once listening ends with no failure; empty when nothing was.
    @ObservationIgnored var onStop: ((String) -> Void)?

    var transcript: String { (confirmed + tentative).trimmingCharacters(in: .whitespacesAndNewlines) }

    var isActive: Bool {
        switch state {
        case .preparing, .listening, .stopping: true
        case .idle, .stopped, .failed: false
        }
    }

    /// How long a pause ends listening: shorter once every word is settled.
    static let pauseAfterSettled: TimeInterval = 1.3
    static let pauseWhileSettling: TimeInterval = 2.4
    /// Listening stops with nothing heard after this, and in any case after `longest`.
    static let silenceBeforeGivingUp: TimeInterval = 10
    static let longest: TimeInterval = 90

    /// How a run of listening ends.
    enum Length: Equatable {
        /// A spoken capture: at a pause, after a silence with nothing said,
        /// or at `longest`.
        case capture
        /// A meeting: only when `stop()` is called, or at `meetingLongest`;
        /// pauses and silence don't end it.
        case meeting
        /// Held to talk, as the Mac's fn key: only when `stop()` is called
        /// (the key let go), or at `longest`; pauses don't end it.
        case held
    }

    /// The longest meeting recorded in one run.
    static let meetingLongest: TimeInterval = 3 * 60 * 60

    /// How the current run ends.
    private(set) var length: Length = .capture
    /// When the current run started listening, for an elapsed-time display.
    private(set) var listeningSince: Date?
    /// Whether the speech model or the microphone ended the run, not a pause
    /// or `stop()`, so what was heard may be only part of what was said.
    private(set) var endedEarly = false

    @ObservationIgnored private var analyzer: SpeechAnalyzer?
    @ObservationIgnored private var capture: CaptureInputSequenceProvider?
    @ObservationIgnored private var microphone: AVCaptureDevice?
    @ObservationIgnored private var input: AsyncStream<AnalyzerInput>.Continuation?
    @ObservationIgnored private var feeder: Task<Void, Never>?
    @ObservationIgnored private var reader: Task<Void, Never>?
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var lastHeard = Date.distantPast
    @ObservationIgnored private var startedAt = Date.distantPast
    /// Bumped by each start and cancel, so a run that's been left behind stops.
    @ObservationIgnored private(set) var run = 0
    @ObservationIgnored private var usesFixture = false

    /// Starts listening. `contextualStrings` are names worth recognising,
    /// such as the library's lists and labels.
    func start(_ source: Source = .microphone, contextualStrings: [String] = [], locale: Locale = .current,
               length: Length = .capture) {
        guard !isActive else { return }
        run += 1
        let run = run
        self.length = length
        listeningSince = nil
        endedEarly = false
        confirmed = ""
        tentative = ""
        level = 0
        usesFixture = source.isFixture
        #if DEBUG
        switch source {
        case let .fixture(text, preparing):
            // A last line marked "~" is still being made out.
            let lines = text.components(separatedBy: "\n")
            if let last = lines.last, last.hasPrefix("~"), lines.count > 1 {
                confirmed = lines.dropLast().joined(separator: "\n") + "\n"
                tentative = String(last.dropFirst())
            } else {
                #if os(macOS)
                // Every line said in full, as the Mac's card reads a line a row.
                confirmed = text.hasSuffix("\n") ? text : text + "\n"
                #else
                confirmed = text
                #endif
            }
            state = preparing ? .preparing(progress: nil) : .listening
            if !preparing {
                listeningSince = .now
                #if os(macOS)
                playFixture(run: run)
                #endif
            }
            return
        case let .fixtureFailure(failure):
            state = .failed(failure)
            return
        default: break
        }
        #endif
        state = .preparing(progress: nil)
        Task { await begin(source, contextualStrings: contextualStrings, locale: locale, run: run) }
    }

    /// Stops listening and keeps what was heard: `onStop` gets it once the
    /// last words are confirmed.
    func stop() {
        switch state {
        case .listening:
            if usesFixture {
                level = 0
                state = .stopped
                onStop?(transcript)
                return
            }
            state = .stopping
            let run = run
            Task { await finish(run: run) }
        case .preparing:
            cancel()
            state = .stopped
            onStop?("")
        default:
            break
        }
    }

    /// Stops listening and forgets what was heard.
    func cancel() {
        run += 1
        let analyzer = analyzer
        tearDown()
        confirmed = ""
        tentative = ""
        state = .idle
        usesFixture = false
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
    }

    #if DEBUG && os(macOS)
    /// A fixture's voice, for recordings of the Mac's listening card: a level
    /// that rises and falls like speech and, with
    /// `OpenlistVoiceFixturePace` (seconds a word), its words said one at
    /// a time, each line settling once it's all said.
    private func playFixture(run: Int) {
        let pace = Double(ProcessInfo.processInfo.environment["OpenlistVoiceFixturePace"] ?? "") ?? 0
        let lines = pace > 0 ? (confirmed + tentative).components(separatedBy: "\n").filter { !$0.isEmpty } : []
        if pace > 0 {
            confirmed = ""
            tentative = ""
        }
        Task { [weak self] in
            let start = Date()
            var line = 0, word = 0
            var next = start.addingTimeInterval(pace)
            while let self, self.run == run, self.state == .listening {
                let t = Date().timeIntervalSince(start)
                let speaking = pace <= 0 || line < lines.count
                self.level = speaking ? max(0, min(1, 0.45 + 0.3 * sin(t * 9) + 0.2 * sin(t * 23 + 1))) : 0.05
                if pace > 0, line < lines.count, Date() >= next {
                    let words = lines[line].split(separator: " ")
                    word += 1
                    if word > words.count {
                        self.confirmed += lines[line] + "\n"
                        self.tentative = ""
                        line += 1
                        word = 0
                        next = Date().addingTimeInterval(pace * 3)
                    } else {
                        self.tentative = words.prefix(word).joined(separator: " ")
                        next = Date().addingTimeInterval(pace)
                    }
                }
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }
    #endif

    // MARK: Listening

    private func begin(_ source: Source, contextualStrings: [String], locale: Locale, run: Int) async {
        do {
            if case .microphone = source, !(await Self.microphoneAccess()) { return fail(.microphoneDenied, run: run) }
            guard let module = await VoiceModule.make(for: locale) else { return fail(.unsupportedLanguage, run: run) }
            try await install(module, run: run)
            guard self.run == run else { return }
            self.locale = module.locale

            let analyzer = SpeechAnalyzer(modules: [module.module],
                                          options: SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .lingering))
            let context = AnalysisContext()
            context.contextualStrings[.general] = contextualStrings
            try await analyzer.setContext(context)
            let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
            try await analyzer.start(inputSequence: stream)
            guard self.run == run else {
                await analyzer.cancelAndFinishNow()
                return
            }
            self.analyzer = analyzer
            self.input = input
            reader = Task { await read(module.updates, run: run) }

            switch source {
            #if DEBUG
            case .fixture, .fixtureFailure: return
            #endif
            case .microphone:
                guard let device = AVCaptureDevice.default(for: .audio) else { return fail(.noMicrophone, run: run) }
                let capture = try await CaptureInputSequenceProvider.providerWithSession(from: device, compatibleWith: [module.module])
                guard self.run == run else { return }
                self.capture = capture
                microphone = device
                let inputs = capture.analyzerInputs
                feeder = Task.detached { [weak self] in
                    var reason = "The microphone stopped."
                    do { for try await element in inputs { input.yield(element) } } catch { reason = error.localizedDescription }
                    await self?.giveUp(reason, run: run)
                }
                nonisolated(unsafe) let session = capture.captureSession
                await Task.detached { session.startRunning() }.value
                // Cancelled while the microphone was starting.
                guard self.run == run else {
                    Task.detached { session.stopRunning() }
                    return
                }
                guard session.isRunning else { return fail(.failed("The microphone didn’t start."), run: run) }
            case let .file(url):
                let converter = try await AnalyzerInputConverter.converter(compatibleWith: [module.module])
                nonisolated(unsafe) let converting = converter
                feeder = Task.detached { [weak self] in
                    await Self.play(url, converter: converting, into: input)
                    await self?.stop()
                }
            }
            guard self.run == run else { return }
            // The model can give up while the microphone is starting.
            guard case .preparing = state else { return tearDown() }
            startedAt = .now
            lastHeard = .now
            listeningSince = startedAt
            state = .listening
            watcher = Task { await watch(run: run) }
        } catch {
            fail(.failed(error.localizedDescription), run: run)
        }
    }

    /// The speech model's words as they come: settled words add up, and the
    /// ones still being made out replace the last guess.
    private func read(_ updates: AsyncThrowingStream<(text: String, isFinal: Bool), Error>, run: Int) async {
        do {
            for try await update in updates {
                guard self.run == run else { return }
                if update.isFinal {
                    confirmed += update.text
                    tentative = ""
                } else {
                    tentative = update.text
                }
                lastHeard = .now
            }
            giveUp("The speech model stopped.", run: run)
        } catch {
            giveUp(error.localizedDescription, run: run)
        }
    }

    /// The speech model or the microphone stopped while there was still
    /// something to hear. The words so far are kept, as `stop()` keeps them.
    func giveUp(_ reason: String, run: Int) {
        guard self.run == run, isListening else { return }
        guard state == .listening, !transcript.isEmpty else { return fail(.failed(reason), run: run) }
        endedEarly = true
        stop()
    }

    /// Meters the microphone and ends listening at a pause, after a silence
    /// with nothing said, or at the longest capture.
    private func watch(run: Int) async {
        var microphoneSeen = Date.now
        while self.run == run, state == .listening {
            try? await Task.sleep(for: .milliseconds(50))
            guard self.run == run, state == .listening else { return }
            if let channel = capture?.captureAudioDataOutput.connections.first?.audioChannels.first {
                // -55 dB and below is a quiet room; -10 dB is loud speech.
                let loudness = max(0, min(1, (Double(channel.averagePowerLevel) + 55) / 45))
                level = level * 0.6 + loudness * 0.4
            }
            let now = Date.now
            if let capture, let microphone {
                // Unplugged, it can go quiet without an error.
                if microphone.isConnected, capture.captureSession.isRunning {
                    microphoneSeen = now
                } else if now.timeIntervalSince(microphoneSeen) > 1 {
                    return giveUp("The microphone was disconnected.", run: run)
                }
            }
            if length == .meeting {
                if now.timeIntervalSince(startedAt) > Self.meetingLongest { stop() }
                continue
            }
            if length == .held {
                if now.timeIntervalSince(startedAt) > Self.longest { stop() }
                continue
            }
            let quiet = now.timeIntervalSince(lastHeard)
            if transcript.isEmpty {
                if now.timeIntervalSince(startedAt) > Self.silenceBeforeGivingUp { stop() }
            } else if quiet > (tentative.isEmpty ? Self.pauseAfterSettled : Self.pauseWhileSettling) {
                stop()
            }
            if now.timeIntervalSince(startedAt) > Self.longest { stop() }
        }
    }

    /// Confirms the last words, ends the input and waits for the model to say
    /// it has nothing more.
    private func finish(run: Int) async {
        let analyzer = analyzer
        await stopCapture()
        try? await analyzer?.finalize(through: nil)
        input?.finish()
        let done = Task { try? await analyzer?.finalizeAndFinishThroughEndOfInput() }
        let deadline = Task {
            try? await Task.sleep(for: .seconds(3))
            await analyzer?.cancelAndFinishNow()
        }
        await done.value
        await reader?.value
        deadline.cancel()
        guard self.run == run else { return }
        // Words never settled still count: they're the best guess there is.
        confirmed += tentative
        tentative = ""
        tearDown()
        state = .stopped
        onStop?(transcript)
    }

    private func fail(_ failure: VoiceCaptureFailure, run: Int) {
        guard self.run == run else { return }
        let analyzer = analyzer
        tearDown()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        state = .failed(failure)
    }

    private func stopCapture() async {
        feeder?.cancel()
        feeder = nil
        watcher?.cancel()
        watcher = nil
        level = 0
        guard let capture else { return }
        self.capture = nil
        nonisolated(unsafe) let session = capture.captureSession
        await Task.detached { session.stopRunning() }.value
    }

    private func tearDown() {
        feeder?.cancel()
        watcher?.cancel()
        reader?.cancel()
        input?.finish()
        if let capture {
            nonisolated(unsafe) let session = capture.captureSession
            Task.detached { session.stopRunning() }
        }
        feeder = nil
        watcher = nil
        reader = nil
        input = nil
        capture = nil
        microphone = nil
        analyzer = nil
        level = 0
    }

    // MARK: Set-up

    private static func microphoneAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .audio)
        default: false
        }
    }

    /// Fetches the language's speech model the first time it's used.
    private func install(_ module: VoiceModule, run: Int) async throws {
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [module.module]) else { return }
        let progress = request.progress
        let meter = Task {
            while !Task.isCancelled, self.run == run {
                state = .preparing(progress: progress.fractionCompleted)
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        defer { meter.cancel() }
        try await request.downloadAndInstall()
    }

    /// Plays a recording into the analyzer at the pace it was spoken, as the
    /// microphone would, then ends.
    nonisolated private static func play(_ url: URL, converter: AnalyzerInputConverter,
                                         into input: AsyncStream<AnalyzerInput>.Continuation) async {
        guard let file = try? AVAudioFile(forReading: url) else { return }
        let format = file.processingFormat
        let chunk = AVAudioFrameCount(max(1, format.sampleRate / 10))
        // A moment of quiet first, as a microphone has before anyone speaks,
        // so the first word isn't clipped.
        if let quiet = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk * 3) {
            quiet.frameLength = quiet.frameCapacity
            for element in (try? converter.convert(quiet, at: nil)) ?? [] { input.yield(element) }
        }
        while file.framePosition < file.length, !Task.isCancelled {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk),
                  (try? file.read(into: buffer, frameCount: chunk)) != nil,
                  let inputs = try? converter.convert(buffer, at: nil) else { return }
            for element in inputs { input.yield(element) }
            try? await Task.sleep(for: .milliseconds(100))
        }
        if let rest = try? converter.flush() { for element in rest { input.yield(element) } }
        // A moment of silence after the last word, as a speaker pauses.
        try? await Task.sleep(for: .milliseconds(600))
    }
}

/// The speech model voice capture listens with: the system's newest one
/// where the device runs it, else the dictation model every device has.
private enum VoiceModule {
    case speech(SpeechTranscriber)
    case dictation(DictationTranscriber)

    static func make(for locale: Locale) async -> VoiceModule? {
        if SpeechTranscriber.isAvailable, let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            return .speech(SpeechTranscriber(locale: supported, transcriptionOptions: [],
                                             reportingOptions: [.volatileResults, .fastResults], attributeOptions: []))
        }
        if let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            return .dictation(DictationTranscriber(locale: supported, contentHints: [.shortForm],
                                                   transcriptionOptions: [.punctuation],
                                                   reportingOptions: [.volatileResults], attributeOptions: []))
        }
        return nil
    }

    var module: any SpeechModule {
        switch self {
        case let .speech(transcriber): transcriber
        case let .dictation(transcriber): transcriber
        }
    }

    var locale: Locale? {
        switch self {
        case let .speech(transcriber): transcriber.selectedLocales.first
        case let .dictation(transcriber): transcriber.selectedLocales.first
        }
    }

    /// Each result's words, and whether the model has settled on them.
    var updates: AsyncThrowingStream<(text: String, isFinal: Bool), Error> {
        switch self {
        case let .speech(transcriber): Self.updates(transcriber.results) { (String($0.text.characters), $0.isFinal) }
        case let .dictation(transcriber): Self.updates(transcriber.results) { (String($0.text.characters), $0.isFinal) }
        }
    }

    private static func updates<Results: AsyncSequence & Sendable>(
        _ results: Results, _ read: @escaping @Sendable (Results.Element) -> (text: String, isFinal: Bool)
    ) -> AsyncThrowingStream<(text: String, isFinal: Bool), Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    for try await result in results { continuation.yield(read(result)) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
