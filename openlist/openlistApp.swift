//
//  openlistApp.swift
//  openlist
//

import SwiftData
import SwiftUI

@main
struct openlistApp: App {
    @NSApplicationDelegateAdaptor(OpenlistApplicationDelegate.self) private var applicationDelegate
    private let container: ModelContainer?
    private let startupError: String?
    private let recoveryStorage: LibraryRestoreStorage
    @State private var env: AppEnvironment?

    init() {
        #if canImport(OpenlistMCP)
        if CommandLine.arguments.dropFirst().first == "--prepare-dot" {
            exit(DotInvitation.stage() ? EXIT_SUCCESS : EXIT_FAILURE)
        }
        #endif
        // Observe before opening the store so early CloudKit setup errors are
        // visible. Review/unsigned builds explicitly opt out, not into another DB.
        let reason = ICloudConfiguration.unavailableReason
        let sync = ICloudSyncMonitor(unavailableReason: reason)
        let storage = LibraryRestoreStorage(originalStoreURL: StoreLocation.storeURL, originalMediaURL: MediaStore.defaultDirectory)
        recoveryStorage = storage
        do {
            let reader = try BackupSnapshotReader(schema: AppPersistence.schema)
            let startup = try storage.activatePending(currentSettings: .init(defaults: ReviewSession.defaults), using: reader)
            let loaded = try AppPersistence.openSelected(startup, storage: storage, iCloudUnavailableReason: reason)
            try storage.applySettings(startup, to: ReviewSession.defaults)
            try MediaStore.shared.selectStartupDirectory(startup.mediaURL)
            if storage.needsDerivedReset(startup, defaults: ReviewSession.defaults) {
                // No environment, foreground observer or other publisher exists
                // yet. Submit the reset before constructing any of those paths.
                NotificationService.shared.beginLibraryRestoreAtStartup()
            }
            container = loaded.container
            startupError = nil
            sync.state.unavailableReason = loaded.iCloudUnavailableReason
            if reason == nil { sync.startupWarning = loaded.iCloudUnavailableReason }

            // Store and @Query must share the main context: views pass their
            // models into mutations, so saving a second context loses edits.
            let context = loaded.container.mainContext
            let environment = AppEnvironment(context: context, sync: sync,
                libraryID: try? LibraryIdentity.read(at: startup.storeURL),
                libraryStorage: storage, libraryStartup: startup)
            _env = State(initialValue: environment)
            // Quick Add floats in a panel of its own rather than a scene.
            QuickCapturePanel.shared.install(env: environment, container: loaded.container)
            // So does voice capture's card and pill, over any app.
            VoicePanel.shared.install(env: environment, container: loaded.container)
            // The menu bar's Today ring and its panel (MacMenuBar), AppKit's
            // own, so the window's scenes don't redraw with it.
            NXMenuBarItem.shared.install(env: environment, container: loaded.container)
            // Menu-bar-only launches must also migrate files and start sync,
            // and take ⌃Space, which needs no window.
            applicationDelegate.onDidLaunch = { [weak environment] in
                guard let environment else { return }
                environment.bootstrap()
                environment.libraryMaintenance?.startDailySnapshots(settings: environment.settings)
                QuickCapturePanel.shared.installHotKeys(settings: environment.settings)
                // Services ▸ Add to Openlist, from any app.
                NSApp.servicesProvider = CaptureService.shared
                NSUpdateDynamicServices()
            }
            // A task just handed off starts now, its toast still up or not.
            applicationDelegate.hasPendingNotifications = { [weak environment] in
                NotificationService.shared.reminders.isRefreshing || environment?.handoffs.hasUnstarted == true
            }
            applicationDelegate.finishPendingNotifications = { [weak environment] in
                await environment?.handoffs.startBeforeQuitting()
                return await NotificationService.shared.reminders.drainForTermination()
            }
            applicationDelegate.persistPendingChanges = { [weak environment] in
                guard let environment else { return }
                // Rows still in the completion dwell show as done; write them first.
                environment.workbench.flushClosings()
                // With nothing to write, a save would only refresh again what
                // the last one did.
                guard environment.store.hasUnsavedChanges || environment.store.persistenceError != nil else { return }
                do { try environment.store.persistChanges() }
                catch {
                    environment.store.persistenceError = "Your latest changes could not be saved. \(error.localizedDescription)"
                    throw error
                }
            }
        } catch {
            container = nil
            _env = State(initialValue: nil)
            startupError = error.localizedDescription
        }
        applicationDelegate.sync = sync
    }

