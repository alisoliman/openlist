import Foundation
nonisolated enum ReviewSession {
    static let identifier = ProcessInfo.processInfo.environment["OPENLIST_CHECK_SESSION"]
    /// `AppSettings` reads its preferences here; checks never create one.
    static var defaults: UserDefaults { .standard }
}
