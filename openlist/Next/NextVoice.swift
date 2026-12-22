//
//  NextVoice.swift
//  openlist
//
//  MacVoice: the "Heard so far" card and the black listening pill, floating
//  over any app (`VoicePanel`) for every Mac voice route, and the toast the
//  card collapses into once ↵ adds the tasks.
//

import AppKit
import SwiftUI

/// The card above the pill, bottom-aligned in the voice panel, so it grows
/// upward as tasks are heard.
struct NXVoiceOverlay: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let draft: NXVoiceDraft

    /// Room under the pill for its shadow, inside the panel.
    static let bottomInset: CGFloat = 40

    var body: some View {
        let added = draft.isOpen ? draft.added : nil
        // ↵ sends the rows off: the card collapses toward the toast below.
        let collapsing = added != nil
        VStack(spacing: 18) {
            if draft.isOpen, draft.isMicrophoneOff {
                // "Openlist can't hear you" in the card's place, no pill.
                NXMicOffCard(typeInstead: draft.typeInstead, openSettings: draft.openMicrophoneSettings)
                    .transition(NXMotion.transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 8)).combined(with: .scale(scale: 0.98, anchor: .bottom)),
                        removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .bottom))), style))
            } else if showsCard || collapsing {
                NXVoiceCard(draft: draft, rows: collapsing ? draft.sent : draft.rows)
                    .scaleEffect(collapsing && style.slides ? 0.4 : 1, anchor: .bottom)
                    .offset(y: collapsing && style.slides ? 40 : 0)
                    .opacity(collapsing ? 0 : 1)
                    .allowsHitTesting(!collapsing)
                    .accessibilityHidden(collapsing)
                    // Esc fades it away.
                    .transition(NXMotion.transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 8)).combined(with: .scale(scale: 0.98, anchor: .bottom)),
                        removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .bottom))), style))
            }
            // The pill's place, kept while the rows wait for ↵ so the card
            // doesn't move, and where the toast rises.
            ZStack {
                Color.clear.frame(width: 1, height: 52)
                if let added {
                    NXVoiceToast(added: added, undo: draft.canUndo ? { draft.undo() } : nil)
                        .transition(NXMotion.transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(y: NXMotion.toastRise)).combined(with: .scale(scale: 0.9)),
                            removal: .opacity.combined(with: .offset(y: 8))), style))
                } else if showsPill {
                    NXVoicePill(draft: draft)
                        .transition(NXMotion.transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(y: 10)).combined(with: .scale(scale: 0.96)),
                            removal: .opacity.combined(with: .scale(scale: 0.96))), style))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, Self.bottomInset)
        .animation(NXMotion.panel(style), value: showsCard)
        .animation(NXMotion.panel(style), value: draft.isMicrophoneOff)
        .animation(NXMotion.panel(style), value: showsPill)
        .animation(NXMotion.panel(style), value: added)
        .animation(NXMotion.panel(style), value: collapsing)
        // The card grows as tasks arrive, all of it together, and rows move
        // up as one goes.
        .animation(NXMotion.state(style), value: draft.rows.map(\.id))
        .animation(NXMotion.state(style), value: draft.pending.isEmpty)
        .environment(\.colorScheme, scheme)
        // VoiceOver hears each task as it's understood.
        .onChange(of: draft.rows.last?.id) { old, new in
            guard draft.isListening, new != nil, new != old, let title = draft.rows.last?.task.snapshot.title else { return }
            AccessibilityNotification.Announcement(title).post()
        }
    }

    /// The card shows once there's something to show: words, tasks, a
    /// failure, or the speech model's download.
    private var showsCard: Bool {
        guard draft.isOpen, draft.added == nil else { return false }
        return !draft.rows.isEmpty || !draft.pending.isEmpty || draft.failure != nil || draft.saveFailure != nil
    }

    private var showsPill: Bool {
        draft.isOpen && draft.added == nil && (draft.isListening || draft.isReading)
    }

    private var scheme: ColorScheme {
        switch env.settings.appearance.colorScheme {
        case .dark?: .dark
        case .light?: .light
        default: NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
        }
    }
}