    var body: some Scene {
        Window("Openlist", id: WindowID.main) {
            if let env, let container {
                // Its motion is the Next style's, which follows Reduce Motion,
                // for keys as well as clicks.
                RootView()
                    .frame(minWidth: 640, minHeight: 420)
                    .environment(env)
                    .modelContainer(container)
                    .preferredColorScheme(env.settings.appearance.colorScheme)
                    .environment(\.calendar, env.settings.calendar)
                    .environment(\.openURL, OpenURLAction { url in
                        // Widget links share the item-link scheme; openLink claims
                        // the ones this build can open before item-link handling.
                        guard LocalLink.isLocal(url) else { return .systemAction }
                        env.openLink(url)
                        return .handled
                    })
                    .task { env.bootstrap() }
                    .onOpenURL { url in
                        // Widget and Settings links handle their own activation.
                        // Quick Add floats over the app in front.
                        if !env.openLink(url) { NSApplication.shared.activate(ignoringOtherApps: true) }
                    }
                    .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
            } else {
                LibraryFailureView(message: startupError ?? "", storage: recoveryStorage)
            }
        }
        .defaultSize(width: 1_180, height: 780)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .handlesExternalEvents(matching: ["*"])
        .commands {
            if let env { AppCommands(env: env) }
        }

        // Openlist ▸ Settings… (⌘,) and the sidebar's gear open it.
        Settings {
            if let env, let container {
                NextSettingsWindow()
                    .environment(env)
                    .modelContainer(container)
                    .preferredColorScheme(env.settings.appearance.colorScheme)
                    .environment(\.calendar, env.settings.calendar)
            }
        }

        // A task's details in a window of their own (Open in new window).
        WindowGroup("Task", id: WindowID.task, for: UUID.self) { $id in
            if let env, let container {
                NXTaskWindow(taskID: id)
                    .environment(env)
                    .modelContainer(container)
                    .preferredColorScheme(env.settings.appearance.colorScheme)
                    .environment(\.calendar, env.settings.calendar)
            }
        }
        .commandsRemoved()
        .defaultSize(width: 540, height: 760)
        .windowResizability(.contentMinSize)

        // Beside the main window rather than over it, so a key can be tried
        // while its line is read; Help ▸ and ⌘/ show and hide it.
        UtilityWindow("Keyboard Shortcuts", id: WindowID.shortcuts) {
            if let env {
                ShortcutsSheet()
                    .environment(env)
                    .preferredColorScheme(env.settings.appearance.colorScheme)
                    .onAppear { env.isShowingShortcuts = true }
                    .onDisappear { env.isShowingShortcuts = false }
            }
        }
        .commandsRemoved()
        .defaultSize(width: 820, height: 640)
        .windowResizability(.contentSize)
    }
}

enum WindowID {
    static let main = "main"
    static let shortcuts = "shortcuts"
    static let task = "task"
}

/// The window when the library can't open: no shell, tray or notices, just
/// what happened and the ways out, on Next paper with the panels' title and
/// buttons.
private struct LibraryFailureView: View {
    let message: String
    let storage: LibraryRestoreStorage
    /// Why the way out just chosen couldn't be prepared, said here under the
    /// reason rather than in an alert after the one that asked.
    @State private var recoveryError: String?

    var body: some View {
        // A restore still waiting to finish is what failed, before it
        // touched the library in use.
        let unfinished = (try? storage.canCancelPending()) == true
        let returning = unfinished && (try? storage.pending())?.destinationGeneration == nil
        VStack(spacing: 14) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: NXGlyph.hero))
                .foregroundStyle(NX.ink(0.4))
                .accessibilityHidden(true)
            NXPanelTitle(!unfinished ? "Your saved data could not be opened"
                : returning ? "The return to your original library couldn’t finish" : "The restore couldn’t finish")
                .multilineTextAlignment(.center)
            Text(unfinished
                 ? "Your current library is unchanged. Cancel the pending restore to keep using it, or quit and open Openlist again to try once more.\n\n\(message)"
                 : "Your existing database has not been replaced. Check available disk space and file permissions, then restart Openlist.\n\n\(message)")
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 460)
                .textSelection(.enabled)
            if let recoveryError {
                NXSheetError(recoveryError)
                    .frame(maxWidth: 460)
                    .textSelection(.enabled)
            }
            HStack(spacing: 8) {
                if unfinished {
                    Button("Cancel Pending Restore and Quit") {
                        recoveryError = nil
                        do { try storage.cancelPending(); ApplicationQuit.request() }
                        catch { showRecoveryError(error) }
                    }
                    .buttonStyle(NXPanelButtonStyle(kind: .secondary))
                }
                if (try? storage.selection())?.generation != nil {
                    Button("Return to Original and Quit") {
                        recoveryError = nil
                        let alert = NSAlert()
                        alert.messageText = "Return to the original library?"
                        alert.informativeText = "Open Openlist again after it quits. The original library will be verified before opening; this restored library's files will be retained for recovery."
                        alert.addButton(withTitle: "Return to Original and Quit")
                        alert.addButton(withTitle: "Cancel")
                        if alert.runModal() == .alertFirstButtonReturn {
                            do { try storage.queueReturnToOriginal(); ApplicationQuit.request() }
                            catch { showRecoveryError(error) }
                        }
                    }
                    .buttonStyle(NXPanelButtonStyle(kind: .secondary))
                }
                Button("Quit Openlist") { ApplicationQuit.request() }
                    .buttonStyle(NXPanelButtonStyle(kind: .secondary))
            }
            .padding(.top, 6)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NX.paper)
    }

    private func showRecoveryError(_ error: Error) {
        recoveryError = "Recovery could not be prepared. \(error.localizedDescription)"
    }
}
