//
//  PhoneTaskRow.swift
//  OpenlistiOS
//

import SwiftUI

/// Where a task's row is drawn, which decides the one value at its end: Today
/// leaves out what Today already says. Select draws a list's own.
enum PhoneRowContext: Equatable {
    /// Today: "3d late", "11:30", a repeat's glyph, a starred task's "1 of 3".
    case today
    /// A list's page, its Select and Find: dates with a repeat's glyph.
    case list
    /// Calendar's days, which say the day: a time, if any.
    case calendar
}

/// A task as a row (`OLTaskChipRow`): its checkbox ticks through
/// `PhoneActions`, so it dwells with its countdown; its date opens the date
/// sheet, as swiping right does; swiping left selects it; holding it lifts
/// it with its menu; and the rest opens Task detail. In its page's
/// selection a tap picks it instead. Open in an iPad's task column beside
/// it, the row sits in the shell's selection wash and reads as selected, as
/// a split view's row does. A flagged task's flag ends the title's first
/// line, whatever date the row shows.
struct PhoneTaskRow: View {
    let task: Block
    var context: PhoneRowContext = .list
    var depth = 0
    var subtitle: String?
    var separator: OLSeparator = .none
    /// Where the task sits on the day displayed by Today's agenda.
    var slot: Date?
    var agendaDay: Date?
    /// The parent may place a due-today subtask outside its original Today group.
    var showsDueToday = false
    /// A starred task's subtasks, done and all, for Today's "1 of 3".
    var subtasks: (done: Int, total: Int)?
    var emphasizesTitle = false
    /// Whether a done task says when it was done: in a fold, not where it
    /// was ticked among open ones.
    var showsCompletion = true
    /// Words to light in the title, and in a passage of the note when the
    /// title doesn't hold them all (Find).
    var highlight: [String] = []
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olOpenTaskID) private var openTaskID
    @Environment(\.olSelectionScope) private var selectionScope
    /// A page of the iPad's main column, which words a deadline as the Mac
    /// does (`Pad`'s "Due today").
    @Environment(\.olPadMetrics) private var isPadPage
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let actions = env.actions
        let navigator = env.navigator
        let closing = actions.isClosing(task.id)
        let isOpen = openTaskID == task.id
        let trailing = task.isCompleted && !closing && !showsCompletion ? nil
            : Self.trailing(for: task, closing: closing, context: context, slot: slot, agendaDay: agendaDay, subtasks: subtasks,
                            showsDueToday: showsDueToday, showsStar: false, spellsDeadline: isPadPage,
                            now: env.now, calendar: env.settings.calendar)
        // At the accessibility sizes, where nothing sits beside the title,
        // Today's row says its list under it unless a time says enough
        // (`PhoneLargeText`): "Travel", or "18:00".
        let listLine = subtitle == nil && Self.saysList(context: context, trailing: trailing,
                                                        large: dynamicTypeSize.isAccessibilitySize && !isPadPage)
            ? library.list(task.listID)?.displayTitle : nil
        // The list's glyph beside its name, as the Mac's rows wear it; not
        // beside Today's "Subtask of …", which names a task, nor its list
        // under the title at the largest sizes, words alone as drawn.
        let list = subtitle == nil ? nil : library.list(task.listID)
        let source = context == .today && subtitle != list?.displayTitle ? nil : list
        let subtitle = subtitle ?? listLine
        let state = Self.check(for: task, closing: closing, now: env.now, calendar: env.settings.calendar)
        let selection = env.selection
        let selecting = selection.isSelecting(in: selectionScope)
        let selectable = selecting && !task.isCompleted && !closing
        let picked = selectable && selection.contains(task.id)
        let pick = { if selectable { selection.toggle(task.id) } }
        OLTaskChipRow(title: task.displayTitle,
                      state: state,
                      // The one flag (a priority from an older version reads
                      // as it), beside whatever the row's value is.
                      starred: task.isFlagged && !task.isCompleted,
                      depth: depth,
                      highlight: highlight,
                      subtitle: subtitle,
                      // The Inbox in the tray glyph its tab wears.
                      subtitleIcon: source.map { $0.isSystemInbox ? "tray" : $0.icon },
                      subtitleAccent: source.map { OLAccentTone.readable($0.displayAccentHex) } ?? OL.muted,
                      note: Self.noteMatch(for: task, words: highlight),
                      emphasizesTitle: emphasizesTitle,
                      trailing: trailing,
                      separator: separator,
                      onToggle: selecting ? pick : {
                          // The finger lifting off a row it just lifted isn't a tap.
                          guard navigator.lift == nil else { return }
                          actions.tick(task)
                      },
                      onOpen: selecting ? pick : {
                          guard navigator.lift == nil else { return }
                          navigator.open(.taskDetail(task.id))
                      },
                      openHint: selecting ? (selectable ? "Selects the task" : "") : "Opens the task",
                      dueControl: selecting ? nil : Self.dueControl(for: task, trailing: trailing, closing: closing,
                                                                    style: .chip),
                      isOpen: isOpen,
                      dwell: closing ? actions.dwells[task.id] : nil,
                      selectionMark: selectable ? picked : nil)
            .background(isOpen ? OL.selectionWash : .clear)
            .phoneRowSelection(task.id, picked: picked)
            .phoneTaskLift(task)
            // The iPad's drag and menu inside the swipe, so a held row lifts
            // into a drag rather than the swipe's pan.
            .padTaskRow(task)
            .phoneTaskSwipe(task)
            .phoneDropGap(task.id)
    }

    /// Whether Today's row, at the accessibility sizes, names its list under
    /// its title: not when its value is a time, which places it as well.
    static func saysList(context: PhoneRowContext, trailing: OLTrailing?, large: Bool) -> Bool {
        guard context == .today, large else { return false }
        guard let trailing else { return true }
        let isTime = trailing.hasTime || (trailing.tone == .due && !trailing.isDue && trailing.text != nil)
        return !isTime
    }

    /// The date at a row's end as a button that opens the date sheet, where
    /// the row shows a date. Not while it dwells: ticked, it's on its way out.
    static func dueControl(for task: Block, trailing: OLTrailing?, closing: Bool,
                           style: PhoneDueButton.Style = .text) -> PhoneDueButton? {
        guard let trailing, trailing.isDue || trailing.tone == .deadline, !closing, !task.isCompleted else { return nil }
        return PhoneDueButton(task: task, trailing: trailing, style: style)
    }

    /// The passage of the note that holds the words the title doesn't, when
    /// Find matched the task by its note.
    static func noteMatch(for task: Block, words: [String]) -> String? {
        guard !words.isEmpty, !task.note.isEmpty else { return nil }
        let title = task.displayTitle
        let missing = words.filter { title.range(of: $0, options: OLMatchHighlight.options) == nil }
        guard !missing.isEmpty else { return nil }
        return OLMatchHighlight.snippet(of: task.note, words: missing)
    }

    /// Done while it dwells or once written, red when it's late, else plain.
    /// The ring's red means late and nothing else: a priority shows as its
    /// flag at the title's end, never in the ring as well.
    static func check(for task: Block, closing: Bool, now: Date, calendar: Calendar) -> OLCheck {
        if closing || task.isCompleted { return .done }
        if let due = task.dueDate, CompactText.dayOffset(from: now, to: due, calendar: calendar) < 0 { return .late }
        return .open
    }

    /// The one value at a row's end. `showsStar`: an undated starred task
    /// on a list's page gives its star here, for a row that doesn't mark it
    /// itself (`OLTaskChipRow`'s `starred:`), which then shows it as a mark.
    /// `spellsDeadline`: a deadline in the Mac's words, "⚑ Due today", as the
    /// iPad's main column draws it (`Pad`), not the phone's "⚑ Today".
    static func trailing(for task: Block, closing: Bool = false, context: PhoneRowContext, slot: Date? = nil,
                         agendaDay: Date? = nil, subtasks: (done: Int, total: Int)? = nil, showsDueToday: Bool = false,
                         showsStar: Bool = true, spellsDeadline: Bool = false, now: Date,
                         calendar: Calendar) -> OLTrailing? {
        let day = agendaDay ?? now
        // A deadline is the row's one red, however far off, and wins its
        // value: "⚑ Today", "⚑ Mon" (PLAN.md, "Deadline").
        if let deadline = task.deadline, !task.isCompleted, !closing {
            let label = TaskDeadline.label(deadline, now: now, calendar: calendar)
            if spellsDeadline { return .deadline(label, accessibilityLabel: label) }
            let text = label.hasPrefix("Due ") ? String(label.dropFirst(4)).capitalizedFirst : label
            return .deadline(text)
        }
        if context == .calendar {
            guard !task.isCompleted || closing else { return nil }
            if task.includesTime, let due = task.dueDate { return .text(CompactText.clock(due, calendar: calendar)) }
            return task.recurrence.map(RecurrenceWording.summary).map { .repeats($0) }
        }
        if task.isCompleted && !closing {
            guard let done = task.completedAt else { return nil }
            return calendar.isDate(done, inSameDayAs: day)
                ? .text(CompactText.clock(done, calendar: calendar))
                : .text(CompactText.day(done, now: now, calendar: calendar), tone: .done)
        }
        let repeats = task.recurrence.map(RecurrenceWording.summary)
        if context == .today, !calendar.isDate(day, inSameDayAs: now) {
            if let due = task.dueDate, calendar.isDate(due, inSameDayAs: day) {
                let text = task.includesTime ? "Due at \(CompactText.clock(due, calendar: calendar))"
                    : "Due \(CompactText.day(due, now: now, calendar: calendar))"
                let deadline = CompactText.Due(text: text, tone: .upcoming,
                                               dayOffset: CompactText.dayOffset(from: now, to: due, calendar: calendar))
                return .due(deadline, repeats: repeats, hasTime: task.includesTime)
            }
            if let slot, calendar.isDate(slot, inSameDayAs: day) {
                return .text("Scheduled at \(CompactText.clock(slot, calendar: calendar))")
            }
        }
        if let due = CompactText.due(task.dueDate, includesTime: task.includesTime, now: now, calendar: calendar) {
            // Today says "Today" itself; a timed slot says more than the day.
            if context == .today, due.tone == .today {
                if let slot, CompactText.dayOffset(from: now, to: slot, calendar: calendar) == 0 {
                    return .text(CompactText.clock(slot, calendar: calendar), tone: .due)
                }
                if !task.includesTime && !showsDueToday { return repeats.map { .repeats($0) } }
            }
            // A planned day gone by says the day, in the secondary grey
            // ("Yesterday", "Mon"): only a deadline is late in red.
            var shown = withTime(due, of: task, now: now, calendar: calendar)
            if due.tone == .late, let date = task.dueDate {
                shown.text = CompactText.day(date, now: now, calendar: calendar)
            }
            return .due(shown, repeats: repeats, hasTime: task.includesTime && due.tone != .late)
        }
        switch context {
        case .today:
            if let slot, CompactText.dayOffset(from: now, to: slot, calendar: calendar) == 0 {
                return .text(CompactText.clock(slot, calendar: calendar), tone: .due)
            }
            if let subtasks, subtasks.total > 0 { return .text("\(subtasks.done) of \(subtasks.total)") }
            return repeats.map { .repeats($0) }
        case .list, .calendar:
            if showsStar, task.isStarred { return .star }
            return repeats.map { .repeats($0) }
        }
    }
}