// MARK: - Card

/// "Heard so far": each task as it's understood, with its chips, the words
/// still being said under them, and what ↵ and esc do.
private struct NXVoiceCard: View {
    @Environment(\.nextStyle) private var style
    let draft: NXVoiceDraft
    /// The rows waiting, or as ↵ sent them off.
    let rows: [NXVoiceDraft.Row]

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                NXVoiceRow(draft: draft, row: row)
                    .transition(NXMotion.transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 6)),
                        removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .leading))), style))
            }
            if !draft.pending.isEmpty {
                NXVoicePendingRow(words: draft.pending, listening: draft.isListening)
                    .transition(.opacity)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !rows.isEmpty || !draft.pending.isEmpty {
                HStack {
                    Text("Heard so far")
                        .font(.system(size: NXType.callout, weight: .semibold))
                        .foregroundStyle(NX.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                    if let label = draft.suggestedLabel {
                        Spacer()
                        Button { draft.removeSuggestedLabel() } label: {
                            HStack(spacing: 6) {
                                Text("#\(label.name)").lineLimit(1)
                                Image(systemName: "xmark").font(.system(size: NXGlyph.check, weight: .semibold))
                            }
                            .font(.system(size: NXType.body, weight: .medium))
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(NX.well, in: Capsule())
                        }
                        .buttonStyle(NXPressable(.dim))
                        .accessibilityLabel("Remove #\(label.name) from these tasks")
                    }
                }
                .padding(EdgeInsets(top: 0, leading: 6, bottom: 2, trailing: 6))
                // Past five tasks the card stops growing and scrolls, the
                // newest in view.
                if rows.count > 5 {
                    ScrollView(.vertical) { list }
                        .frame(height: 380)
                        .defaultScrollAnchor(.bottom)
                } else {
                    list
                }
            }
            if let failure = draft.failure, rows.isEmpty {
                NXVoiceFailure(failure: failure)
                    .padding(EdgeInsets(top: 4, leading: 6, bottom: 10, trailing: 6))
            }
            if let saveFailure = draft.saveFailure {
                Label(saveFailure, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: NXType.callout, weight: .medium))
                    .foregroundStyle(NX.deadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(EdgeInsets(top: 2, leading: 6, bottom: 8, trailing: 6))
            }
            NXVoiceFooter(draft: draft)
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 12, trailing: 16))
        .frame(width: 592, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(NX.voiceCard)
                shape.strokeBorder(NX.panelRim, lineWidth: 1)
            }
            .shadow(color: NX.voiceShadow, radius: 40, y: 30)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Voice capture")
    }
}

/// A task heard: the open ring, its 16/500 title, and its chips, which
/// arrive one by one; hovering shows × to leave it out.
private struct NXVoiceRow: View {
    @Environment(\.nextStyle) private var style
    let draft: NXVoiceDraft
    let row: NXVoiceDraft.Row
    @State private var hovering = false

