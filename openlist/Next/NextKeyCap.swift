//
//  NextKeyCap.swift
//  openlist
//
//  The 2030 key cap, as MacInbox, MacCommand and MacCapture draw it:
//  11/600 in the bar's icon ink on a 7% well, 5pt corners, at least as wide
//  as it's tall. It can press, as the Inbox's legend does with each key.
//

import AppKit
import SwiftUI

struct NXCap: View {
    @Environment(\.nextStyle) private var style
    let text: String
    /// 18pt in the Inbox, 20pt in ⌘K and capture.
    var height: CGFloat = 18
    /// On an ink button, in its own ink at 18%.
    var onInk = false
    /// Pressed: darker and a little smaller, for a moment.
    var pressed = false

    init(_ text: String, height: CGFloat = 18, onInk: Bool = false, pressed: Bool = false) {
        self.text = text
        self.height = height
        self.onInk = onInk
        self.pressed = pressed
    }

    var body: some View {
        Text(text)
            .font(.system(size: NXType.caption, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(onInk ? NX.onPrimary : NX.icon)
            .padding(.horizontal, height > 18 ? 6 : 5)
            .frame(minWidth: height, minHeight: height)
            .background(onInk ? NX.onPrimary.opacity(0.18) : NX.ink(pressed ? 0.18 : 0.07),
                        in: RoundedRectangle(cornerRadius: height > 18 ? 6 : 5, style: .continuous))
            .scaleEffect(pressed && style.slides ? 0.88 : 1)
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// Each reminder retires on this Mac after its action succeeds.
@MainActor @Observable
final class NXKeyHints {
    enum Action: String { case row, capture, paste, complete, date, trash }
    enum Window: Equatable { case main, task(UUID) }

    private static let key = "hints.used"
    private let defaults: UserDefaults?
    private var used: Set<String>
    var revealed: Window?

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        used = Set(defaults?.stringArray(forKey: Self.key) ?? [])
    }

    func record(_ action: Action) {
        guard !used.contains(action.rawValue) else { return }
        used.insert(action.rawValue)
        defaults?.set(used.sorted(), forKey: Self.key)
    }

    func shows(_ action: Action, in window: Window = .main) -> Bool {
        revealed == window || !used.contains(action.rawValue)
    }

    /// The page line's reminders; ⌃Space only while it captures from any app.
    func pageActions(capturesAnywhere: Bool) -> [Action] {
        [.row, .capture, .paste].filter { shows($0) && ($0 != .capture || capturesAnywhere) }
    }

    func showsPage(capturesAnywhere: Bool) -> Bool { !pageActions(capturesAnywhere: capturesAnywhere).isEmpty }
}

/// Each window listens for a deliberate Command hold. A shortcut released
/// before the delay ends never puts a key cap on screen.
struct NXCommandHold: NSViewRepresentable {
    @Environment(AppEnvironment.self) private var env
    let scope: NXKeyHints.Window

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.install(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.scope = scope
    }

    func makeCoordinator() -> Coordinator { Coordinator(hints: env.workbench.hints, scope: scope) }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.uninstall() }

    @MainActor final class Coordinator {
        let hints: NXKeyHints
        var scope: NXKeyHints.Window
        private var monitor: Any?
        private var observers: [NSObjectProtocol] = []
        private var pending: Task<Void, Never>?
        /// Command has been used for something since it went down.
        private var spent = false

        init(hints: NXKeyHints, scope: NXKeyHints.Window) {
            self.hints = hints
            self.scope = scope
        }

        func install(_ view: NSView) {
            let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown,
                                               .leftMouseDragged, .scrollWheel]
            monitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self, weak view] event in
                MainActor.assumeIsolated {
                    guard let self, let window = view?.window else { return }
                    if !event.modifierFlags.contains(.command) {
                        self.spent = false
                        self.hide()
                    } else if event.type != .flagsChanged {
                        // A key, a click, a drag or a scroll with Command held is a
                        // shortcut or a ⌘-click being used, not a look at the hints:
                        // nothing shows until Command is pressed again.
                        self.spent = true
                        self.hide()
                    } else if !self.spent, event.window === window || (event.window == nil && window.isKeyWindow),
                              self.pending == nil, !(window.firstResponder is NSText) {
                        self.pending = Task { @MainActor [weak self, weak window] in
                            try? await Task.sleep(for: .milliseconds(400))
                            // Losing key or resigning active cancels the hold.
                            guard !Task.isCancelled, let self, let window, !(window.firstResponder is NSText) else { return }
                            self.hints.revealed = self.scope
                        }
                    }
                }
                return event
            }
            for name in [NSWindow.didResignKeyNotification, NSApplication.didResignActiveNotification,
                         NSText.didBeginEditingNotification, NSControl.textDidBeginEditingNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.hide() }
                })
            }
        }

        private func hide() {
            pending?.cancel()
            pending = nil
            if hints.revealed == scope { hints.revealed = nil }
        }

        func uninstall() {
            hide()
            if let monitor { NSEvent.removeMonitor(monitor) }
            observers.forEach(NotificationCenter.default.removeObserver)
        }
    }
}

/// A key shown only while Command is held: a place's ⌘-number in the
/// sidebar, or a row tool's badge (`nxToolKey`).
struct NXToolKey: View {
    @Environment(AppEnvironment.self) private var env
    let key: String
    var height: CGFloat = 18
    /// What the cap sits on, when it covers something.
    var ground: Color = .clear

    init(_ key: String, height: CGFloat = 18, ground: Color = .clear) {
        self.key = key
        self.height = height
        self.ground = ground
    }

    var body: some View {
        let show = env.workbench.hints.revealed == .main
        Group {
            if show {
                NXCap(key, height: height)
                    .background(ground, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .transition(.opacity)
            }
        }
        .animation(NXMotion.hover, value: show)
        .allowsHitTesting(false)
    }
}

extension View {
    /// The tool's key as a badge on its corner while Command is held. It
    /// takes no room, so nothing moves under the pointer as it comes and goes,
    /// and sits on the row's own ground so the tool under it doesn't show through.
    func nxToolKey(_ key: String, shown: Bool = true, x: CGFloat = 4, y: CGFloat = 4) -> some View {
        overlay(alignment: .bottomTrailing) {
            if shown { NXToolKey(key, height: 15, ground: NX.rowRaised).offset(x: x, y: y) }
        }
    }
}
