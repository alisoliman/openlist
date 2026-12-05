//
//  TodayScheduleCard.swift
//  OpenlistiOS
//

import SwiftUI

/// Today's Now card: what's under way, the work in hand first with its
/// Start, Resume or Working button, and what comes next today, meetings
/// included (`TodayNowNext`, read from the Mac's `TodaySchedule`). The first
/// line carries the screen's weight after its hero (`OLNowLead`): a module
/// label, the title at title 2, its time as a figure, and the work's button
/// as the screen's one filled primary action; the lines after it stay quiet. A
/// session's line opens its task and a long press gives its menu; a
/// meeting's long press shows its details. Under the lines, quiet notes: the
/// tasks for today with no time yet, which Fit into calendar gives a slot,
/// and a calendar to connect. On Today a chevron folds the card to its
/// first line, what's on now or next and when, and a tap on that line opens
/// it again. On Work the card is the page's one hero: the work in hand,
/// then `footer` (the minutes worked today over the day's strip) under a
/// hairline.
struct TodayScheduleCard<Footer: View>: View {
    let schedule: TodaySchedule
    let work: PhoneWork
    let now: Date
    /// Today's tasks with no time yet, for Fit into calendar.
    var toPlan: [Block] = []
    /// The notes under the lines, and the card when it has no line: off on
    /// the Work tab, which plans nothing.
    var showsNotes = true
    /// Only the work in hand, no next or meeting lines: the Work tab's
    /// card, whose queue below lists what comes next.
    var showsOnlyWork = false
    /// The chevron that folds the card to one line, which stays folded
    /// across launches: Today's card has it; the Work tab's, one line
    /// already, stays open.
    var folds = false
    var cardShadow: OLShadow = .softCard
    /// Drawn at the card's foot, under the lines: Work's day so far.
    @ViewBuilder var footer: Footer
    @AppStorage(Self.foldedKey, store: ReviewSession.defaults) private var storedFold = false
    /// The fold as last set here, ahead of the stored one: a stored value's
    /// change doesn't carry its animation, a state's does.
    @State private var folded: Bool?
    /// VoiceOver on the fold, where it goes once the folded line it was on
    /// opens and goes away.
    @AccessibilityFocusState private var onFold: Bool
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Where Today keeps the card folded.
    static var foldedKey: String { "phone.today.scheduleFolded" }

    init(schedule: TodaySchedule, work: PhoneWork, now: Date, toPlan: [Block] = [], showsNotes: Bool = true,
         showsOnlyWork: Bool = false, folds: Bool = false, cardShadow: OLShadow = .softCard,
         @ViewBuilder footer: () -> Footer) {
        self.schedule = schedule
        self.work = work
        self.now = now
        self.toPlan = toPlan
        self.showsNotes = showsNotes
        self.showsOnlyWork = showsOnlyWork
        self.folds = folds
        self.cardShadow = cardShadow
        self.footer = footer()
    }

