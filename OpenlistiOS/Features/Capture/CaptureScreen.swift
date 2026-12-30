//
//  CaptureScreen.swift
//  OpenlistiOS
//

import SwiftUI
import UIKit

/// New task (`PhoneCapture`): a sheet docked on the keyboard. The title
/// field washes what it recognises as it's typed: a day or time in the
/// ink's wash, an `@list` in its list's colour, completed from the chips
/// that come in under it ("Home", "Home office"); under the field the line
/// it understood ("Monday 7 December, 09:00"). The toolbar sets the date
/// (the date sheet, in place), the list, a label, the flag and a note; the
/// mic opens voice, and the ink ✓ adds and closes. Return adds and keeps the
/// sheet for the next task, saying what it added with Undo. Lines pasted at
/// once are a task each, waiting as rows. What's typed outlives the sheet:
/// something else taking the screen keeps it for the next Capture
/// (`PhoneNavigator.captureDraft`), and swiping it away asks first.
struct CaptureScreen: View {
    let request: CaptureRequest
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var text = ""
    @State private var listID: UUID?
    @State private var labelID: UUID?
    @State private var dueDate = CaptureDueDate.automatic
    @State private var deadline: Date?
    @State private var draftDay: CaptureDraft.DefaultDay?
    // The keyboard may still be leaving as the calendar opens. Give each
    // view its own height so an outgoing field can't shrink the calendar.
    @State private var captureHeight: CGFloat = 236
    @State private var datePanelHeight: CGFloat?
    private var showsDatePanel: Bool { datePanelHeight != nil }
    @State private var confirmsDiscard = false
    /// Added or discarded: nothing is left to keep for later.
    @State private var isFinished = false
    /// Every list, found by name, for the toolbar's list button.
    @State private var picksList = false
    /// Voice (`PhoneVoice`), over the sheet.
    @State private var listens = false
    /// The microphone is off: "Openlist can't hear you" over the sheet,
    /// whose Type instead comes back to the field (MacStates).
    @State private var micOff = false
    @State private var micOffAfterVoice = false
    @State private var hasAppeared = false
    /// Tasks pasted as lines, which ✓ adds together.
    @State private var spoken: [SpokenTask] = []
    /// Why the last Add failed, shown in the sheet: the window's tray is
    /// under it, out of sight.
    @State private var saveError: String?
    /// The note under the task, which Add saves with it, and whether its
    /// line is open.
    @State private var note = ""
    @State private var writesNote = false
    /// Tokens kept as text: plain words wherever they're typed.
    @State private var literals: Set<String> = []
    /// What Return just added, said in the sheet with its Undo, as the
    /// sheet stays for the next task.
    @State private var added: String?
    /// The first task added has gone where the + was dropped.
    @State private var placed = false
    /// Whether the field has the keyboard: a UIKit text view, which
    /// `@FocusState` can't follow.
    @State private var isFocused = false
    @State private var padNoteFocused = false
    @State private var suggestionPosition = ScrollPosition(edge: .leading)
    @State private var fieldPosition = ScrollPosition(edge: .top)
    @FocusState private var noteFocused: Bool

    init(request: CaptureRequest, draft: CaptureDraft? = nil, spoken: [SpokenTask] = []) {
        self.request = request
        // The draft kept for later is a task's: a heading starts blank, and a
        // task let go beside a row goes in that row's list, dated as it says.
        let draft = request.makesHeading == true ? nil : draft
        let spoken = request.makesHeading == true ? [] : spoken
        let isPlaced = request.placeAfter ?? request.placeBefore != nil
        _listID = State(initialValue: isPlaced ? request.listID : draft.map(\.listID) ?? request.listID)
        _labelID = State(initialValue: draft.map(\.labelID) ?? request.labelID)
        _text = State(initialValue: draft?.text ?? "")
        _dueDate = State(initialValue: draft?.dueDate ?? .automatic)
        _draftDay = State(initialValue: isPlaced ? nil : draft?.defaultDay)
        _note = State(initialValue: draft?.note ?? "")
        _writesNote = State(initialValue: !(draft?.note ?? "").isEmpty)
        _deadline = State(initialValue: draft?.deadline)
        _literals = State(initialValue: Set(draft?.literals ?? []))
        _spoken = State(initialValue: spoken)
        #if DEBUG
        // A review session's `OpenlistCaptureText`, typed in for a screenshot.
        if ReviewSession.identifier != nil, let typed = ProcessInfo.processInfo.environment["OpenlistCaptureText"] {
            _text = State(initialValue: typed)
        }
        #endif
    }

