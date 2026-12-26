//
//  NextSettingsData.swift
//  openlist
//
//  Settings' iCloud details and Data group: export, library backup and
//  restore, activity history and reset.
//

import AppKit
import SwiftData
import SwiftUI

/// iCloud's account, transfers and problems, opened beneath the iCloud sync row.
struct NXICloudDetails: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        let state = env.sync.state
        NXSettingDetail {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: state.isEnabled ? "icloud" : "icloud.slash")
                        .font(.system(size: NXType.callout, weight: .semibold))
                    Text(state.title).font(.system(size: NXType.body, weight: .semibold))
                }
                .foregroundStyle(NX.ink)
                Text(state.detail)
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if state.lastUpload != nil || state.lastDownload != nil {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                        if let date = state.lastUpload { transfer("Last upload", date) }
                        if let date = state.lastDownload { transfer("Last download", date) }
                    }
                }
                Button("Check iCloud Status") {
                    env.store.prepareForSync()
                    env.sync.checkAccount()
                    NSApplication.shared.registerForRemoteNotifications()
                }
                .disabled(!state.isEnabled)
                if let error = env.store.syncPreparationError { problem("Files need attention", error) }
                if let error = env.sync.pushRegistrationError { problem("Background updates", error) }
                VStack(alignment: .leading, spacing: 6) {
                    NXCapsTitle(text: "How iCloud sync works")
                    Group {
                        Text("Use the same Apple Account on each device. Transfers run automatically on Apple's schedule, not immediately. Deletions sync too.")
                        Text("macOS can postpone background transfers on low battery, even while charging. Keep this Mac connected to power until its battery recovers if the initial sync is waiting.")
                        Text("Appearance, shortcuts and other app preferences stay on each device. Attachments are imported copies; reattach a file to sync edits made in another app.")
                    }
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 4)
            }
            .padding(.vertical, 10)
        }
        .task { env.sync.checkAccount() }
    }

    private func transfer(_ title: String, _ date: Date) -> some View {
        GridRow {
            Text(title).foregroundStyle(NX.textTertiary)
            Text(NXFormat.moment(date)).foregroundStyle(NX.textSecondary).monospacedDigit()
        }
        .font(.system(size: NXType.caption, weight: .medium))
    }

    private func problem(_ title: String, _ message: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: NXType.callout, weight: .semibold)).foregroundStyle(NX.redText)
            Text(message).font(.system(size: NXType.callout)).foregroundStyle(NX.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

struct NXDataSettings: View {
    @Environment(AppEnvironment.self) private var env

    /// Nothing in Trash counts, a trashed list's lines included, as with the lists.
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]
    @Query(filter: TaskList.availablePredicate) private var lists: [TaskList]

    @State private var isConfirmingReset = false
    @State private var isConfirmingClearHistory = false

    var body: some View {
        let tasks = blocks.filter(\.isTask)
        let completed = tasks.filter(\.isCompleted).count
        let export = env.workbench.export
        // Export every list counts its lists here, with Cancel, once it takes a moment.
        let exporting = export.flatMap { $0.isEveryList && $0.isShown ? $0 : nil }
        NXSettingsGroup(title: "Data") {
            NXSettingRow(label: "Your data",
                         hint: "\(Self.count(lists.count, "list")) · \(Self.count(tasks.count, "task")), \(completed) completed · \(Self.count(blocks.count - tasks.count, "other line"))")
            NXSettingRow(label: "Export every list as Markdown",
                         hint: exporting?.progress
                             ?? "Writes one Markdown file per list, its images and attachments in an assets folder beside it. A list with nested lists becomes one folder holding them all. Existing files are kept.") {
                if let exporting {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { exporting.cancel() }
                } else {
                    Button("Export…") { env.workbench.exportEveryList() }
                        .disabled(export != nil)
                }
            }
            if let library = env.libraryMaintenance {
                NXLibraryBackupRows(library: library)
            }
            NXSettingRow(label: "Activity history",
                         hint: "Clears Activity’s Changes and completion heatmap, and each task’s history, on this Mac and, when connected, in iCloud. Tasks are kept.") {
                Button("Clear All Activity History…", role: .destructive) {
                    isConfirmingClearHistory = true
                }
            }
            NXSettingRow(label: "Reset",
                         hint: "Permanently removes all lists, tasks, labels, and Trash. With iCloud enabled, this also deletes them on your other devices. This cannot be undone.") {
                Button("Delete Everything…", role: .destructive) {
                    isConfirmingReset = true
                }
                .disabled(export != nil || env.workbench.meeting.isActive
                    || env.libraryMaintenance.map { $0.isBusy || $0.hasPendingRestore } == true)
            }
        }
        .sheet(isPresented: $isConfirmingClearHistory) {
            NXConfirmationSheet(title: "Clear all activity history?",
                                message: "This removes every change in Activity, the completion heatmap and each task’s history, including older events, on synced devices. Your tasks are kept.",
                                confirm: "Clear History") { env.workbench.clearActivityHistory() }
        }
        .background {
            // A second sheet, on a view of its own.
            Color.clear.sheet(isPresented: $isConfirmingReset) {
                NXConfirmationSheet(title: "Delete everything?",
                                    message: "All lists, tasks, notes and labels will be permanently removed. These deletions also sync to iCloud and your other devices when connected. Backups and daily snapshots on this Mac are kept.",
                                    confirm: "Delete") { reset() }
            }
        }
    }

    /// "1 list", "3 lists".
    private static func count(_ value: Int, _ noun: String) -> String {
        "\(value) \(noun)\(value == 1 ? "" : "s")"
    }

    private func reset() {
        guard env.workbench.resetLibrary() else { return }
        // Kept beside the library, with titles and notes in them: what an
        // agent changed, and what a sync replaced.
        env.mcp.agentChanges.keep()
        env.chatGPT.cancelHandoffs()
        env.syncConflicts.forgetAll()
        env.calendar.forgetMessages()
        // The page stays open: replacing the route with itself still clears
        // the selection of tasks that are gone, as the reset has closed the
        // details card. A list's or label's screen goes with them.
        switch env.navigator.route {
        case .list, .label: env.navigator.replace(with: .today)
        case let route: env.navigator.replace(with: route)
        }
    }
}

