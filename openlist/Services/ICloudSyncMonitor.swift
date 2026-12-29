#if os(macOS)
import AppKit
#else
import UIKit
#endif
import CloudKit
import CoreData
import Foundation
import Network
import OSLog

@Observable
@MainActor
final class ICloudSyncMonitor {
    var state: ICloudSyncState {
        didSet { if state.isOffline != oldValue.isOffline { updateOffline() } }
    }
    /// Offline as the line shows it: going offline waits `offlineDelay`, so
    /// a moment without the network doesn't flash it and announce it; coming
    /// back is at once.
    private(set) var showsOffline = false
    @ObservationIgnored private var offlineTask: Task<Void, Never>?
    @ObservationIgnored var offlineDelay: Duration = .milliseconds(1500)
    var pushRegistrationError: String?
    var startupWarning: String?
    /// Told, after a pause, of a remote change, a finished import or the app
    /// coming to the front, and whether there's news to read.
    @ObservationIgnored var onRemoteChange: ((_ hasNews: Bool) -> Void)? {
        didSet { if needsRefresh { scheduleRemoteRefresh() } }
    }
    /// Whether anything but this app has written to the library since this
    /// was last asked (`OutsideWrites`), or a refresh has something to try
    /// again. Nil counts as yes.
    @ObservationIgnored var hasNews: (() -> Bool)?
    /// The pause after the last remote change, in seconds.
    nonisolated static let pause = 0.5
    /// Whether coming to the front counts as news. iOS suspends the app in
    /// the background, so it catches up as it comes back; the Mac's runs on,
    /// and its timers, the day's change and waking reach it there.
    #if os(macOS)
    @ObservationIgnored var catchesUpInFront = false
    #else
    @ObservationIgnored var catchesUpInFront = true
    #endif
    /// Told when an export that started at the date given has gone through:
    /// every edit saved before then is in iCloud (`SyncConflictLog`).
    @ObservationIgnored var onExported: ((Date) -> Void)?
    /// Told at once of a remote change or a finished import, without
    /// `onRemoteChange`'s pause, so sync conflicts read history before an
    /// export can follow, and what's on screen reads again before an edit
    /// there can save over what came in.
    @ObservationIgnored var onImported: (() -> Void)?
    #if DEBUG
    /// A review session's Offline (`OpenlistReviewOffline=1`), whose
    /// library never syncs.
    var reviewOffline = ReviewSession.identifier != nil
        && ProcessInfo.processInfo.environment["OpenlistReviewOffline"] == "1"
    #endif
    @ObservationIgnored private var path: NWPathMonitor?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var accountTask: Task<Void, Never>?
    private var needsRefresh = false
    @ObservationIgnored private var cameToFront = false
    private var accountChangedAt: Date?
    private let logger = Logger(subsystem: "solimanali.openlist", category: "iCloud")

    private let watchesNetwork: Bool

