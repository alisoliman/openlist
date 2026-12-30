//
//  PhoneStates.swift
//  OpenlistiOS
//
//  When things don't work (MacStates, in the Mac's words, as sheets or in
//  place): the microphone off, the calendar not allowed yet, offline, and a
//  sync conflict.
//

import SwiftUI
import UIKit

// MARK: - Microphone off

/// Openlist's page in Settings, where the microphone and calendars are
/// allowed.
enum OpenlistSettingsPage {
    static func open() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

/// "Openlist can't hear you", as a sheet: Voice can't listen. Type instead
/// goes to New task for the same place; Open Settings opens Openlist's page
/// in Settings.
struct PhoneMicOffSheet: View {
    let typeInstead: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        OLFittedSheet {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "mic")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(OL.muted)
                        .frame(width: 44, height: 44)
                        .background(OL.sunken, in: .circle)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(StateWords.micOffTitle)
                            .font(.title3.weight(.bold))
                            .tracking(-0.3)
                            .foregroundStyle(OL.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Text(StateWords.micOffDetail(device: SyncConflictLog.currentDevice))
                            .font(.subheadline)
                            .foregroundStyle(OL.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 30)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { buttons }
                    VStack(spacing: 10) { buttons }
                }
                .padding(.top, 24)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("states.micOff")
        }
    }

    @ViewBuilder private var buttons: some View {
        Button(StateWords.typeInstead) {
            typeInstead()
            dismiss()
        }
        .buttonStyle(.olPill(.well, height: 50, block: true, font: .callout.weight(.semibold)))
        .accessibilityIdentifier("states.micOff.type")
        Button(StateWords.openSettings) {
            OpenlistSettingsPage.open()
            dismiss()
        }
        .buttonStyle(.olPill(.ink, height: 50, block: true, font: .callout.weight(.semibold)))
        .accessibilityIdentifier("states.micOff.settings")
    }
}

// MARK: - Calendar not allowed yet

/// Where events would show before Openlist may read the calendar: four grey
/// blocks, what it's for, and Allow calendar, which asks, then shows the
/// calendar; turned down before the tap (or write-only), it opens Settings.
/// In full where there's nothing else to show; `compact`, a card above what
/// is, as Calendar's days and Today's rows.
struct PhoneCalendarAllow: View {
    var compact = false
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @State private var asking = false
    @State private var shown = false

    var body: some View {
        Group {
            if compact { card } else { full }
        }
        .onAppear { shown = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("states.calendar")
    }

    private func blocks(scale: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 6 * scale) {
            ForEach(Array(StateWords.calendarBlocks.enumerated()), id: \.offset) { index, block in
                RoundedRectangle(cornerRadius: max(3, 8 * scale), style: .continuous)
                    .fill(OLTint(light: 0x111214, block.opacity, dark: 0xFFFFFF, block.opacity + 0.01,
                                 increased: block.opacity * 2, (block.opacity + 0.01) * 2).color)
                    .frame(width: 44 * scale, height: block.height * scale)
                    .scaleEffect(y: shown || style.reduceMotion ? 1 : 0.6, anchor: .top)
                    .opacity(shown ? 1 : 0)
                    .animation(style.fading(OLStyle.snappy).delay(style.reduceMotion ? 0 : Double(index) * 0.05), value: shown)
            }
        }
        .accessibilityHidden(true)
    }

    private var hint: String {
        env.calendar.externalCalendars.access == .denied
            ? "Opens Openlist’s page in Settings" : "Lets Openlist read your calendars’ busy time"
    }