    var body: some View {
        let parse = parse(text)
        let snapshot = snapshot(parse)
        // A sheet at accessibility sizes scrolls as a whole. A popover
        // keeps its toolbar at the bottom and scrolls the fields above it.
        let scrolls = !env.navigator.usesSidebar && dynamicTypeSize.isAccessibilitySize && !showsDatePanel
        Group {
            if showsDatePanel {
                ScrollView {
                    datePanel(parse, snapshot: snapshot)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { if showsDatePanel { datePanelHeight = $0 } }
                }
                .frame(idealHeight: datePanelHeight)
                .scrollBounceBehavior(.basedOnSize)
                .transition(.opacity)
            } else if scrolls {
                ScrollView {
                    capture(parse, snapshot: snapshot)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { captureHeight = $0 }
                }
                // As tall as what it holds, as far as there's room.
                .frame(idealHeight: captureHeight)
                .scrollBounceBehavior(.basedOnSize)
                .transition(.opacity)
            } else {
                capture(parse, snapshot: snapshot)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) {
                        // A popover measures just the fields above its pinned toolbar.
                        if !env.navigator.usesSidebar { captureHeight = $0 }
                    }
                    .transition(.opacity)
            }
        }
        // A sheet as tall as what it holds; a popover takes that height
        // itself, and ignores this.
        .presentationDetents([.height(datePanelHeight ?? captureHeight)])
        // A swipe down, often meant only to lower the keyboard, would throw
        // away what's typed, so it asks first rather than springing back
        // without a word.
        .interactiveDismissDisabled(hasDraft || showsDatePanel)
        .onDismissAttempt {
            if showsDatePanel { closeDatePanel() } else if hasDraft { confirmsDiscard = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("New task")
        .accessibilityIdentifier(PhoneRoute.capture(request).screenIdentifier)
        .accessibilityAction(.escape) { showsDatePanel ? closeDatePanel() : cancel() }
        .onAppear {
            guard !hasAppeared else { return }
            hasAppeared = true
            if request.listens || env.navigator.captureListenRequestID == request.id {
                env.navigator.captureListenRequestID = nil
                listen()
            } else {
                isFocused = true
            }
        }
        .onChange(of: env.navigator.captureListenRequestID) {
            guard env.navigator.captureListenRequestID == request.id else { return }
            env.navigator.captureListenRequestID = nil
            listen()
        }
        .onChange(of: draft, initial: true) { _, draft in if !makesHeading { env.navigator.captureDraft = draft } }
        .onChange(of: spoken.map(\.id)) { if !makesHeading { env.navigator.capturedSpoken = spoken } }
        .onDisappear { keptDraft() }
        .confirmationDialog(makesHeading ? "Discard this heading?"
                                : spoken.count > 1 ? "Discard these \(spoken.count) tasks?" : "Discard this task?",
                            isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive, action: discard)
            if !makesHeading { Button("Keep for later", action: close) }
            Button("Keep editing", role: .cancel) {}
        } message: {
            if !makesHeading { Text("Keep it for later, and it’s back the next time you add a task.") }
        }
        .sheet(isPresented: $picksList) {
            let chosen = destination(parse)?.id
            ListPickerSheet(title: "Add to", excluding: Set([chosen].compactMap(\.self))) { choose($0) }
        }
        // Voice over the sheet: what it adds, it adds itself; back here,
        // with nothing typed, the sheet goes too.
        .fullScreenCover(isPresented: $listens, onDismiss: {
            guard micOffAfterVoice else { return }
            micOffAfterVoice = false
            micOff = true
        }) {
            VoiceCaptureScreen(request: CaptureRequest(listID: destination?.id, dueDay: defaultDay,
                                                       someday: defaultSomeday, labelID: labelID), finished: { added in
                listens = false
                if added, !hasDraft { finish() } else { isFocused = true }
            }, microphoneOff: {
                micOffAfterVoice = true
                listens = false
            })
            .environment(env)
            .environment(\.phoneLibrary, library)
            .environment(\.olStyle, style)
            .environment(\.appClock, env.clock)
            .symbolEffectsRemoved(style.reduceMotion)
        }
        .sheet(isPresented: $micOff, onDismiss: { isFocused = true }) {
            PhoneMicOffSheet {}
                .environment(env)
                .environment(\.olStyle, style)
        }
        .animation(style.fading(OLStyle.smooth), value: showsDatePanel)
    }

    /// The mic: Voice over the sheet, or with the microphone off, "Openlist
    /// can't hear you", whose Type instead comes back to the field.
    private func listen() {
        if MicrophoneAccess.isOff { micOff = true } else { listens = true }
    }

