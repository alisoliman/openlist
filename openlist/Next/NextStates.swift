//
//  NextStates.swift
//  openlist
//
//  When things don't work (MacStates): the microphone off, the calendar
//  not allowed yet, offline, and a sync conflict, in the iPhone's words
//  too. The cards are the voice card's glass: white at .92 over a blur, a
//  white rim, 20 pt corners and the deep shadow.
//

import AppKit
import SwiftUI

// MARK: - Parts

/// A library on its way from iCloud can look like a brand-new one.
/// Only replace the empty page, so existing tasks and drafts stay usable.
struct NXWaitForFirstImport: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library

    func body(content: Content) -> some View {
        if env.sync.state.isAwaitingFirstImport && library.isEmptyLibrary {
            ProgressView("Getting your lists from iCloud…")
                .controlSize(.small)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        } else {
            content
        }
    }
}

/// A state's floating card: 20 pt corners on the voice card's glass.
struct NXStateCard<Content: View>: View {
    var width: CGFloat
    var padding: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(width: width, alignment: .leading)
            .background {
                let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(NX.voiceCard)
                    shape.strokeBorder(NX.panelRim, lineWidth: 1)
                }
                .shadow(color: NX.voiceShadow, radius: 32, y: 24)
            }
    }
}

/// The states' 36 pt capsules: a quiet one on a well ("Type instead",
/// "Keep both") and the ink one that says what happens ("Open Settings",
/// "Allow calendar", "Keep selected"). They press to 0.96; on hover the
/// well dims to .94 and the ink lifts.
struct NXStateButton: View {
    enum Kind { case quiet, primary }

    let title: String
    var kind: Kind = .quiet
    var height: CGFloat = 36
    let action: () -> Void

    init(_ title: String, kind: Kind = .quiet, height: CGFloat = 36, action: @escaping () -> Void) {
        self.title = title
        self.kind = kind
        self.height = height
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: NXType.body, weight: kind == .primary ? .semibold : .medium))
                .foregroundStyle(kind == .primary ? NX.onPrimary : NX.ink)
                .lineLimit(1)
                .padding(.horizontal, height < 36 ? 14 : 16)
                .frame(height: height)
                .background(kind == .primary ? NX.primaryButton : NX.ink(0.06), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(NXPressable(kind == .primary ? .lift : .dim))
        .fixedSize()
    }
}

// MARK: - Microphone off

/// "Openlist can't hear you": the microphone is off for Openlist, so voice
/// can't listen. Type instead goes to the typed field of where voice was
/// started; Open Settings opens Privacy & Security › Microphone.
struct NXMicOffCard: View {
    let typeInstead: () -> Void
    let openSettings: () -> Void

    var body: some View {
        NXStateCard(width: 380) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "mic")
                        .font(.system(size: NXGlyph.bar, weight: .medium))
                        .foregroundStyle(NX.textSecondary)
                        .frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(StateWords.micOffTitle)
                            .font(.system(size: NXType.row, weight: .semibold))
                            .foregroundStyle(NX.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text(StateWords.micOffDetail(device: "Mac"))
                            .font(.system(size: NXType.body))
                            .foregroundStyle(NX.textSecondary)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    NXStateButton(StateWords.typeInstead, action: typeInstead)
                        .help("Write the task instead")
                    NXStateButton(StateWords.openSettings, kind: .primary, action: openSettings)
                        .help("Open Privacy & Security › Microphone in System Settings")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(StateWords.micOffTitle)
    }

    /// System Settings at Privacy & Security › Microphone.
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
}

// MARK: - Calendar not allowed yet