extension PhoneTaskRow {
    /// A timed task's due chip: its day and time in one, as the Mac's chip
    /// says it ("18:00" today, "Tomorrow, 18:00", "Fri 25, 18:00" within
    /// the week, "Fri 2 Oct, 18:00" after); late, how late, by day.
    static func withTime(_ due: CompactText.Due, of task: Block, now: Date, calendar: Calendar) -> CompactText.Due {
        guard task.includesTime, due.tone == .upcoming, let date = task.dueDate else { return due }
        var timed = due
        timed.text = CompactText.captureWhen(date, includesTime: true, now: now, calendar: calendar)
        return timed
    }
}

/// A repeat as VoiceOver reads its glyph: "Repeats every Wednesday".
enum RecurrenceWording {
    static func summary(_ rule: Recurrence) -> String {
        let text = rule.displayText
        return "Repeats " + text.prefix(1).lowercased() + text.dropFirst()
    }
}

/// A row's place in its page's selection: picked, the ink's faint well
/// round it, reaching 10 pt past its edges; and where it is on screen, for
/// the right edge's drag.
private struct PhoneRowSelection: ViewModifier {
    let id: UUID
    let picked: Bool
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olSelectionScope) private var selectionScope

    func body(content: Content) -> some View {
        content
            .background {
                if picked {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(OL.line)
                        .padding(.horizontal, -10)
                        .transition(.opacity)
                }
            }
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
                if let selectionScope { env.selection.report(id, in: selectionScope, frame: frame) }
            }
            .onDisappear { if let selectionScope { env.selection.report(id, in: selectionScope, frame: nil) } }
            .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

