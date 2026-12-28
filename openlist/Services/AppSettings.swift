//
//  AppSettings.swift
//  openlist
//

import Foundation
import SwiftUI

/// User preferences, persisted in `UserDefaults`.
@Observable
@MainActor
final class AppSettings {
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var title: String {
            switch self {
            case .system: "System"
            case .light: "Light"
            case .dark: "Dark"
            }
        }
        var colorScheme: ColorScheme? {
            switch self {
            case .system: nil
            case .light: .light
            case .dark: .dark
            }
        }
    }

    enum AfterVoiceCapture: String, CaseIterable, Identifiable {
        case reviewBeforeSaving, saveAutomatically
        var id: String { rawValue }
    }

    /// Every device follows the system by default, as MacSettings draws
    /// Auto chosen (the design canvas is light first, its dark appearance the
    /// system's); an appearance someone picked stays theirs. A launch
    /// override takes precedence for screenshot and UI-test runs.
    var appearance: Appearance {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) }
    }

    static let defaultAppearance = Appearance.system
    /// Default for list documents and Today; lists may explicitly override it.
    var showsCompletedTasks: Bool {
        didSet { defaults.set(showsCompletedTasks, forKey: Key.showsCompleted) }
    }
    var parsesNaturalLanguageDates: Bool {
        didSet { defaults.set(parsesNaturalLanguageDates, forKey: Key.naturalLanguage) }
    }
    var afterVoiceCapture: AfterVoiceCapture {
        didSet { defaults.set(afterVoiceCapture.rawValue, forKey: Key.afterVoiceCapture) }
    }
    var showsMenuBarExtra: Bool {
        didSet { defaults.set(showsMenuBarExtra, forKey: Key.menuBarExtra) }
    }
    var quickCaptureHotKeyEnabled: Bool {
        didSet { defaults.set(quickCaptureHotKeyEnabled, forKey: Key.quickCaptureHotKey) }
    }
    var voiceCaptureHotKeyEnabled: Bool {
        didSet { defaults.set(voiceCaptureHotKeyEnabled, forKey: Key.voiceCaptureHotKey) }
    }
    var voiceCaptureShortcut: CaptureShortcut {
        didSet { defaults.set(try? JSONEncoder().encode(voiceCaptureShortcut), forKey: Key.voiceCaptureShortcut) }
    }
    /// Holding fn (🌐) listens on the Mac, from any app, until it's let go.
    /// Off until turned on, which asks for Input Monitoring.
    var voiceHoldsFn: Bool {
        didSet { defaults.set(voiceHoldsFn, forKey: Key.voiceHoldsFn) }
    }
    var showsDockProgress: Bool {
        didSet { defaults.set(showsDockProgress, forKey: Key.dockProgress) }
    }
    /// Open tasks in Spotlight and Siri's suggestions, indexed on this Mac only.
    var indexesTasksInSpotlight: Bool {
        didSet { defaults.set(indexesTasksInSpotlight, forKey: Key.spotlight) }
    }
    /// 1 = Sunday, 2 = Monday. Zero means follow the locale.
    var firstWeekday: Int {
        didSet { defaults.set(firstWeekday, forKey: Key.firstWeekday) }
    }
    var hasSeededSampleData: Bool {
        didSet { defaults.set(hasSeededSampleData, forKey: Key.seeded) }
    }
    /// The iPhone's first launch (`PhoneWelcome`) has had its turn: shown
    /// and started, or not needed by a library that already held something.
    var hasWelcomed: Bool {
        didSet { defaults.set(hasWelcomed, forKey: Key.welcomed) }
    }
    var mcpEnabled: Bool {
        didSet { defaults.set(mcpEnabled, forKey: Key.mcpEnabled) }
    }
    var mcpAllowsWrites: Bool {
        didSet { defaults.set(mcpAllowsWrites, forKey: Key.mcpAllowsWrites) }
    }
    var mcpPort: Int {
        didSet { defaults.set(mcpPort, forKey: Key.mcpPort) }
    }
    /// Beta: tasks can be handed to coding agents (`HandoffCenter`). Off, and
    /// nothing about it shows, until it's turned on in Settings › Agents.
    var handsOffTasks: Bool {
        didSet { defaults.set(handsOffTasks, forKey: Key.handsOffTasks) }
    }
    /// Local routing only. Selecting a default never enables a provider or title sharing.
    var defaultHarnessRaw: String {
        didSet { defaults.set(defaultHarnessRaw, forKey: Key.defaultHarness) }
    }
    /// An empty exclusion list preserves the choices of people who enabled project handoffs before this setting.
    var disabledProjectAgents: Set<String> {
        didSet { defaults.set(disabledProjectAgents.sorted(), forKey: Key.disabledProjectAgents) }
    }
    /// An agent reads tasks ahead of time and suggests which it could do.
    var suggestsHandoffs: Bool {
        didSet { defaults.set(suggestsHandoffs, forKey: Key.suggestsHandoffs) }
    }
    var suggestingAgentRaw: String {
        didSet { defaults.set(suggestingAgentRaw, forKey: Key.suggestingAgent) }
    }
    /// News about background agents while Openlist isn't in front.
    var notifiesHandoffs: Bool {
        didSet { defaults.set(notifiesHandoffs, forKey: Key.notifiesHandoffs) }
    }
    /// Takes a library snapshot each day, keeping the last fourteen.
    var takesDailySnapshots: Bool {
        didSet { defaults.set(takesDailySnapshots, forKey: Key.dailySnapshots) }
    }

    // MARK: Interface

    var accent: NextAccent {
        didSet { defaults.set(accent.rawValue, forKey: Key.accent) }
    }
    /// Keeps state changes but drops bounces, rings and slides.
    var reducesMotion: Bool {
        didSet { defaults.set(reducesMotion, forKey: Key.reducesMotion) }
    }

    /// Whether the `-settings.reducesMotion` launch argument, as review
    /// recordings pass it, turns Reduce motion on: YES, 1, true, or a Bool.
    static func launchReducesMotion(_ argument: Any?) -> Bool {
        // As `UserDefaults.bool(forKey:)` reads a string: yes, true or 1, any case.
        argument as? Bool ?? (argument as? String).map { ["yes", "1", "true"].contains($0.lowercased()) } ?? false
    }

    /// How long a finished task stays in place before it settles, 2–8 seconds.
    var undoDwellSeconds: Int {
        didSet { defaults.set(undoDwellSeconds, forKey: Key.undoDwell) }
    }
    /// The iPhone's Haptics setting: ticks, holds and selections answer with
    /// the system's feedback. Per device, like every setting here; the Mac
    /// has no haptics and never reads it.
    var playsHaptics: Bool {
        didSet { defaults.set(playsHaptics, forKey: Key.haptics) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = ReviewSession.defaults) {
        self.defaults = defaults
        #if OPENLIST_DEV
        let defaultMCPPort = 45874
        let defaultQuickCaptureHotKey = false
        #else
        let defaultMCPPort = 45873
        let defaultQuickCaptureHotKey = true
        #endif
        defaults.register(defaults: [
            Key.showsCompleted: false,
            Key.naturalLanguage: true,
            Key.menuBarExtra: true,
            Key.quickCaptureHotKey: defaultQuickCaptureHotKey,
            Key.dockProgress: true,
            Key.spotlight: true,
            Key.firstWeekday: 0,
            Key.mcpEnabled: false,
            Key.mcpAllowsWrites: false,
            Key.mcpPort: defaultMCPPort,
            Key.handsOffTasks: false,
            Key.suggestsHandoffs: false,
            Key.notifiesHandoffs: false,
            Key.undoDwell: 5,
            Key.dailySnapshots: true,
            Key.haptics: true,
        ])

        let launchAppearance = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[Key.appearance] as? String
        appearance = Appearance(rawValue: launchAppearance ?? defaults.string(forKey: Key.appearance) ?? "") ?? Self.defaultAppearance
        showsCompletedTasks = defaults.bool(forKey: Key.showsCompleted)
        parsesNaturalLanguageDates = defaults.bool(forKey: Key.naturalLanguage)
        afterVoiceCapture = AfterVoiceCapture(rawValue: defaults.string(forKey: Key.afterVoiceCapture) ?? "") ?? .reviewBeforeSaving
        showsMenuBarExtra = defaults.bool(forKey: Key.menuBarExtra)
        quickCaptureHotKeyEnabled = defaults.bool(forKey: Key.quickCaptureHotKey)
        voiceCaptureHotKeyEnabled = defaults.bool(forKey: Key.voiceCaptureHotKey)
        voiceCaptureShortcut = defaults.data(forKey: Key.voiceCaptureShortcut)
            .flatMap { try? JSONDecoder().decode(CaptureShortcut.self, from: $0) } ?? .defaultVoice
        voiceHoldsFn = defaults.bool(forKey: Key.voiceHoldsFn)
        showsDockProgress = defaults.bool(forKey: Key.dockProgress)
        indexesTasksInSpotlight = defaults.bool(forKey: Key.spotlight)
        firstWeekday = defaults.integer(forKey: Key.firstWeekday)
        hasSeededSampleData = defaults.bool(forKey: Key.seeded)
        hasWelcomed = defaults.bool(forKey: Key.welcomed)
        mcpEnabled = defaults.bool(forKey: Key.mcpEnabled)
        mcpAllowsWrites = defaults.bool(forKey: Key.mcpAllowsWrites)
        mcpPort = defaults.integer(forKey: Key.mcpPort)
        handsOffTasks = defaults.bool(forKey: Key.handsOffTasks)
        defaultHarnessRaw = defaults.string(forKey: Key.defaultHarness) ?? ""
        disabledProjectAgents = Set(defaults.stringArray(forKey: Key.disabledProjectAgents) ?? [])
        suggestsHandoffs = defaults.bool(forKey: Key.suggestsHandoffs)
        suggestingAgentRaw = defaults.string(forKey: Key.suggestingAgent) ?? ""
        notifiesHandoffs = defaults.bool(forKey: Key.notifiesHandoffs)
        takesDailySnapshots = defaults.bool(forKey: Key.dailySnapshots)
        let savedAccent = defaults.string(forKey: Key.accent).flatMap(NextAccent.init(rawValue:))
        // Earlier versions wrote Neutral even when a person never picked an
        // accent. Track subsequent choices separately so picking Neutral in
        // the new palette survives the next launch.
        if !defaults.bool(forKey: Key.usesLavenderPalette), savedAccent == .neutral || savedAccent == .honey {
            defaults.removeObject(forKey: Key.accent)
            accent = .lavender
        } else {
            accent = savedAccent == .honey ? .lavender : savedAccent ?? .lavender
        }
        defaults.set(true, forKey: Key.usesLavenderPalette)
        #if os(macOS)
        // The Mac's Settings no longer offers its own Reduce motion, which
        // only mirrored the system's (MacSettings): only a launch argument,
        // as review recordings pass, still turns it on there.
        #if DEBUG
        reducesMotion = Self.launchReducesMotion(
            UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[Key.reducesMotion])
        #else
        reducesMotion = false
        #endif
        #else
        reducesMotion = defaults.bool(forKey: Key.reducesMotion)
        #endif
        undoDwellSeconds = min(8, max(2, defaults.integer(forKey: Key.undoDwell)))
        playsHaptics = defaults.bool(forKey: Key.haptics)
    }

    /// The region keeps following system changes until a day is chosen.
    static let weekStartOptions = Array(0...7)

    static func weekStartName(_ day: Int, calendar: Calendar = .current) -> String {
        let days = calendar.standaloneWeekdaySymbols
        if (1...days.count).contains(day) { return days[day - 1] }
        return "System (\(days[calendar.firstWeekday - 1]))"
    }

    /// A calendar honouring the user's chosen first day of the week.
    var calendar: Calendar {
        var calendar = Calendar.current
        if firstWeekday >= 1, firstWeekday <= 7 {
            calendar.firstWeekday = firstWeekday
        }
        return calendar
    }

    private enum Key {
        static let appearance = "settings.appearance"
        static let showsCompleted = "settings.showsCompleted"
        static let naturalLanguage = "settings.naturalLanguage"
        static let afterVoiceCapture = "settings.afterVoiceCapture"
        static let menuBarExtra = "settings.menuBarExtra"
        static let quickCaptureHotKey = "settings.quickCaptureHotKey"
        static let voiceCaptureHotKey = "settings.voiceCaptureHotKey"
        static let voiceCaptureShortcut = "settings.voiceCaptureShortcut"
        static let voiceHoldsFn = "settings.voiceHoldsFn"
        // Keep an existing opt-out when replacing the number with the Today ring.
        static let dockProgress = "settings.dockBadge"
        static let spotlight = "settings.spotlight"
        static let firstWeekday = "settings.firstWeekday"
        static let seeded = "settings.hasSeededSampleData"
        static let welcomed = "settings.hasWelcomed"
        static let mcpEnabled = "settings.mcpEnabled"
        static let mcpAllowsWrites = "settings.mcpAllowsWrites"
        static let mcpPort = "settings.mcpPort"
        static let handsOffTasks = "settings.handoffs"
        static let defaultHarness = "settings.defaultHarness"
        static let disabledProjectAgents = "settings.disabledProjectAgents"
        static let suggestsHandoffs = "settings.handoffSuggestions"
        static let suggestingAgent = "settings.handoffSuggestionsAgent"
        static let notifiesHandoffs = "settings.handoffNotifications"
        static let accent = "settings.accent"
        static let usesLavenderPalette = "settings.usesLavenderPalette"
        static let reducesMotion = "settings.reducesMotion"
        static let undoDwell = "settings.undoDwellSeconds"
        static let dailySnapshots = "settings.dailySnapshots"
        static let haptics = "settings.haptics"
    }
}

