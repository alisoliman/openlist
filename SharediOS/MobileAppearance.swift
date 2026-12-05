import SwiftUI

/// The app publishes its device-local appearance for its other processes.
nonisolated enum MobileAppearance {
    private static let key = "extensionAppearance"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: AppGroup.identifier) }

    /// The share sheet and full-color widgets use the same choice as the app.
    /// A nil scheme follows the host when the person selects System.
    static var preferredScheme: ColorScheme? {
        switch defaults?.string(forKey: key) {
        case "system": nil
        case "light": .light
        default: .dark
        }
    }

    /// Only invalidate widget timelines when their appearance has changed.
    static func publish(_ rawValue: String) -> Bool {
        guard let defaults, defaults.string(forKey: key) != rawValue else { return false }
        defaults.set(rawValue, forKey: key)
        return true
    }
}
