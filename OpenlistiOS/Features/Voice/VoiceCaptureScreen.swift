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
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var voice = VoiceCapture()
    /// What was read once listening stopped.
    @State private var heard: [SpokenTask]?
    /// What's been taken out of the preview.
    @State private var removedSteps: Set<String> = []
    @State private var removedNote = false
    @State private var removedTasks: Set<UUID> = []
    /// The list picked for the task, over the one said or the capture's.
    @State private var pickedList: UUID?
    @State private var picksList = false
    @State private var levels: [Double] = Array(repeating: 0, count: Self.bars)
    @State private var started = false
    /// Add was pressed while still listening or reading: add once read.
    @State private var addsWhenRead = false
    @State private var saveError: String?

    static let bars = 34

    var body: some View {
        let outline = SpokenOutline.read(voice.listener.transcript)
        let cards = cards(outline: outline)
        VStack(spacing: 0) {
            HStack {
                OLRoundButton("xmark", label: "Cancel", identifier: "voice.cancel") { close(added: false) }
                Spacer()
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
                            if let note = card.note, !removedNote {
                                noteCard(note)
                                    .transition(style.reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                            }
                        }
                    }
                    .padding(.top, 22)
                    .animation(style.fading(OLStyle.snappy), value: cards.map(\.shape))
                    if let saveError {
                        Label(saveError, systemImage: "exclamationmark.circle")
                            .font(OLFont.meta)
                            .foregroundStyle(OL.danger)
                            .padding(.top, 12)
                    }
                    if case let .failed(failure) = voice.phase {
                        Text(failure == .microphoneDenied ? "Openlist can’t use the microphone." : failure.message)
                            .font(OLFont.meta)
                            .foregroundStyle(failure == .nothingHeard ? OL.muted : OL.danger)
                            .padding(.top, 16)
                            .accessibilityIdentifier("voice.failure")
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
        .olHaptic(.selection, trigger: voice.phase == .listening) { _, listening in listening }
        .sheet(isPresented: $picksList) {
            ListPickerSheet(title: "Add to", excluding: []) { pickedList = $0.id }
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
    /// and dark as the voice was loud.
    private var waveform: some View {
        HStack(spacing: 4) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule(style: .continuous)
                    .fill(OL.ink)
                    .frame(width: 4, height: 8 + 44 * level)
                    .opacity(0.42 + 0.58 * level)
            }
        }
        .frame(height: 60)
        .animation(style.animation(.linear(duration: 0.08)), value: levels)
        .accessibilityHidden(true)
    }

    /// Samples the listener's level while it listens.
    private func sampleLevels() async {
        while !Task.isCancelled, voice.phase == .listening {
            levels = Array(levels.dropFirst()) + [min(1, max(0, voice.listener.level))]
            try? await Task.sleep(for: .milliseconds(70))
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

    /// A task the voice will make.
    struct Card: Identifiable {
        let id: String
        var title: String
        var listID: UUID?
        var steps: [String]
        var note: String?
        /// The heard task it is, once read.
        var task: SpokenTask?
        /// What changes its layout, for the preview's animation.
        var shape: String { "\(id)|\(steps.count)|\(note != nil)" }
    }

    /// The preview: while listening, the outline read from the words so far
    /// (or the words as one task); once read, each task heard, the outline's
    /// steps and note on it when there's one.
    private func cards(outline: SpokenOutline?, heard: [SpokenTask]? = nil) -> [Card] {
        if let heard = heard ?? self.heard {
            let kept = heard.filter { !removedTasks.contains($0.id) }
            if kept.count == 1, let task = kept.first, let outline {
                let title = CaptureParse(outline.title, lists: lists).title
                return [Card(id: "outline", title: title.isEmpty ? task.snapshot.title : title,
                             listID: pickedList ?? task.listID ?? CaptureParse(outline.title, lists: lists).listID,
                             steps: outline.steps.filter { !removedSteps.contains($0) }, note: outline.note, task: task)]
            }
            return kept.map { task in
                Card(id: task.id.uuidString, title: task.snapshot.title,
                     listID: kept.count == 1 ? pickedList ?? task.listID : task.listID, steps: [], task: task)
            }
        }
        let words = voice.listener.transcript
        if let outline {
            let parse = CaptureParse(outline.title, lists: lists)
            return [Card(id: "outline", title: parse.title, listID: pickedList ?? parse.listID,
                         steps: outline.steps.filter { !removedSteps.contains($0) }, note: outline.note)]
        }
        guard !words.isEmpty else { return [] }
        let parse = CaptureParse(words, lists: lists)
        return [Card(id: "outline", title: SpokenOutline.sentenceCase(parse.title), listID: pickedList ?? parse.listID,
                     steps: [])]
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
                    if let task = card.task { removedTasks.insert(task.id) } else { voice.cancel(); close(added: false) }
                }
            }
            Button { picksList = true } label: {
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
                            removeButton("Remove step “\(step)”", small: true) { removedSteps.insert(step) }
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
            removeButton("Remove the note") { removedNote = true }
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
                .contentShape(.circle)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(label)
    }

    // MARK: Controls

    private func controls(cards: [Card]) -> some View {
        let listening = voice.phase == .listening || voice.phase == .understanding
        let steps = cards.reduce(0) { $0 + $1.steps.count }
        let notes = cards.contains { $0.note != nil } && !removedNote ? 1 : 0
        let title = SpokenOutline.addTitle(tasks: cards.count, steps: steps, notes: notes)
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
                    .contentShape(.circle)
            }
            .buttonStyle(OLPressStyle())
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
                    .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(OLPressStyle())
            .disabled(cards.isEmpty)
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
        removedTasks = []
        removedSteps = []
        removedNote = false
        saveError = nil
        voice.onHeard = { tasks in
            heard = tasks
            if voice.completionMode == .saveAutomatically || addsWhenRead { add(tasks) }
        }
        voice.start(vocabulary: SpokenCapture.Vocabulary(lists: library.lists, labels: library.labels),
                    afterCapture: env.settings.afterVoiceCapture, now: { env.now })
        env.haptics.play(.impact)
    }

    /// Adds what was heard (`read`, just now): stops listening first, and
    /// adds once it's read.
    private func add(_ read: [SpokenTask]? = nil) {
        guard let heard = read ?? heard else {
            addsWhenRead = true
            if voice.phase == .listening { voice.stop() } else if voice.phase == .understanding { voice.skipReading() }
            return
        }
        let outline = SpokenOutline.read(voice.listener.transcript)
        let cards = cards(outline: outline, heard: heard)
        let tasks = cards.compactMap { card -> SpokenTask? in
            guard var task = card.task else { return nil }
            task.listID = card.listID
            if card.id == "outline" { task.snapshot.title = card.title }
            return task
        }
        guard !tasks.isEmpty else { return close(added: false) }
        let day = request.defaultDay(now: env.now)
        let result = env.store.saveSpokenTasks(tasks, destinationID: destination?.id, undatedDay: day)
        guard result.error == nil else {
            saveError = "Couldn’t add “\(result.unsaved.first?.snapshot.title ?? "it")”. Try again."
            env.haptics.play(.error)
            return
        }
        var made = result.saved
        if let card = cards.first, card.id == "outline", let task = result.saved.first {
            for step in card.steps {
                made.append(env.store.insertChild(text: step, of: task, at: .last))
            }
            if let note = card.note, !removedNote {
                task.note = note
                task.touch()
            }
            env.store.save()
        }
        let steps = made.count - result.saved.count
        let place = library.list(result.saved.first?.listID)?.displayTitle ?? "Inbox"
        let text = result.saved.count == 1
            ? (steps > 0 ? "Added a task and \(steps) \(steps == 1 ? "step" : "steps") to \(place)" : "Added to \(place)")
            : "Added \(result.saved.count) tasks"
        env.actions.reportCapture(made, text: text)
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