struct CaptureShortcut: Codable, Equatable {
    struct Modifiers: OptionSet, Codable, Sendable {
        let rawValue: UInt32
        static let control = Self(rawValue: 1 << 0)
        static let option = Self(rawValue: 1 << 1)
        static let shift = Self(rawValue: 1 << 2)
        static let command = Self(rawValue: 1 << 3)
        static let supported: Self = [.control, .option, .shift, .command]
    }

    nonisolated enum ValidationFailure: Equatable, Sendable {
        case needsModifiers, unsupportedKey, quickAddCollision, inAppVoiceCollision, systemCollision, menuCollision, systemUnavailable

        var message: String {
            switch self {
            case .needsModifiers: "Use at least two modifiers: Control, Option, Shift or Command."
            case .unsupportedKey: "Choose a letter, number, punctuation key, Space or a function key."
            case .quickAddCollision: "⌃Space is reserved for typed Quick capture. Choose a different combination."
            case .inAppVoiceCollision: "⌥⌘R is reserved for voice capture inside Openlist. Choose a different combination."
            case .systemCollision: "This combination is an enabled macOS system shortcut. Choose a different combination."
            case .menuCollision: "This combination is used by an Openlist menu command. Choose a different combination."
            case .systemUnavailable: "System shortcuts could not be checked. Try recording the shortcut again."
            }
        }
    }