/// Where events would show before Openlist may read the calendar:
/// what it's for, and Allow calendar, which asks, then shows
/// the calendar; turned down before the tap (or write-only), it opens
/// System Settings › Privacy & Security › Calendars. In full where there's
/// nothing else to show; `compact`, a card beside what is, such as the
/// Calendar's rail.
struct NXCalendarAllow: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    var width: CGFloat = 380
    var compact = false
    @State private var asking = false
    @State private var shown = false

    var body: some View {
        if compact { card } else { full }
    }

    private func blocks(scale: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 6 * scale) {
            ForEach(Array(StateWords.calendarBlocks.enumerated()), id: \.offset) { index, block in
                RoundedRectangle(cornerRadius: max(3, 8 * scale), style: .continuous)
                    .fill(NX.ink(block.opacity))
                    .frame(width: 44 * scale, height: block.height * scale)
                    // The blocks settle in one after another.
                    .scaleEffect(y: shown || !style.slides ? 1 : 0.6, anchor: .top)
                    .opacity(shown ? 1 : 0)
                    .animation(NXMotion.state(style).delay(style.slides ? Double(index) * 0.05 : 0), value: shown)
            }
        }
        .accessibilityHidden(true)
    }

    /// The card: small blocks, the words, and Allow calendar, in a well.
    private var card: some View {
        HStack(alignment: .top, spacing: 14) {
            blocks(scale: 0.34)
                .padding(.top, 3)
            VStack(alignment: .leading, spacing: 3) {
                Text(StateWords.calendarTitle)
                    .font(.system(size: NXType.body, weight: .semibold))
                    .foregroundStyle(NX.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(StateWords.calendarDetail)
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textSecondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                NXStateButton(asking ? "Asking…" : StateWords.allowCalendar, kind: .primary, height: 30, action: allow)
                    .disabled(asking)
                    .padding(.top, 9)
                    .help(help)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(NX.ink(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onAppear { shown = true }
        .accessibilityElement(children: .contain)
    }

    private var help: String {
        env.calendar.externalCalendars.access == .denied
            ? "Open Privacy & Security › Calendars in System Settings"
            : "Let Openlist read your calendars’ busy time"
    }

    private var full: some View {
        VStack(spacing: 0) {
            PaperIllustration(scene: .calendar)
                .frame(maxWidth: 180)
            Text(StateWords.calendarTitle)
                .font(.system(size: NXType.row, weight: .semibold))
                .foregroundStyle(NX.ink)
                .padding(.top, 18)
                .accessibilityAddTraits(.isHeader)
            Text(StateWords.calendarDetail)
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.textSecondary)
                .lineSpacing(3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            NXStateButton(asking ? "Asking…" : StateWords.allowCalendar, kind: .primary, action: allow)
                .disabled(asking)
                .padding(.top, 14)
                .help(help)
        }
        .frame(width: width)
        .onAppear { shown = true }
        .accessibilityElement(children: .contain)
    }

    /// Asks, unless the answer was already no: then Settings, where it can
    /// be changed. A no just given to the prompt is left at that.
    private func allow() {
        let external = env.calendar.externalCalendars
        guard external.access != .denied else { return Self.openSettings() }
        asking = true
        Task {
            let allowed = await external.allow()
            asking = false
            if allowed { withAnimation(NXMotion.panel(style)) { env.calendar.refreshCalendars() } }
        }
    }

    static func openSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") else { return }
        NSWorkspace.shared.open(url)
    }
}

// MARK: - Offline

/// The quiet line under the list while sync can't reach iCloud: a cloud
/// and "Offline. Changes are saved here and sync when you're back."
struct NXOfflineLine: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style

    var body: some View {
        let offline = env.sync.isOffline
        VStack(alignment: .leading, spacing: 0) {
            if offline {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "icloud")
                        .font(.system(size: NXType.body, weight: .medium))
                        .foregroundStyle(NX.textSecondary)
                        .accessibilityHidden(true)
                    Text(ICloudSyncState.offlineLine)
                        .font(.system(size: NXType.body))
                        .foregroundStyle(NX.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 14)
                .padding(.horizontal, 10)
                .transition(NXMotion.transition(.opacity.combined(with: .offset(y: 4)), style))
                .accessibilityElement(children: .combine)
            }
        }
        .animation(NXMotion.state(style), value: offline)
        // Coming and going, it's said, as a status is.
        .onChange(of: offline) { _, offline in
            AccessibilityNotification.Announcement(offline ? ICloudSyncState.offlineLine : "Back online").post()
        }
    }
}

// MARK: - Sync conflict

/// "Changed on two devices": both versions, older first, each with its
/// device and time, title and day, and a ring to pick it; Keep both and
/// Keep selected.
struct NXConflictCard: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let conflict: SyncConflict

    private var selected: SyncConflict.Side? { env.syncConflicts.picked }

    var body: some View {
        let now = Date.now
        let notesDiffer = conflict.local.note != conflict.remote.note
        NXStateCard(width: 400, padding: 18) {
            VStack(alignment: .leading, spacing: 0) {
                Text(SyncConflictWords.title)
                    .font(.system(size: NXType.row, weight: .semibold))
                    .foregroundStyle(NX.ink)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 8) {
                    ForEach(conflict.sides, id: \.self) { side in
                        version(side, now: now, showsNote: notesDiffer)
                    }
                }
                .padding(.top, 12)
                if let error = env.syncConflicts.settleError {
                    Text(error)
                        .font(.system(size: NXType.callout, weight: .medium))
                        .foregroundStyle(NX.deadline)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                }
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    NXStateButton("Keep both") { NXConflictKeys.settle(env: env, style: style, both: true) }
                        .help("Keep the selected version, and a copy of the task with the other")
                    NXStateButton("Keep selected", kind: .primary) { NXConflictKeys.settle(env: env, style: style, both: false) }
                        .disabled(selected == nil)
                        .opacity(selected == nil ? 0.45 : 1)
                        .help(selected == nil ? "Pick a version first (↑ ↓)" : "Keep the selected version (↵)")
                }
                .padding(.top, 14)
            }
        }
        .animation(NXMotion.state(style), value: selected)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SyncConflictWords.title)
        // Over the window, it's what VoiceOver reads, and it says so.
        .accessibilityAddTraits(.isModal)
        .onAppear {
            AccessibilityNotification.Announcement("\(SyncConflictWords.title). Pick a version to keep.").post()
        }
    }

    private func version(_ side: SyncConflict.Side, now: Date, showsNote: Bool) -> some View {
        let version = conflict.version(side)
        let on = selected == side
        let calendar = env.settings.calendar
        return Button { env.syncConflicts.picked = side } label: {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle().strokeBorder(on ? NX.ink : NX.openRing, lineWidth: 1.5)
                    Circle().fill(NX.ink).padding(4).scaleEffect(on ? 1 : 0.2).opacity(on ? 1 : 0)
                }
                .frame(width: 16, height: 16)
                .padding(.top, 2)
                VStack(alignment: .leading, spacing: 0) {
                    Text(SyncConflictWords.origin(conflict, side, thisDevice: "Mac", calendar: calendar))
                        .font(.system(size: NXType.callout, weight: .semibold))
                        .foregroundStyle(NX.textSecondary)
                        .monospacedDigit()
                    Text(version.title)
                        .font(.system(size: NXType.subhead))
                        .foregroundStyle(NX.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                    Text(SyncConflictWords.day(version, now: now, calendar: calendar))
                        .font(.system(size: NXType.callout))
                        .foregroundStyle(NX.textSecondary)
                        .monospacedDigit()
                    if showsNote {
                        Text(version.note.isEmpty ? "No note" : version.note)
                            .font(.system(size: NXType.callout))
                            .foregroundStyle(NX.textTertiary)
                            .lineLimit(2)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(NX.ink(on ? 0.07 : 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(NXPressable(.dim))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SyncConflictWords.spoken(conflict, side, thisDevice: "Mac", now: now, calendar: calendar))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

}

/// The conflict card's keys, which the window's key monitor hands it while
/// it's up: ↑ and ↓ pick a version, ↵ keeps it, esc leaves it for later;
/// the rows' keys wait behind it.
@MainActor
enum NXConflictKeys {
    static func handle(_ key: UInt16, env: AppEnvironment) -> Bool {
        let log = env.syncConflicts
        guard let conflict = log.conflict(id: log.offered) else { return false }
        switch key {
        case 126: pick(-1, in: conflict, log: log)
        case 125: pick(1, in: conflict, log: log)
        case 36, 76: if log.picked != nil { settle(env: env, style: env.workbench.style, both: false) }
        case 53:
            log.settleError = nil
            log.offered = nil
        case 48: return false
        default: break
        }
        return true
    }

    static func pick(_ step: Int, in conflict: SyncConflict, log: SyncConflictLog) {
        let sides = conflict.sides
        guard let current = log.picked.flatMap({ sides.firstIndex(of: $0) }) else {
            log.picked = step > 0 ? sides.first : sides.last
            return
        }
        log.picked = sides[min(max(current + step, 0), sides.count - 1)]
    }

    /// Keep selected, or Keep both, as one Undo: with no version picked,
    /// Keep both keeps the task as it is and copies the other version.
    static func settle(env: AppEnvironment, style: NextStyle, both: Bool) {
        let log = env.syncConflicts
        guard let id = log.offered, let side = log.picked ?? (both ? .remote : nil) else { return }
        let workbench = env.workbench
        let undo = workbench.undoManager
        if let undo { workbench.separateUndoStep(using: undo) }
        var settled = false
        withAnimation(NXMotion.state(style)) {
            settled = log.settle(id, keeping: side, both: both, store: env.store, undoManager: undo)
        }
        // Not settled: the card stays, saying why, with both versions.
        if settled { log.offered = nil }
    }
}

/// The conflict card over the window's main pane, on a scrim, as ⌘K's
/// panel floats: offered as Today shows, or the task's details open, while
/// one is waiting. Esc, or a click on the scrim, leaves it for next time.
struct NXConflictLayer: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style

    var body: some View {
        let log = env.syncConflicts
        let conflict = log.conflict(id: log.offered)
        ZStack {
            if let conflict {
                NX.scrim
                    .contentShape(Rectangle())
                    .onTapGesture { close() }
                    .transition(.opacity)
                NXConflictCard(conflict: conflict)
                    .id(conflict.id)
                    .transition(NXMotion.transition(.opacity.combined(with: .scale(scale: 0.98)), style))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(NXMotion.panel(style), value: conflict?.id)
        .onAppear(perform: offer)
        .onChange(of: env.navigator.route) { offer() }
        .onChange(of: env.workbench.inspectedTaskID) { offer() }
        .onChange(of: log.conflicts.map(\.id)) { _, ids in
            // Found while Today is on show: offered the next time it shows.
            if let offered = log.offered, !ids.contains(offered) { log.offered = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in offer() }
    }

    /// Offers the open task's conflict, or on Today the first waiting.
    private func offer() {
        let log = env.syncConflicts
        guard log.offered == nil, !log.conflicts.isEmpty else { return }
        if let id = env.workbench.inspectedTaskID, let conflict = log.conflict(for: id) {
            log.offered = conflict.id
        } else if env.navigator.route == .today,
                  let conflict = log.conflicts.first(where: { env.store.block(id: $0.taskID) != nil }) {
            log.offered = conflict.id
        }
    }

    private func close() {
        env.syncConflicts.settleError = nil
        env.syncConflicts.offered = nil
    }
}
