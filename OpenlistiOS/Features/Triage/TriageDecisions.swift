//
//  TriageDecisions.swift
//  OpenlistiOS
//

import SwiftUI

/// What each decision on a triage card does, wherever the card is dealt:
/// Triage's page, or the Inbox's own pane beside its rows on a wide window
/// (`InboxTriagePane`). Each is one step with Undo in the tray, and each is
/// kept on its pass (`TriageSession`), so the counts and the finished
/// tally agree whichever dealt it.
@MainActor
struct TriageDecider {
    let env: PhoneEnvironment
    let mode: TriageMode

    private var session: TriageSession { env.triage(for: mode) }

    /// To Trash, where it can come back from.
    func trash(_ task: Block) {
        if env.actions.trash([task]) { session.finish(task.id, as: .trashed) }
    }

    /// Already done. A repeat rolls to its next date and stays open: it's
    /// set aside once it has, as the Mac's triage does, so the next card
    /// comes, and Undo brings it back.
    func done(_ task: Block) {
        let due = task.recurrence != nil ? task.dueDate : nil
        let repeats = task.recurrence != nil
        env.actions.complete([task])
        if let due { session.rollOn(task.id, from: due) }
        else if repeats { session.keep(task.id, as: .done) }
        else { session.finish(task.id, as: .done) }
    }

    /// Left where it is, for another pass.
    func skip(_ task: Block) {
        session.keep(task.id)
    }

    /// Hidden until `day`, when it comes back to triage by itself; the
    /// tray's Undo brings it back now.
    func snooze(_ task: Block, until day: Date) {
        env.actions.snooze([task], until: day)
        env.haptics.play(.selection)
        session.finish(task.id, as: .snoozed)
    }

    /// Files an Inbox card as `draft` picks it: moved to its list, dated, or
    /// both, as one step. Moved, it leaves the Inbox; only dated, it waits
    /// there aside.
    func file(_ task: Block, as draft: TriageDraft) {
        let list = draft.listID.flatMap { env.store.list(id: $0) }
        let moves = list.map { $0.id != task.listID } ?? false
        // The Inbox picked for an Inbox task, with no day: nothing to file.
        guard moves || draft.due != nil else { return env.triage.keep(task.id) }
        guard env.actions.file(task, to: list, due: draft.due, includesTime: draft.timed, evening: draft.evening) else { return }
        if moves {
            env.triage.finish(task.id, as: .filed)
        } else if let due = env.store.block(id: task.id)?.dueDate ?? draft.due {
            env.triage.schedule(task.id, due: due)
        }
    }

    /// Gives a No date card its day as one step: it leaves the pass, and the
    /// tray's Undo brings it back.
    func date(_ task: Block, on day: Date, includesTime: Bool? = nil, evening: Bool = false) {
        guard env.actions.file(task, to: nil, due: day, includesTime: includesTime, evening: evening) else { return }
        env.haptics.play(.selection)
        env.undatedTriage.finish(task.id, as: .dated)
    }
}

/// The decisions on a card. Each is a disc named under it, as Working's
/// controls are, so none is a glyph to guess at. Trash is set apart by
/// where it is rather than by red (the design DNA's destructive action):
/// across a phone's row from the others, at the leading edge, or on a wide
/// window 24 pt off the cluster of the rest, which stands centred under the
/// card. Snooze, Already done and the way forward sit together. The way
/// forward is Skip, a plain disc, until a list or a day is picked: then
/// it's Next, the row's one filled disc. It keeps its place and width as it
/// turns, so Snooze and Done never shift under the thumb. One row at every
/// text size, so the cards above keep the screen.
struct TriageDecisions: View {
    let task: Block
    let mode: TriageMode
    let draft: TriageDraft
    @Binding var picksSnooze: Bool
    /// One cluster centred under the card (a wide window), rather than a
    /// row across the screen.
    var clustered = false
    /// Told before each decision is made, with the card it's made on.
    var deciding: (Block) -> Void = { _ in }
    @Environment(PhoneEnvironment.self) private var env

    /// Between the discs of the cluster.
    static let spacing: CGFloat = 12
    /// Trash's distance from the rest, in the cluster.
    static let trashGap: CGFloat = 24