    var keyCode: UInt32
    var modifiers: Modifiers
    var keyLabel = ""

    static let defaultVoice = Self(keyCode: 49, modifiers: [.control, .shift, .option])
    static let typedQuickAdd = Self(keyCode: 49, modifiers: [.control])

    var validationFailure: ValidationFailure? {
        // Typed Quick Capture's ⌃Space says so, rather than asking for a second modifier.
        if keyCode == Self.typedQuickAdd.keyCode, modifiers == Self.typedQuickAdd.modifiers { return .quickAddCollision }
        guard modifiers.subtracting(.supported).isEmpty, modifiers.rawValue.nonzeroBitCount >= 2 else { return .needsModifiers }
        guard Self.keyNames[keyCode] != nil else { return .unsupportedKey }
        if modifiers == [.option, .command], keyCode == 15 || keyLabel.lowercased() == "r" { return .inAppVoiceCollision }
        return nil
    }

    var display: String {
        let symbols = (modifiers.contains(.control) ? "⌃" : "") + (modifiers.contains(.shift) ? "⇧" : "")
            + (modifiers.contains(.option) ? "⌥" : "") + (modifiers.contains(.command) ? "⌘" : "")
        let printable = keyLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = keyCode == 49 || keyCode >= 64 || printable.isEmpty
            || printable.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
            ? Self.keyNames[keyCode] ?? "Unknown key" : String(printable.prefix(8)).uppercased()
        return symbols + key
    }

