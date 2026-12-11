import Foundation

/// Operation completion is not proof of global convergence. Report account
/// availability and individual transfers rather than a misleading "all synced".
nonisolated struct ICloudSyncState {
    enum Account: Equatable {
        case checking, available, signedOut, restricted, temporarilyUnavailable
        case failed(String)
    }

    enum Operation: Hashable, Sendable {
        case setup, download, upload
    }

    var unavailableReason: String?
    var account: Account = .checking
    /// Whether this device has a network path (`NWPathMonitor`).
    var isNetworkReachable = true
    /// The last transfer to finish failed for want of the network, and none
    /// has gone through since.
    private(set) var networkFailing = false
    private(set) var activeOperations: [UUID: Operation] = [:]
    private(set) var failures: [Operation: String] = [:]
    private(set) var lastUpload: Date?
    private(set) var lastDownload: Date?
    private var completedOperations: Set<UUID> = []

    init(unavailableReason: String? = nil) {
        self.unavailableReason = unavailableReason
    }

    var isEnabled: Bool { unavailableReason == nil }

    /// What the quiet line under the list says while sync can't reach
    /// iCloud (MacStates' Offline), on every device.
    static let offlineLine = "Offline. Changes are saved here and sync when you’re back."

    /// Sync is on but can't reach iCloud: no network, or transfers failing
    /// for want of it. Not while signed out or restricted, which aren't
    /// helped by coming back online.
    var isOffline: Bool {
        guard isEnabled else { return false }
        switch account {
        case .signedOut, .restricted: return false
        default: return !isNetworkReachable || networkFailing
        }
    }

    // How the status names the device, the settings app and the system.
    #if os(iOS)
    static let deviceName = "iPhone"
    static let settingsName = "Settings"
    static let systemName = "iOS"
    #else
    static let deviceName = "Mac"
    static let settingsName = "System Settings"
    static let systemName = "macOS"
    #endif

    var title: String {
        guard isEnabled else { return "Local only" }
        if isOffline { return "Offline" }
        switch account {
        case .checking: return "Checking iCloud"
        case .signedOut: return "Sign in to iCloud"
        case .restricted: return "iCloud is restricted"
        case .temporarilyUnavailable, .failed: return "iCloud unavailable"
        case .available:
            if !failures.isEmpty { return "iCloud needs attention" }
            if !activeOperations.isEmpty { return "Syncing with iCloud" }
            return "iCloud available"
        }
    }

    var detail: String {
        if let unavailableReason { return unavailableReason }
        if isOffline { return Self.offlineLine }
        switch account {
        case .checking:
            return "Checking this \(Self.deviceName)'s Apple Account. Your changes are saved locally."
        case .signedOut:
            return "Sign in to your Apple Account in \(Self.settingsName) and enable iCloud for Openlist. Local changes are kept while iCloud is unavailable."
        case .restricted:
            return "This \(Self.deviceName)'s account or parental controls restrict iCloud. Your data is still saved locally."
        case .temporarilyUnavailable:
            return "iCloud is temporarily unavailable. Local changes will sync automatically when it is available again."
        case let .failed(message):
            return "The iCloud account could not be checked. \(message)"
        case .available:
            if let error = failures[.setup] ?? failures[.upload] ?? failures[.download] {
                return "Local data is kept. iCloud will retry automatically. \(error)"
            }
            return "Lists, tasks, notes, labels, images and attachments sync privately through your Apple Account."
        }
    }

    var hasProblem: Bool {
        guard isEnabled else { return false }
        switch account {
        case .checking: return false
        case .available: return !failures.isEmpty
        default: return true
        }
    }

    /// Sync is on and nothing has come down from iCloud yet: no download
    /// has finished or failed, nor setup failed, and the account is being
    /// checked or is there. An empty library then is likely the other
    /// devices' still on its way.
    var isAwaitingFirstImport: Bool {
        guard isEnabled, lastDownload == nil, failures[.download] == nil, failures[.setup] == nil else { return false }
        return account == .checking || account == .available
    }

    mutating func begin(_ operation: Operation, id: UUID) {
        guard isEnabled, !completedOperations.contains(id) else { return }
        activeOperations[id] = operation
    }

    /// A transfer ended. One that failed only for now, `isTransient` as
    /// offline or while iCloud is busy, CloudKit tries again by itself: it's
    /// neither a failure to report nor a transfer made.
    /// `isNetwork` says a failure was for want of the network, which makes
    /// sync offline until a transfer goes through.
    mutating func finish(_ operation: Operation, id: UUID, at date: Date, error: String?, isTransient: Bool = false,
                         isNetwork: Bool = false) {
        guard isEnabled, completedOperations.insert(id).inserted else { return }
        activeOperations.removeValue(forKey: id)
        if error == nil { networkFailing = false } else if isNetwork { networkFailing = true }
        guard !isTransient else { return }
        failures[operation] = error
        guard error == nil else { return }
        switch operation {
        case .setup: break
        case .upload: lastUpload = max(lastUpload ?? .distantPast, date)
        case .download: lastDownload = max(lastDownload ?? .distantPast, date)
        }
    }

    /// The network is back and iCloud answered (the account check went
    /// through): no longer offline, whether or not a transfer has gone
    /// through yet.
    mutating func networkRecovered() {
        guard isNetworkReachable else { return }
        networkFailing = false
    }

    mutating func accountChanged() {
        account = .checking
        activeOperations = [:]
        completedOperations = []
        failures = [:]
        networkFailing = false
        lastUpload = nil
        lastDownload = nil
    }
}
