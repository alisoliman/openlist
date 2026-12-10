import AppKit
import SwiftUI

struct NXVoiceShortcutSetting: View {
    @Environment(AppEnvironment.self) private var env
    @State private var isRecording = false
    @State private var recordingError: String?

    var body: some View {
        @Bindable var settings = env.settings
        // One row: the switch, and beside it the shortcut it turns on, which
        // a click records again.
        // Voice capture's key cap: on or off, and a new shortcut recorded.
        NXSettingRow(label: "Voice capture", hint: shortcutHint,
                     hintColor: registrationFailure != nil ? NX.redText : NX.textSecondary) {
            Menu {
                Toggle("On", isOn: $settings.voiceCaptureHotKeyEnabled)
                    .accessibilityIdentifier("settings.voiceShortcutEnabled")
                Button("Record Shortcut…", action: beginRecording)
            } label: {
                NXKeyCap(text: isRecording ? "Press shortcut…"
                            : settings.voiceCaptureHotKeyEnabled ? settings.voiceCaptureShortcut.display : "Off",
                         dimmed: !settings.voiceCaptureHotKeyEnabled && !isRecording)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(NXPressable(.dim))
            .fixedSize()
            .help("Turn the shortcut on or off, or record a different one")
            .accessibilityLabel("Voice shortcut")
            .accessibilityValue(isRecording ? "Recording" : settings.voiceCaptureHotKeyEnabled ? settings.voiceCaptureShortcut.display : "Off")
            .accessibilityIdentifier("settings.voiceShortcut")
            .background {
                NXShortcutRecorder(isRecording: isRecording, received: receive, cancelled: finishRecording)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        }
        .nxHelp(QuickCaptureHotKey.voice.allowsRegistration ? nil : "Global shortcuts stay off in review sessions")
        .onChange(of: settings.voiceCaptureHotKeyEnabled) { finishRecording() }
        .onChange(of: settings.voiceCaptureShortcut) {
            if !isRecording { QuickCaptureHotKey.refresh(settings: settings) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if isRecording { finishRecording() }
        }
        .onDisappear { if isRecording { finishRecording() } }
        if isRecording {
            HStack(spacing: 12) {
                Text(recordingError ?? "Hold at least two modifiers and press a key. Escape cancels.")
                    .foregroundStyle(recordingError == nil ? NX.textSecondary : NX.redText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Cancel Recording", action: finishRecording)
                    .buttonStyle(.plain)
            }
            .font(.system(size: NXType.callout))
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
            .accessibilityIdentifier("settings.voiceShortcutRecording")
        }
    }

    private var registrationFailure: QuickCaptureHotKey.Failure? {
        env.settings.voiceCaptureHotKeyEnabled ? QuickCaptureHotKey.voice.failure : nil
    }

    private var shortcutHint: String {
        let key = env.settings.voiceCaptureShortcut.display
        switch registrationFailure {
        case .taken: return "\(key) is in use by another app. Change it, or free it there and turn this off and on."
        case .failed: return "\(key) could not be registered. Turn this off and on to retry."
        case let .invalid(reason): return reason.message
        case nil: return "Hold to speak tasks"
        }
    }

    private func beginRecording() {
        guard !isRecording else { return }
        recordingError = nil
        QuickCaptureHotKey.voice.unregister()
        QuickCaptureHotKey.shared.unregister()
        isRecording = true
        AccessibilityNotification.Announcement("Press a shortcut with at least two modifiers. Escape cancels.").post()
    }

    private func receive(_ event: NSEvent) {
        guard isRecording, !event.isARepeat else { return }
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        if event.keyCode == 53, flags.isEmpty { finishRecording(); return }
        var modifiers: CaptureShortcut.Modifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        let shortcut = CaptureShortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers,
                                       keyLabel: event.charactersIgnoringModifiers ?? "")
        if let failure = QuickCaptureHotKey.validationFailure(for: shortcut) {
            recordingError = failure.message
            AccessibilityNotification.Announcement(failure.message).post()
            return
        }
        env.settings.voiceCaptureShortcut = shortcut
        finishRecording()
    }

    private func finishRecording() {
        isRecording = false
        recordingError = nil
        QuickCaptureHotKey.refresh(settings: env.settings)
    }
}

/// Hold fn to talk (MacVoice), beside the voice shortcut: off until turned
/// on, which asks macOS for Input Monitoring, the permission to see a key
/// held in other apps. Its footnote says why, and when that's denied, the
/// way to allow it.
struct NXFnHoldSetting: View {
    @Environment(AppEnvironment.self) private var env
    private let monitor = FnHoldMonitor.shared

    var body: some View {
        @Bindable var settings = env.settings
        let denied = settings.voiceHoldsFn && monitor.status == .denied
        NXSettingRow(label: "Hold fn to talk", hint: hint, hintColor: denied || monitor.status == .failed ? NX.redText : NX.textSecondary) {
            if denied {
                Button("Open Privacy & Security") { NSWorkspace.shared.open(FnHoldMonitor.privacySettings) }
                    .buttonStyle(NXSettingButtonStyle())
                    .help("Allow Openlist in Input Monitoring")
                    .accessibilityIdentifier("settings.voiceHoldsFnPrivacy")
            }
            Toggle("Hold fn to talk", isOn: Binding(get: { settings.voiceHoldsFn }, set: { on in
                settings.voiceHoldsFn = on
                monitor.refresh(enabled: on, asks: on)
            }))
            .toggleStyle(.switch)
            .tint(NX.ink)
            .labelsHidden()
            .accessibilityIdentifier("settings.voiceHoldsFn")
        }
        .nxHelp(monitor.allowsRegistration ? nil : "The fn key isn’t watched in review sessions")
        .accessibilityElement(children: .contain)
    }

    private var hint: String {
        let conflict = "If Keyboard settings’ “Press 🌐 key to” does something, a hold may do it too: set it to Do Nothing."
        switch env.settings.voiceHoldsFn ? monitor.status : .off {
        case .denied:
            return "Input Monitoring is off for Openlist, so it can’t tell when fn is held. Allow it in Privacy & Security, then come back."
        case .failed:
            return "Openlist couldn’t watch the fn key. Turn this off and on to try again."
        case .on, .reviewSession:
            return "Hold fn (🌐) in any app to say tasks; let go to stop. Openlist only watches for fn. \(conflict)"
        case .off:
            return "Hold fn (🌐) in any app to say tasks; let go to stop. To see fn held in other apps, macOS asks you to allow Input Monitoring when this is turned on. \(conflict)"
        }
    }
}

struct NXShortcutRecorder: NSViewRepresentable {
    let isRecording: Bool
    let received: (NSEvent) -> Void
    let cancelled: () -> Void

    func makeNSView(context: Context) -> RecorderView { RecorderView() }

    func updateNSView(_ view: RecorderView, context: Context) {
        view.received = received
        view.cancelled = cancelled
        if isRecording { view.begin() } else { view.end() }
    }

    static func dismantleNSView(_ view: RecorderView, coordinator: ()) { view.cancelRecording() }

    final class RecorderView: NSView {
        var received: (NSEvent) -> Void = { _ in }
        var cancelled: () -> Void = {}
        private var isRecording = false
        private weak var previousResponder: NSResponder?
        private var keyObserver: NSObjectProtocol?

        override var acceptsFirstResponder: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func begin() {
            guard !isRecording else { return }
            isRecording = true
            focus()
        }

        func end() {
            isRecording = false
            let previous = previousResponder
            previousResponder = nil
            if window?.firstResponder === self { window?.makeFirstResponder(previous) }
        }

        func cancelRecording() {
            guard isRecording else { return }
            end()
            cancelled()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
            keyObserver = nil
            guard let window else { cancelRecording(); return }
            keyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
                                                                  object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.cancelRecording() }
            }
            if isRecording { focus() }
        }

        isolated deinit {
            if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
        }

        private func focus() {
            guard let window, window.isKeyWindow, window.firstResponder !== self else { return }
            previousResponder = window.firstResponder
            window.makeFirstResponder(self)
        }

        override func resignFirstResponder() -> Bool {
            if isRecording {
                isRecording = false
                previousResponder = nil
                cancelled()
            }
            return super.resignFirstResponder()
        }

        override func keyDown(with event: NSEvent) {
            if isRecording, let window, window.isKeyWindow, event.window === window {
                received(event)
            } else {
                super.keyDown(with: event)
            }
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard isRecording, let window, window.isKeyWindow, event.window === window else { return false }
            received(event)
            return true
        }
    }
}
