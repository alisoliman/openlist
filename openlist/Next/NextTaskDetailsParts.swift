//
//  NextTaskDetailsParts.swift
//  openlist
//
//  The details card's parts (MacTask): its property chips and their +, the
//  steps, the files and History, and the planning items its ⋯ menu adds.
//

import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// A chip's popover: what it opens from its chip, or from the + for a
/// property not set yet.
enum NXDetailsPicker: Hashable {
    case labels, repeatRule, reminder, estimate
}

// MARK: - Chips

/// The task's properties as chips (MacTask): its date, a red deadline, its
/// labels and the link to where it came from, then what else is set (the
/// flag, a repeat, a reminder, an estimate, a snooze), and a + that offers
/// what isn't. Each opens what changes it, growing from the chip.
struct NXDetailsChips: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    @Environment(\.openURL) private var openURL
    let task: Block
    let place: NXDetailsPlace
    @Binding var picker: NXDetailsPicker?

    var body: some View {
        let now = Date.now
        let labels = library.labels.filter { task.labelIDs.contains($0.id) }
        let chips = Self.chips(for: task, labels: labels)
        NXFlow(spacing: 8, alignment: .center) {
            ForEach(chips, id: \.self) { chip in
                view(for: chip, labels: labels, now: now)
                    .transition(NXMotion.appearing(.scale(scale: 0.85).combined(with: .opacity), style))
            }
        }
        .animation(NXMotion.layout(style), value: chips)
    }

    /// What a chip shows, in the design's order.
    enum Chip: Hashable {
        case date, deadline, label(UUID), source, flag, repeatRule, reminder, estimate, deferred, add
    }

    /// The chips a task shows: its date while it has one or is open, then
    /// what's set, and the + while anything isn't.
    @MainActor
    static func chips(for task: Block, labels: [TaskLabel]) -> [Chip] {
        var chips: [Chip] = []
        if !task.isCompleted || task.when.hasDay || task.when.isSomeday { chips.append(.date) }
        if !task.isCompleted, task.deadline != nil { chips.append(.deadline) }
        chips += labels.map { .label($0.id) }
        if task.inlineSource != nil { chips.append(.source) }
        if task.isFlagged { chips.append(.flag) }
        if task.recurrence != nil { chips.append(.repeatRule) }
        if reminderText(for: task) != nil { chips.append(.reminder) }
        if task.schedulingEstimateMinutes > 0 { chips.append(.estimate) }
        if task.deferredUntil != nil { chips.append(.deferred) }
        if !addable(for: task, hasLabels: !labels.isEmpty).isEmpty { chips.append(.add) }
        return chips
    }

    /// What the + offers: what isn't set yet, in its menu's order.
    enum Addition: String, CaseIterable {
        case deadline = "Deadline", repeatRule = "Repeat", reminder = "Reminder", label = "Label", flag = "Flag",
             estimate = "Estimate"
    }

    @MainActor
    static func addable(for task: Block, hasLabels: Bool) -> [Addition] {
        let schedulable = Workbench.isSchedulable(task)
        return Addition.allCases.filter { addition in
            switch addition {
            case .deadline: schedulable && task.deadline == nil
            case .repeatRule: task.recurrence == nil
            case .reminder: reminderText(for: task) == nil
            case .label: !hasLabels
            case .flag: !task.isFlagged
            case .estimate: !task.isCompleted && task.schedulingEstimateMinutes == 0
            }
        }
    }

    /// A reminder's words: its own day and time, or "At the time" (the
    /// iPhone's) for a timed task that reminds you when it's planned.
    @MainActor
    static func reminderText(for task: Block) -> String? {
        if let at = task.reminderAt { return NXFormat.dueAndClock(at) }
        return ReminderPicker.dueTimeReminder(of: task) != nil ? "At the time" : nil
    }

    /// The date chip's words, as the rows' date chips say them.
    static func dateText(for task: Block, now: Date) -> String {
        let when = task.when
        if !when.hasDay, !when.isSomeday, task.isPlanned(on: now) { return "Today" }
        return when.label(now: now)
    }

    @ViewBuilder
    private func view(for chip: Chip, labels: [TaskLabel], now: Date) -> some View {
        let workbench = env.workbench
        switch chip {
        case .date:
            let text = Self.dateText(for: task, now: now)
            let anchor = NXDatePanelAnchor.details(task.id, "date", in: place)
            if Workbench.isSchedulable(task) {
                NXPropertyChip(icon: "calendar", text: text, open: workbench.datePanel?.anchor == anchor,
                               help: "Change date  D", label: "Date: \(text)") {
                    workbench.openDatePanel([task.id], anchor: anchor, hangsFromRow: false)
                }
                .modifier(NXDatePanelAnchorReport(anchor: anchor))
            } else {
                // A done task's date reads as it was, with nothing to press.
                NXPropertyChip(icon: "calendar", text: text, help: Workbench.doneTaskSchedule,
                               label: "Date: \(text)", action: nil)
            }
        case .deadline:
            if let deadline = task.deadline {
                let text = NXTaskHistory.deadlineChip(deadline, now: now)
                let anchor = NXDatePanelAnchor.details(task.id, "deadline", in: place)
                NXPropertyChip(icon: nil, text: text, tone: .deadline, open: workbench.datePanel?.anchor == anchor,
                               help: "Change the deadline", label: text) {
                    openDeadline(anchor)
                }
                .modifier(NXDatePanelAnchorReport(anchor: anchor))
            }
        case let .label(id):
            if let label = labels.first(where: { $0.id == id }) {
                NXPropertyChip(icon: "tag", text: label.name, help: "Labels  ⇧⌘L", label: "Label \(label.name)") {
                    picker = .labels
                }
                .popover(isPresented: binding(.labels, shown: id == labels.first?.id), arrowEdge: .bottom) {
                    LabelPicker(block: task).environment(env)
                }
            }
        case .source:
            if let source = task.inlineSource {
                let url = source.url
                NXPropertyChip(icon: url == nil ? Self.symbol(for: source) : "link", text: source.label,
                               help: url.map { "Open \($0.absoluteString)" } ?? "Where this task came from",
                               label: source.label) {
                    if let url { openURL(url) }
                }
                .disabled(url == nil)
            }
        case .flag:
            NXPropertyChip(icon: "flag.fill", text: "Flagged", help: "Unflag  F", label: "Flagged") {
                workbench.star([task.id])
            }
        case .repeatRule:
            if let recurrence = task.recurrence {
                NXPropertyChip(icon: "repeat", text: recurrence.displayText, help: "Repeat",
                               label: "Repeats \(recurrence.displayText)") {
                    picker = .repeatRule
                }
                .popover(isPresented: binding(.repeatRule), arrowEdge: .bottom) { schedule(.repeatRule) }
            }
        case .reminder:
            if let text = Self.reminderText(for: task) {
                NXPropertyChip(icon: "bell", text: text, help: "Reminder", label: "Reminder \(text)") {
                    picker = .reminder
                }
                .popover(isPresented: binding(.reminder), arrowEdge: .bottom) { schedule(.reminder) }
            }
        case .estimate:
            let text = DurationText.text(for: task.schedulingEstimateMinutes)
            NXPropertyChip(icon: "timer", text: text, help: "Estimate", label: "Estimate \(text)") {
                picker = .estimate
            }
            .popover(isPresented: binding(.estimate), arrowEdge: .bottom) { NXEstimatePicker(task: task).environment(env) }
        case .deferred:
            if let deferred = task.deferredUntil {
                let snoozed = task.selectedForDay == nil
                let text = "\(snoozed ? "Snoozed" : "Deferred") until \(NXFormat.dueLabel(deferred))"
                Menu {
                    Button(snoozed ? "Stop Snoozing" : "Clear Deferral") { workbench.clearDeferral(task.id) }
                } label: {
                    NXPropertyChip.Label(icon: "moon.zzz", text: text)
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(NXPressable(.dim))
                .fixedSize()
                .accessibilityLabel(text)
            }
        case .add:
            addMenu(Self.addable(for: task, hasLabels: !labels.isEmpty))
        }
    }

    /// The + and what it offers; each opens where it's set, from the +.
    private func addMenu(_ additions: [Addition]) -> some View {
        let workbench = env.workbench
        let anchor = NXDatePanelAnchor.details(task.id, "add", in: place)
        return Menu {
            ForEach(additions, id: \.self) { addition in
                Button(addition == .flag ? "Flag" : addition.rawValue + "…") {
                    // Once the menu has closed, so a popover can open.
                    DispatchQueue.main.async { add(addition, anchor: anchor) }
                }
            }
        } label: {
            Image(systemName: "plus").font(.system(size: NXGlyph.bar, weight: .medium))
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(NXIconButtonStyle(size: 32, radius: 16, foreground: NX.textSecondary,
                                       on: workbench.datePanel?.anchor == anchor))
        .fixedSize()
        .help("Repeat, reminder, label…")
        .accessibilityLabel("Add a property")
        .modifier(NXDatePanelAnchorReport(anchor: anchor))
        // What isn't set opens from here, each on its own anchor.
        .background {
            ZStack {
                if additions.contains(.label) {
                    Color.clear.popover(isPresented: binding(.labels), arrowEdge: .bottom) {
                        LabelPicker(block: task).environment(env)
                    }
                }
                if additions.contains(.repeatRule) {
                    Color.clear.popover(isPresented: binding(.repeatRule), arrowEdge: .bottom) { schedule(.repeatRule) }
                }
                if additions.contains(.reminder) {
                    Color.clear.popover(isPresented: binding(.reminder), arrowEdge: .bottom) { schedule(.reminder) }
                }
                if additions.contains(.estimate) {
                    Color.clear.popover(isPresented: binding(.estimate), arrowEdge: .bottom) {
                        NXEstimatePicker(task: task).environment(env)
                    }
                }
            }
        }
    }

    private func add(_ addition: Addition, anchor: String) {
        switch addition {
        case .deadline: openDeadline(anchor)
        case .repeatRule: picker = .repeatRule
        case .reminder: picker = .reminder
        case .label: picker = .labels
        case .flag: env.workbench.star([task.id])
        case .estimate: picker = .estimate
        }
    }

    /// The date panel on the Deadline tab, from `anchor`.
    private func openDeadline(_ anchor: String) {
        let workbench = env.workbench
        workbench.openDatePanel([task.id], anchor: anchor, hangsFromRow: false, deadline: true)
    }

    /// The popover for `section` on show, from the chip it belongs to.
    private func binding(_ section: NXDetailsPicker, shown: Bool = true) -> Binding<Bool> {
        Binding(get: { shown && picker == section },
                set: { if !$0, picker == section { picker = nil } })
    }

    private func schedule(_ section: TaskSchedulePicker.Section) -> some View {
        TaskSchedulePicker(block: task, section: section).environment(env)
    }

    /// A source without a link, by how it came.
    static func symbol(for source: TaskSource) -> String {
        switch source.kind {
        case .voice: "waveform"
        case .quickCapture: "bolt"
        case .shareSheet: "square.and.arrow.down"
        case .browser: "safari"
        case .meeting: "person.2"
        case .agent: "sparkles"
        default: "link"
        }
    }
}

/// A property chip (MacTask): 32pt, the symbol and its words, 500 13, on the
/// well, the deadline's red on its wash, the ink while its panel is open; a
/// hover dims it and a press scales it, as the design's chips do.
struct NXPropertyChip: View {
    enum Tone { case plain, deadline }
    let icon: String?
    let text: String
    var tone: Tone = .plain
    var open = false
    let help: String
    let label: String
    let action: (() -> Void)?

    init(icon: String?, text: String, tone: Tone = .plain, open: Bool = false, help: String,
         label: String, action: (() -> Void)?) {
        self.icon = icon
        self.text = text
        self.tone = tone
        self.open = open
        self.help = help
        self.label = label
        self.action = action
    }

    var body: some View {
        if let action {
            Button(action: action) {
                Label(icon: icon, text: text, tone: tone, open: open)
            }
            .buttonStyle(NXPressable(open ? .lift : .dim))
            .fixedSize()
            .help(help)
            .accessibilityLabel(label)
        } else {
            Label(icon: icon, text: text, tone: tone, quiet: true)
                .fixedSize()
                .help(help)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
        }
    }

    /// The chip's face, which a menu's label uses too.
    struct Label: View {
        @Environment(\.nextStyle) private var style
        let icon: String?
        let text: String
        var tone: Tone = .plain
        var open = false
        /// Read only: the words in the secondary ink.
        var quiet = false

        var body: some View {
            let ink: Color = tone == .deadline ? NX.deadline : open ? NX.onPrimary : quiet ? NX.textSecondary : NX.ink
            HStack(spacing: 7) {
                if let icon {
                    Image(systemName: icon).font(.system(size: NXGlyph.chip, weight: .medium))
                }
                Text(text)
                    .font(.system(size: NXType.body, weight: .medium))
                    .monospacedDigit()
                    .contentTransition(NXMotion.number(style))
                    .animation(NXMotion.state(style), value: text)
                    .lineLimit(1)
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(tone == .deadline ? NX.deadlineWash : open ? NX.ink : NX.well, in: Capsule())
            .nxDeadlineOpen(tone == .deadline && open)
            .contentShape(Capsule())
        }
    }
}

/// How long the task takes, as the calendar plans it: a few lengths to pick,
/// or one typed, the length the calendar suggests from how long tasks like
/// it took, and the time recorded on it so far.
struct NXEstimatePicker: View {
    @Environment(AppEnvironment.self) private var env
    let task: Block
    static let lengths = [15, 30, 45, 60, 90, 120]

    var body: some View {
        if task.modelContext != nil, !task.isDeleted { content }
    }

    private var content: some View {
        let workbench = env.workbench
        let own = task.schedulingEstimateMinutes
        let shown = own > 0 ? own : workbench.defaultEstimate
        let suggestion = env.store.suggestedDuration(for: task).flatMap { $0.minutes != shown ? $0 : nil }
        let recorded = Int(env.calendar.trackedMinutes(for: task).rounded())
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                NXPanelTitle("Estimate")
                Spacer(minLength: 8)
                NXDurationField(minutes: shown) { workbench.setEstimate(task.id, minutes: $0) }
            }
            NXFlow(spacing: 6) {
                ForEach(Self.lengths, id: \.self) { minutes in
                    NXPickerPill(isOn: own == minutes) { workbench.setEstimate(task.id, minutes: minutes) } label: {
                        Text(DurationText.text(for: minutes))
                    }
                }
            }
            if suggestion != nil || own > 0 {
                HStack(spacing: 6) {
                    if let suggestion {
                        Button("Use \(DurationText.text(for: suggestion.minutes))") {
                            workbench.setEstimate(task.id, minutes: suggestion.minutes)
                        }
                        .buttonStyle(NXPanelButtonStyle(kind: .quiet, size: .small))
                        .help(suggestion.description)
                    }
                    if own > 0 {
                        Button("Clear") { env.store.setTaskEstimate(0, for: task) }
                            .buttonStyle(NXPanelButtonStyle(kind: .quiet, size: .small))
                            .help("Plan it at the usual \(DurationText.text(for: workbench.defaultEstimate))")
                    }
                }
                .padding(.leading, -5)
            }
            if recorded > 0 {
                Text("\(DurationText.text(for: recorded)) recorded")
                    .font(.system(size: NXType.caption, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(NX.textTertiary)
            }
        }
        .padding(16)
        .frame(width: 280)
    }
}

/// A task's duration, typed as it's said: "45", "1h30", "1.5 hours". At rest
/// it's the duration's text; a click opens it for typing, all of it
/// selected. Return or leaving the field sets it, and Esc, or text that
/// isn't a duration, puts back what it was.
struct NXDurationField: View {
    @Environment(\.nextStyle) private var style
    let minutes: Int
    let onCommit: (Int) -> Void
    /// What's being typed; nil shows the duration.
    @State private var draft: String?
    @State private var hovering = false
    @FocusState private var focused: Bool
    @FocusState private var buttonFocused: Bool

    private var shown: String { DurationText.text(for: minutes) }

    var body: some View {
        Group {
            if draft != nil {
                TextField("Duration", text: Binding(get: { draft ?? "" }, set: { draft = $0 }))
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { if commit() { returnFocus() } else { NSSound.beep() } }
                    .onExitCommand {
                        draft = nil
                        returnFocus()
                    }
                    .onChange(of: focused) { _, now in if !now, !commit() { draft = nil } }
                    // Once it's on screen, or the focus can miss it.
                    .onAppear { DispatchQueue.main.async { focused = true } }
            } else {
                Button { draft = shown } label: {
                    Text(shown).frame(maxWidth: .infinity, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(NXPressStyle())
                .focused($buttonFocused)
                .help("Type a duration")
            }
        }
        .font(.system(size: NXType.callout, weight: .semibold))
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .foregroundStyle(NX.ink)
        .frame(width: 70)
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(NX.ink(draft != nil ? 0.06 : hovering ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(draft != nil ? style.focusRing : .clear, lineWidth: 2))
        .onHover { hovering = $0 }
        .accessibilityLabel("Duration")
        .accessibilityValue(shown)
    }

    private func commit() -> Bool {
        guard let draft else { return true }
        guard let typed = DurationText.minutes(from: draft) else { return false }
        if typed != minutes { onCommit(typed) }
        self.draft = nil
        return true
    }

    private func returnFocus() {
        DispatchQueue.main.async { buttonFocused = true }
    }
}

// MARK: - Steps

/// "Steps · 1 of 3", whose count rolls; the task's steps, every task under
/// it in document order, ticked from here and struck once done; steps
/// suggested for a title that reads like a small project; and "Add a step".
struct NXDetailsSteps: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let task: Block
    let place: NXDetailsPlace
    @Binding var revealedStep: UUID?
    @Query private var blocks: [Block]

    init(task: Block, place: NXDetailsPlace, revealedStep: Binding<UUID?>) {
        self.task = task
        self.place = place
        _revealedStep = revealedStep
        _blocks = OutlineEditor.blocksQuery(for: DocumentContext(listID: task.listID ?? UUID()))
    }

    var body: some View {
        let workbench = env.workbench
        let live = blocks.filter { $0.modelContext != nil && !$0.isDeleted }
        let rows = Self.steps(of: task.id, in: live).filter { !workbench.flying.contains($0.id) }
        let done = rows.filter { $0.block.isCompleted || workbench.closing[$0.id] != nil }.count
        // Not two levels down, as the document nests no deeper.
        let depth = Self.depth(of: task, in: live)
        VStack(alignment: .leading, spacing: 0) {
            if !rows.isEmpty {
                HStack(spacing: 0) {
                    Text("Steps · ")
                    Text("\(done)").contentTransition(NXMotion.number(style))
                    Text(" of ")
                    Text("\(rows.count)").contentTransition(NXMotion.number(style))
                }
                .font(.system(size: NXType.body, weight: .semibold))
                .foregroundStyle(NX.textSecondary)
                .monospacedDigit()
                .animation(NXMotion.state(style), value: done)
                .animation(NXMotion.state(style), value: rows.count)
                .padding(.bottom, 2)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .accessibilityLabel("Steps, \(done) of \(rows.count) done")
                .transition(.opacity)
            }
            ForEach(rows) { row in
                NXDetailsStepRow(row: row, place: place, parentID: task.id, revealedStep: $revealedStep)
                    .transition(NXMotion.appearing(NXMotion.row(style), style))
            }
            if depth < OutlinePolicy.maximumDepth, !task.isCompleted, env.handoffs.item(of: task) == nil {
                let offer = workbench.stepOffer
                let automatic = rows.isEmpty && offer.offersSteps(for: task)
                let showing = offer.shows(.task(task.id))
                if automatic || showing {
                    NXStepOfferCard(target: .task(task.id), title: task.displayTitle) {
                        workbench.addSuggestedStep($0, to: .task(task.id))
                    }
                    .padding(.vertical, 6)
                }
                HStack {
                    NXAddStepRow(taskID: task.id)
                    if rows.isEmpty, !automatic, !showing, offer.isAvailable {
                        Button { offer.requestSteps(for: task) } label: {
                            Label("Suggest", systemImage: "sparkle")
                                .font(.system(size: NXType.body, weight: .medium))
                                .foregroundStyle(NX.textSecondary)
                                .padding(.horizontal, 8)
                                .frame(height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(NXPressable(.well(8)))
                        .accessibilityLabel("Suggest steps")
                        .transition(.opacity)
                    }
                }
            }
        }
        .animation(NXMotion.state(style), value: workbench.stepOffer.shows(.task(task.id)))
        .animation(NXMotion.layout(style), value: rows.map(\.id))
    }

    /// Every task under `id`, at any depth, in document order.
    static func steps(of id: UUID, in live: [Block]) -> [BlockRow] {
        BlockTree.flatten(live, root: id, respectCollapse: false).filter(\.block.isTask)
    }

    /// How many lines the task is under.
    static func depth(of task: Block, in live: [Block]) -> Int {
        let byID = Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var depth = 0
        var seen: Set<UUID> = [task.id]
        var next = task.parentID
        while let id = next, seen.insert(id).inserted, let block = byID[id] {
            depth += 1
            next = block.parentID
        }
        return depth
    }
}

/// One step: the 18pt ring and its 15pt words, struck in the secondary ink
/// once done; deeper steps step in. A click on its words opens its details.
private struct NXDetailsStepRow: View {
    @Environment(AppEnvironment.self) private var env
    let row: BlockRow
    let place: NXDetailsPlace
    let parentID: UUID
    @Binding var revealedStep: UUID?
    @State private var hovering = false

    /// Its details, in the main window: from a task's own window, it comes forward.
    private func open(_ id: UUID) {
        NXDetailsPlace.showMain(from: place, env: env)
        env.workbench.inspectStep(id, from: parentID)
    }

    var body: some View {
        let workbench = env.workbench
        let task = row.block
        let closing = workbench.closing[task.id]
        let done = task.isCompleted || closing != nil
        HStack(spacing: 12) {
            // A step can be with an agent by itself.
            let handoff = env.handoffs.item(of: task)
            NXCheckbox(filled: done, closing: closing, title: task.displayTitle, size: 18, agent: handoff, draft: env.handoffs.draft(of: task)) {
                if env.handoffs.isAway(task.id) { open(task.id) } else { workbench.toggle(task.id) }
            }
            .help(done ? "Reopen" : "Complete")
            Button { open(task.id) } label: {
                NXStrikeText(text: task.text.trimmingCharacters(in: .whitespacesAndNewlines), struck: closing ?? task.isCompleted,
                             closing: closing != nil, dimmed: done, size: NXType.row,
                             dimmedColor: NX.textSecondary, strikeColor: NX.textSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NXPressStyle())
            .help("Open its details")
            // Its own minute clock, as the card has no page clock to pass down.
            TimelineView(.everyMinute) { context in
                NXRowDeadline(task: task, now: context.now, detailsAnchor: deadlineAnchor)
            }
        }
        .padding(.horizontal, NXDetailsMetrics.stepInset)
        .frame(minHeight: 38)
        .background(alignment: .leading) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(hovering ? NX.hoverWell : .clear)
                .padding(.vertical, 2)
                .animation(NXMotion.hover, value: hovering)
        }
        .onHover { hovering = $0 }
        // With no deadline chip to hang from, the date panel hangs from the
        // step itself, in the window it's in.
        .background {
            if task.deadline == nil || done { Color.clear.modifier(NXDatePanelAnchorReport(anchor: deadlineAnchor)) }
        }
        // From a task's own window, what opens in the main window brings it
        // forward; its dates open by the step, where it is.
        .contextMenu {
            NXTaskMenu(ids: [task.id], showMain: { [place, env] in NXDetailsPlace.showMain(from: place, env: env) },
                       dateAnchor: deadlineAnchor)
        }
        // One element, its title once: the ring, the words and the deadline
        // are its actions, the deadline in its value.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(task.displayTitle)
        .accessibilityValue(([closing != nil ? "Completing" : done ? "Completed" : "Open"]
                             + (task.deadline.flatMap { done ? nil : TaskDeadline.label($0, now: .now) }.map { [$0] } ?? []))
            .joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens its details")
        .accessibilityAction { open(task.id) }
        .accessibilityAction(named: done ? "Reopen" : "Complete") { workbench.toggle(task.id) }
        .accessibilityActions {
            if task.deadline != nil, !done {
                Button("Change deadline") {
                    workbench.openDatePanel([task.id], anchor: deadlineAnchor, hangsFromRow: false, deadline: true)
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                revealedStep = nil
                workbench.trashStep(row.id, under: parentID)
            } label: {
                Image(systemName: "trash")
            }
            .accessibilityLabel("Move to Trash")
        } onPresentationChanged: { shown in
            if shown { revealedStep = row.id }
            else if revealedStep == row.id { revealedStep = nil }
        }
        .padding(.horizontal, -NXDetailsMetrics.stepInset)
        .padding(.leading, CGFloat(row.depth) * 26)
    }

    private var deadlineAnchor: String { NXDatePanelAnchor.details(parentID, "step-\(row.block.id)", in: place) }
}

/// "Add a step": the + and the words in the tertiary ink, which open a line
/// to type the step on. Return adds it and leaves the line open for the
/// next; Esc, or leaving it empty, closes it.
private struct NXAddStepRow: View {
    @Environment(AppEnvironment.self) private var env
    let taskID: UUID
    @State private var writing = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus")
                .font(.system(size: NXGlyph.row, weight: .regular))
                .frame(width: 18, height: 18)
                .foregroundStyle(NX.textTertiary)
            if writing {
                TextField("Add a step", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: NXType.row))
                    .foregroundStyle(NX.ink)
                    .focused($focused)
                    .onSubmit(add)
                    .onExitCommand { close() }
                    .onChange(of: focused) { _, now in if !now { if text.isEmpty { close() } else { add(); close() } } }
                    .onAppear { DispatchQueue.main.async { focused = true } }
            } else {
                Text("Add a step")
                    .font(.system(size: NXType.row))
                    .foregroundStyle(NX.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minHeight: 38)
        .contentShape(Rectangle())
        .onTapGesture { if !writing { writing = true } }
        .accessibilityElement(children: writing ? .contain : .ignore)
        .accessibilityLabel("Add a step")
        .accessibilityAddTraits(writing ? [] : .isButton)
        .accessibilityAction { writing = true }
    }

    private func add() {
        let step = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !step.isEmpty else { return }
        env.workbench.addStep(step, to: taskID)
        text = ""
    }

    private func close() {
        text = ""
        writing = false
        focused = false
    }
}

extension Workbench {
    /// A step can move to another task while its swipe action is revealed.
    func trashStep(_ id: UUID, under parentID: UUID) {
        guard !flying.contains(id), let step = store.block(id: id), step.isTask, let listID = step.listID,
              BlockTree.ancestors(of: step, in: store.blocks(inList: listID)).contains(where: { $0.id == parentID })
        else { return }
        NotificationCenter.default.post(name: .commitPendingEditorDrafts, object: nil)
        trash([id])
    }

    /// "Add a step" in the details: a task under `id`, after its last step,
    /// as one Undo step logged in Changes.
    func addStep(_ text: String, to id: UUID) {
        guard let task = store.block(id: id), task.isTask, let listID = task.listID else { return }
        let label = "Added step \(NXFormat.quoted(text)) to \(describe([task]))"
        var added: UUID?
        store.undoableEditorEdit(in: listID, name: label, undoManager: undoManager,
                                 didRegister: { self.logEdit(label, ids: [id]) }) {
            added = store.insertChild(kind: .task, text: text, of: task, at: .last).id
        }
        store.save()
        if let added { flash(\.fresh, [added], for: 700) }
    }
}

// MARK: - Files

/// The files kept with the task, each a card with its thumbnail, name and
/// size, and "Attach a file". Files dropped on the details are kept too.
struct NXDetailsFiles: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let task: Block

    var body: some View {
        let workbench = env.workbench
        let attachments = env.store.attachments(for: task.id)
        let attaching = workbench.attaching[task.id] ?? 0
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(attachments.enumerated()), id: \.element.id) { index, attachment in
                AttachmentRow(attachment: attachment, attaches: index == attachments.count - 1 ? { attach() } : nil) {
                    workbench.removeAttachment(attachment)
                }
                .transition(NXMotion.appearing(NXMotion.row(style), style))
            }
            if attaching > 0 {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small).frame(width: 36, height: 36)
                    Text(attaching == 1 ? "Attaching…" : "Attaching \(attaching) files…")
                        .font(.system(size: NXType.subhead, weight: .medium))
                        .foregroundStyle(NX.textTertiary)
                }
                .padding(.horizontal, 12)
                .frame(height: 52)
                .accessibilityElement(children: .combine)
            }
            if attachments.isEmpty, env.handoffs.item(of: task) == nil {
                Button { attach() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "paperclip")
                            .font(.system(size: NXGlyph.row, weight: .regular))
                            .frame(width: 18, height: 18)
                        Text("Attach a file").font(.system(size: NXType.row))
                    }
                    .foregroundStyle(NX.textTertiary)
                    .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(NXPressStyle())
                .help("Attach a file, or drop one on the details")
            }
        }
        .animation(NXMotion.layout(style), value: attachments.map(\.id))
    }

    private func attach() { NXTaskFiles(workbench: env.workbench).choose(for: task) }
}

/// Keeps files with a task, chosen in the Open panel or dropped, as one
/// Workbench step (`Workbench.attachFiles`).
struct NXTaskFiles {
    let workbench: Workbench

    func choose(for block: Block) {
        let id = block.id
        Task {
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = true
            panel.canChooseDirectories = false
            guard await panel.nxRun() == .OK else { return }
            workbench.attachFiles(panel.urls, to: id)
        }
    }

    func drop(_ providers: [NSItemProvider], on blockID: UUID) -> Bool {
        // The provider calls back off the main actor, so carry the id rather
        // than the model object itself.
        let dropped = DroppedFiles(workbench: workbench, blockID: blockID, count: providers.count)
        for (index, provider) in providers.enumerated() {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                Task { @MainActor in dropped.receive(url, at: index) }
            }
        }
        return true
    }
}

