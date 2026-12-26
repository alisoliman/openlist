//
//  NextMeeting.swift
//  openlist
//
//  Meeting notes on the Mac (MacMeeting): Record Meeting listens on this
//  Mac, with a small indicator of the time it has run and Stop; the notes
//  Apple Intelligence makes from it become a document waiting in the Inbox,
//  drawn as the artboard's page.
//

import AppKit
import SwiftData
import SwiftUI

/// A meeting being recorded and made into notes, from the menu bar, the
/// File menu or ⌘K. The engine is `MeetingRecorder`; this names the meeting
/// after the calendar's event under way, and saves what it makes.
@Observable
@MainActor
final class NXMeetingSession {
    enum Phase: Equatable {
        case idle
        case starting
        case recording(since: Date)
        case summarising
        case failed(String)
        /// The microphone is off for Openlist: "Openlist can't hear you",
        /// with Open Settings.
        case microphoneOff
    }

    @ObservationIgnored private weak var workbench: Workbench?
    @ObservationIgnored private(set) lazy var recorder = MeetingRecorder()
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) private var quitObserver: NSObjectProtocol?
    private(set) var phase: Phase = .idle
    /// Notes that couldn't be saved, kept for Retry rather than lost.
    private(set) var unsaved: MeetingNotes?
    /// What saves the notes; a stand-in for checks.
    @ObservationIgnored var saveNotes: ((MeetingNotes) -> TaskList?)?
    /// What starts the recorder, named; a stand-in for checks.
    @ObservationIgnored var startRecorder: ((String?) -> Void)?

    init(workbench: Workbench) {
        self.workbench = workbench
        // Quitting stops the microphone; a recording can't outlive the app.
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                                              queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopForQuit() }
        }
    }

    deinit {
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
    }

    /// There's no time to summarise, but the words so far are kept.
    func stopForQuit() {
        guard isActive else { return }
        watcher?.cancel()
        let notes = recorder.stopNow()
        phase = .idle
        if let notes { save(notes) }
    }

    var isActive: Bool {
        switch phase {
        case .idle, .failed, .microphoneOff: false
        default: true
        }
    }

    /// Record Meeting: listens until Stop, named after the event under way.
    func start(now: Date = .now) {
        guard !isActive, let workbench else { return }
        let title = Self.eventUnderWay(workbench.calendar.externalCalendars
            .busyTimes(in: DateInterval(start: now.addingTimeInterval(-6 * 3600), end: now.addingTimeInterval(3600))), at: now)?.title
        // A new recording: an earlier one's unsaved notes go with its failure.
        unsaved = nil
        phase = .starting
        if let startRecorder { return startRecorder(title) }
        recorder.start(title: title)
        watch()
    }

    /// Stop: the notes are made, then saved to the Inbox.
    func stop() { recorder.stop() }

    /// Throws the recording away.
    func cancel() {
        recorder.cancel()
        watcher?.cancel()
        phase = .idle
    }

    /// Puts a failure away; notes that couldn't be saved go with it.
    func dismissFailure() {
        switch phase {
        case .failed, .microphoneOff: break
        default: return
        }
        unsaved = nil
        phase = .idle
    }

    /// Tries again to save notes that couldn't be.
    func retrySave() {
        guard let notes = unsaved else { return }
        save(notes)
    }

    /// The meeting on the calendar now: the one that started last, not busy
    /// time with no title of its own, nor a day-long hold.
    static func eventUnderWay(_ busy: [FixedBusyTime], at now: Date) -> FixedBusyTime? {
        busy.filter { $0.start <= now && now < $0.end && !$0.isBusyOnly && !$0.isAllDayHold && !$0.title.isEmpty }
            .max { $0.start < $1.start }
    }

    /// Saves finished notes as a meeting document in the Inbox and says so,
    /// with Open.
    func save(_ notes: MeetingNotes) {
        guard let workbench else { return }
        let store = workbench.store
        guard let list = (saveNotes ?? { store.createMeeting(from: $0, deviceID: store.calendarDeviceID) })(notes) else {
            // Kept, for Retry: the recording is never made again.
            unsaved = notes
            phase = .failed("The meeting's notes could not be saved.")
            return
        }
        unsaved = nil
        phase = .idle
        workbench.showTray("Meeting notes in Inbox · \(list.displayTitle)", icon: "waveform", tone: .neutral,
                           destination: TrayDestination(label: "Open", route: .list(list.id)))
    }

    /// Follows the recorder until its notes are made or it fails.
    private func watch() {
        watcher?.cancel()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                switch recorder.state {
                case .preparing: phase = .starting
                case .recording:
                    if case .recording = phase {} else {
                        phase = .recording(since: recorder.listener.listeningSince ?? .now)
                    }
                case .summarising: phase = .summarising
                case let .finished(notes):
                    let endedEarly = recorder.listener.endedEarly
                    save(notes)
                    recorder.cancel()
                    if endedEarly, phase == .idle { phase = .failed("Recording stopped early. Notes so far are in Inbox.") }
                    return
                case let .failed(failure):
                    phase = failure == .microphoneDenied ? .microphoneOff : .failed(failure.message)
                    return
                case .idle:
                    phase = .idle
                    return
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    #if DEBUG
    /// A review session's recording, without the microphone.
    func review(_ phase: Phase) { self.phase = phase }
    #endif
}

// MARK: - The indicator

/// Over the window while a meeting records: a pulsing dot, the time it has
/// run, rolling, and Stop; then "Summarising" while the notes are made.
struct NXMeetingIndicator: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style

    var body: some View {
        let session = env.workbench.meeting
        ZStack {
            if session.phase != .idle {
                content(session)
                    .transition(NXMotion.transition(.move(edge: .top).combined(with: .opacity), style))
            }
        }
        .animation(NXMotion.panel(style), value: session.phase == .idle)
        .padding(.top, 50)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func content(_ session: NXMeetingSession) -> some View {
        HStack(spacing: 10) {
            switch session.phase {
            case .idle:
                EmptyView()
            case .starting:
                NXRecordingDot(pulsing: false)
                Text("Starting to record…").font(.system(size: NXType.body, weight: .semibold))
            case let .recording(since):
                NXRecordingDot(pulsing: true)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("Recording · " + Pomodoro.clock(max(0, context.now.timeIntervalSince(since)).rounded(.down)))
                        .font(.system(size: NXType.body, weight: .semibold).monospacedDigit())
                        .contentTransition(NXMotion.number(style))
                        .animation(NXMotion.state(style), value: Int(context.now.timeIntervalSince(since)))
                }
                Button("Stop") { session.stop() }
                    .font(.system(size: NXType.callout, weight: .semibold))
                    .buttonStyle(NXHoverButtonStyle(hover: NX.primaryButtonHover, rest: NX.primaryButton, radius: 14,
                                                    padding: EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12),
                                                    foreground: NX.onPrimary, hoverForeground: NX.onPrimary))
                    .help("Stop and make the notes")
                Button { session.cancel() } label: {
                    Image(systemName: "xmark").font(.system(size: NXGlyph.check, weight: .bold))
                }
                .buttonStyle(NXIconButtonStyle(size: 24, radius: 12))
                .help("Throw the recording away")
                .accessibilityLabel("Discard recording")
            case .summarising:
                Image(systemName: "sparkle").font(.system(size: NXGlyph.chip, weight: .semibold))
                    .symbolEffect(.pulse, isActive: style.slides)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Summarising on this Mac…").font(.system(size: NXType.body, weight: .semibold))
                    NXIndeterminateBar().frame(width: 140, height: 3)
                }
            case .microphoneOff:
                Image(systemName: "mic.slash").font(.system(size: NXGlyph.chip, weight: .semibold))
                    .foregroundStyle(NX.textSecondary)
                    .accessibilityHidden(true)
                Text(StateWords.micOffTitle).font(.system(size: NXType.body, weight: .semibold))
                Button(StateWords.openSettings) {
                    if let url = NXMicOffCard.settingsURL { NSWorkspace.shared.open(url) }
                    session.dismissFailure()
                }
                .font(.system(size: NXType.callout, weight: .semibold))
                .buttonStyle(NXHoverButtonStyle(hover: NX.primaryButtonHover, rest: NX.primaryButton, radius: 14,
                                                padding: EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12),
                                                foreground: NX.onPrimary, hoverForeground: NX.onPrimary))
                .help("Open Privacy & Security › Microphone in System Settings")
                Button { session.dismissFailure() } label: {
                    Image(systemName: "xmark").font(.system(size: NXGlyph.check, weight: .bold))
                }
                .buttonStyle(NXIconButtonStyle(size: 24, radius: 12))
                .accessibilityLabel("Dismiss")
            case let .failed(message):
                Image(systemName: "exclamationmark.circle").font(.system(size: NXGlyph.chip, weight: .semibold))
                    .foregroundStyle(NX.deadline)
                Text(message).font(.system(size: NXType.body, weight: .semibold))
                if session.unsaved != nil {
                    Button("Retry") { session.retrySave() }
                        .font(.system(size: NXType.callout, weight: .semibold))
                        .buttonStyle(NXHoverButtonStyle(hover: NX.primaryButtonHover, rest: NX.primaryButton, radius: 14,
                                                        padding: EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12),
                                                        foreground: NX.onPrimary, hoverForeground: NX.onPrimary))
                        .help("Try saving the notes again")
                }
                Button { session.dismissFailure() } label: {
                    Image(systemName: "xmark").font(.system(size: NXGlyph.check, weight: .bold))
                }
                .buttonStyle(NXIconButtonStyle(size: 24, radius: 12))
                .accessibilityLabel("Dismiss")
            }
        }
        .foregroundStyle(NX.ink)
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 40)
        .nxGlass(radius: 20)
        .animation(NXMotion.state(style), value: session.phase)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Meeting recording")
    }
}

