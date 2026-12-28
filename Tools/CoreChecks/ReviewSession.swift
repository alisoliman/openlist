import Foundation

/// The check run's own media folder, which Tools/CoreChecks/core.sh names.
/// Never nil: MediaStore would use the app's folder, and some checks remove
/// the folder two above their media, which would be Application Support.
nonisolated enum ReviewSession {
    static let identifier: String? = {
        guard let name = ProcessInfo.processInfo.environment["OPENLIST_CHECK_SESSION"], !name.isEmpty else {
            preconditionFailure("OPENLIST_CHECK_SESSION is unset: start this from its Tools/run-<name>-checks.sh")
        }
        return name
    }()
}