    private func capture(_ parse: CaptureParse, snapshot: CaptureSnapshot) -> some View {
        let compactNote = env.navigator.usesSidebar && writesNote
        return VStack(alignment: .leading, spacing: 0) {
            if env.navigator.usesSidebar {
                ScrollView {
                    fields(parse, snapshot: snapshot)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { captureHeight = $0 }
                }
                .frame(idealHeight: captureHeight)
                .scrollBounceBehavior(.basedOnSize)
                .scrollPosition($fieldPosition)
                // The note can grow after taking focus, and the keyboard
                // can shrink the viewport after the note appears.
                .onScrollGeometryChange(for: CGFloat.self) {
                    max(0, $0.contentSize.height - $0.containerSize.height)
                } action: { _, bottom in
                    if padNoteFocused { fieldPosition.scrollTo(y: bottom) }
                }
                .onChange(of: padNoteFocused) {
                    if padNoteFocused { fieldPosition.scrollTo(edge: .bottom) }
                }
                .onChange(of: isFocused, initial: true) {
                    if isFocused { fieldPosition.scrollTo(edge: .top) }
                }
            } else {
                fields(parse, snapshot: snapshot)
            }
            toolbar(parse, snapshot: snapshot)
                .padding(.top, dynamicTypeSize.isAccessibilitySize || compactNote ? 8 : 14)
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(style.fading(OLStyle.snappy), value: completion != nil)
    }

    private func fields(_ parse: CaptureParse, snapshot: CaptureSnapshot) -> some View {
        return VStack(alignment: .leading, spacing: 0) {
            // At the largest text sizes the sheet scrolls, where a swipe down
            // scrolls it too: Cancel says plainly how to put it away.
            if dynamicTypeSize.isAccessibilitySize && !env.navigator.usesSidebar {
                Button("Cancel", action: cancel)
                    .buttonStyle(.olLink())
                    .padding(.leading, -10)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("capture.cancel")
            }
            if !spoken.isEmpty {
                heard
            } else {
                field(parse)
                if !makesHeading, let line = understood(snapshot, parse: parse) {
                    understoodLine(line, parse: parse)
                        .padding(.top, 6)
                }
                if !makesHeading, let completion {
                    suggestions(completion)
                        .padding(.top, 12)
                        .transition(style.reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -6)))
                }
                if writesNote {
                    Group {
                        if env.navigator.usesSidebar {
                            // Share the title's UIKit focus handoff after the mic
                            // sheet. Fit the note field above a landscape keyboard
                            // and scroll longer notes inside it.
                            CaptureTextView(text: $note, isFocused: $padNoteFocused, prompt: "Note",
                                            runs: [], textStyle: .subheadline,
                                            lineLimit: dynamicTypeSize.isAccessibilitySize ? 2 : 4, onReturn: nil)
                        } else {
                            TextField("Note", text: $note, prompt: Text("Note").foregroundStyle(OL.muted), axis: .vertical)
                                .font(OLFont.note)
                                .foregroundStyle(OL.ink)
                                .lineLimit(1...4)
                                .focused($noteFocused)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(OL.sunken, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.top, env.navigator.usesSidebar && !dynamicTypeSize.isAccessibilitySize ? 8 : 12)
                    .accessibilityIdentifier("capture.note")
                }
                if let added {
                    HStack(spacing: 8) {
                        Label(added, systemImage: "checkmark.circle.fill")
                            .font(OLFont.meta)
                            .foregroundStyle(OL.successText)
                            .lineLimit(1)
                            // One element, the words: the tick is decoration.
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(added)
                            .accessibilityIdentifier("capture.added")
                        Spacer(minLength: 4)
                        Button("Undo") {
                            env.actions.undoLatest()
                            self.added = nil
                        }
                        .buttonStyle(.olLink(small: true))
                        .accessibilityLabel("Undo, take back what was added")
                        .accessibilityIdentifier("capture.undoAdded")
                    }
                    .padding(.top, 10)
                }
            }
            if let saveError {
                Label(saveError, systemImage: "exclamationmark.circle")
                    .font(OLFont.meta)
                    .foregroundStyle(OL.danger)
                    .padding(.top, 12)
                    .accessibilityIdentifier("capture.saveError")
            }
        }
    }

    // MARK: Toolbar

    private func toolbar(_ parse: CaptureParse, snapshot: CaptureSnapshot) -> some View {
        let done = spoken.isEmpty && parse.title.isEmpty && added != nil && !hasDraft
        let canAdd = done || !spoken.isEmpty || !parse.title.isEmpty
        // Lit when Add would give it a day (a default one, Today's, too) or
        // Someday, as the artboard draws it: not once the day is cleared.
        let dated = Self.showsDate(snapshot)
        // Keep the 44 pt targets and the Add action visible at narrow widths.
        return AdaptiveControlLine(spacing: 8, lineSpacing: 4) {
            HStack(spacing: 4) {
                if dynamicTypeSize.isAccessibilitySize && env.navigator.usesSidebar {
                    // Keep Cancel in reach even when the fields need to scroll.
                    tool(label: "Cancel", identifier: "capture.cancel", on: false) {
                        Image(systemName: "xmark")
                    } action: { cancel() }
                }
                if makesHeading {
                    Label("Heading", systemImage: "number")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(OL.muted)
                        .padding(.leading, 6)
                } else {
                    tool(label: "Date", identifier: "capture.dueDate", on: dated || deadline != nil) {
                        OLCalendarGlyph().frame(width: 20, height: 20)
                    } action: {
                        isFocused = false
                        noteFocused = false
                        padNoteFocused = false
                        datePanelHeight = DatePanel.initialHeight
                    }
                    .accessibilityValue(dateValue(snapshot))
                    .contextMenu { clearDates(snapshot) }
                    .accessibilityActions { clearDates(snapshot) }
                    tool(label: "List", identifier: "capture.list", on: parse.listID != nil || listID != request.listID) {
                        Image(systemName: "folder")
                    } action: { picksList = true }
                    .accessibilityValue(destination(parse)?.displayTitle ?? "Inbox")
                    tool(label: "Label", identifier: "capture.label", on: !snapshot.labels.isEmpty) {
                        Image(systemName: "tag")
                    } action: { insertToken("#") }
                    tool(label: parse.isFlagged ? "Unflag" : "Flag", identifier: "capture.flag", on: parse.isFlagged) {
                        Image(systemName: parse.isFlagged ? "flag.fill" : "flag")
                            .contentTransition(.symbolEffect(.replace))
                    } action: { toggleFlag(parse) }
                    tool(label: writesNote ? "Note" : "Add note", identifier: "capture.addNote", on: writesNote) {
                        Image(systemName: "doc.plaintext")
                    } action: {
                        writesNote.toggle()
                        if env.navigator.usesSidebar {
                            isFocused = !writesNote
                            padNoteFocused = writesNote
                        } else {
                            noteFocused = writesNote
                            if !writesNote { isFocused = true }
                        }
                    }
                }
            }
            HStack(spacing: 4) {
                Spacer(minLength: 0)
                if !makesHeading {
                    Button(action: listen) {
                        Image(systemName: "mic")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(OL.ink)
                            .frame(width: 40, height: 40)
                            .background(OL.sunken, in: .circle)
                            .padding(2)
                            .contentShape(.rect)
                    }
                    .olShapeButton(.circle, inset: 2)
                    .accessibilityLabel("Speak")
                    .accessibilityHint("Listens for a task, its steps and a note.")
                    .accessibilityIdentifier("capture.voice")
                }
                Button {
                    done ? finish() : spoken.isEmpty ? add(parse) : addSpoken()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(canAdd ? OL.onAccent : OL.muted)
                        .frame(width: 40, height: 40)
                        .background(canAdd ? OL.accent : OL.sunken, in: .circle)
                        .padding(2)
                        .contentShape(.rect)
                }
                .olShapeButton(.circle, inset: 2, color: OL.onAccent.opacity(0.14))
                .disabled(!canAdd)
                .keyboardShortcut(.return, modifiers: .command)
                .animation(style.fading(OLStyle.snappy), value: canAdd)
                .accessibilityLabel(done ? "Done" : makesHeading ? "Add heading"
                    : spoken.count > 1 ? "Add \(spoken.count) tasks" : "Add task")
                .accessibilityIdentifier("capture.add")
            }
        }
        .padding(.horizontal, -2)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background {
            // Esc puts the sheet away, asking first when something's typed.
            Button("Cancel", action: cancel).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
        }
    }

    @ViewBuilder private func clearDates(_ snapshot: CaptureSnapshot) -> some View {
        if Self.showsDate(snapshot) {
            Button("Clear date", systemImage: "calendar.badge.minus") {
                dueDate = .cleared
                env.haptics.play(.selection)
            }
        }
        if deadline != nil {
            Button("Clear deadline", systemImage: "calendar.badge.minus") {
                deadline = nil
                env.haptics.play(.selection)
            }
        }
    }

    /// One of the toolbar's 40 pt glyphs, in the bar's grey, or the ink when it's set.
    private func tool(label: String, identifier: String, on: Bool, @ViewBuilder glyph: () -> some View,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            glyph()
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(on ? OL.ink : OL.icon)
                .frame(width: 36, height: 36)
                .background(on ? OL.sunken : .clear, in: .circle)
                .animation(style.fading(OLStyle.snappy), value: on)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .olShapeButton(.circle, inset: 2)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    /// Types `mark` at the end, after a space, so the field suggests what it
    /// can be (`#` a label).
    private func insertToken(_ mark: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        text = trimmed.isEmpty ? mark : trimmed + " " + mark
        isFocused = true
        env.haptics.play(.selection)
    }

    /// The flag: a `!` at the end, or the priority or `!` typed taken out.
    private func toggleFlag(_ parse: CaptureParse) {
        if let mark = parse.first(.priority) {
            var typed = text
            typed.removeSubrange(mark.range)
            text = typed.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        } else {
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            text = trimmed.isEmpty ? "!" : trimmed + " !"
        }
        env.haptics.play(.selection)
    }

    // MARK: The date

    /// The date sheet's panel in the sheet, setting what Add saves.
    private func datePanel(_ parse: CaptureParse, snapshot: CaptureSnapshot) -> some View {
        let now = env.now
        let calendar = env.settings.calendar
        let when = TaskWhen(date: snapshot.date, includesTime: snapshot.includesTime, isEvening: snapshot.isEvening,
                            isSomeday: snapshot.isSomeday)
        return DatePanel(title: parse.title.isEmpty ? "New task" : parse.title,
                         selection: TaskDateSelection(when: when, deadline: deadline, calendar: calendar),
                         now: now, calendar: calendar, back: closeDatePanel) { change in
            switch change {
            case let .when(picked, keepsTime):
                var picked = picked
                if keepsTime, snapshot.includesTime, let day = picked.date, !picked.isEvening {
                    picked = when.moved(to: day, calendar: calendar)
                }
                dueDate = CaptureDueDate(picked, calendar: calendar)
            case let .deadline(day):
                deadline = day
            }
            env.haptics.play(.selection)
            closeDatePanel()
        }
        .padding(.bottom, env.navigator.usesSidebar ? 12 : 0)
    }

    private func closeDatePanel() {
        datePanelHeight = nil
        isFocused = true
    }

    /// What it understood, in the secondary grey, cross-fading as it
    /// changes; where it read a day from the words, a tap offers to keep
    /// them as text instead ("sun" in "buy sun cream").
    @ViewBuilder private func understoodLine(_ line: AttributedString, parse: CaptureParse) -> some View {
        let typed = dueDate == .automatic ? parse.marks.filter { [.date, .time, .repeatRule].contains($0.kind) } : []
        let spoken = String(line.characters)
        let text = Text(line)
            .font(.footnote.monospacedDigit())
            .foregroundStyle(OL.muted)
            .contentTransition(.opacity)
            .animation(style.fading(OLStyle.press), value: line)
        if typed.isEmpty && inheritedLabel == nil {
            text
                .accessibilityLabel("Saves as \(spoken)")
                .accessibilityIdentifier("capture.understood")
        } else {
            Menu {
                if let inheritedLabel {
                    Button("Remove #\(inheritedLabel.name)", systemImage: "tag.slash") { labelID = nil }
                }
                ForEach(typed, id: \.raw) { mark in
                    Button("Keep “\(mark.raw)” as text", systemImage: "textformat") {
                        literals.insert(CaptureParse.literal(mark.raw))
                        env.haptics.play(.selection)
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    text.multilineTextAlignment(.leading)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(OL.muted)
                }
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(OLRowPressStyle())
            .padding(.vertical, -8)
            .accessibilityLabel("Saves as \(spoken)")
            .accessibilityHint(inheritedLabel == nil ? "Keeps date words as text" : "Change the suggested details")
            .accessibilityIdentifier("capture.understood")
        }
    }

    /// What Add would save has a day, or Someday: the date button is lit,
    /// and Clear date is offered.
    static func showsDate(_ snapshot: CaptureSnapshot) -> Bool {
        snapshot.date != nil || snapshot.isSomeday
    }

    /// The Date button's value: the day it would save, an evening with its
    /// time ("Tonight · 20:00"), Someday, and the deadline when there's one;
    /// "None" when there's neither.
    private func dateValue(_ snapshot: CaptureSnapshot) -> String {
        let calendar = env.settings.calendar
        let now = env.now
        var parts: [String] = []
        if snapshot.isSomeday {
            parts.append("Someday")
        } else if let date = snapshot.date {
            parts.append(snapshot.isEvening
                ? TaskWhen(date: date, includesTime: snapshot.includesTime, isEvening: true).label(now: now, calendar: calendar)
                : CompactText.captureWhen(date, includesTime: snapshot.includesTime, now: now, calendar: calendar))
        }
        if let deadline { parts.append(TaskDeadline.label(deadline, now: now, calendar: calendar)) }
        return parts.isEmpty ? "None" : parts.joined(separator: ", ")
    }

    /// What Add will save, in words: "Monday 7 December, 09:00", a
    /// deadline, and the list when it isn't typed or the Inbox.
    private func understood(_ snapshot: CaptureSnapshot, parse: CaptureParse) -> AttributedString? {
        let now = env.now
        let calendar = env.settings.calendar
        let when = TaskWhen(date: snapshot.date, includesTime: snapshot.includesTime, isEvening: snapshot.isEvening,
                            isSomeday: snapshot.isSomeday)
        var line = AttributedString()
        func append(_ words: String, tint: Color? = nil) {
            if !line.characters.isEmpty { line += AttributedString(" · ") }
            var part = AttributedString(words)
            part.foregroundColor = tint
            line += part
        }
        if when.hasDay || when.isSomeday { append(when.description(now: now, calendar: calendar)) }
        if let deadline { append(TaskDeadline.label(deadline, now: now, calendar: calendar), tint: OL.danger) }
        if parse.listID == nil, let list = destination, !list.isSystemInbox { append("in \(list.displayTitle)") }
        if let inheritedLabel { append("#\(inheritedLabel.name)") }
        return line.characters.isEmpty ? nil : line
    }

    /// The tasks heard, each with what it saves and its list when that isn't
    /// the one picked below, and a way to leave one out.
    private var heard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if draft != nil {
                Text("Your typed draft is kept. Add these tasks, then continue typing.")
                    .font(OLFont.meta)
                    .foregroundStyle(OL.muted)
            }
            ForEach(spoken) { task in
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(task.snapshot.title)
                            .font(OLFont.captureInput)
                            .foregroundStyle(OL.ink)
                        let chips = spokenChips(task)
                        if !chips.isEmpty {
                            OLFlowLayout {
                                ForEach(chips, id: \.label) { chip in chip }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    OLIconButton("xmark", label: "Leave out “\(task.snapshot.title)”", kind: .bare, iconSize: 15) {
                        spoken.removeAll { $0.id == task.id }
                        saveError = nil
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tasks heard")
        .accessibilityIdentifier("capture.heard")
    }

    private func spokenChips(_ task: SpokenTask) -> [OLTokenChip] {
        var chips: [OLTokenChip] = []
        if let list = task.listID.flatMap({ id in library.lists.first { $0.id == id } }), list.id != destination?.id {
            chips.append(CaptureToken.list(list))
        }
        let snapshot = task.snapshot
        if let date = snapshot.date {
            chips.append(CaptureToken.date(CompactText.captureWhen(date, includesTime: snapshot.includesTime, now: env.now,
                                                                   calendar: env.settings.calendar)))
        }
        if snapshot.isSomeday { chips.append(CaptureToken.date("Someday")) }
        if let rule = snapshot.recurrence { chips.append(CaptureToken.repeatRule(rule.displayText)) }
        if snapshot.estimateMinutes > 0 { chips.append(CaptureToken.estimate(CompactText.estimate(snapshot.estimateMinutes))) }
        if snapshot.priority != .none { chips.append(CaptureToken.flag) }
        chips += snapshot.labels.map { labelChip($0).chip }
        return chips
    }

    /// Freezes the due day of pending rows when Capture will keep them as a batch.
    private func applyingDefaultDay(to tasks: [SpokenTask]) -> [SpokenTask] {
        let date = defaultDay
        guard date != nil || defaultSomeday else { return tasks }
        return tasks.map { task in
            guard task.snapshot.date == nil && !task.snapshot.isSomeday else { return task }
            var dated = task
            dated.snapshot.date = date
            dated.snapshot.isSomeday = defaultSomeday && task.snapshot.recurrence == nil
            dated.snapshot.includesTime = false
            return dated
        }
    }

    /// Adds the tasks heard, each to the list it named or the one picked.
    private func addSpoken() {
        guard !spoken.isEmpty else { return }
        let result = env.store.saveSpokenTasks(spoken, destinationID: destination?.id, calendar: env.settings.calendar)
        spoken = result.unsaved
        if !result.saved.isEmpty { env.actions.reportCapture(result.saved) }
        guard result.error != nil else {
            if draft == nil { finish() } else { isFocused = true }
            return
        }
        failed("Couldn’t add “\(result.unsaved[0].snapshot.title)”. Try again.")
    }

    private var hasDraft: Bool {
        !text.isEmpty || !spoken.isEmpty || !note.isEmpty || deadline != nil
    }

    /// What's typed, as the navigator keeps it while Capture is away.
    private var draft: CaptureDraft? {
        text.isEmpty && note.isEmpty && deadline == nil ? nil
            : CaptureDraft(text: text, listID: listID, dueDate: dueDate, note: note.isEmpty ? nil : note,
                           deadline: deadline, literals: literals.isEmpty ? nil : literals.sorted(),
                           defaultDay: .init(date: defaultDay, someday: defaultSomeday ? true : nil), labelID: labelID)
    }

    /// Cancel: closes at once with nothing to lose, else asks first.
    private func cancel() {
        if hasDraft { confirmsDiscard = true } else { discard() }
    }

    /// Throws away what's typed or heard, and closes.
    private func discard() {
        finish()
    }

    /// Closes with nothing kept: all added, or discarded.
    private func finish() {
        isFinished = true
        if !makesHeading {
            env.navigator.captureDraft = nil
            env.navigator.capturedSpoken = []
        }
        env.navigator.dismissSheet()
    }

    /// Closes, keeping whatever is typed or heard for the next Capture.
    private func close() {
        env.navigator.dismissSheet()
    }

    /// Closed with a draft by anything but Add or Discard: says it's kept,
    /// with the way back to it.
    private func keptDraft() {
        guard hasDraft, !isFinished, !makesHeading else { return }
        let navigator = env.navigator
        let listID = listID
        env.tray.show("Kept what you were writing", icon: "square.and.pencil", tone: .neutral, seconds: 6,
                      actionTitle: "Open") {
            var request = navigator.captureRequest
            request.listID = listID
            navigator.open(.capture(request))
        }
    }

    private func failed(_ message: String) {
        saveError = message
        AccessibilityNotification.Announcement(message).post()
        env.haptics.play(.error)
    }

    // MARK: Field

    /// The typed text with its tokens tinted where they are, as the Mac's
    /// capture card shows them, in the field that takes the typing.
    private func field(_ parse: CaptureParse) -> some View {
        CaptureTextView(text: Binding(get: { text }, set: { typed in
            let next = self.parse(typed)
            dueDate = dueDate.afterEditing(from: parse, to: next)
            // Typing clears a failed Add's reason; the field's own tidying
            // of Return, which runs the Add, doesn't.
            saveError = nil
            text = typed
        }), isFocused: $isFocused, prompt: makesHeading ? "New heading" : "New task",
            runs: makesHeading ? [.init(text: text, color: OL.Pair.ink.uiColor, bold: true)] : runs(parse),
            textStyle: .title3, example: makesHeading ? nil : example, lineSpacing: 6, onLines: { pasted in
                // Lines pasted at once are a task each, waiting as rows, and the
                // field stays as it was; one line pasted with its break is words.
                if !makesHeading, let lines = CaptureLines.tasks(in: pasted) {
                    takePasted(lines)
                    return nil
                }
                return pasted.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }.joined(separator: " ")
            }) {
            add(self.parse(text), keepsOpen: true)
        }
        // The line's whole width, empty or not: an empty field would
        // otherwise be measured by its few words and wrap the example.
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: 30)
        // Return adds; a break that still arrives, pasted, adds what's there.
        .onChange(of: text) { _, typed in
            guard typed.contains("\n") else { return }
            text = typed.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            add(self.parse(text), keepsOpen: true)
        }
        .accessibilityHint("Type a day, @list, #label or ! to flag the task.")
        .accessibilityIdentifier("capture.field")
    }

    /// The phone sheet shows a day and one of the person's own lists
    /// (the shortest name, so the line stays short), all in the prompt's
    /// grey, as the Mac's Quick Add draws it: tinted tokens would read as
    /// words already typed. Typed, the tokens take their colours.
    private var example: String? {
        // Keep the actual destination under the iPad field unambiguous,
        // including when the window narrows and the popover becomes a sheet.
        guard UIDevice.current.userInterfaceIdiom != .pad else { return nil }
        let list = library.destinations.filter { !$0.isSystemInbox }.min { $0.displayTitle.count < $1.displayTitle.count }
        let day = env.settings.parsesNaturalLanguageDates ? " fri 9am" : ""
        return "Pay the water bill\(day)" + (list.map { " @" + $0.displayTitle } ?? "")
    }

    /// The text's runs (`PhoneCapture`): words in ink; a token in semibold on
    /// its wash, a day, time or repeat on the ink's, an `@list` (named in
    /// full, or the one it's becoming) on its list's colour in that colour's
    /// dark.
    private func runs(_ parse: CaptureParse) -> [CaptureTextView.Run] {
        let ink = OL.Pair.ink.uiColor
        let typing = CaptureParse.listCompletion(in: text, lists: library.lists.map { ($0.id, $0.displayTitle) })
        var runs: [CaptureTextView.Run] = []
        var offset = text.startIndex
        for segment in parse.segments {
            let end = text.index(offset, offsetBy: segment.text.count, limitedBy: text.endIndex) ?? text.endIndex
            defer { offset = end }
            guard let kind = segment.kind else {
                // An `@` still being typed takes the wash of the list it's
                // becoming, as it's typed.
                if let typing, let list = library.list(typing.matches.first),
                   typing.range.lowerBound >= offset, typing.range.upperBound <= end {
                    let before = String(text[offset..<typing.range.lowerBound])
                    let token = String(text[typing.range])
                    let after = String(text[typing.range.upperBound..<end])
                    if !before.isEmpty { runs.append(.init(text: before, color: ink)) }
                    runs.append(Self.listRun(token, list: list))
                    if !after.isEmpty { runs.append(.init(text: after, color: ink)) }
                } else {
                    runs.append(.init(text: segment.text, color: ink))
                }
                continue
            }
            if dueDate != .automatic, kind == .date || kind == .time {
                // Keep the editable words and cursor in place; the date
                // sheet now sets the date instead of these superseded tokens.
                runs.append(.init(text: segment.text, color: OL.Pair.muted.uiColor, mark: .strikethrough))
                continue
            }
            switch kind {
            case .list:
                if let list = library.list(parse.listID) {
                    runs.append(Self.listRun(segment.text, list: list))
                } else {
                    runs.append(.init(text: segment.text, color: ink, wash: Self.inkWash, bold: true))
                }
            case .label:
                let color = library.labelColor(named: String(segment.text.dropFirst()).lowercased())
                runs.append(.init(text: segment.text, color: OL.Pair.mutedStrong.uiColor,
                                  wash: color.map { UIColor($0).withAlphaComponent(0.16) } ?? Self.inkWash, bold: true))
            // An agent is only ever read on the Mac.
            case .date, .time, .repeatRule, .estimate, .priority, .agent:
                runs.append(.init(text: segment.text, color: ink, wash: Self.inkWash, bold: true))
            }
        }
        return runs
    }

    /// A day or time's wash: the ink at .12, white at .16 in dark.
    static let inkWash = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.16) : OLColorPair.uiColor(0x111214, alpha: 0.12)
    }

    /// An `@list` on its colour's wash, in the colour's readable dark.
    static func listRun(_ text: String, list: TaskList) -> CaptureTextView.Run {
        let hex = list.isSystemInbox ? ListAccent.graphite.hex : list.accent.hex
        return .init(text: text, color: OLColorPair.readable(hex).uiColor,
                     wash: OLColorPair.uiColor(hex, alpha: 0.16), bold: true)
    }

    // MARK: What Add saves

    private var defaultDay: Date? {
        if let draftDay { return draftDay.date }
        return request.defaultDay(now: env.now).map { env.settings.calendar.startOfDay(for: $0) }
    }

    private var defaultSomeday: Bool {
        if let draftDay { return draftDay.someday == true }
        return request.someday == true
    }

    private var inheritedLabel: TaskLabel? { labelID.flatMap(library.label) }
    private var defaultLabels: [String] { inheritedLabel.map { [$0.name.lowercased()] } ?? [] }

    /// Add and Return save the same date the calendar chip previews, and the note.
    private func snapshot(_ parse: CaptureParse) -> CaptureSnapshot {
        var snapshot = dueDate.snapshot(parse, defaultDay: defaultDay, calendar: env.settings.calendar,
                                        defaultSomeday: defaultSomeday, labels: defaultLabels)
        snapshot.note = note
        return snapshot
    }

    /// The text read as the field tints it and Add saves it: its dates while
    /// Settings reads them, an `@` naming a list, and the words kept as text.
    private func parse(_ text: String) -> CaptureParse {
        CaptureParse(text, parsesDates: env.settings.parsesNaturalLanguageDates, reference: env.now,
                     lists: library.lists.map { ($0.id, $0.displayTitle) }, literals: literals)
    }

    /// Lines pasted as rows, each read for its own tokens, `@` list included.
    private func takePasted(_ lines: [String]) {
        let lists = library.lists.map { ($0.id, $0.displayTitle) }
        let tasks = lines.map { line in
            let parse = CaptureParse(line, parsesDates: env.settings.parsesNaturalLanguageDates, reference: env.now, lists: lists)
            return SpokenTask(snapshot: parse.snapshot(labels: defaultLabels), listID: parse.listID)
        }.filter { !$0.snapshot.title.isEmpty }
        spoken += applyingDefaultDay(to: tasks)
        saveError = nil
        env.haptics.play(.selection)
    }

    // MARK: Suggestions

    /// The `@list` or `#label` being typed, with what it could be.
    private var completion: CaptureCompletion? {
        CaptureCompletion.typing(text, lists: library.lists.map { ($0.id, $0.displayTitle) },
                                 labels: library.labels.map(\.name))
    }

    private func suggestions(_ completion: CaptureCompletion) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(completion.options.enumerated()), id: \.element.id) { index, option in
                    suggestion(option, first: index == 0) {
                        // A suggestion can be leaving as the next keystroke lands.
                        guard let current = self.completion, current.kind == completion.kind,
                              current.options.contains(option) else { return }
                        text = current.completing(text, with: option)
                        isFocused = true
                        env.haptics.play(.selection)
                    }
                    .accessibilityLabel((completion.kind == .list ? "List " : "Label ") + option.name)
                    .accessibilityHint("Completes what you're typing")
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .scrollPosition($suggestionPosition)
        .onChange(of: completion.options) { suggestionPosition.scrollTo(edge: .leading) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Suggestions")
        .accessibilityIdentifier("capture.suggestions")
    }

    /// A suggestion (`PhoneCapture`): a list's ring in its colour, or a
    /// label's dot, and its name, 34 pt, the first on its colour's wash in semibold.
    private func suggestion(_ option: CaptureCompletion.Option, first: Bool, action: @escaping () -> Void) -> some View {
        let list = library.list(option.listID)
        let hex: UInt32? = list.map { $0.isSystemInbox ? ListAccent.graphite.hex : $0.accent.hex }
        let dot = list == nil ? library.labelColor(named: option.name) : nil
        return Button(action: action) {
            HStack(spacing: 8) {
                if let list, list.isSystemInbox {
                    Image(systemName: "tray").font(.system(size: 12, weight: .semibold))
                } else if let hex {
                    OLListRing(hex: hex, progress: 0.15, size: 14)
                } else if let dot {
                    Circle().fill(dot).frame(width: 8, height: 8)
                }
                Text(option.name)
                    .font(first ? .subheadline.weight(.semibold) : .subheadline)
                    .lineLimit(1)
            }
            .foregroundStyle(OL.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background {
                Capsule(style: .continuous)
                    .fill(first ? (hex.map { OLColorPair.color($0).opacity(0.12) } ?? OL.sunken) : OL.sunken)
            }
            .padding(.vertical, 5)
            .contentShape(Capsule(style: .continuous))
        }
        .olShapeButton(Capsule(style: .continuous), inset: 5, edges: .vertical)
        .padding(.vertical, -5)
    }

    /// A label as its chip shows it: grey, with its colour as a dot, as the
    /// Mac's; a name no label has yet says Add makes it.
    private func labelChip(_ name: String) -> (chip: OLTokenChip, spoken: String) {
        let name = name.lowercased()
        guard let color = library.labelColor(named: name) else {
            return (OLTokenChip("New #" + name, symbol: "plus", foreground: OL.muted), "New #" + name)
        }
        return (OLTokenChip(name, dot: color), "#" + name)
    }

    /// The list Add saves into: the one picked, else the Inbox, which also
    /// takes what's captured on an archived list's page.
    private var destination: TaskList? {
        library.lists.first { $0.id == listID } ?? library.inbox
    }

    private func destination(_ parse: CaptureParse) -> TaskList? {
        library.list(parse.listID) ?? destination
    }

    /// A list's chip: the task goes there, and an `@` token naming another
    /// gives way, its words leaving the text. While rows wait, the typed
    /// text is out of sight and kept as it is.
    private func choose(_ list: TaskList) {
        if spoken.isEmpty, let token = parse(text).first(.list) {
            var typed = text
            typed.removeSubrange(token.range)
            text = typed.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
        listID = list.id
    }

    /// Adds the typed task. Add closes the sheet; Return clears it for the
    /// next task, aimed at the same list, and says what it added there.
    private func add(_ parse: CaptureParse, keepsOpen: Bool = false) {
        if makesHeading { return addHeading(keepsOpen: keepsOpen) }
        var snapshot = snapshot(parse)
        guard !snapshot.title.isEmpty else { return }
        if let deadline { snapshot.deadline = deadline }
        let target = destination(parse)
        do {
            let block = try env.store.saveCapture(snapshot, destinationID: target?.id, calendar: env.settings.calendar)
            place(block)
            env.actions.reportCapture(block)
            guard keepsOpen else { return finish() }
            added = "Added “\(block.displayTitle)” to \(target?.displayTitle ?? "Inbox")"
            AccessibilityNotification.Announcement(added ?? "").post()
            listID = target?.id ?? listID
            text = ""
            note = ""
            writesNote = false
            literals = []
            dueDate = .automatic
            labelID = request.labelID
            deadline = nil
            draftDay = nil
            noteFocused = false
            padNoteFocused = false
            isFocused = true
        } catch {
            failed("Couldn’t add the task. Try again.")
        }
    }

    // MARK: Where the + was dropped

    /// Dropped on a list's left edge (`PhoneMagicPlus`): this makes a heading.
    private var makesHeading: Bool { request.makesHeading == true }

    /// The first task added goes where the + was dropped: after the row it
    /// was let go under, or above the first, in that row's list.
    private func place(_ block: Block) {
        guard !placed, request.placeAfter ?? request.placeBefore != nil else { return }
        placed = true
        Self.place(block, after: request.placeAfter, before: request.placeBefore, in: env.store)
    }

    /// Moves `block` beside the row the + was let go by: after `after`, or
    /// above `before`, as that row's sibling. Nothing when that row is gone
    /// or in another list.
    @discardableResult
    static func place(_ block: Block, after: UUID?, before: UUID?, in store: Store) -> Bool {
        guard let anchorID = after ?? before, let anchor = store.block(id: anchorID),
              let listID = block.listID, anchor.listID == listID else { return false }
        let siblings = store.children(of: anchor.parentID, listID: listID).filter { $0.id != block.id }
        let above: Block? = if after != nil {
            siblings.firstIndex { $0.id == anchor.id }.flatMap { $0 + 1 < siblings.count ? siblings[$0 + 1] : nil }
        } else {
            anchor
        }
        guard store.move(block, toParent: anchor.parentID, above: above, in: listID) else { return false }
        store.save()
        return true
    }

    /// The heading typed, where the + was dropped, with Undo.
    private func addHeading(keepsOpen: Bool) {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let list = destination else { return }
        let heading = env.store.appendBlock(kind: .heading2, text: title, to: DocumentContext(listID: list.id))
        place(heading)
        env.store.save()
        env.actions.reportHeading(heading)
        finish()
    }
}

/// Each parsed token names its meaning with words and a glyph.
enum CaptureToken {
    static func date(_ label: String) -> OLTokenChip {
        OLTokenChip(label, symbol: "calendar", fill: OL.collection[3].fill)
    }

    static func repeatRule(_ label: String) -> OLTokenChip {
        OLTokenChip(label, symbol: "repeat", fill: OL.collection[3].fill)
    }

    static func estimate(_ label: String) -> OLTokenChip {
        OLTokenChip(label, symbol: "timer", fill: OL.collection[2].fill)
    }

    /// A priority token, saved as the one flag whatever its level.
    static var flag: OLTokenChip { OLTokenChip("Flagged", symbol: "flag.fill") }

    static func list(_ list: TaskList) -> OLTokenChip {
        list.isSystemInbox ? OLTokenChip(list.displayTitle, symbol: "tray")
            : OLTokenChip(list.displayTitle, glyph: list.icon)
    }
}