    var body: some View {
        if clustered {
            HStack(alignment: .top, spacing: Self.trashGap) {
                trash
                HStack(alignment: .top, spacing: Self.spacing) { rest }
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(alignment: .top, spacing: Self.spacing) {
                trash
                Spacer(minLength: 8)
                rest
            }
        }
    }

    private var decider: TriageDecider { TriageDecider(env: env, mode: mode) }

    private var trash: some View {
        Self.captioned("Trash") {
            // Named as everywhere else it goes: it can come back from Trash.
            OLIconButton("trash", label: "Move to Trash", kind: .plain, size: .large) { decide(decider.trash) }
                .accessibilityIdentifier("triage.delete")
        }
    }

    @ViewBuilder private var rest: some View {
        Self.captioned("Snooze") { snoozeMenu }
        Self.captioned("Done") {
            // A disc like its neighbours, its tick in the status green: the
            // way forward beside it stays the row's one coloured fill.
            OLIconButton("checkmark", label: "Already done", kind: .plain, size: .large, tint: OL.success) {
                decide(decider.done)
            }
            .accessibilityIdentifier("triage.done")
        }
        forwardDisc
    }

    private func decide(_ step: (Block) -> Void) {
        deciding(task)
        step(task)
    }

    /// A decision's disc with its name under it, as Working names Stop, Pause
    /// and Done. The name is the disc's label, or the start of it, so
    /// VoiceOver hears it once, from the button, and Voice Control finds it
    /// by the word on screen. Past the first accessibility size the name
    /// holds, as the disc does; a long press shows both large.
    /// `reserving`: names it may take instead, which it keeps the room of,
    /// so it stands as wide whichever it shows.
    static func captioned(_ name: String, reserving names: [String] = [],
                          @ViewBuilder disc: () -> some View) -> some View {
        VStack(spacing: 4) {
            disc()
            ZStack {
                ForEach(names, id: \.self) { Text($0).hidden() }
                Text(name)
            }
            .font(OLFont.meta.weight(.medium))
            .foregroundStyle(OL.muted)
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityHidden(true)
        }
        .fixedSize()
    }

    /// Snooze: hides the card until a day, when it comes back by itself.
    private var snoozeMenu: some View {
        let calendar = env.settings.calendar
        return Menu {
            Section("Snooze until") {
                ForEach(Store.snoozeDays(from: env.now, calendar: calendar), id: \.title) { option in
                    Button("\(option.title) · \(CompactText.day(option.day, now: env.now, calendar: calendar))") {
                        decide { decider.snooze($0, until: option.day) }
                    }
                }
                Button("Pick a date…", systemImage: "calendar") { picksSnooze = true }
            }
        } label: {
            Image(systemName: "moon.zzz")
                .font(.system(size: OLIconButton.Size.large.icon, weight: .semibold))
                .foregroundStyle(OL.ink)
                .frame(width: OLIconButton.Size.large.rawValue, height: OLIconButton.Size.large.rawValue)
                .background(Circle().fill(OL.sunken))
                .contentShape(.circle)
                .contentShape(.hoverEffect, .circle)
        }
        // A disc like the icon buttons beside it, and lifts as they do.
        .buttonStyle(OLPressStyle(hover: .lift))
        .accessibilityLabel("Snooze")
        .accessibilityHint("Hides it until a day you pick, when it comes back by itself")
        .accessibilityShowsLargeContentViewer { Label("Snooze", systemImage: "moon.zzz") }
        .accessibilityIdentifier("triage.snooze")
    }

    /// The way forward as a disc named under it, as the decisions beside it
    /// are: Skip's arrow in the accent's words, Next filled. Skip leaves the
    /// card where it is for another pass; Next files what's picked. No
    /// date's days date the card as they're tapped, so it never needs Next.
    @ViewBuilder private var forwardDisc: some View {
        if mode == .inbox && !draft.isEmpty {
            Self.captioned("Next", reserving: ["Skip"]) {
                OLIconButton("arrow.right", label: "Next", kind: .accent, size: .large) {
                    let draft = draft
                    decide { decider.file($0, as: draft) }
                }
                .accessibilityHint(nextHint)
                .accessibilityIdentifier("triage.next")
            }
        } else {
            Self.captioned("Skip", reserving: ["Next"]) {
                OLIconButton("arrow.uturn.forward", label: "Skip", kind: .plain, size: .large, tint: OL.accentText) {
                    decide(decider.skip)
                }
                .accessibilityHint(mode == .inbox ? "Leaves it in the Inbox and shows the next task"
                                   : "Leaves it without a date and shows the next task")
                .accessibilityIdentifier("triage.later")
            }
        }
    }

    private var nextHint: String {
        draft.summary(list: draft.listID.flatMap { env.store.list(id: $0) }, now: env.now, calendar: env.settings.calendar)
    }
}

/// A triage card's pickers: Pick a date (a day for an Inbox card's Next,
/// or a No date card's day, given at once), More's list picker, and
/// Snooze's own date. On the page rather than on the card or the
/// decisions, which move as cards are dealt. What a picker gives lands on
/// the card it was opened on, once the picker has gone, never on the next.
struct TriageSheets: ViewModifier {
    let card: Block?
    let mode: TriageMode
    @Binding var draft: TriageDraft
    @Binding var picksDate: Bool
    @Binding var picksList: Bool
    @Binding var picksSnooze: Bool
    /// Told before a picker's decision is made, with the card it's made on.
    var deciding: (Block) -> Void = { _ in }
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    /// The card on show, so a date picked for one never lands on the next.
    @State private var shownCard: UUID?
    /// The day picked for a No date card, given once the picker has gone:
    /// the next card mustn't come in under a sheet still closing.
    @State private var pickedDay: (id: UUID, date: Date, includesTime: Bool, evening: Bool)?
    /// The day picked in Snooze's picker, given once it has gone, as No
    /// date's is.
    @State private var snoozeDay: (id: UUID, date: Date)?

