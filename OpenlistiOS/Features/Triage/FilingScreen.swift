//
//  FilingScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// Filing (`PhoneInbox`): the Inbox's captures one at a time, from the
/// Inbox's "File N tasks" and Today's "N to file". Back and ✦ File all as
/// suggested over the title with its progress dashes (the one on show
/// wider, those done filled); then the capture on a big white card over
/// the two still to come: where it came from ("From Share sheet · 2 h
/// ago"), its title and note, and "✦ Suggested" with its list and day as
/// chips, which a tap changes; at its foot ‹ Snooze, "Tap to change" and
/// File ›. The card follows a swipe: right files it, left snoozes it until
/// tomorrow. The filed card leaves toward its list and the next comes up
/// from the stack. Once the last has gone, "All clear!" fades in.
///
/// The suggestion is the Mac Inbox's (`NextLibrary.inboxSuggestion`): the
/// list its words point to, else the one captures are most often filed
/// into, and the day it has or its words say. Each filing is one step with
/// Undo in the tray; File all files them one after another as one step.
///
/// No date reviews undated tasks in their own lists. File gives a task the
/// day picked. Pulling down on the card or tapping its trash button moves
/// it to Trash with Undo, without applying the draft day.
struct FilingScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Environment(\.dismiss) private var dismiss
    /// The documents' blocks, for the lists' order No date deals in.
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]
    /// The list and day changed on the card on show, over its suggestion.
    @State private var draft = TriageDraft()
    @State private var reminderDaysByCard: [UUID: [Date: TaskWhen]] = [:]
    @State private var picksDate = false
    @State private var picksList = false
    /// Which way the card leaves when a decision is saved.
    @State private var exit = FilingCardDrag.Decision.file
    @State private var drag: FilingCardDrag?
    @State private var pageAtTop = true
    @State private var deciding = false
    @State private var filingAll = false
    /// File all at work, which stops with the screen.
    @State private var filingAllTask: Task<Void, Never>?

    var body: some View {
        let navigator = env.navigator
        let mode = navigator.triageMode
        let session = env.triage(for: mode)
        let queue = switch mode {
        case .inbox: library.inboxQueue(triage: session, closing: env.actions.closing, now: env.now)
        case .undated: library.undatedQueue(blocks: blocks, triage: session, closing: env.actions.closing, now: env.now)
        }
        let reviewed = session.reviewed(queue: queue)
        let total = reviewed + queue.count
        let card = queue.first
        let offersBatch = mode == .inbox && Self.canFileAll(queue, draft: draft, library: library)
        OLScreen(identifier: PhoneRoute.triage(mode).screenIdentifier, escape: close) {
            VStack(alignment: .leading, spacing: 0) {
                OLPageBar {
                    // Back to where it was opened: the Inbox, or Today; on an
                    // iPad, where it's the Inbox's page, the page under it.
                    let pushed = navigator.topRoute == .triage(mode)
                    OLRoundButton("chevron.left",
                                  label: pushed ? env.backTitle(for: .triage(mode))
                                      : env.title(of: navigator.topRoute ?? navigator.tabRoot),
                                  identifier: "triage.close", action: close)
                        .keyboardShortcut(.cancelAction)
                } trailing: {
                    if offersBatch {
                        Button { fileAll(queue) } label: {
                            OLRoundGlyph(symbol: filingAll ? "tray.and.arrow.down" : "sparkle")
                                .contentTransition(.opacity)
                                .animation(style.fading(OLStyle.snappy), value: filingAll)
                        }
                        .buttonStyle(OLPressStyle())
                        .disabled(filingAll)
                        .accessibilityLabel(filingAll ? "Filing as suggested" : "File all as suggested")
                        .accessibilityIdentifier("triage.fileAll")
                        .transition(.opacity)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    OLTitle(mode == .inbox ? "Inbox" : "No date")
                    Spacer(minLength: 0)
                    if total > 0 {
                        FilingDashes(done: reviewed, total: total, showsCurrent: card != nil)
                    }
                }
                .padding(.horizontal, OLMetrics.contentInset)
                .padding(.top, 4)
            }
        } content: {
            ZStack(alignment: .top) {
                if let card {
                    stack(card, mode: mode)
                        .disabled(filingAll || deciding)
                        .id(card.id)
                        .transition(cardTransition)
                } else {
                    finished(mode, reviewed: reviewed)
                        .transition(.opacity)
                }
            }
            .padding(.top, 22)
        }
        .animation(style.fading(OLStyle.smooth), value: card?.id)
        .animation(style.fading(OLStyle.snappy), value: offersBatch)
        .onChange(of: card?.id, initial: true) { old, new in
            draft.changeCard(from: old, to: new, reminders: &reminderDaysByCard)
            drag = nil
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top <= 0.5
        } action: { _, atTop in pageAtTop = atTop }
        .modifier(TriageSheets(card: card, draft: $draft, picksDate: $picksDate, picksList: $picksList,
                               shownWhen: card.flatMap { filing($0, mode: mode).when }))
        .onAppear {
            env.triage.begin()
            env.undatedTriage.begin()
        }
        // File all stops with the screen; what it filed is still one step with Undo.
        .onDisappear { filingAllTask?.cancel() }
    }

    /// Keep a card moving in the direction of the decision.
    /// With Reduce Motion, cards fade.
    private var cardTransition: AnyTransition {
        guard !style.reduceMotion else { return .opacity }
        let removal: AnyTransition = switch exit {
        case .file: .offset(x: 420, y: -80).combined(with: .scale(scale: 0.8)).combined(with: .opacity)
        case .snooze: .offset(x: -420).combined(with: .opacity)
        case .trash: .offset(y: 180).combined(with: .scale(scale: 0.9)).combined(with: .opacity)
        }
        return .asymmetric(insertion: .scale(scale: 0.95, anchor: .top).combined(with: .offset(y: 14)).combined(with: .opacity),
                           removal: removal)
    }

    private func close() {
        if env.navigator.cover == .triage { env.navigator.dismissCover() } else { dismiss() }
    }

    // MARK: The card

    /// The card on the two still to come.
    private func stack(_ card: Block, mode: TriageMode) -> some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        let (list, when) = filing(card, mode: mode)
        let changesDay = when.map { PhoneActions.changesDay($0, of: card) } ?? false
        let canFile = (mode == .inbox && list != nil) || changesDay
        let trash = {
            decide(.trash) {
                // A sync or another window can change the queue during a pull.
                guard mode == .undated, !card.isDeleted, card.trashID == nil,
                      library.undatedQueue(blocks: blocks, triage: env.undatedTriage, closing: env.actions.closing,
                                           now: env.now).first?.id == card.id else { return false }
                return TriageDecider(env: env, mode: mode).trash(card)
            }
        }
        let offset = drag?.offset ?? .zero
        return FilingCard(task: card, mode: mode, draft: draft, now: env.now,
                          list: list, when: when, canFile: canFile, picksDate: $picksDate,
                          picksList: $picksList, snooze: { snooze(card, mode: mode) },
                          file: { file(card, mode: mode) }, trash: trash)
            // A button moving along with the finger must not also receive
            // a tap when a pull ends, even if the pull falls short.
            .disabled(drag != nil)
            .offset(offset)
            .rotationEffect(.degrees(style.reduceMotion ? 0 : Double(offset.width / 24)), anchor: .bottom)
            .background(alignment: .top) {
                if offset.height > 0 {
                    let armed = drag?.decision == .trash
                    Label(armed ? "Release to move to Trash" : "Pull down to move to Trash",
                          systemImage: armed ? "trash.fill" : "arrow.down")
                        .font(OLFont.buttonSmall)
                        .foregroundStyle(armed ? OL.danger : OL.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: offset.height)
                        .opacity(min(1, offset.height / 80))
                        .accessibilityHidden(true)
                } else if let drag, offset.width != 0 {
                    FilingSwipeCue(drag: drag, mode: mode, canFile: canFile)
                        .padding(.top, 62)
                }
            }
            .olHaptic(.selection, trigger: drag?.armed(canFile: canFile)) { _, choice in choice != nil }
            .gesture(FilingCardPan(canPullDown: mode == .undated && pageAtTop) { value, state in
                if state == .changed || state == .began {
                    drag = value
                    return
                }
                switch state == .ended ? value?.released(after: drag, canFile: canFile) : nil {
                case .file: file(card, mode: mode)
                case .snooze: snooze(card, mode: mode)
                case .trash where mode == .undated: trash()
                default: withAnimation(style.animation(OLStyle.snappy)) { drag = nil }
                }
            })
            .background(alignment: .bottom) {
                // The two still to come, peeking under it.
                ZStack(alignment: .bottom) {
                    shape.fill(OL.Tint.filingGhost(0).color)
                        .padding(.horizontal, 18)
                        .padding(.bottom, -16)
                        .padding(.top, 24)
                    shape.fill(OL.Tint.filingGhost(1).color)
                        .padding(.horizontal, 9)
                        .padding(.bottom, -8)
                        .padding(.top, 12)
                }
                .accessibilityHidden(true)
            }
            .padding(.horizontal, OLMetrics.contentInset - 4)
            .padding(.bottom, 24)
            .accessibilityActions {
                if canFile { Button("File") { file(card, mode: mode) } }
                if mode == .undated { Button("Move to Trash", role: .destructive, action: trash) }
            }
            .accessibilityAction(named: "Snooze until tomorrow") { snooze(card, mode: mode) }
    }

    // MARK: Deciding

    /// Where the card files: the list and day changed on it, else its
    /// suggestion's.
    private func filing(_ card: Block, mode: TriageMode) -> (list: TaskList?, when: TaskWhen?) {
        let calendar = env.settings.calendar
        switch mode {
        case .inbox:
            let suggestion = library.inboxSuggestion(for: card, now: env.now, calendar: calendar)
            let list = library.destinations.first { $0.id == (draft.listID ?? suggestion?.listID) }
            return (list, draft.when ?? suggestion?.when ?? (card.when.hasDay || card.when.isSomeday ? card.when : nil))
        case .undated:
            return (library.list(card.listID), draft.when ?? NextLibrary.saidWhen(for: card, now: env.now, calendar: calendar))
        }
    }

    /// A day, or Someday: somewhere for the card to be filed for.
    static func dates(_ when: TaskWhen?) -> Bool {
        when.map { $0.hasDay || $0.isSomeday } ?? false
    }

    private func file(_ card: Block, mode: TriageMode) {
        let (list, when) = filing(card, mode: mode)
        let reminderDays = draft.reminderDays
        let decider = TriageDecider(env: env, mode: mode)
        decide(.file) {
            switch mode {
            case .inbox: decider.file(card, as: TriageDraft(listID: list?.id, when: when, reminderDays: reminderDays))
            case .undated: when.map { decider.date(card, as: $0, reminderDays: reminderDays) } ?? false
            }
        }
    }

    private func snooze(_ card: Block, mode: TriageMode) {
        let tomorrow = Store.snoozeDays(from: env.now, calendar: env.settings.calendar)[0].day
        decide(.snooze) { TriageDecider(env: env, mode: mode).snooze(card, until: tomorrow) }
    }

    private func decide(_ direction: FilingCardDrag.Decision, action: @escaping @MainActor () -> Bool) {
        guard !deciding else { return }
        deciding = true
        exit = direction
        Task { @MainActor in
            defer { deciding = false }
            // Let the card take its removal transition before it leaves.
            try? await Task.sleep(for: .milliseconds(16))
            let saved = withAnimation(style.fading(OLStyle.smooth)) { action() }
            if !saved {
                withAnimation(style.animation(OLStyle.snappy)) { drag = nil }
            } else if direction == .file {
                env.haptics.play(.success)
            }
        }
    }

    /// Inbox suggestions always fall back to the most used destination.
    static func canFileAll(_ queue: [Block], draft: TriageDraft, library: NextLibrary) -> Bool {
        draft.isEmpty && !queue.isEmpty && !library.destinations.isEmpty
    }

    /// Files every capture with a suggestion as it suggests, one after
    /// another, as one step: "Filed 3 as suggested", with Undo (the tray's,
    /// shake or ⌘Z), which puts back only those. Leaving the screen stops it
    /// where it got to.
    private func fileAll(_ queue: [Block]) {
        guard !filingAll, Self.canFileAll(queue, draft: draft, library: library) else { return }
        let suggestions = library.inboxSuggestions(for: queue, now: env.now, calendar: env.settings.calendar)
        let plans = queue.compactMap { task in suggestions[task.id].map { (task.id, $0) } }
        filingAll = true
        exit = .file
        let env = env
        let style = style
        filingAllTask = Task { @MainActor in
            let changes = PhoneActions.partsUndoManager()
            let result = await Self.file(plans, env: env, changes: changes, animation: style.fading(OLStyle.smooth)) {
                env.haptics.play(.selection)
                try? await Task.sleep(for: .milliseconds(style.reduceMotion ? 120 : 380))
            }
            filingAll = false
            guard !result.filed.isEmpty || result.skipped > 0 else { return }
            let session = env.triage
            if env.actions.reportParts(result.message, icon: "sparkle", tone: .accent, changes: changes, undone: {
                session.undeal(result.filed)
            }) {
                env.haptics.play(result.skipped > 0 ? .warning : .success)
            }
        }
    }

    struct BatchResult {
        var filed: [UUID] = []
        var skipped = 0

        var message: String {
            if skipped == 0 { return "Filed \(filed.count) as suggested" }
            if filed.isEmpty { return skipped == 1 ? "Couldn’t file 1 task" : "Couldn’t file \(skipped) tasks" }
            return "Filed \(filed.count), skipped \(skipped)"
        }
    }

    /// One undo step for the batch. Only a card that moved gets a beat
    /// before the next one. Cancellation leaves unattempted cards out.
    static func file(_ plans: [(id: UUID, suggestion: InboxSuggestion)], env: PhoneEnvironment, changes: UndoManager,
                     animation: Animation? = nil, didFile: () async -> Void = {}) async -> BatchResult {
        let store = env.store
        let hadUndo = changes.canUndo
        var result = BatchResult()
        for (id, suggestion) in plans {
            if Task.isCancelled { break }
            let filed = withAnimation(animation) {
                guard let task = store.block(id: id), task.trashID == nil, !task.isCompleted,
                      store.list(id: task.listID)?.isSystemInbox == true else { return false }
                changes.beginUndoGrouping()
                defer { changes.endUndoGrouping() }
                guard let moved = try? store.moveSelection([id], to: suggestion.listID, undoManager: changes),
                      moved.contains(id) else { return false }
                if let when = suggestion.when, when.hasDay, let task = store.block(id: id) {
                    store.setWhen(when, for: [task], now: env.now, calendar: env.settings.calendar, undoManager: changes)
                }
                env.triage.finish(id)
                return true
            }
            if filed {
                result.filed.append(id)
                await didFile()
            } else {
                result.skipped += 1
            }
        }
        // Even an empty group can make Undo available after a failed move.
        if !hadUndo && result.filed.isEmpty && result.skipped > 0 { changes.removeAllActions() }
        return result
    }

    // MARK: Finished

    @ViewBuilder private func finished(_ mode: TriageMode, reviewed: Int) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(OL.ink)
                .frame(width: 64, height: 64)
                .background(OL.sunken, in: .circle)
                .accessibilityHidden(true)
            Text(mode == .inbox ? "All clear!" : "Review complete")
                .font(.title3.weight(.bold))
                .foregroundStyle(OL.ink)
            if mode == .undated {
                Text(reviewed == 0 ? "No undated tasks to review."
                     : "You went through \(reviewed == 1 ? "1 task" : "\(reviewed) tasks").")
                    .font(.subheadline)
                    .foregroundStyle(OL.muted)
                    .multilineTextAlignment(.center)
            }
            Button(mode == .inbox ? "Back to Inbox" : "Done", action: close)
                .buttonStyle(.olPill(.ink))
                .padding(.top, 8)
                .accessibilityIdentifier("triage.finished")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
        .padding(.horizontal, OLMetrics.gutter)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("triage.empty")
    }
}