    /// The card: small blocks, the words, and Allow calendar.
    private var card: some View {
        HStack(alignment: .top, spacing: 14) {
            blocks(scale: 0.4)
                .padding(.top, 4)
            VStack(alignment: .leading, spacing: 3) {
                Text(StateWords.calendarTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OL.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(StateWords.calendarDetail)
                    .font(.footnote)
                    .foregroundStyle(OL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button(asking ? "Asking…" : StateWords.allowCalendar, action: allow)
                    .buttonStyle(.olPill(.ink, font: .footnote.weight(.semibold)))
                    .disabled(asking)
                    .padding(.top, 9)
                    .accessibilityHint(hint)
                    .accessibilityIdentifier("states.allowCalendar")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(OL.Tint.settingsCard.color, in: .rect(cornerRadius: 20, style: .continuous))
    }

    private var full: some View {
        VStack(spacing: 0) {
            PaperIllustration(scene: .calendar)
                .frame(maxWidth: 180)
            Text(StateWords.calendarTitle)
                .font(.headline)
                .foregroundStyle(OL.ink)
                .multilineTextAlignment(.center)
                .padding(.top, 18)
                .accessibilityAddTraits(.isHeader)
            Text(StateWords.calendarDetail)
                .font(.subheadline)
                .foregroundStyle(OL.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            Button(asking ? "Asking…" : StateWords.allowCalendar, action: allow)
                .buttonStyle(.olPill(.ink, height: 44, font: .subheadline.weight(.semibold)))
                .disabled(asking)
                .padding(.top, 16)
                .accessibilityHint(hint)
                .accessibilityIdentifier("states.allowCalendar")
        }
        .frame(maxWidth: 340)
        .frame(maxWidth: .infinity)
    }

    /// Asks, unless the answer was already no: then Settings, where it can
    /// be changed. A no just given to the prompt is left at that.
    private func allow() {
        let external = env.calendar.externalCalendars
        guard external.access != .denied else { return OpenlistSettingsPage.open() }
        asking = true
        Task {
            let allowed = await external.allow()
            asking = false
            guard allowed else { return }
            env.haptics.play(.success)
            withAnimation(style.fading(OLStyle.smooth)) { env.calendar.refreshCalendars(now: env.now) }
        }
    }
}

// MARK: - Offline

/// The quiet line under the list while sync can't reach iCloud: a cloud
/// and "Offline. Changes are saved here and sync when you're back."
struct PhoneOfflineLine: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style

    var body: some View {
        let offline = env.sync.isOffline
        VStack(alignment: .leading, spacing: 0) {
            if offline {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "icloud")
                        .font(.footnote.weight(.medium))
                        .accessibilityHidden(true)
                    Text(ICloudSyncState.offlineLine)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
                .padding(.horizontal, OLMetrics.contentInset)
                .padding(.top, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(style.reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 4)))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("states.offline")
            }
        }
        .animation(style.fading(OLStyle.snappy), value: offline)
        .onChange(of: offline) { _, offline in
            AccessibilityNotification.Announcement(offline ? ICloudSyncState.offlineLine : "Back online").post()
        }
    }
}

// MARK: - Sync conflict

/// "Changed on two devices", as a sheet: both versions, older first, each
/// with its device and time, title and day, and a ring to pick it; Keep
/// both and Keep selected. Swiped away, it's offered again next time.
struct PhoneConflictSheet: View {
    let conflict: SyncConflict
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @Environment(\.dismiss) private var dismiss
    @State private var selected: SyncConflict.Side?

    var body: some View {
        let now = env.now
        let notesDiffer = conflict.local.note != conflict.remote.note
        OLFittedSheet {
            VStack(alignment: .leading, spacing: 0) {
                OLSheetTitle(SyncConflictWords.title)
                    .onAppear { env.navigator.conflictShownOffer = env.navigator.conflictOffer }
                    .padding(.top, 30)
                VStack(spacing: 10) {
                    ForEach(conflict.sides, id: \.self) { side in
                        version(side, now: now, showsNote: notesDiffer)
                    }
                }
                .padding(.top, 16)
                if let error = env.syncConflicts.settleError {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(OLFont.meta)
                        .foregroundStyle(OL.danger)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                        .accessibilityIdentifier("states.conflict.error")
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { buttons }
                    VStack(spacing: 10) { buttons }
                }
                .padding(.top, 20)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .animation(style.fading(OLStyle.snappy), value: selected)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("states.conflict")
        }
        .olHaptic(.selection, trigger: selected)
    }

    @ViewBuilder private var buttons: some View {
        Button("Keep both") { settle(both: true) }
            .buttonStyle(.olPill(.well, height: 50, block: true, font: .callout.weight(.semibold)))
            .accessibilityHint("Keeps the selected version, and a copy of the task with the other")
            .accessibilityIdentifier("states.conflict.both")
        Button("Keep selected") { settle(both: false) }
            .buttonStyle(.olPill(.ink, height: 50, block: true, font: .callout.weight(.semibold)))
            .disabled(selected == nil)
            .accessibilityHint(selected == nil ? "Pick a version first" : "")
            .accessibilityIdentifier("states.conflict.keep")
    }

    private func version(_ side: SyncConflict.Side, now: Date, showsNote: Bool) -> some View {
        let version = conflict.version(side)
        let on = selected == side
        let calendar = env.settings.calendar
        let device = SyncConflictLog.currentDevice
        return Button { selected = side } label: {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle().strokeBorder(on ? OL.ink : OL.lineStrong, lineWidth: 1.5)
                    Circle().fill(OL.ink).padding(5).scaleEffect(on || style.reduceMotion ? 1 : 0.2).opacity(on ? 1 : 0)
                }
                .frame(width: 20, height: 20)
                .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(SyncConflictWords.origin(conflict, side, thisDevice: device, calendar: calendar))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(OL.muted)
                        .monospacedDigit()
                    Text(version.title)
                        .font(.callout)
                        .foregroundStyle(OL.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(SyncConflictWords.day(version, now: now, calendar: calendar))
                        .font(.footnote)
                        .foregroundStyle(OL.muted)
                        .monospacedDigit()
                    if showsNote {
                        Text(version.note.isEmpty ? "No note" : version.note)
                            .font(.footnote)
                            .foregroundStyle(OL.muted)
                            .lineLimit(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .background(OLTint(light: 0x111214, on ? 0.07 : 0.04, dark: 0xFFFFFF, on ? 0.1 : 0.06,
                               increased: on ? 0.14 : 0.08, on ? 0.18 : 0.12).color,
                        in: .rect(cornerRadius: 16, style: .continuous))
            .contentShape(.rect(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(OLPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SyncConflictWords.spoken(conflict, side, thisDevice: device, now: now, calendar: calendar))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("states.conflict.\(side.rawValue)")
    }

    /// With no version picked, Keep both keeps the task as it is and copies
    /// the other version.
    private func settle(both: Bool) {
        guard let side = selected ?? (both ? .remote : nil) else { return }
        let undo = env.actions.sceneUndoManager
        // Not settled: the sheet stays, saying why, with both versions.
        guard env.syncConflicts.settle(conflict.id, keeping: side, both: both, store: env.store, undoManager: undo) else {
            env.haptics.play(.error)
            return
        }
        env.haptics.play(.success)
        _ = env.tray.show(both ? "Kept both" : "Kept the selected version", icon: "checkmark.circle", seconds: 4,
                          action: undo?.canUndo == true ? { undo?.undo() } : nil)
        env.navigator.conflict = nil
        dismiss()
    }
}

/// Offers a waiting sync conflict as Today shows, or its task's page: the
/// root presents it (`PhoneNavigator.conflict`). Also as the app comes back
/// to the front on it, and as a conflict is found while it's on show, but
/// never over another sheet, Voice, search or a lifted row.
struct OfferSyncConflict: ViewModifier {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    /// The task whose page this is; nil on Today, which offers any.
    var taskID: UUID?
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                isShown = true
                offer()
            }
            .onDisappear { isShown = false }
            .onChange(of: scenePhase) { _, phase in if phase == .active, isShown { offer() } }
            .onChange(of: env.syncConflicts.conflicts.map(\.id)) { if isShown { offer() } }
    }

    private func offer() {
        let log = env.syncConflicts
        guard env.navigator.conflict == nil, !log.conflicts.isEmpty else { return }
        log.refresh(from: env.store)
        let conflict = taskID.flatMap { log.conflict(for: $0) }
            ?? (taskID == nil ? log.conflicts.first { env.store.block(id: $0.taskID) != nil } : nil)
        guard let conflict else { return }
        // Once whatever is opening has settled.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            let navigator = env.navigator
            // Not over the navigator's own layers, nor over anything presented
            // anywhere in the window: a page's own sheet (a task's Flag and
            // labels, Repeat, Plan at), or one from an iPad's column.
            guard isShown, navigator.conflict == nil, navigator.isQuiet,
                  !PadWindowState.isPresenting(in: PadWindowState.keyWindow) else { return }
            // Each offer its own number: only this one, never shown, is given
            // back, so a later offer's sheet is never taken from under it.
            navigator.conflictOffer &+= 1
            let offer = navigator.conflictOffer
            navigator.conflict = conflict.id
            // A presentation that couldn't happen gives the offer back, so a
            // later one can; a sheet still on its way gets its time.
            try? await Task.sleep(for: .seconds(3))
            if navigator.conflictOffer == offer, navigator.conflictShownOffer != offer, navigator.conflict == conflict.id {
                navigator.conflict = nil
            }
        }
    }
}

extension View {
    /// Offers a waiting sync conflict as this page shows (`OfferSyncConflict`).
    func olOffersSyncConflict(taskID: UUID? = nil) -> some View { modifier(OfferSyncConflict(taskID: taskID)) }
}

// MARK: - Presenting

/// The root's sheets for these states: "Openlist can't hear you" in
/// Voice's place, whose Type instead opens New task for the same place once
/// it has gone, and a sync conflict offered.
struct PhoneStatesPresenter: ViewModifier {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    /// Type instead was chosen: New task opens once the sheet has gone.
    @State private var types: CaptureRequest?

    func body(content: Content) -> some View {
        @Bindable var navigator = env.navigator
        content
            .sheet(item: $navigator.micOff, onDismiss: {
                guard var typed = types else { return }
                types = nil
                typed.listens = false
                navigator.open(.capture(typed))
            }) { request in
                PhoneMicOffSheet { types = request }
                    .environment(env)
                    .environment(\.olStyle, style)
                    .environment(\.appClock, env.clock)
            }
            .sheet(item: Binding(get: { env.syncConflicts.conflict(id: navigator.conflict) },
                                 set: { if $0 == nil { navigator.conflict = nil; env.syncConflicts.settleError = nil } })) { conflict in
                PhoneConflictSheet(conflict: conflict)
                    .environment(env)
                    .environment(\.phoneLibrary, library)
                    .environment(\.olStyle, style)
                    .environment(\.appClock, env.clock)
            }
    }
}