/// A drop's files as their providers hand them over, attached together, in
/// the order dropped, once the last has arrived.
private final class DroppedFiles {
    let workbench: Workbench
    let blockID: UUID
    private var urls: [URL?]
    private var remaining: Int

    init(workbench: Workbench, blockID: UUID, count: Int) {
        self.workbench = workbench
        self.blockID = blockID
        urls = Array(repeating: nil, count: count)
        remaining = count
    }

    func receive(_ url: URL?, at index: Int) {
        urls[index] = url
        remaining -= 1
        guard remaining == 0 else { return }
        workbench.attachFiles(urls.compactMap(\.self), to: blockID)
    }
}

// MARK: - History

/// History starts collapsed and remembers the disclosure choice on this Mac.
struct NXDetailsHistory: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @AppStorage("details.historyOpen", store: ReviewSession.defaults) private var open = false
    let task: Block
    @State private var showsAll = false
    @State private var limit = 50

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(NXMotion.state(style)) { open.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "clock").font(.system(size: NXGlyph.chip, weight: .medium))
                    Text("History").font(.system(size: NXType.body, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: NXGlyph.disclosure, weight: .semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .foregroundStyle(NX.textSecondary)
                .frame(minHeight: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(NXPressStyle())
            .help(open ? "Hide History" : "Show History")
            .accessibilityLabel("History")
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .accessibilityAddTraits(.isHeader)
            if open {
                // Queried only while open.
                NXDetailsHistoryLines(task: task, showsAll: $showsAll, limit: $limit,
                                      excluded: Array(env.store.uncommittedActivityIDs))
                    .id(task.id)
                    .transition(.opacity.combined(with: .offset(y: style.slides ? -4 : 0)))
            }
        }
    }
}

