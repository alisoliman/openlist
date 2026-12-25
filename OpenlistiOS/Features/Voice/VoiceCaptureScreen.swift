//
//  VoiceCaptureScreen.swift
//  OpenlistiOS
//

import SwiftUI
import UIKit

/// Voice (`PhoneVoice`): holding the + (or Capture's mic) listens. The page
/// says Listening over a waveform that follows the voice, the words as
/// they're heard (understood in ink, the rest grey), and a preview of what
/// will be made that grows as it's said: the task with its list and steps,
/// each removable, and a note on its own card. Stop ends listening; the ink
/// button adds it all ("Add task, 3 steps and note"). On device throughout.
struct VoiceCaptureScreen: View {
    let request: CaptureRequest
    /// Called once it's put away, added or cancelled; `added` when tasks were.
    var finished: (_ added: Bool) -> Void = { _ in }
    /// Typing the task instead, when Voice can't listen: New task for the
    /// same place. Nil goes back to where Voice came from (Capture's field).
    var typeInstead: (() -> Void)?
    /// The microphone turned down as Voice asked for it: Voice goes, and
    /// "Openlist can't hear you" shows in its place (`PhoneMicOffSheet`).
    var microphoneOff: () -> Void = {}
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Environment(\.scenePhase) private var scenePhase
    @State private var voice = VoiceCapture()
    /// What was read once listening stopped.
    @State private var heard: [SpokenTask]?
    /// What's been taken out, the lists picked, and whether Add has gone.
    @State private var preview = VoicePreview()
    /// The card whose list is being picked.
    @State private var picksListFor: String?
    @State private var levels: [Double] = Array(repeating: 0, count: Self.bars)
    @State private var started = false
    @State private var saveError: String?
    @State private var ignoresLabel = false

    private var inheritedLabel: TaskLabel? {
        ignoresLabel ? nil : request.labelID.flatMap(library.label)
    }

    static let bars = 34