/// The recording dot: red, its glow pulsing while it records; still with
/// Reduce Motion.
private struct NXRecordingDot: View {
    @Environment(\.nextStyle) private var style
    let pulsing: Bool
    @State private var beat = false

    var body: some View {
        Circle().fill(NX.deadline)
            .frame(width: 9, height: 9)
            .background {
                Circle().fill(NX.deadline.opacity(0.3))
                    .scaleEffect(beat && pulsing && style.slides ? 2.2 : 1)
                    .opacity(beat && pulsing && style.slides ? 0 : 1)
            }
            .onAppear {
                guard pulsing, style.slides else { return }
                withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { beat = true }
            }
            .accessibilityHidden(true)
    }
}

/// Progress with no end known yet: a short ink run sliding along its track.
private struct NXIndeterminateBar: View {
    @Environment(\.nextStyle) private var style

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !style.slides)) { context in
            GeometryReader { geo in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                ZStack(alignment: .leading) {
                    Capsule().fill(NX.ink(0.1))
                    Capsule().fill(NX.ink)
                        .frame(width: geo.size.width * 0.35)
                        .offset(x: style.slides ? (geo.size.width * 1.35) * phase - geo.size.width * 0.35 : geo.size.width * 0.32)
                }
                .clipShape(Capsule())
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - The page

/// A meeting's notes as MacMeeting draws them: "Meeting · 32 min ·
/// recorded on this Mac · in Inbox", the title, Summary, the action items
/// with their days and a File each, Your notes, and the transcript folded
/// away.
struct NXMeetingPage: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let list: TaskList
    @State private var showsTranscript = false
    @State private var notes = SyncedTextDraft()
    @State private var notesLoadedFor: UUID?
    @FocusState private var writing: Bool

    var body: some View {
        let store = env.store
        let items = store.meetingActionItems(of: list)
        NXPageScroll(rowIDs: items.map(\.id), topMargin: NXShellMetrics.taskPageTop) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 0).id(ContentReveal.Anchor.pageHeader)
                // MacMeeting's eyebrow says where the notes wait; the Inbox's
                // card for them files them.
                Text(list.meeting?.eyebrow(thisDevice: store.calendarDeviceID, waitsInInbox: list.waitsInInbox) ?? "Meeting")
                    .font(.system(size: NXType.body))
                    .foregroundStyle(NX.textSecondary)
                Text(list.displayTitle)
                    .font(.system(size: NXType.pageTitle, weight: .bold))
                    .kerning(-NXType.pageTitle * 0.025)
                    .foregroundStyle(NX.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6 + NXShellMetrics.titleOffset)
                    .padding(.bottom, NXShellMetrics.titleOffset)
                    .accessibilityAddTraits(.isHeader)
                if !list.summary.isEmpty {
                    heading("Summary").padding(.top, 28)
                    prose(list.summary)
                }
                if !items.isEmpty {
                    heading("Action items").padding(.top, 26)
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, task in
                            NXMeetingActionRow(task: task, index: index)
                                .transition(NXMotion.transition(.asymmetric(insertion: .opacity,
                                                                             removal: .opacity.combined(with: .offset(x: -48))), style))
                        }
                    }
                    .frame(maxWidth: 760, alignment: .leading)
                    .animation(NXMotion.state(style), value: items.map(\.id))
                }
                heading("Your notes").padding(.top, 26)
                TextField("Add your notes", text: $notes.value, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: NXType.row))
                    .lineSpacing(NXType.row * 0.6 - (NX.lineHeight(NXType.row) - NXType.row))
                    .foregroundStyle(NX.textStrong)
                    .focused($writing)
                    .frame(maxWidth: 640, alignment: .leading)
                    .onSubmit { saveNotes() }
                    .onChange(of: writing) { _, isWriting in if !isWriting { saveNotes() } }
                transcript
                    .padding(.top, 20)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, NXShellMetrics.pageSide)
        }
        .modifier(NXPageEntrance())
        .onAppear(perform: loadNotes)
        // Notes not being edited here follow what another device or an agent writes.
        .onChange(of: savedNotes(of: list)) { _, text in notes.receive(text) }
        // Moving to another meeting's notes keeps what was written in this one's.
        .onChange(of: list.id) { _, _ in
            saveNotes()
            loadNotes()
        }
        .onDisappear { saveNotes() }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.system(size: NXType.title, weight: .semibold))
            .foregroundStyle(NX.ink)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func prose(_ text: String) -> some View {
        Text(text)
            .font(.system(size: NXType.row))
            .lineSpacing(NXType.row * 0.6 - (NX.lineHeight(NXType.row) - NXType.row))
            .foregroundStyle(NX.textStrong)
            .textSelection(.enabled)
            .frame(maxWidth: 640, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var transcript: some View {
        let paragraphs = env.store.meetingTranscript(of: list)
        if !paragraphs.isEmpty {
            Button { showsTranscript.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "doc.plaintext").font(.system(size: NXGlyph.chip))
                    Text("Transcript").font(.system(size: NXType.subhead))
                    Image(systemName: "chevron.right").font(.system(size: NXGlyph.disclosure, weight: .bold))
                        .rotationEffect(.degrees(showsTranscript ? 90 : 0))
                }
                .foregroundStyle(NX.ink)
                .contentShape(Rectangle())
            }
            .buttonStyle(NXPressable())
            .accessibilityValue(showsTranscript ? "Expanded" : "Collapsed")
            .animation(NXMotion.state(style), value: showsTranscript)
            if showsTranscript {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(paragraphs) { paragraph in
                        Text(paragraph.text)
                            .font(.system(size: NXType.subhead))
                            .foregroundStyle(NX.textSecondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(.top, 12)
                .transition(NXMotion.transition(.opacity.combined(with: .offset(y: -6)), style))
            }
        }
    }

    private func savedNotes(of meeting: TaskList) -> String {
        env.store.meetingNotesBlocks(of: meeting).map(\.text).joined(separator: "\n")
    }

    private func loadNotes() {
        notesLoadedFor = list.id
        notes.reset(to: savedNotes(of: list))
    }

    /// What was written goes back into the notes it was loaded from, a
    /// meeting switched away from included. Notes only read are left alone:
    /// they may have changed since on another device.
    private func saveNotes() {
        guard let id = notesLoadedFor, let meeting = env.store.list(id: id) else { return }
        if let edited = notes.editedValue(normalize: { $0.trimmingCharacters(in: .whitespacesAndNewlines) }) {
            env.store.setMeetingNotes(edited, of: meeting)
        }
        notes.reset(to: savedNotes(of: meeting))
    }
}

/// An action item: its ring, title, day and File, which sends it to a list.
private struct NXMeetingActionRow: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    let task: Block
    let index: Int
    @State private var hovering = false
    @State private var arrived = false

    var body: some View {
        let workbench = env.workbench
        HStack(spacing: 12) {
            NXCheckbox(filled: task.isCompleted, closing: workbench.closing[task.id],
                       title: task.displayTitle, size: 18) {
                workbench.toggle(task.id)
            }
            NXStrikeText(text: task.displayTitle, struck: task.isCompleted, closing: false, dimmed: task.isCompleted,
                         size: NXType.row, dimmedColor: NX.textSecondary, strikeColor: NX.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let due = task.dueDate {
                Text(task.when.label(now: .now))
                    .font(.system(size: NXType.body))
                    .foregroundStyle(NX.textSecondary)
                    .accessibilityLabel("Due \(due.formatted(.dateTime.weekday(.wide).day().month(.wide)))")
            }
            Menu {
                ForEach(library.lists.filter { !$0.isSystemInbox && $0.id != task.listID && !$0.waitsInInbox }) { list in
                    Button(list.displayTitle) {
                        withAnimation(NXMotion.state(style)) { env.store.moveToList(task, list: list) }
                        env.store.save()
                        workbench.showTray("Filed in \(list.displayTitle)", icon: "folder", tone: .neutral)
                    }
                }
            } label: {
                Image(systemName: "folder").font(.system(size: NXGlyph.row))
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(NXIconButtonStyle(size: 30, radius: 9))
            .fixedSize()
            .help("File")
            .accessibilityLabel("File")
        }
        .frame(height: 44)
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .background(hovering ? NX.rowHover : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(NXMotion.hover, value: hovering)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { workbench.click(task.id, command: NXModifiers.command, shift: NXModifiers.shift) }
        .contextMenu { NXTaskMenu(ids: workbench.menuTargets(for: task.id), surface: .meeting) }
        .modifier(NXDatePanelAnchorReport(anchor: NXDatePanelAnchor.row(task.id)))
        // The action items arrive one after another.
        .opacity(arrived ? 1 : 0)
        .offset(y: arrived || !style.slides ? 0 : 6)
        .onAppear {
            withAnimation((style.slides ? NXMotion.smooth : NXMotion.fade).delay(Double(index) * 0.09)) { arrived = true }
        }
        .accessibilityElement(children: .contain)
        .id(task.id)
    }
}

/// File for a meeting's notes waiting in the Inbox: into a list, as one of
/// its pages, or as a list of its own.
struct NXMeetingFileMenu: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let list: TaskList

    var body: some View {
        Menu {
            Button("Keep as a List") { file(under: nil) }
            Divider()
            ForEach(library.lists.filter { !$0.isSystemInbox && $0.id != list.id && !$0.waitsInInbox }) { parent in
                Button(parent.displayTitle) { file(under: parent) }
            }
        } label: {
            Text("File").font(.system(size: NXType.body, weight: .semibold))
                .foregroundStyle(NX.ink)
                .frame(height: 32)
                .padding(.horizontal, 14)
                .background(NX.ink(0.06), in: Capsule())
                .contentShape(Capsule())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(NXPressable(.dim))
        .fixedSize()
        .help("File these notes")
    }

    private func file(under parent: TaskList?) { env.workbench.fileMeeting(list, under: parent) }
}

extension Workbench {
    /// Files a meeting's notes waiting in the Inbox into `parent`, as one of
    /// its pages, or as a list of its own, and says so.
    func fileMeeting(_ list: TaskList, under parent: TaskList?) {
        let title = list.displayTitle
        guard store.fileMeeting(list, under: parent) else { return }
        showTray(parent.map { "Filed “\(title)” in \($0.displayTitle)" } ?? "“\(title)” is a list of its own",
                 icon: "folder", tone: .neutral)
    }
}

// MARK: - In the Inbox

/// Meetings' notes waiting in the Inbox, each a card until it's filed:
/// "Meeting · 32 min · recorded on this Mac", its title, the summary, how
/// many action items, File and Open.
struct NXMeetingInboxCards: View {
    @Environment(\.nextStyle) private var style
    @Query(filter: TaskList.availablePredicate) private var lists: [TaskList]

    var body: some View {
        let waiting = lists.filter(\.waitsInInbox)
            .sorted { ($0.inboxWaitingSince ?? .distantPast) > ($1.inboxWaitingSince ?? .distantPast) }
        VStack(alignment: .leading, spacing: 10) {
            ForEach(waiting) { list in
                NXMeetingInboxCard(list: list)
                    // Filed, it leaves toward its list.
                    .transition(NXMotion.transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: -8)),
                                                                 removal: .opacity.combined(with: .offset(x: -60))), style))
            }
        }
        .padding(.top, waiting.isEmpty ? 0 : 26)
        .animation(NXMotion.state(style), value: waiting.map(\.id))
    }
}