private struct NXDetailsHistoryLines: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Environment(\.nextStyle) private var style
    let task: Block
    @Binding var showsAll: Bool
    @Binding var limit: Int
    @Query private var events: [ActivityEvent]

    init(task: Block, showsAll: Binding<Bool>, limit: Binding<Int>, excluded: [UUID]) {
        self.task = task
        _showsAll = showsAll
        _limit = limit
        // One past the page, which says there's more.
        _events = Query(Store.taskActivityDescriptor(for: task.id, excluding: excluded, limit: limit.wrappedValue + 1))
    }

    var body: some View {
        let library = library
        let change = env.mcp.agentChanges.change(for: task.id)
        // "2 min" moves on while the card stays open.
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let lines = NXTaskHistory.lines(source: task.source, createdAt: task.createdAt, events: Array(events.prefix(limit)),
                                            agentChange: change, handoffs: env.handoffs.history(of: task.id), listTitle: { library.list($0)?.displayTitle }, now: context.now)
            let shown = showsAll ? lines : Array(lines.prefix(NXTaskHistory.recent))
            VStack(alignment: .leading, spacing: 8) {
                ForEach(shown) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Circle().fill(NX.openRing).frame(width: 7, height: 7)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                        Text(line.text)
                            .foregroundStyle(NX.textStrong)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(NXTaskHistory.time(line.at, now: context.now))
                            .foregroundStyle(NX.textSecondary)
                            .monospacedDigit()
                            .contentTransition(NXMotion.number(style))
                    }
                    .font(.system(size: NXType.body))
                    // 13/1.4: the line box's leading between wrapped lines and, halved, around them.
                    .lineSpacing(NXType.body * 1.4 - NX.lineHeight(NXType.body))
                    .padding(.vertical, (NXType.body * 1.4 - NX.lineHeight(NXType.body)) / 2)
                    .help(line.detail ?? "")
                    .accessibilityElement(children: .combine)
                    .transition(.opacity)
                }
                if lines.count > shown.count || (showsAll && events.count > limit) {
                    Button(showsAll ? "Show older" : "Show all \(lines.count > NXTaskHistory.recent && events.count <= limit ? "\(lines.count)" : "")"
                        .trimmingCharacters(in: .whitespaces)) {
                        withAnimation(NXMotion.state(style)) {
                            if showsAll { limit += 50 } else { showsAll = true }
                        }
                    }
                    .buttonStyle(NXCrumbLinkStyle())
                    .padding(.leading, 19)
                }
                if showsAll, lines.count > NXTaskHistory.recent {
                    Button("Show less") { withAnimation(NXMotion.state(style)) { showsAll = false } }
                        .buttonStyle(NXCrumbLinkStyle())
                        .padding(.leading, 19)
                }
            }
        }
    }
}