    func body(content: Content) -> some View {
        content
            .onChange(of: card?.id, initial: true) { _, id in shownCard = id }
            .sheet(isPresented: $picksDate, onDismiss: datePicked) {
                if let card {
                    let id = card.id
                    switch mode {
                    case .inbox:
                        // Tonight is the evening itself (`TaskWhen.tonight`), as the rows' menus plan it.
                        DuePickerSheet(date: pickerDate(for: card), includesTime: draft.timed ?? card.includesTime,
                                       now: env.now, clears: false, onTonight: {
                                           guard shownCard == id else { return }
                                           draft.due = env.settings.calendar.startOfDay(for: env.now)
                                           draft.timed = false
                                           draft.evening = true
                                       }) { date, timed in
                            guard shownCard == id else { return }
                            draft.due = date
                            draft.timed = date == nil ? nil : timed
                            draft.evening = false
                        }
                    case .undated:
                        DuePickerSheet(date: nil, includesTime: false, now: env.now, clears: false, onTonight: {
                            guard shownCard == id else { return }
                            pickedDay = (id, env.settings.calendar.startOfDay(for: env.now), false, true)
                        }) { date, timed in
                            guard shownCard == id, let date else { return }
                            pickedDay = (id, date, timed, false)
                        }
                    }
                }
            }
            .sheet(isPresented: $picksList) {
                if let card {
                    let id = card.id
                    ListPickerSheet(title: "Move to", excluding: Set([card.listID].compactMap(\.self)),
                                    suggested: library.suggestedDestination(for: card)) { list in
                        guard shownCard == id else { return }
                        draft.listID = list.id
                    }
                }
            }
            .sheet(isPresented: $picksSnooze, onDismiss: snoozePicked) {
                if let card {
                    let id = card.id
                    DuePickerSheet(title: "Snooze until", date: nil, includesTime: false, now: env.now, clears: false) { date, _ in
                        guard shownCard == id, let date else { return }
                        snoozeDay = (id, date)
                    }
                }
            }
    }

    /// Dates the No date card the picker was opened on, once it has gone.
    private func datePicked() {
        guard let picked = pickedDay else { return }
        pickedDay = nil
        guard let task = env.store.block(id: picked.id) else { return }
        deciding(task)
        TriageDecider(env: env, mode: .undated).date(task, on: picked.date, includesTime: picked.includesTime,
                                                      evening: picked.evening)
    }

    /// Snoozes the card the picker was opened on, once it has gone.
    private func snoozePicked() {
        guard let picked = snoozeDay else { return }
        snoozeDay = nil
        guard let task = env.store.block(id: picked.id) else { return }
        deciding(task)
        TriageDecider(env: env, mode: mode).snooze(task, until: picked.date)
    }

    /// Where the picker opens: the day picked, at the card's own time when
    /// it has one and a chip gave only the day; else the card's date.
    private func pickerDate(for card: Block) -> Date? {
        guard let due = draft.due else { return card.dueDate }
        guard draft.timed == nil, card.includesTime, let time = card.dueDate else { return due }
        let clock = env.settings.calendar.dateComponents([.hour, .minute], from: time)
        return env.settings.calendar.date(bySettingHour: clock.hour ?? 9, minute: clock.minute ?? 0, second: 0, of: due) ?? due
    }
}