    var body: some View {
        let chips = NXVoiceChip.chips(for: row, in: draft)
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .strokeBorder(NX.openRing, lineWidth: 1.5)
                .frame(width: 18, height: 18)
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(row.task.snapshot.title)
                    .font(.system(size: NXType.lead, weight: .medium))
                    .foregroundStyle(NX.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                if !chips.isEmpty {
                    NXFlow(spacing: 6) {
                        ForEach(Array(chips.enumerated()), id: \.element.id) { index, chip in
                            NXVoiceChipView(chip: chip, delay: Double(index) * 0.07)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(NXMotion.state(style), value: chips.map(\.id))
            Button { draft.drop(row.id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: NXType.callout, weight: .semibold))
                    .foregroundStyle(NX.icon)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NXPressable(.well(7)))
            .opacity(showsDrop ? 1 : 0)
            .allowsHitTesting(showsDrop)
            .animation(NXMotion.hover, value: showsDrop)
            .help("Leave out")
            .accessibilityLabel("Leave out “\(row.task.snapshot.title)”")
        }
        .padding(EdgeInsets(top: 10, leading: 6, bottom: 10, trailing: 6))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Leave out") { draft.drop(row.id) }
    }

    private var showsDrop: Bool {
        #if DEBUG
        if draft.reviewHoverRow == row.id { return true }
        #endif
        return hovering
    }
}

/// The words still being said: the artboard's partly filled ring, the
/// words in the secondary ink, and a caret.
private struct NXVoicePendingRow: View {
    @Environment(\.nextStyle) private var style
    let words: String
    let listening: Bool
    @State private var blink = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NXProgressRing(progress: 0.25, color: NX.openRing, size: 18)
                .padding(.top, 1)
            HStack(spacing: 3) {
                Text(words)
                    .font(.system(size: NXType.lead, weight: .medium))
                    .foregroundStyle(NX.textSecondary)
                    .lineLimit(2)
                    .contentTransition(.opacity)
                if listening {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(NX.ink)
                        .frame(width: 2, height: 18)
                        .opacity(blink ? 0.15 : 1)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The artboard keeps its empty chip line's 6 pt under the words.
        .padding(EdgeInsets(top: 10, leading: 6, bottom: 16, trailing: 6))
        .animation(.easeOut(duration: 0.12), value: words)
        .onAppear {
            guard style.slides else { return }
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true).delay(0.6)) { blink = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Still hearing: \(words)")
    }
}

/// A chip on a heard task: the list with its ring in its colour, the day,
/// the red deadline, a label or the flag (28 tall, 13/500, fully round).
struct NXVoiceChip: Identifiable, Equatable {
    enum Kind: Equatable { case list(UUID), day, deadline, label, flag }
    var id: String
    var kind: Kind
    var text: String

    static func chips(for row: NXVoiceDraft.Row, in draft: NXVoiceDraft, now: Date = .now) -> [NXVoiceChip] {
        let snapshot = row.task.snapshot
        var chips: [NXVoiceChip] = []
        let when = TaskWhen(date: snapshot.date, includesTime: snapshot.includesTime, isEvening: snapshot.isEvening,
                            isSomeday: snapshot.isSomeday)
        if when.hasDay || when.isSomeday {
            chips.append(NXVoiceChip(id: "day", kind: .day, text: when.label(now: now)))
        } else if let day = draft.destination.undatedDay(now: now) {
            // What a task said with no day gets: today, tonight, the row's day.
            let undated = TaskWhen(date: day, isEvening: draft.destination.isEvening)
            chips.append(NXVoiceChip(id: "day", kind: .day, text: undated.label(now: now)))
        } else if draft.destination.someday, snapshot.recurrence == nil {
            chips.append(NXVoiceChip(id: "day", kind: .day, text: "Someday"))
        }
        // The Inbox is where a task said with no list goes: no chip says so.
        if let list = draft.list(for: row), !list.isSystemInbox {
            chips.append(NXVoiceChip(id: "list", kind: .list(list.id), text: list.displayTitle))
        }
        if let deadline = snapshot.deadline {
            chips.append(NXVoiceChip(id: "deadline", kind: .deadline, text: deadlineText(deadline, now: now)))
        }
        for label in snapshot.labels { chips.append(NXVoiceChip(id: "label-\(label)", kind: .label, text: label)) }
        if snapshot.isFlagged || snapshot.priority != .none { chips.append(NXVoiceChip(id: "flag", kind: .flag, text: "Flagged")) }
        return chips
    }

    /// "Due today", "Due tomorrow", "Due Mon", else "Due Sun 28 Feb", as
    /// MacVoice writes a deadline months off; a year more than ten months away.
    static func deadlineText(_ deadline: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let offset = TaskWhen.dayOffset(from: now, to: deadline, calendar: calendar)
        guard offset > 6 || offset < -1 else { return TaskDeadline.label(deadline, now: now, calendar: calendar) }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? .current
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = offset > 300 ? "EEE d MMM yyyy" : "EEE d MMM"
        return "Due " + formatter.string(from: deadline)
    }
}

private struct NXVoiceChipView: View {
    @Environment(\.nextStyle) private var style
    let chip: NXVoiceChip
    let delay: Double
    @State private var shown = false

    var body: some View {
        let deadline = chip.kind == .deadline
        HStack(spacing: 6) {
            glyph
            Text(chip.text)
                .contentTransition(NXMotion.number(style))
        }
        .font(.system(size: NXType.body, weight: .medium))
        .foregroundStyle(deadline ? NX.deadline : NX.ink)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(deadline ? NX.deadlineWash : NX.well, in: Capsule())
        .fixedSize()
        // Chips arrive one by one, with a short rise.
        .opacity(shown ? 1 : 0)
        .offset(y: shown || !style.slides ? 0 : 4)
        .onAppear {
            withAnimation((style.slides ? NXMotion.snappy : NXMotion.fade).delay(delay)) { shown = true }
        }
        .animation(NXMotion.state(style), value: chip.text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder private var glyph: some View {
        switch chip.kind {
        case let .list(id):
            NXVoiceListRing(listID: id)
        case .day:
            Image(systemName: "calendar").font(.system(size: NXType.callout, weight: .medium))
        case .deadline:
            EmptyView()
        case .label:
            Image(systemName: "number").font(.system(size: NXType.caption, weight: .semibold)).foregroundStyle(NX.textSecondary)
        case .flag:
            Image(systemName: "flag.fill").font(.system(size: NXType.callout, weight: .medium)).foregroundStyle(NX.ink)
        }
    }

    private var spoken: String {
        switch chip.kind {
        case .list: "List \(chip.text)"
        case .day: "When: \(chip.text)"
        case .deadline: chip.text
        case .label: "Label \(chip.text)"
        case .flag: "Flagged"
        }
    }
}

/// A list's ring in its colour, filled as far as the list is done.
private struct NXVoiceListRing: View {
    @Environment(AppEnvironment.self) private var env
    let listID: UUID

    var body: some View {
        if let list = env.store.list(id: listID) {
            let tasks = env.store.blocks(inList: list.id).filter { $0.kind == .task && $0.trashID == nil }
            let done = tasks.filter(\.isCompleted).count
            NXListIcon(list: list, progress: tasks.isEmpty ? 0 : Double(done) / Double(tasks.count), size: 13)
        }
    }
}

/// Why it couldn't listen, or heard nothing. A microphone that's off is
/// "Openlist can't hear you" (`NXMicOffCard`) instead.
private struct NXVoiceFailure: View {
    let failure: VoiceCaptureFailure

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: failure == .nothingHeard ? "mic" : "mic.slash")
                .font(.system(size: NXType.body, weight: .medium))
            Text(failure.message)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: NXType.subhead))
        .foregroundStyle(failure == .nothingHeard ? NX.textSecondary : NX.deadline)
    }
}

/// What can be said or pressed now: corrections while listening, ↵ add
/// all and esc discard.
private struct NXVoiceFooter: View {
    let draft: NXVoiceDraft