extension View {
    /// A task row's selection well and place, for `PhoneSelect`.
    func phoneRowSelection(_ id: UUID, picked: Bool) -> some View {
        modifier(PhoneRowSelection(id: id, picked: picked))
    }
}

/// A task's menu on the iPad's sidebar layout, where a held row drags and
/// the pointer's secondary click opens it (`PadTaskRow`); the phone's held
/// row lifts instead (`PhoneTaskLift`). The lift's menu as the system's
/// (`PhoneLongPress`, `PhoneTaskQuickActions`): Today, Tonight, Tomorrow
/// and More… in a row, the task's own day dimmed; then Move to list…,
/// Flag, Start focus, Copy link, and Move to Trash in red. A done or
/// dwelling task has only what still applies to it.
struct PhoneTaskMenu: View {
    let task: Block
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let actions = PhoneTaskQuickActions(task: task, env: env)
        let open = !task.isCompleted && !env.actions.isClosing(task.id)
        let haptics = env.haptics
        if open {
            ControlGroup {
                ForEach(actions.days) { day in
                    Button(day.kind == .more ? "More…" : day.label, systemImage: day.symbol) {
                        if day.kind != .more { haptics.play(.selection) }
                        actions.choose(day.kind)
                    }
                    .disabled(day.isOn)
                    .accessibilityIdentifier("menu.\(day.kind)")
                }
            }
        }
        Section {
            Button("Move to list…", systemImage: "folder") { actions.moveToList() }
            if open {
                Button(actions.flagTitle, systemImage: actions.flagSymbol) { actions.toggleFlag() }
                Button("Start focus", systemImage: "forward.end") { actions.startFocus() }
            }
            if actions.canCopyLink {
                Button("Copy link", systemImage: "link") { actions.copyLink() }
            }
        }
        Button("Move to Trash", systemImage: "trash", role: .destructive) {
            if actions.trash() { haptics.play(.warning) }
        }
    }
}

private extension String {
    /// "today" as "Today".
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