extension OL.Tint {
    /// The cards still to come under Filing's card: white at .55 and .4.
    static func filingGhost(_ depth: Int) -> OLTint {
        depth == 0 ? OLTint(light: 0xFFFFFF, 0.4, dark: 0xFFFFFF, 0.04, increased: 0.6, 0.08)
            : OLTint(light: 0xFFFFFF, 0.55, dark: 0xFFFFFF, 0.06, increased: 0.75, 0.1)
    }
}

/// Revealed on the side the card has just uncovered. Until File is
/// available, explain the missing choice in the same space.
private struct FilingSwipeCue: View {
    let drag: FilingCardDrag
    let mode: TriageMode
    let canFile: Bool
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let filing = drag.offset.width > 0
        let leading = filing == (direction == .leftToRight)
        let blocked = filing && !canFile
        let armed = drag.armed(canFile: canFile) != nil
        let missing = mode == .undated ? "Pick a day" : "Pick a list"
        let symbol = mode == .undated ? "calendar" : "folder"
        VStack(spacing: 6) {
            OLSwipeCue(progress: blocked ? nil : drag.horizontalProgress, armed: armed) {
                Image(systemName: blocked ? symbol : filing ? "tray.and.arrow.down" : "moon.zzz")
            }
            Text(blocked ? missing : filing ? "File" : "Snooze")
                .font(.caption.weight(.semibold))
                .foregroundStyle(armed ? OL.ink : OL.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 84)
        .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
        .opacity(min(1, drag.horizontalProgress * 1.5))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The current position stays readable even when the queue is too long
/// for individual marks. The last action leaves the completed count.
struct FilingDashes: View {
    let done: Int
    let total: Int
    var showsCurrent = true
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let position = min(total, done + (showsCurrent ? 1 : 0))
        HStack(spacing: 10) {
            if total <= 8 && !typeSize.isAccessibilitySize {
                HStack(spacing: 4) {
                    ForEach(0..<total, id: \.self) { index in
                        Capsule()
                            .fill(index < position ? OL.ink : OL.ink.opacity(0.18))
                            .frame(width: showsCurrent && index == done ? 14 : 5, height: 5)
                    }
                }
            }
            Text("\(position) of \(total)")
                .font(OLFont.meta.weight(.semibold))
                .foregroundStyle(OL.muted)
                .rollingCount(position)
        }
        .animation(style.animation(OLStyle.snappy), value: position)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(position) of \(total)")
        .accessibilityIdentifier("triage.position")
    }
}

/// The capture on Filing's card: where and when it came, its title and
/// note, its suggestion as chips, and Snooze, "Tap to change" and File.
private struct FilingCard: View {
    let task: Block
    let mode: TriageMode
    let draft: TriageDraft
    let now: Date
    let list: TaskList?
    let when: TaskWhen?
    let canFile: Bool
    @Binding var picksDate: Bool
    @Binding var picksList: Bool
    let snooze: () -> Void
    let file: () -> Void
    let trash: () -> Void
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style

