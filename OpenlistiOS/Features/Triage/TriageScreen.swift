//
//  TriageScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// Triage (mockup 08), a full-screen cover dealing one card at a time from
/// the pass its switch picks, on a dashboard page: the task large on a card
/// washed in its list's colour and as tall as what's on it, the choices on
/// a card under it, the decisions at the thumb, each disc named under it, a
/// segmented bar across the top filling as it goes
/// (docs/design/ios-taste/B.md). On a wide, tall window (an iPad's) the
/// lists and the days stand side by side, as on the Mac, the decisions one
/// cluster right under them, and the whole hand in the middle of the page.
/// The Inbox, oldest first: pick a list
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
    /// More's list picker, for the Inbox card on show.
    @State private var picksList = false
    /// Snooze's own date picker.
    @State private var picksSnooze = false
    /// Bumped as each card is dealt, so it comes in at the top of the page,
    /// not wherever the last one was scrolled to.
    @State private var dealt = 0
    /// The home indicator's room under the page, which the decisions' names
    /// reach into as the dock's tab names do.
    @State private var bottomInset: CGFloat = 0

    /// How tall the page stands without the keyboard, measured, for
    /// centring the bar, the card and its decisions on an iPad.
    @State private var pageHeight: CGFloat = 0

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
        OLScreen(identifier: PhoneRoute.triage(mode).screenIdentifier, mode: .dashboard) {
            if !centres { bar(card: card, reviewed: reviewed, total: total) }
        } content: {
            if centres {
                // On an iPad the progress, the card and its decisions (or
                // the finished pass) are one block in the middle of the
                // page, the card right under the bar that counts it, rather
                // than the bar at the top and the card far below it.
                TriageCentring(height: centredHeight, floor: Self.trayRoom - OLMetrics.screenBottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        bar(card: card, reviewed: reviewed, total: total)
                        hand(card: card, mode: mode, session: session, queue: queue, reviewed: reviewed)
                    }
                    .frame(maxWidth: Self.columnWidth)
                    .frame(maxWidth: .infinity)
                }
            } else {
                hand(card: card, mode: mode, session: session, queue: queue, reviewed: reviewed)
                    .frame(maxWidth: .infinity)
            }
        }
        .environment(\.olScrollToTop, dealt)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !centres {
                // A phone's decisions wait at the thumb on every card, so
                // they stand in the same place whatever the card above them
                // holds.
                Group {
                    if let card {
                        OLActionDock { TriageDecisions(task: card, mode: mode, draft: draft, picksSnooze: $picksSnooze) }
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
        // brings up: the card stays where it was dealt.
        .background {
            Color.clear
                .ignoresSafeArea(.keyboard)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { pageHeight = $0 }
                .accessibilityHidden(true)
        }
        .animation(style.fading(.snappy(duration: 0.3)), value: card?.id)
        .animation(style.fading(.snappy(duration: 0.2)), value: draft)
        .onChange(of: card?.id, initial: true) { old, id in
            draft = TriageDraft()
            if old != id { dealt += 1 }
        }
        // Here rather than on the decisions, which move between the page
        // and the dock.
        .modifier(TriageSheets(card: card, mode: mode, draft: $draft, picksDate: $picksDate,
                               picksList: $picksList, picksSnooze: $picksSnooze))
        .onAppear {
            env.triage.begin()
            env.undatedTriage.begin()
        }
    }

    /// The way out, the pass's progress and where it stands: "1 of 6" as
    /// it goes, "6 of 6" once it's done.
    @ViewBuilder private func bar(card: Block?, reviewed: Int, total: Int) -> some View {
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
    }

    /// The switch, the card and, on an iPad, its decisions right under it;
    /// or the pass done.
    @ViewBuilder private func hand(card: Block?, mode: TriageMode, session: TriageSession, queue: [Block],
                                   reviewed: Int) -> some View {
        @Bindable var navigator = env.navigator
        let centres = centresCard
        VStack(alignment: .leading, spacing: 0) {
            if let card {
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
                if centres {
                    // One cluster right under the choices, where the eye
                    // already is.
                    TriageDecisions(task: card, mode: mode, draft: draft, picksSnooze: $picksSnooze, clustered: true)
                        .padding(.top, Self.handGap)
                }
            } else if centres {
                // As a card was: no switch once the pass is done.
                finished(mode, reviewed: reviewed, tally: session.tally(queue: queue), fills: false) {
                    VStack(spacing: 4) {
                        finishedButton(mode)
                        otherPass(after: mode)
                    }
                    .padding(.top, 8)
                }
            } else {
                finished(mode, reviewed: reviewed, tally: session.tally(queue: queue), fills: true) {
                    otherPass(after: mode)
                }
            }
        }
    }

    /// A wide, tall window, an iPad's: the card dealt in a centred column
    /// with its decisions right under it, rather than a phone's column
    /// stretched with them at the screen's foot, a long way from the card.
    private var centresCard: Bool {
        widthClass == .regular && heightClass == .regular
    }

    /// The room an iPad's bar, card and decisions are centred in: the page
    /// without the keyboard, less the screen's margins above and below.
    private var centredHeight: CGFloat {
        guard pageHeight > 0 else { return 0 }
        return max(0, pageHeight - OLMetrics.screenTop - OLMetrics.screenBottom)
    }

    /// Between the choices and the decisions under them.
    static let handGap: CGFloat = 20

    /// The column a card is dealt in on a wide window: the page's paper,
    /// room for the lists and the days side by side.
    static let columnWidth: CGFloat = OLMetrics.paperWidth

    /// The tray's place at the foot of the screen: a message 56 high, 76
    /// above the bottom edge of the safe area, and a little air.
    static let trayRoom: CGFloat = 148

    /// The dock's fade over the page above it.
    private static let dockFade: CGFloat = 16

    /// Closes triage: the cover it's in, or, shown as a page of the window,
    /// back to the page it came from.
    private func close() {
        if env.navigator.cover == .triage { env.navigator.dismissCover() } else { dismiss() }
    }

    /// The card on show. A No date card's days date it at once.
    private func cardView(_ card: Block, mode: TriageMode) -> some View {
        Group {
            switch mode {
            case .inbox:
                TriageCard(task: card, now: env.now, draft: $draft, picksDate: $picksDate, picksList: $picksList)
            case .undated:
                UndatedTriageCard(task: card, now: env.now, picksDate: $picksDate) {
                    TriageDecider(env: env, mode: .undated).date(card, on: $0)
                }
            }
        }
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

/// An Inbox card: the task, and where and when it goes.
struct TriageCard: View {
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
        let picked = library.list(draft.listID)
        VStack(alignment: .leading, spacing: OLMetrics.cardGap) {
            // A plain card until a list is picked, then faintly washed in
            // that list's own colour, its emoji in the Inbox's tray's
            // place: the card becomes where it's going.
            TriageTaskCard(accent: picked?.accent.hex) {
                TriageCardHeader(task: task, icon: picked?.icon, words: CompactText.captured(task.createdAt, now: now))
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
/// waited, one quiet line in the secondary ink ("🏔 Weekend in Kyoto · 3
/// days ago"), the list's emoji first and the Inbox's tray before a list is
/// picked; and Details, which opens the task's page over triage, Back
/// returning to the card. Not the list's colour, nor capitals: the wash says
/// which list, and the title is the card's voice. At the accessibility
/// sizes it wraps as a sentence does, back to the card's edge under the
/// emoji. The whole screen is triage, so the card doesn't name its pass
/// again; the picker above does.
private struct TriageCardHeader: View {
    let task: Block
    /// The list's emoji (or, from older data, its symbol's name); nil for
    /// the Inbox's tray.
    let icon: String?
    let words: String
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .center) {
            Text("\(glyph)\u{00A0}\u{00A0}\(words)")
                .font(OLFont.meta.weight(.medium))
                .foregroundStyle(OL.muted)
                // Whole at the accessibility sizes, where two lines can't
                // hold a list's path and the age.
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(words)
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

    /// The emoji as the words' first character, so a second line starts
    /// under it rather than indented past it.
    private var glyph: Text {
        guard let icon else { return Text(Image(systemName: "tray")) }
        if ListIcon.isSymbolName(icon) { return Text(Image(systemName: icon)) }
        return Text(icon.isEmpty ? "📋" : icon)
    }
}

/// The card the task is on, which is the screen's subject: the page's own
/// card, faintly washed from its top in the list's colour (`accent`) as a
/// list's page is (`OLListWash`), the header at its top and the title,
/// large, at its foot, as a poster sets its name. With no list yet (an
/// Inbox card before one is picked) it's a plain card: colour only where it
/// says something. Its words are ink and secondary ink, which read on any
/// wash.
private struct TriageTaskCard<Header: View, Title: View>: View {
    var accent: UInt32?
    @ViewBuilder var header: Header
    @ViewBuilder var title: Title

    init(accent: UInt32?, @ViewBuilder header: () -> Header, @ViewBuilder title: () -> Title) {
        self.accent = accent
        self.header = header()
        self.title = title()
    }

    var body: some View {
        // As tall as what's on it, no taller: an empty poster is room the
        // choices and decisions under it should have.
        VStack(alignment: .leading, spacing: 0) {
            header
            // One block: the title and its facts, 24 pt under the header.
            VStack(alignment: .leading, spacing: 0) { title }
                .padding(.top, 24)
        }
        .padding(OLMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                if let accent { TriageWash(hex: accent).id(accent).transition(.opacity) }
            }
        }
        .olCard()
    }
}

/// A list's colour over a triage card, as its page's header wears it: a
/// faint tint at the card's top at the list page's own strength
/// (`OLListWash.strength`, one value for both), eased out to nothing at its
/// foot, so the card reads as tinted, not filled. Everything on it is ink.
struct TriageWash: View {
    let hex: UInt32

    static var strength: Double { OLListWash.strength }

    var body: some View {
        let color = OLColorPair.color(hex)
        LinearGradient(stops: [.init(color: color.opacity(Self.strength), location: 0),
                               .init(color: color.opacity(Self.strength * 0.55), location: 0.4),
                               .init(color: color.opacity(Self.strength * 0.18), location: 0.75),
                               .init(color: color.opacity(0), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
            // The task washed in its list's own colour.
            TriageTaskCard(accent: list?.accent.hex) {
                // "🏡 Home · 4 days ago": a nested list by its path.
                TriageCardHeader(task: task, icon: list?.icon ?? "",
                                 words: [ListsTaskOverview.source(of: task, in: library), CompactText.ago(task.createdAt, now: now)]
                                    .compactMap(\.self).joined(separator: " · "))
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
/// reviewed, filling as it appears, the serif title, then a line of how
/// many each kind of decision took (`TriageTallyLine`). With nothing
/// reviewed, the ring holds a tick and a line says why there was nothing
/// to do.
struct TriageFinished<Accessory: View>: View {
    let title: String
    var message: String?
    let reviewed: Int
    let tally: [(decision: TriageSession.Decision, count: Int)]
    /// Whether it centres itself in what the page leaves it; false where
    /// it stands at the top with its action under it.
    var fills = true
    /// Under the tally: the action on a wide window, the other pass.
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
                TriageTallyLine(tally: tally)
            }
            accessory
        }
        .padding(.vertical, 24)
    }
}

/// What each decision of a pass took, as one line in the manner of the
/// Inbox's age legend: each decision's glyph, its count in ink and its word
/// in grey ("1 filed  1 done  2 in Trash"), centred, and the decisions none
/// took left out. Six small figures don't need a card each. It wraps
/// between entries, never inside one. VoiceOver hears it as one line:
/// "1 filed, 1 done, 2 in Trash".
struct TriageTallyLine: View {
    let tally: [(decision: TriageSession.Decision, count: Int)]

    var body: some View {
        let entries = tally.map { entry in
            let glyph = Text(Image(systemName: entry.decision.symbol)).foregroundStyle(tint(entry.decision))
            let count = Text(entry.count.formatted()).fontWeight(.semibold).foregroundStyle(OL.ink).monospacedDigit()
            // No break inside an entry: the glyph, count and word stay together.
            let word = entry.decision.phrase.replacingOccurrences(of: " ", with: "\u{00A0}")
            return Text("\(glyph)\u{00A0}\(count)\u{00A0}\(word)")
        }
        entries.dropFirst().reduce(entries.first ?? Text("")) { line, entry in Text("\(line)\u{2002}\u{2002}\(entry)") }
            .font(OLFont.note)
            .foregroundStyle(OL.muted)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tally.map { "\($0.count) \($0.decision.phrase)" }.joined(separator: ", "))
            .accessibilityIdentifier("triage.tally")
    }

    /// The done tick in the status green, the rest in grey.
    private func tint(_ decision: TriageSession.Decision) -> Color {
        decision == .done ? OL.success : OL.muted
    }
}

/// Its one subview centred in `height`, keeping `floor` free under it
/// where it can: an iPad's triage hand in the middle of the page, lifted
/// only as far as it must be to keep the tray's place under its decisions
/// clear, and as tall as it is where it's taller than the page, to scroll.
private struct TriageCentring: Layout {
    let height: CGFloat
    let floor: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: proposal.width ?? size.width, height: max(height, size.height + floor))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        let free = bounds.height - size.height
        let top = max(0, min(free / 2, free - floor))
        subview.place(at: CGPoint(x: bounds.minX, y: bounds.minY + top),
                      proposal: ProposedViewSize(width: bounds.width, height: size.height))
    }
}