private struct NXMeetingInboxCard: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let list: TaskList
    @State private var hovering = false

    var body: some View {
        let store = env.store
        let items = store.meetingActionItems(of: list).count
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "waveform").font(.system(size: NXGlyph.chip, weight: .medium))
                Text(list.meeting?.eyebrow(thisDevice: store.calendarDeviceID, waitsInInbox: false) ?? "Meeting")
            }
            .font(.system(size: NXType.callout))
            .foregroundStyle(NX.textSecondary)
            Text(list.displayTitle)
                .font(.system(size: NXType.title, weight: .semibold))
                .foregroundStyle(NX.ink)
                .padding(.top, 6)
            if !list.summary.isEmpty {
                Text(list.summary)
                    .font(.system(size: NXType.subhead))
                    .foregroundStyle(NX.textSecondary)
                    .lineLimit(2)
                    .padding(.top, 4)
            }
            HStack(spacing: 8) {
                Text(items == 1 ? "1 action item" : "\(items) action items")
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textSecondary)
                    .contentTransition(NXMotion.number(style))
                Spacer(minLength: 8)
                NXMeetingFileMenu(list: list)
                Button { env.workbench.go(.list(list.id)) } label: {
                    Text("Open").font(.system(size: NXType.body, weight: .semibold)).foregroundStyle(NX.onPrimary)
                        .frame(height: 32).padding(.horizontal, 16)
                        .background(NX.primaryButton, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(NXPressable(.lift))
                .help("Open the meeting's notes")
            }
            .padding(.top, 14)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NX.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: NX.edgeShadow, radius: 1, y: 1)
        .shadow(color: NX.raisedShadow.opacity(hovering ? 0.7 : 0.35), radius: hovering ? 18 : 12, y: hovering ? 12 : 8)
        .animation(NXMotion.hover, value: hovering)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { env.workbench.go(.list(list.id)) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Meeting notes, \(list.displayTitle)")
    }
}