    var body: some View {
        HStack(spacing: 14) {
            Text(lead)
                .lineLimit(1)
                .contentTransition(.opacity)
            Spacer(minLength: 0)
            // ↵ adds while listening and while what was said is read, too.
            let hearing = draft.isListening || draft.isReading
            if !draft.rows.isEmpty || hearing {
                key("↵", draft.saveFailure == nil ? "add all" : "try again",
                    spoken: draft.saveFailure == nil ? "Add all" : "Try again", action: draft.addAll)
            }
            let closes = draft.rows.isEmpty && !hearing
            key("esc", closes ? "close" : "discard", spoken: closes ? "Close" : "Discard", action: draft.discard)
        }
        .font(.system(size: NXType.callout))
        .foregroundStyle(NX.textSecondary)
        .padding(.top, 10)
        .overlay(alignment: .top) { Rectangle().fill(NX.border).frame(height: 1) }
        .padding(EdgeInsets(top: 4, leading: 6, bottom: 0, trailing: 6))
        .animation(NXMotion.fade, value: lead)
    }

    private var lead: String {
        if draft.isListening { return "Say “make that Friday” to fix the last one" }
        if draft.isReading { return draft.voice.intelligence == .available ? "Reading with Apple Intelligence…" : "Reading…" }
        guard !draft.rows.isEmpty else { return "" }
        // The way it started says more over the rows waiting.
        switch draft.trigger {
        case .fn: return "Hold fn to say more"
        case let .key(key): return "\(key) to say more"
        case .click: return draft.voice.usedIntelligence ? "Read by Apple Intelligence" : ""
        }
    }