/// A quiet link under History: 12 in the tertiary ink, the ink under the pointer.
private struct NXCrumbLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: NXType.callout, weight: .medium))
                .foregroundStyle(hovering ? NX.ink : NX.textTertiary)
                .animation(NXMotion.hover, value: hovering)
                .nxPress(configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

// MARK: - Planning

/// The planning the ⋯ menu adds in the details: where the calendar has the
/// task, how its sessions run, Defer, and the sessions recorded on it.
struct NXDetailsPlanningItems: View {
    @Environment(AppEnvironment.self) private var env
    let task: Block
    let place: NXDetailsPlace
    @Binding var deferring: Bool
    @Binding var showsHistory: Bool

    var body: some View {
        let workbench = env.workbench
        Menu("Planning", systemImage: "calendar.badge.clock") {
            if !workbench.isDoneOrClosing(task) {
                Button(workbench.isPlanned(task) ? "Remove from Today" : "Plan for Today") { workbench.plan([task.id]) }
                Button("Find a Slot") { workbench.fit(task.id) }
            }
            if let placement = CalendarWeek.shownSlot(of: task.id, occurrenceID: task.occurrenceID,
                                                      in: env.calendar.visibleBlocks, now: .now,
                                                      calendar: env.settings.calendar) {
                Button("Show in Calendar · \(NXFormat.dueLabel(placement.start)) \(NXFormat.clock(placement.start))") {
                    NXDetailsPlace.showMain(from: place, env: env)
                    workbench.showOnCalendar(slotOf: task.id, occurrenceID: task.occurrenceID)
                }
            }
            Toggle("Keep Sessions Together", isOn: Binding(get: { task.keepsSessionsTogether },
                                                           set: { env.store.setKeepTogether($0, for: task) }))
            Toggle("Track Away from This Mac", isOn: Binding(get: { task.tracksAwayFromMac },
                                                             set: { env.store.setTracksAway($0, for: task) }))
            if !task.isCompleted {
                Button("Defer Work…") { DispatchQueue.main.async { deferring = true } }
            }
            if task.deferredUntil != nil {
                Button(task.selectedForDay == nil ? "Stop Snoozing" : "Clear Deferral") { workbench.clearDeferral(task.id) }
            }
            Button("Calendar History…") { showsHistory = true }
        }
    }
}