    var body: some View {
        let calendar = env.settings.calendar
        let changed = !draft.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(eyebrow(calendar: calendar))
                    .font(OLFont.meta)
                    .foregroundStyle(OL.muted)
                    .accessibilityIdentifier("triage.source")
                if mode == .undated {
                    let commands = undatedCardCommands
                    Spacer(minLength: 0)
                    OLIconButton("trash", label: "Move to Trash", kind: .bare, iconSize: 17, tint: OL.danger, action: trash)
                        .accessibilityIdentifier("triage.trash")
                        .accessibilityHint("Moves the task and any steps to Trash.")
                        .keyboardShortcut(PhoneCommands.usesMenuBar ? nil : commands?.shortcut)
                        .focusedSceneValue(\.undatedCard, commands)
                        .help("Move to Trash")
                }
            }
            // The task's page opens over the card, and Back comes back to it.
            Button { env.navigator.open(.taskDetail(task.id)) } label: {
                Text(task.displayTitle)
                    .font(.system(.title, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundStyle(OL.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(OLRowPressStyle())
            .padding(.top, mode == .undated ? 0 : 12)
            .accessibilityHint("Opens the task")
            .accessibilityIdentifier("triage.title")
            if !task.note.isEmpty {
                Text(task.note)
                    .font(.subheadline)
                    .lineSpacing(4)
                    .foregroundStyle(OL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            Spacer(minLength: 24)
            HStack(spacing: 6) {
                if mode == .inbox && list != nil && !changed {
                    Image(systemName: "sparkle")
                        .font(.system(size: 11, weight: .bold))
                        .transition(.opacity)
                }
                if changed || (mode == .inbox && list != nil) || FilingScreen.dates(when) {
                    Text(changed ? "Changed" : mode == .inbox && list != nil ? "Suggested" : "Its day")
                        .contentTransition(.opacity)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(OL.ink)
            .accessibilityHidden(true)
            OLFlowLayout(lineSpacing: 0) {
                if mode == .inbox, library.destinations.isEmpty {
                    Button { picksList = true } label: { OLWellChip("New list", symbol: "plus") }
                        .buttonStyle(OLPressStyle())
                        .accessibilityIdentifier("triage.newList")
                } else if mode == .inbox {
                    Button { picksList = true } label: { listChip(list) }
                        .buttonStyle(OLPressStyle())
                        .accessibilityLabel("List, \(list?.displayTitle ?? "none")")
                        .accessibilityHint("Changes where it’s filed")
                        .accessibilityIdentifier("triage.list")
                } else if let list {
                    listChip(list)
                        .accessibilityElement(children: .combine)
                }
                let day = dayWords(when)
                Button { picksDate = true } label: { dayChip(when, words: day) }
                    .buttonStyle(OLPressStyle())
                    .accessibilityLabel("Day, \(day.text)")
                    .accessibilityHint("Changes its day")
                    .accessibilityIdentifier("triage.day")
            }
            .padding(.top, 8)
            .animation(style.fading(OLStyle.snappy), value: draft)
            footer(canFile: canFile)
                .padding(.top, 18)
        }
        .padding(.top, mode == .undated ? 12 : 24)
        .padding(.horizontal, 22)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, minHeight: 400, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(OL.card)
                .shadow(color: OL.Pair.warmShadow.color.opacity(0.12), radius: 25, y: 24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("triage.card")
    }

    /// The date picker and any task opened over the card own the keyboard.
    private var undatedCardCommands: UndatedCardCommands? {
        let navigator = env.navigator
        guard navigator.visibleRoute == .triage(.undated), !picksDate, !navigator.layerIsUp,
              !navigator.windowIsCovered else { return nil }
        return UndatedCardCommands {
            guard !navigator.usesSidebar || !PadWindowState.isCovered(PadWindowState.keyWindow) else { return }
            trash()
        }
    }

    /// No date shows the same step count as task details, since the steps
    /// move to Trash with the task.
    private func eyebrow(calendar: Calendar) -> String {
        if mode == .undated {
            let name = list?.displayTitle ?? "No date"
            let steps = library.subtasks(of: task).count
            guard steps > 0 else { return name }
            return "\(name) · \(steps == 1 ? "1 step" : "\(steps) steps")"
        }
        let line = InboxCaptureText.sourceLine(for: task, now: now, calendar: calendar)
        return task.inlineSource == nil ? "Added \(line.prefix(1).lowercased() + line.dropFirst())" : "From \(line)"
    }

    private func listChip(_ list: TaskList?) -> some View {
        HStack(spacing: 8) {
            if let list, !list.isSystemInbox {
                OLListRowMark(list: list, size: 15)
            } else {
                Image(systemName: "tray").font(.system(size: 14, weight: .medium))
            }
            Text(list?.displayTitle ?? "Pick a list")
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .font(OLFont.chip)
        .foregroundStyle(list == nil ? OL.muted : OL.ink)
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .background(OL.sunken, in: .capsule)
        .frame(minHeight: 44)
        .contentShape(.rect)
        .id(list?.id)
        .transition(.opacity)
    }

    /// What the day chip says, and whether it's a day to file on (in ink):
    /// "Mon 7", "Tonight", "Someday"; "No date" once "none" has the card's
    /// day coming off; else "Pick a day". Its VoiceOver label says the same.
    private func dayWords(_ when: TaskWhen?) -> (text: String, shown: Bool) {
        let clears = when == .unscheduled && PhoneActions.changesDay(.unscheduled, of: task)
        guard FilingScreen.dates(when) || clears else { return ("Pick a day", false) }
        return ((when ?? .unscheduled).label(now: now, calendar: env.settings.calendar), true)
    }

    /// The day it files on, with the moon for an evening.
    private func dayChip(_ when: TaskWhen?, words: (text: String, shown: Bool)) -> some View {
        let label = words.text
        return HStack(spacing: 8) {
            Image(systemName: when?.isEvening == true ? "moon" : when?.isSomeday == true ? "archivebox" : "calendar")
                .font(.system(size: 14, weight: .medium))
            Text(label).lineLimit(1)
        }
        .font(OLFont.chip)
        .foregroundStyle(words.shown ? OL.ink : OL.muted)
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .background(OL.sunken, in: .capsule)
        .frame(minHeight: 44)
        .contentShape(.rect)
        .id(label)
        .transition(.opacity)
    }

    /// The gesture hint fits between Snooze and File when space allows.
    private func footer(canFile: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                snoozeMenu
                Spacer(minLength: 4)
                Text(mode == .undated ? "↓ Trash" : "Tap to change")
                    .foregroundStyle(OL.muted)
                    .fixedSize()
                    .accessibilityHidden(true)
                Spacer(minLength: 4)
                fileButton(canFile: canFile)
            }
            HStack(spacing: 8) {
                snoozeMenu
                Spacer(minLength: 4)
                fileButton(canFile: canFile)
            }
        }
        .font(OLFont.meta)
        .padding(.top, 2)
        .overlay(alignment: .top) { Rectangle().fill(OL.rowLine).frame(height: 1).padding(.top, -12) }
    }

    /// ‹ Snooze: until tomorrow, or held, another day.
    private var snoozeMenu: some View {
        Menu {
            Section("Snooze until") {
                ForEach(Store.snoozeDays(from: now, calendar: env.settings.calendar), id: \.title) { option in
                    Button("\(option.title) · \(CompactText.day(option.day, now: now, calendar: env.settings.calendar))") {
                        TriageDecider(env: env, mode: mode).snooze(task, until: option.day)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                Text("Snooze")
            }
            .fixedSize()
            .frame(minHeight: 44)
            .contentShape(.rect)
        } primaryAction: {
            snooze()
        }
        .foregroundStyle(OL.muted)
        .accessibilityLabel("Snooze until tomorrow")
        .accessibilityHint("Hold for other days")
        .accessibilityIdentifier("triage.snooze")
    }

    /// File ›, as suggested.
    private func fileButton(canFile: Bool) -> some View {
        Button(action: file) {
            HStack(spacing: 6) {
                Text("File").fontWeight(.semibold)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
            }
            .fixedSize()
            .foregroundStyle(canFile ? OL.ink : OL.muted)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .disabled(!canFile)
        .accessibilityLabel("File")
        .accessibilityIdentifier("triage.next")
    }
}