/// Backing up and restoring the whole library, and a restore in progress.
private struct NXLibraryBackupRows: View {
    @Environment(AppEnvironment.self) private var env
    @Bindable var library: LibraryMaintenance
    @State private var confirmsReturn = false

    var body: some View {
        let failure = library.error ?? library.pendingQuitError
        VStack(spacing: 0) {
            NXSettingRow(label: "Library backup and restore",
                         hint: library.isBusy ? "Working with library…"
                             : failure ?? library.status
                             ?? "A complete, unencrypted package of your library, history and files. Keep it somewhere private. Markdown export remains available for readable documents.",
                         hintColor: failure != nil && !library.isBusy ? NX.redText : NX.textTertiary, selectable: true) {
                if library.isBusy { ProgressView().controlSize(.small) }
                HStack(spacing: 6) {
                    Button("Back Up Library…") {
                        Task {
                            // Said in the tray too, as an export is.
                            guard let name = await library.exportBackup() else { return }
                            env.workbench.showTray("Backed up the library to \(NXFormat.quoted(name))", icon: "externaldrive")
                        }
                    }
                    Button("Restore Backup…") { Task { await library.chooseBackup() } }
                }
                .disabled(library.isBusy || library.hasPendingRestore)
            }
            if library.isLocalRestore {
                NXSettingRow(label: "Restored library · Local only",
                             hint: "This copy does not synchronize with iCloud. Your original library is retained separately.") {
                    Button("Return to Original Library…") { confirmsReturn = true }
                        .disabled(library.isBusy || library.hasPendingRestore)
                }
            }
            if library.hasPendingRestore {
                NXSettingRow(label: "Restore pending",
                             hint: "If quitting was stopped by a save error, save your changes and quit again, or cancel the pending restore.") {
                    HStack(spacing: 6) {
                        Button("Quit Openlist") { library.requestQuit() }
                        Button("Cancel Pending Restore") { library.cancelPending() }
                    }
                }
            }
            NXSettingRow(label: "Recovery files", hint: "Your original library and the recovery backups a restore keeps") {
                Button("Show Recovery Files") { library.showRecoveryFiles() }
            }
        }
        .sheet(isPresented: Binding(get: { library.preview != nil }, set: { if !$0 { library.preview = nil } }),
               onDismiss: { library.previewDidDismiss() }) {
            if let preview = library.preview {
                LibraryRestorePreview(preview: preview, library: library)
            }
        }
        .background {
            // A second sheet, on a view of its own.
            Color.clear.sheet(isPresented: $confirmsReturn) {
                NXConfirmationSheet(title: "Return to the original library?",
                                    message: "Open Openlist again after it quits. The original library and its preferences will return, including its previous iCloud behaviour. This restored copy will be retained separately; its changes are not merged into the original.",
                                    confirm: "Return to Original and Quit", isDestructive: false) {
                    Task { await library.returnToOriginal() }
                }
            }
        }
    }
}