    var body: some View {
        let cards = cards()
        VStack(spacing: 0) {
            HStack {
                OLRoundButton("xmark", label: "Cancel", identifier: "voice.cancel") { close(added: false) }
                Spacer()
                if let inheritedLabel {
                    Button { ignoresLabel = true } label: {
                        HStack(spacing: 6) {
                            Text("#\(inheritedLabel.name)").lineLimit(1)
                            Image(systemName: "xmark")
                        }
                    }
                    .buttonStyle(.olPill(.well, height: 44, font: OLFont.meta.weight(.semibold)))
                    .accessibilityLabel("Remove #\(inheritedLabel.name)")
                    .accessibilityIdentifier("voice.removeLabel")
                }
            }
            .padding(.horizontal, OLMetrics.gutter)
            ScrollView {
                VStack(spacing: 0) {
                    status
                        .padding(.top, 26)
                    waveform
                        .padding(.top, 14)
                    transcript
                        .padding(.top, 18)
                        .padding(.horizontal, 8)
                    VStack(spacing: 10) {
                        ForEach(cards) { card in
                            taskCard(card)
                                .transition(style.reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                            if let note = card.note {
                                noteCard(note)
                                    .transition(style.reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                            }
                        }
                    }
                    .padding(.top, 22)
                    .animation(style.fading(OLStyle.snappy), value: cards.map(\.shape))
                    // In the page's own greys: red is only for deadlines and
                    // Trash (DESIGN.md).
                    if let saveError {
                        Label(saveError, systemImage: "exclamationmark.circle")
                            .font(OLFont.meta)
                            .foregroundStyle(OL.mutedStrong)
                            .padding(.top, 12)
                    }
                    if case let .failed(failure) = voice.phase {
                        failed(failure)
                            .padding(.top, 16)
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, OLMetrics.gutter)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            controls(cards: cards)
                .padding(.horizontal, OLMetrics.gutter)
                .padding(.bottom, 6)
        }
        .frame(maxWidth: OLMetrics.paperWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { OLGround().ignoresSafeArea() }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { close(added: false) }
        .accessibilityIdentifier("screen.voice")
        .onAppear(perform: start)
        .onDisappear { voice.cancel() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { voice.sceneDepartedActive(isBackground: phase == .background) }
        }
        .task(id: voice.phase == .listening) { await sampleLevels() }
        .onChange(of: voice.phase) { _, phase in
            if case .failed(.microphoneDenied) = phase {
                voice.cancel()
                microphoneOff()
            }
        }
        .olHaptic(.selection, trigger: voice.phase == .listening) { _, listening in listening }
        .sheet(isPresented: Binding(get: { picksListFor != nil }, set: { if !$0 { picksListFor = nil } })) {
            ListPickerSheet(title: "Add to", excluding: []) { list in
                if let card = picksListFor { preview.pickedLists[card] = list.id }
            }
        }
    }

    // MARK: Listening

    private var status: some View {
        HStack(spacing: 6) {
            switch voice.phase {
            case .listening:
                Image(systemName: "mic.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .symbolEffect(.pulse, options: .repeating, isActive: !style.reduceMotion)
                    .accessibilityHidden(true)
                Text("Listening")
            case .preparing:
                Text("Getting ready…")
            case .understanding:
                ProgressView().controlSize(.mini)
                Text("Reading what you said…")
            default:
                Text(heard == nil ? "Say a task" : "Heard")
            }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(OL.ink)
        .frame(minHeight: 18)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("voice.status")
    }

    /// The voice's level, newest at the right edge: bars 4 pt wide, as tall
    /// and dark as the voice was loud. Under Reduce Motion, calm: the bars
    /// keep one height and only darken with the voice, a few times a second.
    private var waveform: some View {
        HStack(spacing: 4) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule(style: .continuous)
                    .fill(OL.ink)
                    .frame(width: 4, height: style.reduceMotion ? 18 : 8 + 44 * level)
                    .opacity(0.42 + 0.58 * level)
            }
        }
        .frame(height: 60)
        .animation(style.reduceMotion ? nil : .linear(duration: 0.08), value: levels)
        .accessibilityHidden(true)
    }

    /// Samples the listener's level while it listens: 14 times a second, or
    /// 4 under Reduce Motion.
    private func sampleLevels() async {
        while !Task.isCancelled, voice.phase == .listening {
            levels = Array(levels.dropFirst()) + [min(1, max(0, voice.listener.level))]
            try? await Task.sleep(for: .milliseconds(style.reduceMotion ? 250 : 70))
        }
        if voice.phase != .listening { levels = levels.map { $0 * 0.3 } }
    }

    /// What's been said, in quotes: understood words in ink, the rest grey,
    /// turning as they're confirmed.
    private var transcript: some View {
        let listener = voice.listener
        let confirmed = listener.confirmed.trimmingCharacters(in: .whitespaces)
        let tentative = listener.tentative
        return Group {
            if confirmed.isEmpty && tentative.isEmpty {
                Text(voice.phase == .listening ? "Say a task, its steps, and anything to note." : " ")
                    .foregroundStyle(OL.muted)
            } else {
                Text("“\(Text(verbatim: confirmed).foregroundStyle(OL.ink))\(Text(verbatim: tentative.isEmpty ? "" : " " + tentative.trimmingCharacters(in: .whitespaces)).foregroundStyle(OL.muted))”")
                    .foregroundStyle(OL.ink)
            }
        }
        .font(.system(.title3).leading(.loose))
        .tracking(-0.2)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .contentTransition(.interpolate)
        .animation(style.fading(OLStyle.snappy), value: confirmed)
        .accessibilityIdentifier("voice.transcript")
    }

    // MARK: The preview

    typealias Card = VoicePreview.Card

    /// The preview of what's been said, or of `heard` once read.
    private func cards(heard: [SpokenTask]? = nil) -> [Card] {
        preview.cards(transcript: voice.listener.transcript, heard: heard ?? self.heard, lists: lists)
    }

    private var lists: [(id: UUID, name: String)] {
        library.lists.filter { !$0.isEffectivelyArchived }.map { ($0.id, $0.displayTitle) }
    }

    /// Where a task goes when it names no list: the capture's list, else the Inbox.
    private var destination: TaskList? {
        library.list(request.listID).flatMap { $0.isEffectivelyArchived ? nil : $0 } ?? library.inbox
    }

    private func taskCard(_ card: Card) -> some View {
        let list = library.list(card.listID) ?? destination
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(card.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(OL.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(.opacity)
                removeButton("Remove “\(card.title)”") {
                    if let task = card.task { preview.removedTasks.insert(task.id) } else { voice.cancel(); close(added: false) }
                }
            }
            Button { picksListFor = card.id } label: {
                HStack(spacing: 6) {
                    if let list {
                        OLListRing(hex: list.isSystemInbox ? ListAccent.graphite.hex : list.accent.hex, progress: 0, size: 12)
                    }
                    Text(list?.displayTitle ?? "Inbox")
                }
                .font(.caption)
                .foregroundStyle(OL.ink)
                .padding(.horizontal, 10)
                .frame(minHeight: 26)
                .background(OL.sunken, in: Capsule(style: .continuous))
                .contentShape(.hoverEffect, Capsule(style: .continuous))
                .padding(.vertical, 9)
                .contentShape(.rect)
            }
            .buttonStyle(OLPressStyle())
            .padding(.vertical, -9)
            .padding(.top, 4)
            .accessibilityLabel("List, \(list?.displayTitle ?? "Inbox")")
            .accessibilityHint("Picks another list")
            .accessibilityIdentifier("voice.list")
            if !card.steps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(card.steps, id: \.self) { step in
                        HStack(spacing: 10) {
                            Circle().strokeBorder(OL.lineStrong, lineWidth: 1.5).frame(width: 14, height: 14)
                            Text(step)
                                .font(.subheadline)
                                .foregroundStyle(OL.mutedStrong)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            removeButton("Remove step “\(step)”", small: true) { preview.removedSteps.insert(step) }
                        }
                        .transition(style.reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
                        .accessibilityIdentifier("voice.step")
                    }
                }
                .padding(.top, 8)
                .padding(.leading, 2)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 14)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(OL.card)
                .shadow(color: OL.Pair.warmShadow.color.opacity(0.08), radius: 12, y: 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice.task")
    }

    private func noteCard(_ note: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.plaintext")
                .font(.system(size: 17))
                .foregroundStyle(OL.icon)
                .accessibilityHidden(true)
            Text("\(Text(note).foregroundStyle(OL.mutedStrong)) \(Text("· note on the task").foregroundStyle(OL.muted))")
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            removeButton("Remove the note") { preview.removedNote = true }
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 12)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(OL.card)
                .shadow(color: OL.Pair.warmShadow.color.opacity(0.08), radius: 12, y: 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice.note")
    }

    private func removeButton(_ label: String, small: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: small ? 11 : 14, weight: .medium))
                .foregroundStyle(OL.muted)
                .frame(width: small ? 28 : 32, height: small ? 28 : 32)
                .contentShape([.interaction, .hoverEffect], .circle)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(label)
    }

    // MARK: When it can't listen

    /// Whether the mic can listen again: unless it failed in a way trying
    /// again can't help.
    private var canListenAgain: Bool {
        if case let .failed(failure) = voice.phase { return Self.canRetry(failure) }
        return true
    }

    /// What went wrong, in plain words, never the system's: what to do
    /// next comes with it.
    static func failureWords(_ failure: VoiceCaptureFailure) -> String {
        switch failure {
        // Not shown here: "Openlist can't hear you" takes Voice's place.
        case .microphoneDenied: StateWords.micOffTitle
        case .noMicrophone: "There’s no microphone to listen with."
        case .unsupportedLanguage: "Openlist can’t listen in your language yet."
        case .nothingHeard: "Didn’t catch that. Try again, a little closer to the microphone."
        case .failed: "Openlist couldn’t listen just now."
        }
    }

    /// Whether listening again could help: not without a microphone, the
    /// language, or leave to use the microphone.
    static func canRetry(_ failure: VoiceCaptureFailure) -> Bool {
        switch failure {
        case .nothingHeard, .failed: true
        case .microphoneDenied, .noMicrophone, .unsupportedLanguage: false
        }
    }

    /// The words, then Try again (or Settings), and Type it instead.
    private func failed(_ failure: VoiceCaptureFailure) -> some View {
        VStack(spacing: 12) {
            Text(Self.failureWords(failure))
                .font(OLFont.meta)
                .foregroundStyle(OL.mutedStrong)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("voice.failure")
            HStack(spacing: 8) {
                if Self.canRetry(failure) {
                    chip("Try again", symbol: "arrow.clockwise", identifier: "voice.retry") { listen() }
                }
                chip("Type it instead", symbol: "keyboard", identifier: "voice.type") {
                    voice.cancel()
                    if let typeInstead { typeInstead() } else { close(added: false) }
                }
            }
        }
    }

    private func chip(_ title: String, symbol: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(OL.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(OL.sunken, in: Capsule(style: .continuous))
                .contentShape(.hoverEffect, Capsule(style: .continuous))
                .padding(.vertical, 4)
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(OLPressStyle())
        .accessibilityIdentifier(identifier)
    }

    // MARK: Controls

    private func controls(cards: [Card]) -> some View {
        let listening = voice.phase == .listening || voice.phase == .understanding
        let title = VoicePreview.addTitle(cards)
        return HStack(spacing: 12) {
            Button {
                if listening { voice.stop() } else { listen() }
            } label: {
                Image(systemName: listening ? "stop.fill" : "mic.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(OL.ink)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 56, height: 56)
                    .background(OL.sunken, in: .circle)
                    .contentShape([.interaction, .hoverEffect], .circle)
            }
            .buttonStyle(OLPressStyle())
            // Listening again can't help without a microphone, the leave to
            // use it, or the language.
            .disabled(!listening && !canListenAgain)
            .accessibilityLabel(listening ? "Stop listening" : "Listen again")
            .accessibilityIdentifier("voice.stop")
            Button { add() } label: {
                Text(title)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(OL.onAccent)
                    .contentTransition(.numericText())
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(OL.accent, in: Capsule(style: .continuous))
                    .shadow(color: OL.Pair.ink.color.opacity(0.18), radius: 12, y: 10)
                    .contentShape([.interaction, .hoverEffect], Capsule(style: .continuous))
            }
            .buttonStyle(OLPressStyle())
            // Once Add has gone, it's gone: the page is on its way out.
            .disabled(cards.isEmpty || preview.hasAdded)
            .animation(style.fading(OLStyle.snappy), value: title)
            .accessibilityIdentifier("voice.add")
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    // MARK: Doing

    private func start() {
        guard !started else { return }
        started = true
        listen()
    }

    private func listen() {
        heard = nil
        preview.restart()
        saveError = nil
        voice.onHeard = { tasks in
            heard = tasks
            if voice.completionMode == .saveAutomatically || preview.addsWhenRead { add(tasks) }
        }
        voice.start(vocabulary: SpokenCapture.Vocabulary(lists: library.lists, labels: library.labels),
                    afterCapture: env.settings.afterVoiceCapture, now: { env.now })
        env.haptics.play(.impact)
    }

    /// Adds what was heard (`read`, just now), as the preview shows it:
    /// stops listening first, and adds once it's read. Once only.
    private func add(_ read: [SpokenTask]? = nil) {
        guard !preview.hasAdded else { return }
        guard let heard = read ?? heard else {
            preview.addsWhenRead = true
            if voice.phase == .listening { voice.stop() } else if voice.phase == .understanding { voice.skipReading() }
            return
        }
        let cards = cards(heard: heard)
        guard cards.contains(where: { $0.task != nil }) else { return close(added: false) }
        guard preview.beginAdding() else { return }
        let saved = VoicePreview.save(cards, into: env.store, destinationID: destination?.id,
                                      undatedDay: request.defaultDay(now: env.now), someday: request.someday == true,
                                      labels: inheritedLabel.map { [$0.name.lowercased()] } ?? [],
                                      calendar: env.settings.calendar)
        guard saved.error == nil else {
            preview.addingFailed(saved: saved.heardIDs)
            env.actions.reportCapture(saved.made)
            saveError = "Couldn’t add “\(saved.unsavedTitle ?? "it")”. Try again."
            env.haptics.play(.error)
            return
        }
        let place = library.list(saved.tasks.first?.listID)?.displayTitle ?? "Inbox"
        let text = SpokenOutline.addedText(tasks: saved.tasks.count, steps: saved.steps, notes: saved.notes, place: place)
        env.actions.reportCapture(saved.made, text: text)
        close(added: true)
    }

    private func close(added: Bool) {
        voice.cancel()
        finished(added)
    }
}

extension SpokenOutline {
    /// Words said as a title: its first letter capitalised.
    static func sentenceCase(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".")))
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
    }
}
