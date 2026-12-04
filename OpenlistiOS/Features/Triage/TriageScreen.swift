//
//  TriageScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// Triage (mockup 08), a full-screen cover dealing one card at a time from
/// the pass its switch picks, on a dashboard page: the task large on a card
/// of its own colour and as tall as what's on it, the choices on a card
/// under it, the decisions right under those, each disc named under it (at
/// the thumb instead where the screen can't hold them all), a segmented bar
/// across the top filling as it goes (docs/design/ios-taste/B.md). On a
/// wide, tall window (an iPad's) the lists and the days stand side by side,
/// as on the Mac. The Inbox, oldest first: pick a list
/// to move it to (the one its words point to first, every list behind
/// More), a day for it, or both, then Next files it in one step: a day alone
/// leaves it in the Inbox. A tap on the title edits it, tokens and all. No
/// date: the lists' tasks with no day yet, in the lists' order, where a
/// day's chip dates the card at once. Either way Trash sends it to Trash, ✓
/// marks it done, Snooze hides it until a day, when it comes back by
/// itself, and Skip leaves it where it is for another pass. Each is one step
/// with Undo in the tray. Done, a closed ring counts the pass and what each
/// decision took.
struct TriageScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.dismiss) private var dismiss
    /// The documents' blocks, for the lists' order No date deals in.
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]
    @State private var picksDate = false
    /// The list and day picked on the card on show, for Next.
    @State private var draft = TriageDraft()
    /// The card on show, so a date picked for one never lands on the next.
    @State private var shownCard: UUID?
    /// The day picked for a No date card, given once the picker has gone:
    /// the next card mustn't come in under a sheet still closing.
    @State private var pickedDay: (id: UUID, date: Date, includesTime: Bool)?
    /// More's list picker, for the Inbox card on show.
    @State private var picksList = false
    /// Snooze's own date picker, and the day picked there, given once it has
    /// gone, as No date's is.
    @State private var picksSnooze = false
    @State private var snoozeDay: (id: UUID, date: Date)?
    /// Bumped as each card is dealt, so it comes in at the top of the page,
    /// not wherever the last one was scrolled to.
    @State private var dealt = 0
    /// The home indicator's room under the page, which the decisions' names
    /// reach into as the dock's tabs do.
    @State private var bottomInset: CGFloat = 0

    /// How tall the screen's parts stand, measured, for whether the
    /// decisions fit right under the choices (`decisionsInline`).
    @State private var room = TriageRoom()

    var body: some View {
        @Bindable var navigator = env.navigator
        let mode = navigator.triageMode
        let session = env.triage(for: mode)
        let queue = switch mode {
        case .inbox: library.inboxQueue(triage: session, closing: env.actions.closing, now: env.now)
        case .undated: library.undatedQueue(blocks: blocks, triage: session, closing: env.actions.closing, now: env.now)
        }
        let reviewed = session.reviewed(queue: queue)
        let total = reviewed + queue.count
        let card = queue.first
        let centres = centresCard
        // The decisions under the choices, where the eye already is: always
        // on a wide, tall window, and on a phone wherever the whole hand and
        // the tray's place under it fit the screen; else at the thumb.
        let inline = card != nil && (centres || decisionsInline)
        OLScreen(identifier: PhoneRoute.triage(mode).screenIdentifier, mode: .dashboard) {
            OLTopBar {
                HStack(spacing: 6) {
                    OLIconButton("xmark", label: "Close triage", kind: .bare, iconSize: 22) { close() }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("triage.close")
                    if total > 0 {
                        OLSegmentedProgress(done: reviewed, total: total, showsCurrent: card != nil)
                            .frame(maxWidth: .infinity)
                    }
                }
            } trailing: {
                // "1 of 6" as it goes, and "6 of 6" once it's done.
                if total > 0 {
                    Text("\(card == nil ? reviewed : reviewed + 1) of \(total)")
                        .font(OLFont.eyebrow.monospacedDigit())
                        .foregroundStyle(OL.muted)
                        .padding(.leading, 8)
                        .padding(.trailing, 10)
                        .contentTransition(.numericText())
                        .accessibilityIdentifier("triage.position")
                }
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { room.bar = $0 }
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                if let card {
                    VStack(alignment: .leading, spacing: 0) {
                        OLViewPicker("Triage", options: TriageMode.allCases.map { pass in
                            OLViewPicker.Option(value: pass, title: pass.title, symbol: pass.symbol, identifier: "triage.mode.\(pass.rawValue)")
                        }, selection: $navigator.triageMode)
                            .padding(.top, 6)
                        // The card leaving and the one coming in share the
                        // spot, rather than stacking for the moment both show.
                        ZStack(alignment: .top) {
                            cardView(card, mode: mode)
                                .id(card.id)
                                // With Reduce Motion the next card fades in rather than sliding.
                                .transition(style.reduceMotion ? .opacity
                                            : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                          removal: .opacity))
                        }
                        .padding(.top, 16)
                    }
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { room.hand = $0 }
                    if inline {
                        decisions(card, mode: mode)
                            .padding(.top, Self.handGap)
                            // The tray's place under them, which answers each
                            // decision with Undo and mustn't cover the next.
                            .padding(.bottom, Self.trayRoom - OLMetrics.screenBottom)
                    }
                } else if centres {
                    // Right under the progress, as a card was: no switch once
                    // the pass is done, and no room left standing above it.
                    finished(mode, reviewed: reviewed, tally: session.tally(queue: queue), fills: false) {
                        VStack(spacing: 4) {
                            finishedButton(mode)
                            otherPass(after: mode)
                        }
                        .padding(.top, 8)
                    }
                    .padding(.bottom, Self.trayRoom - OLMetrics.screenBottom)
                } else {
                    finished(mode, reviewed: reviewed, tally: session.tally(queue: queue), fills: true) {
                        otherPass(after: mode)
                    }
                }
            }
            .frame(maxWidth: centres ? Self.columnWidth : nil)
            .frame(maxWidth: .infinity)
        }
        .environment(\.olScrollToTop, dealt)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !centres && !inline {
                Group {
                    if let card {
                        OLActionDock { decisions(card, mode: mode) }
                    } else {
                        OLActionDock { finishedButton(mode) }
                    }
                }
                // Into the home indicator's room, as the dock's tab names
                // are, so the discs stand where they stood before they were
                // named and the tray still clears them.
                .padding(.bottom, -min(12, max(0, bottomInset - 22)))
                // The page fades in over the dock's top edge and is solid
                // behind its discs and names, so the choices scrolling under
                // it never show between them: at the accessibility sizes
                // the cards run on under the dock at rest.
                .padding(.top, Self.dockFade)
                .background {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [OL.ground.opacity(0), OL.ground], startPoint: .top, endPoint: .bottom)
                            .frame(height: Self.dockFade)
                        OL.ground
                    }
                    .ignoresSafeArea(edges: .bottom)
                    .accessibilityHidden(true)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.bottom) { bottomInset = $0 }
        // The page's height without the keyboard, which an edited title
        // brings up: the decisions stay where they were dealt.
        .background {
            Color.clear
                .ignoresSafeArea(.keyboard)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { room.page = $0 }
                .accessibilityHidden(true)
        }
        .animation(style.fading(.snappy(duration: 0.3)), value: card?.id)
        .animation(style.fading(.snappy(duration: 0.2)), value: draft)
        .onChange(of: card?.id, initial: true) { old, id in
            draft = TriageDraft()
            shownCard = id
            if old != id { dealt += 1 }
        }
        .sheet(isPresented: $picksDate, onDismiss: datePicked) {
            if let card {
                let id = card.id
                switch mode {
                case .inbox:
                    DuePickerSheet(date: pickerDate(for: card), includesTime: draft.timed ?? card.includesTime,
                                   now: env.now, clears: false) { date, timed in
                        guard shownCard == id else { return }
                        draft.due = date
                        draft.timed = date == nil ? nil : timed
                    }
                case .undated:
                    DuePickerSheet(date: nil, includesTime: false, now: env.now, clears: false) { date, timed in
                        guard shownCard == id, let date else { return }
                        pickedDay = (id, date, timed)
                    }
                }
            }
        }
        // Here rather than on the decisions, which move between the page
        // and the dock.
        .sheet(isPresented: $picksSnooze, onDismiss: { snoozePicked(session: session) }) {
            if let card {
                let id = card.id
                DuePickerSheet(title: "Snooze until", date: nil, includesTime: false, now: env.now, clears: false) { date, _ in
                    guard shownCard == id, let date else { return }
                    snoozeDay = (id, date)
                }
            }
        }
        .onAppear {
            env.triage.begin()
            env.undatedTriage.begin()
        }
    }

    /// A wide, tall window, an iPad's: the card dealt in a centred column
    /// with its decisions right under it, rather than a phone's column
    /// stretched with them at the screen's foot, a long way from the card.
    private var centresCard: Bool {
        widthClass == .regular && heightClass == .regular
    }

    /// Whether a phone's decisions fit right under the choices: the top bar,
    /// the switch and the hand, the decisions, and the tray's place under
    /// them, all on the page at once. Where they don't (the accessibility
    /// text sizes, a long Move to, a small phone) they wait at the thumb.
    /// Each part is measured where it stands either way, so the answer
    /// doesn't change with it.
    private var decisionsInline: Bool {
        guard room.page > 0, room.bar > 0, room.hand > 0, room.decisions > 0 else { return false }
        let needed = OLMetrics.screenTop + room.bar + room.hand + Self.handGap + room.decisions + Self.trayRoom
        return needed <= room.page
    }

    /// Between the choices and the decisions under them.
    private static let handGap: CGFloat = 20

    /// The column a card is dealt in on a wide window: the page's paper,
    /// room for the lists and the days side by side.
    static let columnWidth: CGFloat = OLMetrics.paperWidth

    /// The tray's place at the foot of the screen: a message 56 high, 76
    /// above the bottom edge of the safe area, and a little air.
    private static let trayRoom: CGFloat = 148

    /// The dock's fade over the page above it.
    private static let dockFade: CGFloat = 16

    /// Closes triage: the cover it's in, or, shown as a page of the window,
    /// back to the page it came from.
    private func close() {
        if env.navigator.cover == .triage { env.navigator.dismissCover() } else { dismiss() }
    }

    /// The card on show, with More's list picker for an Inbox card.
    private func cardView(_ card: Block, mode: TriageMode) -> some View {
        Group {
            switch mode {
            case .inbox:
                TriageCard(task: card, now: env.now, draft: $draft, picksDate: $picksDate, picksList: $picksList)
            case .undated:
                UndatedTriageCard(task: card, now: env.now, picksDate: $picksDate) { date(card, on: $0) }
            }
        }
        .sheet(isPresented: $picksList) {
            let id = card.id
            ListPickerSheet(title: "Move to", excluding: Set([card.listID].compactMap(\.self)),
                            suggested: library.suggestedDestination(for: card)) { list in
                guard shownCard == id else { return }
                draft.listID = list.id
            }
        }
    }

    /// The decisions. Trash stands alone at the leading edge, set apart by
    /// where it is rather than by red (the design DNA's destructive action);
    /// Snooze, Already done and the way forward sit together at the trailing
    /// side. Each is a disc named under it, as Working's controls are, so
    /// none is a glyph to guess at. The way forward is Skip, a plain disc,
    /// until a list or a day is picked: then it's Next, the row's one filled
    /// disc. It keeps its place and width as it turns, so Snooze and Done
    /// never shift under the thumb. One row at every text size, so the cards
    /// above keep the screen.
    private func decisions(_ task: Block, mode: TriageMode) -> some View {
        let session = env.triage(for: mode)
        return HStack(alignment: .top, spacing: 12) {
            captioned("Trash") {
                // Named as everywhere else it goes: it can come back from Trash.
                OLIconButton("trash", label: "Move to Trash", kind: .plain, size: .large) {
                    if env.actions.trash([task]) { session.finish(task.id, as: .trashed) }
                }
                .accessibilityIdentifier("triage.delete")
            }
            Spacer(minLength: 8)
            captioned("Snooze") { snoozeMenu(task, session: session) }
            captioned("Done") {
                // A disc like its neighbours, its tick in the status green: the
                // way forward beside it stays the row's one coloured fill.
                OLIconButton("checkmark", label: "Already done", kind: .plain, size: .large, tint: OL.success) {
                    let due = task.recurrence != nil ? task.dueDate : nil
                    let repeats = task.recurrence != nil
                    env.actions.complete([task])
                    // A repeat rolls to its next date and stays open: set it
                    // aside once it has, as the Mac's triage does, so the next
                    // card comes, and Undo brings it back.
                    if let due { session.rollOn(task.id, from: due) }
                    else if repeats { session.keep(task.id, as: .done) }
                    else { session.finish(task.id, as: .done) }
                }
                .accessibilityIdentifier("triage.done")
            }
            forwardDisc(task, mode: mode)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { room.decisions = $0 }
    }

    /// A decision's disc with its name under it, as Working names Stop, Pause
    /// and Done. The name is the disc's label, or the start of it, so
    /// VoiceOver hears it once, from the button, and Voice Control finds it
    /// by the word on screen. Past the first accessibility size the name
    /// holds, as the disc does; a long press shows both large.
    /// `reserving`: names it may take instead, which it keeps the room of,
    /// so it stands as wide whichever it shows.
    private func captioned(_ name: String, reserving names: [String] = [],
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
    private func snoozeMenu(_ task: Block, session: TriageSession) -> some View {
        let calendar = env.settings.calendar
        return Menu {
            Section("Snooze until") {
                ForEach(Store.snoozeDays(from: env.now, calendar: calendar), id: \.title) { option in
                    Button("\(option.title) · \(CompactText.day(option.day, now: env.now, calendar: calendar))") {
                        snooze(task, until: option.day, session: session)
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

    /// The way forward: Skip, which leaves the card where it is for another
    /// pass, until a list or a day is picked; then Next, which files it.
    /// No date's days date the card as they're tapped, so it never needs Next.
    private func forwards(_ mode: TriageMode) -> Bool {
        mode == .inbox && !draft.isEmpty
    }

    private func skipHint(_ mode: TriageMode) -> String {
        mode == .inbox ? "Leaves it in the Inbox and shows the next task" : "Leaves it without a date and shows the next task"
    }

    private var nextHint: String {
        draft.summary(list: draft.listID.flatMap { env.store.list(id: $0) }, now: env.now, calendar: env.settings.calendar)
    }

    /// The way forward as a disc named under it, as the decisions beside it
    /// are: Skip's arrow in the accent's words, Next filled.
    @ViewBuilder private func forwardDisc(_ task: Block, mode: TriageMode) -> some View {
        if forwards(mode) {
            captioned("Next", reserving: ["Skip"]) {
                OLIconButton("arrow.right", label: "Next", kind: .accent, size: .large) { file(task) }
                    .accessibilityHint(nextHint)
                    .accessibilityIdentifier("triage.next")
            }
        } else {
            captioned("Skip", reserving: ["Next"]) {
                OLIconButton("arrow.uturn.forward", label: "Skip", kind: .plain, size: .large, tint: OL.accentText) {
                    env.triage(for: mode).keep(task.id)
                }
                .accessibilityHint(skipHint(mode))
                .accessibilityIdentifier("triage.later")
            }
        }
    }

    /// Snoozes the card on show: it leaves the pass, and comes back to
    /// triage that morning; the tray's Undo brings it back now.
    private func snooze(_ task: Block, until day: Date, session: TriageSession) {
        env.actions.snooze([task], until: day)
        env.haptics.play(.selection)
        session.finish(task.id, as: .snoozed)
    }

    /// Snoozes the card the picker was opened on, once it has gone.
    private func snoozePicked(session: TriageSession) {
        guard let picked = snoozeDay else { return }
        snoozeDay = nil
        guard let task = env.store.block(id: picked.id) else { return }
        snooze(task, until: picked.date, session: session)
    }

    /// The pass done: a closed ring round how many it reviewed, what each
    /// decision took, and for No date, how many it skipped to go over again;
    /// `accessory` under it. Its action waits at the thumb
    /// (`finishedButton`), or right under it on a wide window, where `fills`
    /// is false.
    @ViewBuilder private func finished(_ mode: TriageMode, reviewed: Int,
                                       tally: [(decision: TriageSession.Decision, count: Int)], fills: Bool,
                                       @ViewBuilder accessory: () -> some View) -> some View {
        switch mode {
        case .inbox:
            TriageFinished(title: "Inbox triaged", message: reviewed == 0 ? "Nothing is waiting in the Inbox." : nil,
                           reviewed: reviewed, tally: tally, fills: fills, accessory: accessory)
        case .undated:
            // With none left on the pass, what's still undated was skipped.
            let kept = library.undatedCount(kept: [], closing: env.actions.closing, now: env.now)
            if reviewed == 0, kept == 0 {
                TriageFinished(title: "Nothing without a date", message: "Every open task in your lists has a day.",
                               reviewed: 0, tally: [], fills: fills, accessory: accessory)
            } else {
                TriageFinished(title: "All triaged",
                               message: reviewed == 0 ? "You skipped \(kept == 1 ? "1 task" : "\(kept) tasks") to go over again." : nil,
                               reviewed: reviewed, tally: tally, fills: fills, accessory: accessory)
            }
        }
    }

    /// The other pass, where it has cards waiting: the switch's job once
    /// this pass is done and the switch has gone. Worded as the Inbox's own
    /// link to No date is.
    @ViewBuilder private func otherPass(after mode: TriageMode) -> some View {
        let closing = env.actions.closing
        switch mode {
        case .inbox:
            let undated = library.undatedCount(triage: env.undatedTriage, closing: closing, now: env.now)
            if undated > 0 {
                OLLinkRow("without a date in your lists", count: undated, topSpacing: 4) {
                    env.navigator.triageMode = .undated
                }
                .accessibilityHint("Triages them one by one")
                .accessibilityIdentifier("triage.otherPass")
            }
        case .undated:
            let inbox = library.inboxQueue(triage: env.triage, closing: closing, now: env.now).count
            if inbox > 0 {
                OLLinkRow("to triage in the Inbox", count: inbox, topSpacing: 4) {
                    env.navigator.triageMode = .inbox
                }
                .accessibilityHint("Triages them one by one")
                .accessibilityIdentifier("triage.otherPass")
            }
        }
    }

    /// The finished pass's one action, filled, where Next was: back to the
    /// Inbox, or over what No date skipped.
    @ViewBuilder private func finishedButton(_ mode: TriageMode) -> some View {
        let kept = mode == .undated ? library.undatedCount(kept: [], closing: env.actions.closing, now: env.now) : 0
        if kept > 0 {
            Button { env.undatedTriage.reviewKept() } label: {
                OLPrimaryLabel("Review what you skipped", block: true)
            }
            .olPrimaryButton(block: true)
        } else {
            Button { close() } label: {
                OLPrimaryLabel("Back to Inbox", block: true)
            }
            .olPrimaryButton(block: true)
        }
    }

    /// Files the card as picked: moved to its list, dated, or both, as one
    /// step. Moved, it leaves the Inbox; only dated, it waits there aside.
    private func file(_ task: Block) {
        let list = draft.listID.flatMap { env.store.list(id: $0) }
        let moves = list.map { $0.id != task.listID } ?? false
        // The Inbox picked for an Inbox task, with no day: nothing to file.
        guard moves || draft.due != nil else { return env.triage.keep(task.id) }
        guard env.actions.file(task, to: list, due: draft.due, includesTime: draft.timed) else { return }
        if moves {
            env.triage.finish(task.id, as: .filed)
        } else if let due = env.store.block(id: task.id)?.dueDate ?? draft.due {
            env.triage.schedule(task.id, due: due)
        }
    }

    /// Gives a No date card its day as one step: it leaves the pass, and the
    /// tray's Undo brings it back.
    private func date(_ task: Block, on day: Date, includesTime: Bool? = nil) {
        guard env.actions.file(task, to: nil, due: day, includesTime: includesTime) else { return }
        env.haptics.play(.selection)
        env.undatedTriage.finish(task.id, as: .dated)
    }

    /// Dates the No date card the picker was opened on, once it has gone.
    private func datePicked() {
        guard let picked = pickedDay else { return }
        pickedDay = nil
        guard let task = env.store.block(id: picked.id) else { return }
        date(task, on: picked.date, includesTime: picked.includesTime)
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

/// What's picked on the card before Next: a list, a day, or both.
struct TriageDraft: Equatable {
    var listID: UUID?
    var due: Date?
    /// Set by the picker; nil for a chip's day, which keeps the card's time.
    var timed: Bool?

    var isEmpty: Bool { listID == nil && due == nil }

    /// "Files it in Home, due tomorrow", for Next's hint.
    func summary(list: TaskList?, now: Date, calendar: Calendar) -> String {
        let day = due.map { "due \(CompactText.day($0, now: now, calendar: calendar).lowercased())" }
        return ["Files it", list.map { "in \($0.displayTitle)" }, day].compactMap(\.self).joined(separator: " ")
    }
}

private struct TriageCard: View {
    let task: Block
    let now: Date
    @Binding var draft: TriageDraft
    @Binding var picksDate: Bool
    @Binding var picksList: Bool
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    /// The edit line's text while it's open, in the title's place.
    @State private var editing: String?
    @FocusState private var editFocused: Bool
    /// The choices' width inside their card, which no chip runs past.
    @State private var chipsWidth: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The lists Move to shows as chips before More.
    private static let shownLists = 8

    var body: some View {
        VStack(alignment: .leading, spacing: OLMetrics.cardGap) {
            // The task, in the Inbox's copper until a list is picked, then
            // in that list's own colour: the card becomes where it's going.
            TriageTaskCard(accent: library.list(draft.listID)?.accent.hex) {
                TriageCardHeader(task: task) {
                    Label(CompactText.captured(task.createdAt, now: now), systemImage: "tray")
                }
            } title: {
                if let editing {
                    editLine(editing)
                } else {
                    Button { open() } label: {
                        Text(task.displayTitle)
                            .font(TriageType.title)
                            .foregroundStyle(OL.ink)
                            .multilineTextAlignment(.leading)
                            .modifier(TriageTitleRoom())
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityHint("Edits the title, or adds a date, @list, #label, !priority or ~estimate")
                    .accessibilityIdentifier("triage.title")
                }
                TriageContext(task: task, now: now)
            }
            choices(TriageChoiceArrangement(width: chipsWidth, dynamicTypeSize: dynamicTypeSize))
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { chipsWidth = $0 }
                .padding(OLMetrics.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .olCard()
        }
    }

    /// Move to and When: chips, rows, or the lists beside the days.
    @ViewBuilder private func choices(_ arrangement: TriageChoiceArrangement) -> some View {
        switch arrangement {
        case .columns:
            HStack(alignment: .top, spacing: 28) {
                moveTo(arrangement).frame(maxWidth: .infinity, alignment: .topLeading)
                when(arrangement).frame(maxWidth: .infinity, alignment: .topLeading)
            }
        case .rows, .chips:
            VStack(alignment: .leading, spacing: 20) {
                moveTo(arrangement)
                when(arrangement)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The lists to move it to: the one its words point to first, marked,
    /// then the rest, and every list behind More.
    private func moveTo(_ arrangement: TriageChoiceArrangement) -> some View {
        let suggested = library.suggestedDestination(for: task)
        let lists = moveTargets(suggested: suggested)
        let more = library.destinations.count > Self.shownLists
        return VStack(alignment: .leading, spacing: 10) {
            TriageChoiceLabel("Move to")
            if arrangement == .chips {
                TriageFlowLayout {
                    ForEach(lists) { list in
                        let on = draft.listID == list.id
                        let isSuggested = list.id == suggested?.id
                        OLChipButton(OLChip(name(of: list), symbol: isSuggested ? "sparkles" : nil,
                                            glyph: isSuggested ? nil : list.icon, style: on ? .on : .plain)) {
                            draft.listID = on ? nil : list.id
                        }
                        .accessibilityLabel(name(of: list) + (isSuggested ? ", suggested" : ""))
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .triageChipFit(chipsWidth)
                    }
                    if more {
                        OLChipButton(OLChip("More", symbol: "magnifyingglass")) { picksList = true }
                            .accessibilityLabel("More lists")
                            .accessibilityHint("Find any list by name")
                            .accessibilityIdentifier("triage.moreLists")
                    }
                }
            } else {
                // Rows, each list's name whole: beside the days on a wide
                // window, how many are open in each as the Mac's are.
                VStack(spacing: 6) {
                    ForEach(lists) { list in
                        let on = draft.listID == list.id
                        let isSuggested = list.id == suggested?.id
                        TriageChoiceRow(title: name(of: list), glyph: isSuggested ? nil : list.icon,
                                        symbol: isSuggested ? "sparkles" : nil,
                                        count: arrangement == .columns ? library.openCount(in: list.id) : nil,
                                        isOn: on) {
                            draft.listID = on ? nil : list.id
                        }
                        .accessibilityLabel(name(of: list) + (isSuggested ? ", suggested" : ""))
                    }
                    if more {
                        TriageChoiceRow(title: "Other list…", symbol: "magnifyingglass") { picksList = true }
                            .accessibilityLabel("More lists")
                            .accessibilityHint("Find any list by name")
                            .accessibilityIdentifier("triage.moreLists")
                    }
                }
            }
        }
    }

    /// The days it can have: the presets, or the days ahead as tiles beside
    /// the lists; and the picker, for any other.
    private func when(_ arrangement: TriageChoiceArrangement) -> some View {
        let calendar = env.settings.calendar
        let presets = PhoneDay.allCases.map { ($0, $0.date(now: now, calendar: calendar)) }
        let isOn = { (date: Date) in
            draft.timed == nil && draft.due.map { calendar.isDate($0, inSameDayAs: date) } == true
        }
        let toggle = { (date: Date) in
            draft.due = isOn(date) ? nil : date
            draft.timed = nil
        }
        // A date from the picker, not one of the days offered, shows on it.
        let offered: [Date] = arrangement == .columns
            ? (0..<8).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now)) }
            : presets.map(\.1)
        let custom = draft.due != nil && (draft.timed != nil || !offered.contains(where: isOn))
        let picked = custom ? pickedLabel(calendar: calendar) : ""
        return VStack(alignment: .leading, spacing: 10) {
            TriageChoiceLabel("When")
            switch arrangement {
            case .chips:
                TriageFlowLayout {
                    ForEach(presets, id: \.0) { day, date in
                        OLChipButton(OLChip(day.title, style: isOn(date) ? .on : .plain)) { toggle(date) }
                            .accessibilityAddTraits(isOn(date) ? .isSelected : [])
                            .triageChipFit(chipsWidth)
                    }
                    OLChipButton(OLChip(picked, icon: .calendar, style: custom ? .on : .plain)) { picksDate = true }
                        .accessibilityLabel(custom ? "Date, \(picked)" : "Pick a date")
                        .accessibilityAddTraits(custom ? .isSelected : [])
                        .triageChipFit(chipsWidth)
                }
            case .rows:
                VStack(spacing: 6) {
                    ForEach(presets, id: \.0) { day, date in
                        TriageChoiceRow(title: day.title, isOn: isOn(date)) { toggle(date) }
                    }
                    TriageChoiceRow(title: custom ? picked : "Pick a date", symbol: "calendar", isOn: custom) {
                        picksDate = true
                    }
                    .accessibilityLabel(custom ? "Date, \(picked)" : "Pick a date")
                }
            case .columns:
                TriageDayGrid(now: now, calendar: calendar,
                              load: TriageDayGrid.load(of: library.open, now: now, calendar: calendar),
                              isOn: isOn, pick: toggle)
                OLChipButton(OLChip(custom ? picked : "Pick a date", icon: .calendar, style: custom ? .on : .plain)) {
                    picksDate = true
                }
                .accessibilityLabel(custom ? "Date, \(picked)" : "Pick a date")
                .accessibilityAddTraits(custom ? .isSelected : [])
                .padding(.top, 2)
            }
        }
    }

    /// The suggested list first, then the lists in the sidebar's order, up
    /// to `shownLists`, and the one picked from More when it's further down.
    private func moveTargets(suggested: TaskList?) -> [TaskList] {
        var lists = library.destinations
        if let suggested { lists = [suggested] + lists.filter { $0.id != suggested.id } }
        var shown = Array(lists.prefix(Self.shownLists))
        if let picked = library.list(draft.listID), !shown.contains(where: { $0.id == picked.id }) { shown.append(picked) }
        return shown
    }

    /// A nested list by its path, as Move to has no room to show where it is otherwise.
    private func name(of list: TaskList) -> String {
        library.hierarchy.parent(of: list.id) == nil ? list.displayTitle : library.hierarchy.path(for: list.id)
    }

    /// "Fri 25", "Fri 25, 18:00".
    private func pickedLabel(calendar: Calendar) -> String {
        guard let due = draft.due else { return "" }
        return CompactText.captureWhen(due, includesTime: draft.timed ?? false, now: now, calendar: calendar)
    }

    // MARK: Edit line

    private func open() {
        editing = task.displayTitle
        editFocused = true
    }

    /// The title as a capture line: a new title, and tokens. Done writes the
    /// title, repeat, labels, priority and estimate over the task; a day it
    /// names, and an `@` list, are picked on the card for Next.
    private func editLine(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Title, a date, @list, #label…", text: Binding(get: { editing ?? "" }, set: { editing = $0 }),
                      axis: .vertical)
                .font(TriageType.title)
                .foregroundStyle(OL.ink)
                .focused($editFocused)
                .submitLabel(.done)
                .onSubmit { apply(text: editing ?? text) }
                // A field that wraps takes Return as a new line; here it's Done.
                .onChange(of: editing) { _, typed in
                    guard let typed, typed.contains("\n") else { return }
                    apply(text: typed.replacingOccurrences(of: "\n", with: " "))
                }
                .accessibilityIdentifier("triage.edit")
            // In ink, on the card's colour: the accent's words hold their
            // contrast on surfaces, not on a fill.
            HStack(spacing: 6) {
                Button("Cancel") { editing = nil }
                    .buttonStyle(TriageInkLink())
                Button("Done") { apply(text: editing ?? text) }
                    .buttonStyle(TriageInkLink(strong: true))
                    .accessibilityIdentifier("triage.editDone")
            }
            .padding(.horizontal, -10)
        }
        .onAppear { editFocused = true }
    }

    private func apply(text: String) {
        let parse = CaptureParse(text, parsesDates: env.settings.parsesNaturalLanguageDates, reference: now,
                                 lists: library.lists.map { ($0.id, $0.displayTitle) })
        var snapshot = parse.snapshot()
        if let due = snapshot.date {
            draft.due = due
            draft.timed = snapshot.includesTime
        }
        if let listID = parse.listID, listID != task.listID { draft.listID = listID }
        snapshot.date = nil
        snapshot.includesTime = false
        env.actions.write(snapshot, over: task)
        editing = nil
        editFocused = false
    }
}

/// The top of a triage card: where the task stands and how long it has
/// waited, in a module's small capitals, and Details, which opens the task's
/// page over triage, Back returning to the card. The whole screen is triage,
/// so the card doesn't name its pass again; the picker above does.
private struct TriageCardHeader<Detail: View>: View {
    let task: Block
    @ViewBuilder var detail: Detail
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .center) {
            detail
                .font(OLFont.unit)
                .foregroundStyle(OL.ink)
                // Whole at the accessibility sizes, where two lines can't
                // hold a list's path and the age.
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            Spacer(minLength: 8)
            OLIconButton("info.circle", label: "Details", kind: .bare, iconSize: 18) {
                env.navigator.open(.taskDetail(task.id))
            }
            .padding(.vertical, -12)
            .padding(.trailing, -10)
            .accessibilityHint("Opens the task's page")
            .accessibilityIdentifier("triage.details")
        }
    }
}

/// The card the task is on, which is the screen's subject: a mesh of the
/// Inbox's copper, or of a list's own colour (`accent`), the header at its
/// top and the title, large, at its foot, as a poster sets its name. Every
/// tone of either holds ink at 4.5:1 (7:1), so everything on it is in ink.
private struct TriageTaskCard<Header: View, Title: View>: View {
    var accent: UInt32?
    @ViewBuilder var header: Header
    @ViewBuilder var title: Title
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(accent: UInt32?, @ViewBuilder header: () -> Header, @ViewBuilder title: () -> Title) {
        self.accent = accent
        self.header = header()
        self.title = title()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: OLMetrics.cardRadius, style: .continuous)
        // As tall as what's on it, no taller: an empty poster is room the
        // choices and decisions under it should have.
        VStack(alignment: .leading, spacing: 0) {
            header
            // One block: the title and its facts, 24 pt under the header.
            VStack(alignment: .leading, spacing: 0) { title }
                .padding(.top, 24)
        }
        .foregroundStyle(OL.ink)
        .padding(OLMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                if let accent {
                    let tones = OLPosterBackground.tones(accent).map { $0.resolved(scheme, contrast: contrast) }
                    OLMeshFill(light: tones[1], base: tones[2], deep: tones[0])
                        .transition(.opacity)
                } else {
                    // The Inbox's copper from Work's amber, without the brick
                    // beyond it, which would read as late.
                    OLMeshFill(light: OL.collection[2].fill, base: PhoneTab.inbox.identity.fill,
                               deep: PhoneTab.inbox.identity.fill)
                        .transition(.opacity)
                }
            }
            .id(accent)
        }
        .clipShape(shape)
        .overlay { if contrast == .increased { shape.strokeBorder(OL.line, lineWidth: 1) } }
        .olShadow(.card)
    }
}

/// A text button on the task's card: the link's measure, in ink.
private struct TriageInkLink: ButtonStyle {
    var strong = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(strong ? OLFont.buttonSmall : OLFont.buttonSmall.weight(.regular))
            .foregroundStyle(OL.ink)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .contentShape(.rect)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .hoverEffect(.highlight, isEnabled: isEnabled)
    }
}

enum TriageType {
    /// The task's title, the screen's largest words: 28/34 semibold.
    static let title = Font.title.weight(.semibold)
}

/// A phone's card keeps two of the title's lines whatever its length, the
/// title at their foot, so a one-line task doesn't deal a shorter card than
/// the last and move the choices and decisions under the thumb. Not at the
/// accessibility sizes, where every line is room the choices need, nor on a
/// wide window, where most titles take one.
private struct TriageTitleRoom: ViewModifier {
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Two of `TriageType.title`'s 34 pt lines.
    @ScaledMetric(relativeTo: .title) private var twoLines: CGFloat = 68

    @ViewBuilder func body(content: Content) -> some View {
        // Every line of it, whatever the card is offered.
        let title = content.fixedSize(horizontal: false, vertical: true)
        if widthClass == .compact && !dynamicTypeSize.isAccessibilitySize {
            title.frame(maxWidth: .infinity, minHeight: twoLines, alignment: .bottomLeading)
        } else {
            title.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// What a card's task holds, so it can be filed without opening it: its
/// note's first lines, then its day, priority, labels, subtasks and files.
private struct TriageContext: View {
    let task: Block
    let now: Date
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        let facts = facts
        if !task.note.isEmpty || !facts.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if !task.note.isEmpty {
                    Text(task.note)
                        .font(OLFont.meta)
                        .foregroundStyle(OL.ink)
                        .lineLimit(3)
                        .accessibilityLabel("Note: \(task.note)")
                }
                if let first = facts.first {
                    // In ink, as everything on the card's colour is: grey
                    // words don't hold their contrast on every tone of it.
                    facts.dropFirst().reduce(first.text) { line, fact in Text("\(line) · \(fact.text)") }
                        .font(OLFont.meta.weight(.medium))
                        .foregroundStyle(OL.ink)
                        .accessibilityLabel(facts.map(\.spoken).joined(separator: " · "))
                }
            }
            .padding(.top, 10)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("triage.context")
        }
    }

    /// Each fact as it reads, a label's with its colour as a dot, and as
    /// VoiceOver hears it.
    private var facts: [(text: Text, spoken: String)] {
        var facts: [(text: Text, spoken: String)] = []
        func add(_ words: String) { facts.append((Text(words), words)) }
        if let due = CompactText.due(task.dueDate, includesTime: task.includesTime, now: now, calendar: env.settings.calendar) {
            add(due.text)
        }
        if task.priority != .none { add("\(task.priority.title) priority") }
        for label in task.labelIDs.compactMap({ library.label($0) }) {
            facts.append((Text.olLabel(label.name, color: label.accent.color), "#" + label.name))
        }
        let subtasks = task.listID.map { listID in library.tasks(in: listID).filter { $0.parentID == task.id } } ?? []
        if !subtasks.isEmpty { add(subtasks.count == 1 ? "1 subtask" : "\(subtasks.count) subtasks") }
        let files = env.store.attachments(for: task.id).count
        if files > 0 { add(files == 1 ? "1 file" : "\(files) files") }
        return facts
    }
}

/// A No date card: the task, its list and how long it has waited, and the
/// days it can have. A day's chip, or the picker's Set, dates it at once.
private struct UndatedTriageCard: View {
    let task: Block
    let now: Date
    @Binding var picksDate: Bool
    let date: (Date) -> Void
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    /// The choices' width inside their card, which no chip runs past.
    @State private var chipsWidth: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let hint = "Dates it and shows the next task"

    var body: some View {
        let calendar = env.settings.calendar
        let list = library.list(task.listID)
        VStack(alignment: .leading, spacing: OLMetrics.cardGap) {
            // The task on its list's own colour.
            TriageTaskCard(accent: list?.accent.hex) {
                // "🏡 Home · added 4 days ago": a nested list by its path.
                TriageCardHeader(task: task) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if let list { OLListGlyph(icon: list.icon, accent: list.accent.color, size: 13) }
                        Text([ListsTaskOverview.source(of: task, in: library), CompactText.added(task.createdAt, now: now)]
                            .compactMap(\.self).joined(separator: " · "))
                    }
                }
            } title: {
                Text(task.displayTitle)
                    .font(TriageType.title)
                    .foregroundStyle(OL.ink)
                    .modifier(TriageTitleRoom())
                    .accessibilityAddTraits(.isHeader)
                TriageContext(task: task, now: now)
            }
            VStack(alignment: .leading, spacing: 10) {
                TriageChoiceLabel("When")
                switch TriageChoiceArrangement(width: chipsWidth, dynamicTypeSize: dynamicTypeSize) {
                case .chips:
                    TriageFlowLayout {
                        ForEach(PhoneDay.allCases) { day in
                            OLChipButton(OLChip(day.title)) { date(day.date(now: now, calendar: calendar)) }
                                .accessibilityHint(Self.hint)
                                .triageChipFit(chipsWidth)
                        }
                        OLChipButton(OLChip("", icon: .calendar)) { picksDate = true }
                            .accessibilityLabel("Pick a date")
                    }
                case .rows:
                    VStack(spacing: 6) {
                        ForEach(PhoneDay.allCases) { day in
                            TriageChoiceRow(title: day.title) { date(day.date(now: now, calendar: calendar)) }
                                .accessibilityHint(Self.hint)
                        }
                        TriageChoiceRow(title: "Pick a date", symbol: "calendar") { picksDate = true }
                    }
                case .columns:
                    // The days ahead across the card, each with how full it is.
                    TriageDayGrid(now: now, calendar: calendar, columns: 8,
                                  load: TriageDayGrid.load(of: library.open, now: now, calendar: calendar),
                                  isOn: { _ in false }, hint: Self.hint) { date($0) }
                    OLChipButton(OLChip("Pick a date", icon: .calendar)) { picksDate = true }
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { chipsWidth = $0 }
            .padding(OLMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .olCard()
        }
    }
}

/// The pass done, as an accomplishment: a closed ring round the number
/// reviewed, filling as it appears, the serif title, then one tile for each
/// kind of decision with how many it took. With nothing reviewed, the ring
/// holds a tick and a line says why there was nothing to do.
private struct TriageFinished<Accessory: View>: View {
    let title: String
    var message: String?
    let reviewed: Int
    let tally: [(decision: TriageSession.Decision, count: Int)]
    /// Whether it centres itself in what the page leaves it; false where
    /// it stands at the top with its action under it.
    var fills = true
    /// Under the tiles: the action on a wide window, the other pass.
    @ViewBuilder var accessory: Accessory
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @State private var closed = 0.0
    /// Whether the tick of a pass with nothing in it has drawn itself in.
    @State private var tickDrawn = false
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 176

    var body: some View {
        // Centred in what the page leaves it, and scrolling when the text
        // is too large for that.
        ZStack {
            if fills { Color.clear.containerRelativeFrame(.vertical) { height, _ in height * 0.7 } }
            content
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            closed = 1
            if reviewed > 0 { env.haptics.play(.success) }
        }
    }

    private var content: some View {
        VStack(spacing: 18) {
            OLProgressRing(value: closed, lineWidth: 14) {
                if reviewed > 0 {
                    VStack(spacing: 0) {
                        Text(reviewed.formatted())
                            .olHeroFont()
                            .foregroundStyle(OL.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text("reviewed")
                            .font(OLFont.unit)
                            .foregroundStyle(OL.muted)
                    }
                } else {
                    // The tick draws itself in as the ring closes round it.
                    OLTick()
                        .trim(from: 0, to: tickDrawn || style.reduceMotion ? 1 : 0)
                        .stroke(OL.success, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        .frame(width: 44, height: 44)
                        .onAppear {
                            withAnimation(style.animation(.easeOut(duration: 0.35).delay(0.12))) { tickDrawn = true }
                        }
                }
            }
            .frame(width: min(ringSize, 260), height: min(ringSize, 260))
            // The figure and its word as one line: "6 reviewed this session."
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(reviewed > 0 ? "\(reviewed) reviewed this session." : "")
            .accessibilityAddTraits(.isStaticText)
            .accessibilityHidden(reviewed == 0)
            VStack(spacing: 6) {
                OLTitle(title, size: 28, lineHeight: 32, style: .title)
                    .multilineTextAlignment(.center)
                if let message {
                    Text(message)
                        .font(OLFont.note)
                        .foregroundStyle(OL.muted)
                        .multilineTextAlignment(.center)
                }
            }
            if !tally.isEmpty {
                TriageTileGrid(spacing: OLMetrics.cardGap) {
                    ForEach(tally, id: \.decision) { entry in
                        OLStatTile(entry.count, title: entry.decision.title, symbol: entry.decision.symbol,
                                   tint: tint(entry.decision))
                    }
                }
                .padding(.top, 8)
            }
            accessory
        }
        .padding(.vertical, 24)
    }

    /// A done tick in the status green, Trash in grey, the rest in the brand.
    private func tint(_ decision: TriageSession.Decision) -> Color {
        switch decision {
        case .done: OL.success
        case .trashed: OL.muted
        default: OL.accentRing
        }
    }
}

/// How tall a phone's triage page and its parts stand: the page without
/// the keyboard, the top bar, the switch with the card and its choices, and
/// the row of decisions.
private struct TriageRoom: Equatable {
    var page: CGFloat = 0
    var bar: CGFloat = 0
    var hand: CGFloat = 0
    var decisions: CGFloat = 0
}

/// The finished pass's tiles: all in one row where each holds its name on
/// one line, else rows of three, or two where three would leave one alone
/// (four kinds), else one a row. A tile is never narrower than its name, so
/// no name breaks inside a word ("Snooze-d" on an iPad in portrait). The
/// tiles in a row stand as tall as its tallest.
private struct TriageTileGrid: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.reduce(0, +)
            + spacing * CGFloat(subviews.count - 1)
        let rows = rows(width: width, subviews: subviews)
        return CGSize(width: width, height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            for (place, index) in row.indices.enumerated() {
                let x = bounds.minX + CGFloat(place) * (row.tileWidth + spacing)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: row.tileWidth, height: row.height))
            }
            y += row.height + spacing
        }
    }

    /// The most columns whose tiles each hold the widest tile's words on
    /// one line, from those that leave no tile alone on its row.
    private func columns(width: CGFloat, subviews: Subviews) -> Int {
        let count = subviews.count
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let candidates = [count] + [3, 2].filter { $0 < count && !($0 == 3 && count == 4) }
        return candidates.first { columns in
            (width - spacing * CGFloat(columns - 1)) / CGFloat(columns) >= widest
        } ?? 1
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [(indices: Range<Int>, tileWidth: CGFloat, height: CGFloat)] {
        let columns = max(1, columns(width: width, subviews: subviews))
        let tileWidth = max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        return stride(from: 0, to: subviews.count, by: columns).map { start in
            let indices = start..<min(start + columns, subviews.count)
            let height = indices.map { subviews[$0].sizeThatFits(ProposedViewSize(width: tileWidth, height: nil)).height }.max() ?? 0
            return (indices, tileWidth, height)
        }
    }
}