/// A confirmation in a Next sheet: Settings' own, Delete List's, and
/// Trash's Hold to Erase and Hold to Empty Trash when clicked rather than
/// held, or used from the keyboard or VoiceOver, which can't hold. The
/// question, what it does, a quieter `detail` if any, and Cancel beside the
/// button that does it. Escape cancels. Return presses the button only when
/// `returnConfirms`, for what Undo takes back or what was chosen on purpose,
/// as Empty Trash; for the rest of what can't be undone, as Settings' and a
/// Trash row's Erase, it presses neither.
struct NXConfirmationSheet: View {
    let title: String
    let message: String
    var detail: String?
    let confirm: String
    var isDestructive = true
    var returnConfirms = false
    let action: () -> Void
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let style = env.workbench.style
        VStack(alignment: .leading, spacing: 16) {
            NXPanelTitle(title)
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .foregroundStyle(NX.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .foregroundStyle(NX.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.system(size: NXType.body))
            .lineSpacing(2)
            HStack(spacing: 8) {
                Spacer()
                // Never styled as the default: Return doesn't cancel, and a
                // filled Cancel would say it does (Alerts › Buttons: "you
                // don't want to make a Cancel button the default button").
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(NXPanelButtonStyle(kind: .secondary))
                Button(confirm, role: isDestructive ? .destructive : nil) {
                    dismiss()
                    action()
                }
                .keyboardShortcut(returnConfirms ? KeyboardShortcut.defaultAction : nil)
                .buttonStyle(NXPanelButtonStyle(kind: isDestructive ? .destructive : .primary))
            }
        }
        .padding(24)
        .frame(width: 430)
        .presentationBackground(NX.card)
        .tint(style.controlTint)
        // Presented from the window, outside the Next shell's style.
        .environment(\.nextStyle, style)
    }
}

/// What a backup holds, before it replaces the library shown on this Mac.
private struct LibraryRestorePreview: View {
    let preview: LibraryBackupPackage.Validated
    @Bindable var library: LibraryMaintenance
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        let style = env.workbench.style
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                NXPanelTitle("Restore this backup?")
                Text("Format \(preview.manifest.version) · \(NXFormat.moment(preview.manifest.createdAt))")
                    .font(.system(size: NXType.callout, weight: .medium))
                    .foregroundStyle(NX.textTertiary)
            }
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 6) {
                row("Lists", "\(preview.snapshot.lists.filter { $0.trashID == nil && $0.mergedIntoID == nil }.count)")
                row("Archived lists", "\(preview.snapshot.lists.filter { $0.isArchived && $0.trashID == nil && $0.mergedIntoID == nil }.count)")
                row("Trash items", "\(preview.snapshot.lists.filter { $0.trashID == $0.id }.count + preview.snapshot.blocks.filter { $0.trashID == $0.id }.count)")
                row("Tasks (including Trash)", "\(preview.snapshot.taskCount)")
                row("Other lines (including Trash)", "\(preview.snapshot.blocks.count - preview.snapshot.taskCount)")
                row("Labels", "\(preview.snapshot.labels.count)")
                row("Activity entries", "\(preview.snapshot.activity.count)")
                row("Calendar records", "\(preview.snapshot.workSessions.count + preview.snapshot.completions.count + preview.snapshot.placements.count)")
                row("Files", "\(preview.manifest.assets.count) · \(ByteCountFormatter.string(fromByteCount: Int64(preview.mediaBytes), countStyle: .file))")
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NX.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(NXHairlineBorder(RoundedRectangle(cornerRadius: 10, style: .continuous), NX.border))
            Text("This replaces the library shown on this Mac with a local-only restored copy. It does not replace, reset or merge your iCloud library. Your original library and a recovery backup are kept.")
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Open Openlist again after it quits to finish. Library preferences will be restored; permissions and connections stay on this Mac. Any open work session will be paused at its last recorded time.")
                .font(.system(size: NXType.callout))
                .foregroundStyle(NX.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if let error = library.error {
                Text(error).font(.system(size: NXType.callout)).foregroundStyle(NX.redText).textSelection(.enabled)
            }
            HStack(spacing: 6) {
                if library.isBusy {
                    ProgressView().controlSize(.small)
                    Text("Working with library…").font(.system(size: NXType.callout)).foregroundStyle(NX.textTertiary)
                }
                Spacer()
                // Still a way out while the restore is prepared: it's dropped
                // then, rather than queued.
                Button("Cancel", role: .cancel) { library.cancelPreview() }
                    .buttonStyle(NXPanelButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button("Restore and Quit", role: .destructive) { Task { await library.confirmRestore() } }
                    .buttonStyle(NXPanelButtonStyle(kind: .destructive))
                    .disabled(library.isBusy)
            }
        }
        .padding(24)
        .frame(width: 490)
        .presentationBackground(NX.card)
        .tint(style.controlTint)
        // Presented from the window, outside the Next shell's style.
        .environment(\.nextStyle, style)
        .interactiveDismissDisabled(library.isBusy)
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(NX.textTertiary)
            Text(value).foregroundStyle(NX.ink).monospacedDigit()
        }
        .font(.system(size: NXType.body))
    }
}