    /// A key and what it does, which a click does too.
    private func key(_ key: String, _ words: String, spoken: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                NXCap(key, height: 20)
                Text(words)
            }
            // Room for the hover well beside the cap and its words, which
            // keeps the artboard's 20 pt line.
            .padding(.horizontal, 4)
            .frame(height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(NXPressable(.well(7)))
        .padding(.horizontal, -4)
        .help("\(spoken) (\(key))")
        .accessibilityLabel(spoken)
    }
}

// MARK: - Pill

/// The black listening pill: a waveform from the input level, the time
/// rolling, how to stop the way it started, and Stop.
extension NX {
    /// The listening pill: black, and in dark mode the dock's #1C1C1E, so
    /// it stands off a black window.
    static let voicePill = dynamic(light: 0x000000, dark: 0x1C1C1E, increasedLight: 0x000000, increasedDark: 0x2A2A2D)
}

private struct NXVoicePill: View {
    @Environment(\.nextStyle) private var style
    let draft: NXVoiceDraft

    var body: some View {
        HStack(spacing: 14) {
            NXVoiceWaveform(listener: draft.voice.listener, live: draft.isListening)
            status
            if draft.isListening {
                Button(action: draft.stop) {
                    Image(systemName: "stop")
                        .font(.system(size: NXType.micro, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.12), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(NXPressable(.dim))
                .help("Stop")
                .accessibilityLabel("Stop")
                .transition(.opacity)
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, draft.isListening ? 8 : 20)
        .frame(height: 52)
        .environment(\.colorScheme, .dark)
        // Outside the dark scheme, so the pill follows the window's
        // appearance: black, or the dock's raised grey on dark's black.
        .background(NX.voicePill, in: Capsule())
        .overlay { Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1) }
        .shadow(color: .black.opacity(0.3), radius: 20, y: 14)
        .animation(NXMotion.state(style), value: draft.isListening)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Listening")
    }

    @ViewBuilder private var status: some View {
        if let progress = draft.downloadProgress {
            Text("Getting the speech model · \(Int(progress * 100))%")
                .font(.system(size: NXType.callout))
                .monospacedDigit()
                .foregroundStyle(Color(white: 0x8A / 255))
                .contentTransition(NXMotion.number(style))
        } else if case .preparing = draft.voice.phase {
            Text("Getting ready…")
                .font(.system(size: NXType.callout))
                .foregroundStyle(Color(white: 0x8A / 255))
        } else if draft.isReading {
            Label(draft.voice.intelligence == .available ? "Reading with Apple Intelligence…" : "Reading…",
                  systemImage: draft.voice.intelligence == .available ? "apple.intelligence" : "ellipsis")
                .font(.system(size: NXType.callout))
                .foregroundStyle(Color(white: 0xB4 / 255))
        } else {
            NXVoiceElapsed(since: draft.startedAt)
            stopHint
        }
    }

    private var stopHint: some View {
        let hint = draft.trigger.stopHint
        return HStack(spacing: 6) {
            if let lead = hint.lead { Text(lead) }
            if let key = hint.key {
                Text(key)
                    .font(.system(size: NXType.caption, weight: .semibold))
                    .foregroundStyle(Color(white: 0xD6 / 255))
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            Text(hint.trail)
        }
        .font(.system(size: NXType.callout))
        .foregroundStyle(Color(white: 0x8A / 255))
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// The time since listening started, its digits rolling.
private struct NXVoiceElapsed: View {
    @Environment(\.nextStyle) private var style
    let since: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = max(0, Int(context.now.timeIntervalSince(since ?? context.now)))
            Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                .font(.system(size: NXType.body))
                .monospacedDigit()
                .foregroundStyle(Color(white: 0xB4 / 255))
                .contentTransition(NXMotion.number(style))
                .animation(NXMotion.state(style), value: seconds)
                .accessibilityLabel("\(seconds) seconds")
        }
    }
}

/// Fourteen bars that follow the microphone's level, newest on the right.
private struct NXVoiceWaveform: View {
    @Environment(\.nextStyle) private var style
    let listener: VoiceListener
    let live: Bool
    @State private var levels = [Double](repeating: 0, count: 14)

    /// The artboard's bars, as the shape a word makes, which the level scales.
    private static let profile: [Double] = [6, 12, 20, 14, 24, 10, 18, 8, 16, 22, 12, 6, 10, 4].map { $0 / 24 }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<14, id: \.self) { index in
                let level = levels[index]
                let height = 4 + 20 * min(1, level * (0.55 + 0.45 * Self.profile[index]) * 1.4)
                RoundedRectangle(cornerRadius: 2)
                    .fill(.white)
                    .frame(width: 3, height: height)
                    .opacity(0.4 + 0.6 * min(1, level * 1.4))
            }
        }
        .frame(height: 24)
        .task(id: live) {
            while live, !Task.isCancelled {
                let next = Array(levels.dropFirst()) + [max(0, min(1, listener.level))]
                if style.slides { withAnimation(.linear(duration: 0.08)) { levels = next } } else { levels = next }
                try? await Task.sleep(for: .milliseconds(80))
            }
            withAnimation(NXMotion.fade) { levels = levels.map { $0 * 0.2 } }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Toast

/// What ↵ added: the toast, the ink's pill with a round Undo.
private struct NXVoiceToast: View {
    let added: NXVoiceDraft.Added
    let undo: (() -> Void)?

    var body: some View {
        HStack(spacing: 14) {
            Text(added.text)
                .font(.system(size: NXType.subhead))
                .contentTransition(.opacity)
            if let undo {
                Button(action: undo) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: NXGlyph.row, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.14), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(NXPressable(.dim))
                .help("Undo (⌘Z)")
                .accessibilityLabel("Undo")
            }
        }
        .foregroundStyle(.white)
        .frame(minHeight: 48)
        .padding(.leading, 18)
        .padding(.trailing, undo != nil ? 6 : 18)
        .environment(\.colorScheme, .dark)
        .background(NX.inverse, in: Capsule())
        .shadow(color: NX.toastShadow, radius: 20, y: 18)
        .accessibilityElement(children: .combine)
    }
}

extension NX {
    /// MacVoice's card: white at 92% over a blur; the panels' near-black in dark mode.
    static let voiceCard = dynamicAlpha(light: (0xFFFFFF, 0.92), dark: (0x1C1C1E, 0.94),
                                        increasedLight: (0xFFFFFF, 1), increasedDark: (0x1C1C1E, 1))
    /// Its deep shadow, `0 30px 80px rgba(30,30,60,.22)`.
    static let voiceShadow = dynamicAlpha(light: (0x1E1E3C, 0.22), dark: (0x000000, 0.6))
}
