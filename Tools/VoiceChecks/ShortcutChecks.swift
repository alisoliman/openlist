import AppKit
import Carbon
import Foundation

@MainActor
func runVoiceShortcutChecks() {
    let suite = "VoiceShortcutChecks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    check(!settings.voiceCaptureHotKeyEnabled, "The global voice shortcut is opt-in on every device and build")
    check(settings.voiceCaptureShortcut == CaptureShortcut(keyCode: 49, modifiers: [.control, .shift, .option]),
          "Control-Shift-Option-Space is the initial voice combination")
    settings.voiceCaptureHotKeyEnabled = true
    settings.voiceCaptureShortcut = CaptureShortcut(keyCode: 40, modifiers: [.control, .command], keyLabel: "K")
    let restored = AppSettings(defaults: defaults)
    check(restored.voiceCaptureHotKeyEnabled && restored.voiceCaptureShortcut == settings.voiceCaptureShortcut,
          "The enabled state and user-recorded key combination persist")
    settings.voiceCaptureHotKeyEnabled = false
    check(!AppSettings(defaults: defaults).voiceCaptureHotKeyEnabled, "Disabling global voice persists")
    defaults.set(Data("invalid".utf8), forKey: "settings.voiceCaptureShortcut")
    check(AppSettings(defaults: defaults).voiceCaptureShortcut == .defaultVoice, "Corrupt shortcut data has a safe initial combination")

    check(CaptureShortcut.defaultVoice.display == "⌃⇧⌥Space" && CaptureShortcut.defaultVoice.validationFailure == nil,
          "The initial combination is valid and explicitly labelled")
    let modifierSets: [CaptureShortcut.Modifiers] = [[], [.shift], [.option], [.command], [.control]]
    for modifiers in modifierSets {
        check(CaptureShortcut(keyCode: 0, modifiers: modifiers).validationFailure == .needsModifiers,
              "Bare typing keys and single-modifier editing keys cannot become global voice shortcuts")
    }
    check(CaptureShortcut(keyCode: 56, modifiers: [.control, .option]).validationFailure == .unsupportedKey,
          "A modifier by itself cannot be recorded as a key")
    check(CaptureShortcut(keyCode: 49, modifiers: .init(rawValue: 255)).validationFailure == .needsModifiers,
          "Unknown modifier bits are rejected")
    check(CaptureShortcut.typedQuickAdd.validationFailure == .quickAddCollision, "The typed Quick Add combination stays reserved")
    check(CaptureShortcut(keyCode: 15, modifiers: [.option, .command]).validationFailure == .inAppVoiceCollision,
          "The existing in-app voice shortcut stays reserved")
    check(CaptureShortcut(keyCode: 47, modifiers: [.option, .command], keyLabel: "r").validationFailure == .inAppVoiceCollision,
          "The in-app voice shortcut also stays reserved on a different keyboard layout")
    check(CaptureShortcut(keyCode: 40, modifiers: [.control, .command]).validationFailure == nil,
          "A user can choose another modified typing key")

    // Use the input-source binding, independent of this Mac's shortcuts.
    let nextSource = CaptureShortcut(keyCode: 49, modifiers: [.control, .option])
    func symbolic(_ enabled: Bool) -> [String: Any] {
        [kHISymbolicHotKeyCode as String: 49,
         kHISymbolicHotKeyModifiers as String: controlKey | optionKey,
         kHISymbolicHotKeyEnabled as String: enabled]
    }
    check(QuickCaptureHotKey.validationFailure(for: .defaultVoice, systemHotKeys: [symbolic(true)], mainMenu: nil) == nil,
          "The default avoids the macOS input-source binding")
    settings.voiceCaptureShortcut = nextSource
    check(AppSettings(defaults: defaults).voiceCaptureShortcut == nextSource,
          "A saved custom Control-Option-Space binding is never silently replaced")

    let menu = NSMenu(title: "Fixture")
    let parent = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
    let submenu = NSMenu(title: "File")
    parent.submenu = submenu
    menu.addItem(parent)
    let item = NSMenuItem(title: "Fixture command", action: nil, keyEquivalent: "k")
    item.keyEquivalentModifierMask = [.control, .command]
    submenu.addItem(item)
    let menuShortcut = CaptureShortcut(keyCode: 40, modifiers: [.control, .command], keyLabel: "k")
    check(QuickCaptureHotKey.validationFailure(for: menuShortcut, systemHotKeys: [], mainMenu: menu) == .menuCollision,
          "Nested menu equivalents remain reserved even while disabled")
    item.keyEquivalentModifierMask = [.shift, .command]
    check(QuickCaptureHotKey.validationFailure(for: menuShortcut, systemHotKeys: [], mainMenu: menu) == nil,
          "Another menu modifier combination does not collide")
    item.keyEquivalent = "K"
    item.keyEquivalentModifierMask = [.command]
    let uppercase = CaptureShortcut(keyCode: 40, modifiers: [.shift, .command], keyLabel: "k")
    check(QuickCaptureHotKey.validationFailure(for: uppercase, systemHotKeys: [], mainMenu: menu) == .menuCollision,
          "Uppercase menu equivalents also reserve Shift")

    var systemKeys: [[String: Any]] = []
    var registered: [CaptureShortcut] = []
    var released = 0
    var failure: QuickCaptureHotKey.Failure?
    var triggers = 0
    let hotKey = QuickCaptureHotKey(route: .voice, allowsRegistration: true, validation: {
        QuickCaptureHotKey.validationFailure(for: $0, systemHotKeys: systemKeys, mainMenu: nil)
    }) { shortcut, identifier in
        check(identifier == 2, "Voice registrations use a distinct Carbon hotkey ID")
        registered.append(shortcut)
        if let failure { return .failure(failure) }
        return .success { released += 1 }
    }
    hotKey.onTrigger = { triggers += 1 }
    hotKey.trigger()
    check(triggers == 0, "A disabled hotkey cannot dispatch a queued event")
    hotKey.register(.defaultVoice)
    check(hotKey.isRegistered && hotKey.failure == nil && registered == [.defaultVoice], "An enabled valid combination registers once")
    hotKey.register(.defaultVoice)
    check(registered.count == 1 && released == 0, "Repeated registration refreshes do not re-register unchanged keys")
    hotKey.trigger()
    check(triggers == 1, "An active voice hotkey dispatches its own action")
    let changed = CaptureShortcut(keyCode: 40, modifiers: [.control, .command])
    hotKey.register(changed)
    check(registered == [.defaultVoice, changed] && released == 1, "Editing unregisters the old key before registering the new one")
    hotKey.register(.typedQuickAdd)
    check(!hotKey.isRegistered && hotKey.failure == .invalid(.quickAddCollision) && registered.count == 2 && released == 2,
          "A local collision gives feedback and leaves no stale key active")
    failure = .taken
    hotKey.register(.defaultVoice)
    check(!hotKey.isRegistered && hotKey.failure == .taken, "Another app owning the combination produces collision feedback")
    failure = nil
    hotKey.register(.defaultVoice)
    check(hotKey.isRegistered && hotKey.failure == nil, "Registration can recover after the other app frees the key")
    hotKey.unregister()
    hotKey.trigger()
    check(!hotKey.isRegistered && hotKey.failure == nil && triggers == 1, "Disabling unregisters and suppresses late triggers")

    systemKeys = [symbolic(false)]
    hotKey.register(nextSource)
    check(hotKey.isRegistered && registered.last == nextSource, "A disabled system binding is available")
    let registrations = registered.count, releases = released
    systemKeys = [symbolic(true)]
    hotKey.register(nextSource)
    check(!hotKey.isRegistered && hotKey.failure == .invalid(.systemCollision)
          && registered.count == registrations && released == releases + 1,
          "An enabled binding releases the old registration and prevents a new one")

    let fixture = QuickCaptureHotKey(route: .voice, allowsRegistration: false) { _, _ in
        preconditionFailure("A review fixture must never call the real hotkey registration backend")
    }
    fixture.register(.defaultVoice)
    check(!fixture.isRegistered && fixture.failure == nil, "Fixture registration is suppressed even when stored settings enable it")
    let typedFixture = QuickCaptureHotKey(route: .typed, allowsRegistration: false) { _, _ in
        preconditionFailure("Typed fixture shortcuts must also stay local")
    }
    typedFixture.register()
    check(!typedFixture.isRegistered, "Review fixtures cannot grab the existing typed shortcut either")

    let signature = QuickCaptureHotKey.signature
    check(QuickCaptureHotKey.route(signature: signature, identifier: 1) == .typed, "Typed Carbon events route only to typed Quick Add")
    check(QuickCaptureHotKey.route(signature: signature, identifier: 2) == .voice, "Voice Carbon events have their own route")
    check(QuickCaptureHotKey.route(signature: signature, identifier: 3) == nil
          && QuickCaptureHotKey.route(signature: 0, identifier: 1) == nil, "Unrelated hotkey events are never consumed")
    let now = Date.now
    check(QuickCaptureRequest().keepsDraft(keptUntil: now.addingTimeInterval(60), now: now)
          && !QuickCaptureRequest().keepsDraft(keptUntil: now.addingTimeInterval(-1), now: now),
          "The typed Quick Add retention policy stays unchanged")
}