    var body: some View {
        let calendar = env.settings.calendar
        let store = env.store
        let model = lines(TodayNowNext(schedule: schedule, work: work, now: now, calendar: calendar,
                                       task: { store.block(id: $0) }, list: { library.list($0)?.displayTitle }))
        let connection = PhoneSchedule.connection(env.calendar.externalCalendars)
        let isFolded = folds && (folded ?? storedFold)
        let notes = !isFolded && showsNotes && (!toPlan.isEmpty || connection != .connected)
        let hasFooter = Footer.self != EmptyView.self
        if showsNotes || !model.lines.isEmpty || hasFooter {
            OLNowCard(shadow: cardShadow) {
                VStack(alignment: .leading, spacing: 0) {
                    // The top line, folded or not, with the fold beside it;
                    // one fades into the other as the card folds.
                    HStack(alignment: .top, spacing: 0) {
                        ZStack(alignment: .leading) {
                            if isFolded {
                                summary(model)
                            } else if let first = model.lines.first {
                                // Its own, as the lines below are, so a new
                                // first line fades in for the last.
                                line(first, lead: true).id(first.id)
                            } else if let empty = model.emptyText {
                                Text(empty)
                                    .font(OLFont.note)
                                    .foregroundStyle(OL.muted)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .accessibilityIdentifier("today.schedule.empty")
                                    .accessibilityActions { foldAction }
                            }
                        }
                        if folds {
                            OLNowCardFold(isFolded: isFolded) { fold(!isFolded) }
                                .accessibilityFocused($onFold)
                                // Into the card's margin, so the chevron
                                // sits near its edge with a full-size target.
                                .padding(.trailing, -14)
                                .accessibilityIdentifier("today.schedule.fold")
                        }
                    }
                    if !isFolded, model.lines.count > 1 {
                        Rectangle().fill(OL.line).frame(height: 1).padding(.vertical, 4).accessibilityHidden(true)
                        ForEach(model.lines.dropFirst()) { line in
                            self.line(line)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                if notes {
                    Rectangle().fill(OL.line).frame(height: 1).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        if !toPlan.isEmpty {
                            OLNowNote(toPlan.count == 1 ? "1 task has no time yet" : "\(toPlan.count) tasks have no time yet",
                                      actionTitle: "Fit into calendar", identifier: "today.fit") { env.actions.fit(toPlan) }
                                .accessibilityHint(toPlan.count == 1 ? "Finds it a free slot today" : "Finds each a free slot today")
                        }
                        switch connection {
                        case .connected:
                            EmptyView()
                        case .notConnected:
                            OLNowNote("No calendar connected", actionTitle: "Connect", identifier: "today.connect") {
                                PhoneSchedule.connect(env)
                            }
                            .accessibilityHint("Shows your meetings here, and plans around them")
                        case .unavailable:
                            OLNowNote("Calendar access is off", actionTitle: "Settings", identifier: "today.connect") {
                                PhoneSchedule.connect(env)
                            }
                            .accessibilityHint("Opens Settings, where Openlist can be allowed your calendars")
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 4)
                }
                if hasFooter {
                    if !model.lines.isEmpty {
                        Rectangle().fill(OL.line).frame(height: 1).accessibilityHidden(true)
                    }
                    footer
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                        .padding(.bottom, 16)
                }
            }
            .animation(style.animation(.snappy(duration: 0.25)), value: model.lines.map(\.id))
            .olFeedback(.selection, trigger: isFolded)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("today.schedule")
        }
    }

    /// The model with the lines this card shows: the work's alone on Work.
    private func lines(_ model: TodayNowNext) -> TodayNowNext {
        guard showsOnlyWork else { return model }
        var model = model
        model.lines.removeAll { if case .work = $0.kind { false } else { true } }
        return model
    }

    /// The card folded to its first line: what's on now or next and when,
    /// or that nothing is. A tap opens the card again.
    private func summary(_ model: TodayNowNext) -> some View {
        let first = model.lines.first
        let empty = model.emptyText ?? ""
        return Button {
            fold(false)
            onFold = true
        } label: {
            OLNowCardSummary(role: first?.role, title: first?.title ?? empty, time: first?.brief)
                .contentShape(.rect)
        }
        .buttonStyle(OLRowPressStyle())
        .accessibilityLabel(first.map { "\($0.role.label): \($0.title)" } ?? empty)
        .accessibilityValue(first?.brief ?? "")
        .accessibilityHint("Shows the whole schedule")
        .accessibilityIdentifier("today.schedule.summary")
    }

    /// Folds the card or opens it, the page below moving up or down with it,
    /// and keeps it so for the next launch.
    private func fold(_ isFolded: Bool) {
        withAnimation(style.animation(.snappy(duration: 0.3))) { folded = isFolded }
        storedFold = isFolded
    }

    /// A line's VoiceOver action that folds the card, where it folds.
    @ViewBuilder private var foldAction: some View {
        if folds {
            Button("Collapse schedule") { fold(true) }
        }
    }

    @ViewBuilder private func line(_ line: TodayNowNext.Line, lead: Bool = false) -> some View {
        let id = "today.schedule.\(line.role == .next ? "next" : "now")"
        // The list's glyph, as its tasks' rows wear it: the Inbox's tray.
        let list = line.listID.flatMap { library.list($0) }
        let icon = list.map { $0.isSystemInbox ? "tray" : $0.icon }
        let accent = list.map { OLAccentTone.readable($0.displayAccentHex) } ?? OL.muted
        let drawn = Group {
            if lead {
                OLNowLead(role: line.role, label: line.leadLabel, symbol: line.symbol, title: line.title,
                          figure: line.figure, context: line.context, listIcon: icon, listAccent: accent,
                          detail: line.detail, tint: PhoneTab.today.identity.text)
            } else {
                OLNowCardLine(role: line.role, title: line.title, detail: line.detail, listIcon: icon, listAccent: accent)
            }
        }
        switch line.kind {
        case let .work(state):
            let title = state == .working ? "Open Working" : state == .paused ? "Resume" : "Start working"
            let symbol = state == .working ? "timer" : "play.fill"
            if lead {
                // The screen's one primary action, under the line it acts on.
                VStack(alignment: .leading, spacing: 4) {
                    workButton(drawn, id: id)
                    let large = dynamicTypeSize.isAccessibilitySize
                    Button { work.play(env) } label: {
                        // The page sets ink on everything; the fill's words are white.
                        // At the accessibility sizes the capsule is the card's
                        // width and its words keep one line, giving up a
                        // little size before they'd break.
                        Label(title, systemImage: symbol)
                            .foregroundStyle(OL.onAccent)
                            .lineLimit(large ? 1 : nil)
                            .minimumScaleFactor(large ? 0.8 : 1)
                            .frame(maxWidth: large ? .infinity : nil)
                    }
                    .olPrimaryButton(block: large)
                    .padding(.bottom, 10)
                }
            } else {
                HStack(spacing: 10) {
                    workButton(drawn, id: id)
                    OLIconButton(symbol, label: title, kind: .accent, iconSize: 16) { work.play(env) }
                }
            }
        case .session:
            let task = line.taskID.flatMap { env.store.block(id: $0) }
            Button { if let id = line.taskID { env.navigator.open(.taskDetail(id)) } } label: { drawn }
                .buttonStyle(OLRowPressStyle())
                .contextMenu { if let task { PhoneTaskMenu(task: task) } }
                .accessibilityHint("Opens the task")
                .accessibilityActions { foldAction }
                .accessibilityIdentifier(id)
        case .meeting:
            if let meeting = line.meeting {
                drawn
                    .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contextMenu {
                        Button("Show in Timeline", systemImage: "calendar.day.timeline.left") {
                            env.navigator.openTimeline(on: nil)
                        }
                        Button("Open in Calendar", systemImage: "calendar") { openCalendar(at: meeting.start) }
                    } preview: {
                        OLMeetingDetails(title: meeting.title, start: meeting.start, end: meeting.end,
                                         location: meeting.place, calendarTitle: meeting.calendarTitle, now: now,
                                         calendar: env.settings.calendar)
                    }
                    .accessibilityValue([line.detail, meeting.calendarTitle.map { "\($0) calendar" }]
                        .compactMap(\.self).joined(separator: ", "))
                    .accessibilityAction(named: "Show in Timeline") { env.navigator.openTimeline(on: nil) }
                    .accessibilityActions { foldAction }
                    .accessibilityIdentifier(id)
            }
        }
    }

    /// The work's line, which opens Working.
    private func workButton(_ drawn: some View, id: String) -> some View {
        Button { env.navigator.open(.working) } label: { drawn }
            .buttonStyle(OLRowPressStyle())
            .accessibilityHint("Opens Working")
            .accessibilityActions { foldAction }
            .accessibilityIdentifier(id)
    }

    private func openCalendar(at date: Date) {
        if let url = PhoneSchedule.calendarApp(at: date) { openURL(url) }
    }
}

extension TodayScheduleCard where Footer == EmptyView {
    init(schedule: TodaySchedule, work: PhoneWork, now: Date, toPlan: [Block] = [], showsNotes: Bool = true,
         showsOnlyWork: Bool = false, folds: Bool = false, cardShadow: OLShadow = .softCard) {
        self.init(schedule: schedule, work: work, now: now, toPlan: toPlan, showsNotes: showsNotes,
                  showsOnlyWork: showsOnlyWork, folds: folds, cardShadow: cardShadow) { EmptyView() }
    }
}