    private static let keyNames: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B",
        12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4",
        22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O",
        32: "U", 33: "[", 34: "I", 35: "P", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\",
        43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 49: "Space", 50: "`", 64: "F17", 79: "F18",
        80: "F19", 90: "F20", 96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9",
        103: "F11", 105: "F13", 106: "F16", 107: "F14", 109: "F10", 111: "F12", 113: "F15",
        118: "F4", 120: "F2", 122: "F1"
    ]
}

/// Lavender is the interface accent. Prior color choices remain selectable.
enum NextAccent: String, CaseIterable, Identifiable {
    case lavender, honey, neutral, violet, blue, green, orange
    static var allCases: [NextAccent] { [.lavender, .neutral, .violet, .blue, .green, .orange] }
    var id: String { rawValue }
    /// The accent as 0xRRGGBB, which the widget snapshot carries, so the
    /// widgets can never drift from the app. Neutral's is the light
    /// appearance's ink, which they draw as their own ink in each appearance;
    /// the retired Honey's is Neutral's.
    nonisolated var hex: UInt32 {
        switch self {
        case .lavender: 0x5E6AD2
        case .honey, .neutral: 0x17161A
        case .violet: 0x7C4DF0
        case .blue: 0x2F6FE0
        case .green: 0x1F8A6D
        case .orange: 0xC2532B
        }
    }
}
