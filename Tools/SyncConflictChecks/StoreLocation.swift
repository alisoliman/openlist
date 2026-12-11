import Foundation

/// The app's, which needs the App Group: the log's default file is never
/// used here, each device names its own.
nonisolated enum StoreLocation {
    static var privateDirectory: URL { URL(fileURLWithPath: CommandLine.arguments[1]) }
}