    /// `watchesNetwork` false leaves the network path and the account to the
    /// caller, as the checks do: CloudKit ends an unsigned process that asks
    /// for an account.
    init(unavailableReason: String?, watchesNetwork: Bool = true) {
        self.watchesNetwork = watchesNetwork
        state = ICloudSyncState(unavailableReason: unavailableReason)
        observers.append(NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event,
                  let snapshot = CloudEventSnapshot(event) else { return }
            MainActor.assumeIsolated {
                guard let self, self.state.isEnabled else { return }
                self.receive(snapshot)
            }
        })
        observe(.NSPersistentStoreRemoteChange) { monitor in
            monitor.onImported?()
            monitor.scheduleRemoteRefresh()
        }
        observe(.CKAccountChanged) { monitor in
            monitor.accountChangedAt = .now
            monitor.state.accountChanged()
            monitor.checkAccount()
        }
        observe(Self.didBecomeActive) { monitor in
            monitor.checkAccount()
            // A write while suspended may have arrived without a notification.
            // Read it before the user can edit a stale line.
            monitor.onImported?()
            monitor.cameToFront = true
            monitor.scheduleRemoteRefresh()
        }
        if watchesNetwork { watchNetwork() }
    }

    #if DEBUG
    /// A review session drawn as synced (`OpenlistReviewSynced=1`), as a
    /// signed build's sidebar is in the README's screenshots.
    let reviewSynced = ReviewSession.identifier != nil
        && ProcessInfo.processInfo.environment["OpenlistReviewSynced"] == "1"
    #endif

    /// Whether the quiet Offline line shows under the list: sync is on and
    /// can't reach iCloud, for more than a moment.
    var isOffline: Bool {
        #if DEBUG
        if reviewOffline { return true }
        #endif
        return showsOffline
    }

    private func updateOffline() {
        guard state.isOffline else {
            offlineTask?.cancel()
            offlineTask = nil
            if showsOffline { showsOffline = false }
            return
        }
        guard !showsOffline, offlineTask == nil else { return }
        offlineTask = Task { [weak self, offlineDelay] in
            try? await Task.sleep(for: offlineDelay)
            guard !Task.isCancelled, let self else { return }
            offlineTask = nil
            if state.isOffline { showsOffline = true }
        }
    }

    /// Follows whether this device has a network path, while sync is on.
    private func watchNetwork() {
        guard state.isEnabled else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            // A connection made on demand (a VPN that dials when asked) is
            // a path, not offline.
            let reachable = path.status != .unsatisfied
            Task { @MainActor in
                guard let self, self.state.isNetworkReachable != reachable else { return }
                self.state.isNetworkReachable = reachable
                // Back online: CloudKit tries again by itself, and the account
                // may need checking.
                if reachable { self.checkAccount() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "solimanali.openlist.network"))
        path = monitor
    }

    #if os(macOS)
    private static let didBecomeActive = NSApplication.didBecomeActiveNotification
    #else
    private static let didBecomeActive = UIApplication.didBecomeActiveNotification
    #endif

    isolated deinit {
        path?.cancel()
        offlineTask?.cancel()
        refreshTask?.cancel()
        accountTask?.cancel()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    private func observe(
        _ name: Notification.Name,
        handler: @escaping @MainActor (ICloudSyncMonitor) -> Void
    ) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state.isEnabled else { return }
                handler(self)
            }
        })
    }

    func checkAccount() {
        guard state.isEnabled, watchesNetwork else { return }
        accountTask?.cancel()
        accountTask = Task { [weak self] in
            do {
                let status = try await CKContainer(identifier: ICloudConfiguration.containerIdentifier).accountStatus()
                guard !Task.isCancelled, let self else { return }
                // iCloud answered: with a path, it's reachable again.
                state.networkRecovered()
                switch status {
                case .available: state.account = .available
                case .noAccount: state.account = .signedOut
                case .restricted: state.account = .restricted
                case .temporarilyUnavailable: state.account = .temporarilyUnavailable
                case .couldNotDetermine: state.account = .failed("Try checking again when you are online.")
                @unknown default: state.account = .failed("This version of \(ICloudSyncState.systemName) returned an unknown account status.")
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                logger.error("iCloud account check failed: \(error.localizedDescription)")
                // Offline, or with iCloud busy, the account is as it was: it's
                // checked again as Openlist comes back to the front.
                guard !ICloudError.isTransient(error) else { return }
                state.account = .failed(ICloudError.message(for: error))
            }
        }
    }

    private func receive(_ event: CloudEventSnapshot) {
        if let accountChangedAt, event.startDate < accountChangedAt { return }
        guard let endDate = event.endDate else {
            state.begin(event.operation, id: event.identifier)
            return
        }
        state.finish(event.operation, id: event.identifier, at: endDate, error: event.error, isTransient: event.isTransient,
                     isNetwork: event.isNetwork)
        if let error = event.error { logger.error("iCloud operation failed: \(error)") }
        if event.operation == .download, event.error == nil { onImported?() }
        if event.operation == .upload, event.error == nil { onExported?(event.startDate) }
        if event.operation == .download, event.error == nil { scheduleRemoteRefresh() }
    }

    private nonisolated struct CloudEventSnapshot: Sendable {
        let operation: ICloudSyncState.Operation
        let identifier: UUID
        let startDate: Date
        let endDate: Date?
        let error: String?
        /// The failure is one CloudKit tries again by itself, like being offline.
        let isTransient: Bool
        /// The failure was for want of the network.
        let isNetwork: Bool

        init?(_ event: NSPersistentCloudKitContainer.Event) {
            switch event.type {
            case .setup: operation = .setup
            case .import: operation = .download
            case .export: operation = .upload
            @unknown default: return nil
            }
            identifier = event.identifier
            startDate = event.startDate
            endDate = event.endDate
            error = event.succeeded || event.endDate == nil
                ? nil : (event.error.map { ICloudError.message(for: $0) } ?? "The iCloud operation did not finish successfully.")
            isTransient = error != nil && event.error.map(ICloudError.isTransient) == true
            isNetwork = error != nil && event.error.map(ICloudError.isNetwork) == true
        }
    }

    private func scheduleRemoteRefresh() {
        needsRefresh = true
        guard onRemoteChange != nil else { return }
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.pause))
            guard !Task.isCancelled, let self else { return }
            needsRefresh = false
            let catchesUp = cameToFront && catchesUpInFront
            cameToFront = false
            // Asked even to catch up, so the next answer counts from here.
            let isNews = hasNews?() ?? true
            onRemoteChange?(isNews || catchesUp)
        }
    }
}

#if os(macOS)
@MainActor
final class OpenlistApplicationDelegate: NSObject, NSApplicationDelegate {
    var sync: ICloudSyncMonitor?
    var onDidLaunch: (() -> Void)?
    var persistPendingChanges: (() throws -> Void)?
    var finishPendingNotifications: (() async -> Bool)?
    var hasPendingNotifications: (() -> Bool)?
    private var isTerminating = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        onDidLaunch?()
    }

    func applicationDidResignActive(_ notification: Notification) {
        guard !isTerminating else { return }
        commitEditingDrafts()
        Task { @MainActor in
            await Task.yield()
            try? persistPendingChanges?()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard persistPendingChanges != nil else { return .terminateNow }
        guard !isTerminating else { return .terminateLater }
        isTerminating = true
        commitEditingDrafts()
        Task { @MainActor in
            do {
                try await TerminationDrain.run(commitDrafts: commitEditingDrafts,
                    persist: { try self.persistPendingChanges?() },
                    wait: { await self.finishPendingNotifications?() ?? true },
                    hasPendingWork: { self.hasPendingNotifications?() ?? false },
                    finish: { sender.reply(toApplicationShouldTerminate: true) })
            } catch {
                // Preserve retryable edits and show the Store's save error.
                isTerminating = false
                sender.reply(toApplicationShouldTerminate: false)
            }
        }
        return .terminateLater
    }

    private func commitEditingDrafts() {
        NotificationCenter.default.post(name: .commitPendingEditorDrafts, object: nil)
        for window in NSApplication.shared.windows { window.makeFirstResponder(nil) }
    }

    func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        sync?.pushRegistrationError = nil
    }

    func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        sync?.pushRegistrationError = "Background change notifications are unavailable. \(error.localizedDescription)"
        Logger(subsystem: "solimanali.openlist", category: "iCloud")
            .error("Remote notification registration failed: \(error.localizedDescription)")
    }
}
#endif
