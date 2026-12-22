//
//  QuickCapturePanel.swift
//  openlist
//

import AppKit
import SwiftData
import SwiftUI

/// Quick Capture: the design's capture card floating over whatever app is in
/// front, from ⌃Space, a widget or File ▸ Quick Capture.
///
/// A non-activating panel takes typing without making Openlist the active
/// app, so the main window stays where it is and focus goes back to the app
/// you were in once the panel closes. Return closes it, done with the draft.
/// Escape, ⌘W and clicking or switching away close it too, but keep what was
/// typed for the next Quick Capture for a few minutes, as Spotlight keeps its
/// query, all selected, so typing over it starts afresh.
@MainActor
final class QuickCapturePanel: NSObject, NSWindowDelegate {
    static let shared = QuickCapturePanel()

    /// How a card closes, which decides what happens to its draft and to focus.
    enum Dismissal {
        /// Return adding the task, or Escape and ⌘W with nothing typed: the
        /// draft is done with.
        case finished
        /// Escape, ⌘W or a click around the card: the draft waits, and focus
        /// goes back.
        case dismissed
        /// Another window or app took the keyboard: the draft waits, and
        /// focus stays where it went.
        case resigned
    }

    /// How long a draft put aside by a click away waits for the next Quick Capture,
    /// and for the next capture in the main window.
    static let keptDraftLifetime: TimeInterval = 5 * 60

    private var env: AppEnvironment?
    private var container: ModelContainer?
    private var panel: CapturePanel?
    /// The open card's draft, and after a click away the one the next card resumes.
    private var draft: QuickCaptureDraft?
    private var keptUntil: Date?
    /// Where the panel's top-left corner sits, kept as the card grows and shrinks.
    private var topLeft: NSPoint?
    /// The app to give focus back to on close, when showing the card made
    /// Openlist the active app.
    private var returnTo: NSRunningApplication?
    /// Showing any window unhides a hidden app, all its windows with it, so a
    /// card shown while Openlist was hidden (⌘H) hides it again on close.
    private var hidesOnClose = false

    /// When Openlist last became the active app, for `showFromWidget`.
    private var activatedAt: Date?
    // What `showFromWidget` needs to tell which app you were in: the last one
    // with windows of its own, Openlist included, and not a widget's host.
    private var lastRegularApp: NSRunningApplication?
    private var cameFromRegular: NSRunningApplication?
    /// When Openlist last came out of hiding, for `showFromWidget`.
    private var unhiddenAt: Date?
    private var observers: [NSObjectProtocol] = []
    private var activationObserver: NSObjectProtocol?
    /// Ordering the panel out resigns its key status, which would close it again.
    private var isClosing = false

    /// Hands the panel the library once it has opened at launch.
    func install(env: AppEnvironment, container: ModelContainer) {
        self.env = env
        self.container = container
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                               queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.activated(app) }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didUnhideNotification, object: nil,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.unhiddenAt = .now }
        })
    }

    /// Wires ⌃Space to the panel at launch, whether or not a window opens,
    /// and registers it while Settings has it on.
    func installHotKeys(settings: AppSettings) {
        QuickCaptureHotKey.shared.onTrigger = { [weak self] in self?.show() }
        // The voice shortcut is the voice panel's (`VoicePanel`).
        QuickCaptureHotKey.refresh(settings: settings)
    }

    /// Opens the card, resuming a draft put aside by a click away. A widget's
    /// request re-aims the card, an open one included, so the Quick Capture
    /// widget's always starts on Inbox with no date; without one, from the hot
    /// key or File ▸ Quick Capture, the card stays as it was.
    func show(_ request: QuickCaptureRequest? = nil) {
        guard let env, let container else { return }
        env.workbench.hints.record(.capture)
        let panel = panel ?? makePanel()
        self.panel = panel
        if panel.isVisible, let draft {
            draft.beginPresentation()
            if let request { draft.apply(request) }
            panel.makeKeyAndOrderFront(nil)
            return
        }
        let draft: QuickCaptureDraft
        // A draft put aside comes back all selected, as the field takes the
        // keys, so typing replaces it, as the window's capture brings its own back.
        if let kept = self.draft,
           (request ?? QuickCaptureRequest()).keepsDraft(keptUntil: keptUntil, now: .now) {
            if let request { kept.apply(request) }
            draft = kept
        } else {
            draft = QuickCaptureDraft(store: env.store, settings: env.settings, request: request ?? QuickCaptureRequest())
        }
        self.draft = draft
        draft.beginPresentation()
        keptUntil = nil
        // The app in front, whose page ⌥ attaches: by default when it's a
        // browser. From a widget, whose host has no window, it's the app
        // that was in front before (`returnTo`).
        let front = NSWorkspace.shared.frontmostApplication
        draft.opens(over: Self.canReturn(to: front) ? front : returnTo)
        // Motion is the card's own, from the Next style, which follows Reduce Motion.
        let host = NSHostingView(rootView: QuickCaptureView(draft: draft, close: { [weak self] in self?.close($0) })
            .environment(env)
            .modelContainer(container)
            .environment(\.calendar, env.settings.calendar))
        // The panel takes the card's size, and follows it as chips wrap or a notice shows.
        host.sizingOptions = .standardBounds
        panel.contentView = host
        panel.appearance = env.settings.appearance.colorScheme.flatMap { NSAppearance(named: $0 == .dark ? .darkAqua : .aqua) }
        panel.setContentSize(host.fittingSize)
        place(panel)
        hidesOnClose = NSApp.isHidden
        // VoiceOver reads the active app, so with it on Openlist activates to
        // put the card in front of it, and gives focus back on close. The card
        // takes the keyboard once Openlist is active, so activating can't hand
        // it to another window and close the card.
        if NSWorkspace.shared.isVoiceOverEnabled, !NSApp.isActive {
            returnTo = returnTo ?? NSWorkspace.shared.frontmostApplication
            panel.orderFrontRegardless()
            keyOnActivation()
            NSApp.activate()
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    private func keyOnActivation() {
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        activationObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                                    object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.keyAfterActivation() }
        }
        // In case activation is refused.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.keyAfterActivation() }
    }

    private func keyAfterActivation() {
        guard let activationObserver else { return }
        NotificationCenter.default.removeObserver(activationObserver)
        self.activationObserver = nil
        if let panel, panel.isVisible { panel.makeKeyAndOrderFront(nil) }
    }

    /// From a widget's Quick Capture. Opening the widget's link can make Openlist
    /// the active app, and show it if it was hidden, before or after the card
    /// opens. The card then gives focus back to the app you were in when it
    /// closes, and hides Openlist again, as if Openlist had stayed where it was.
    func showFromWidget(_ request: QuickCaptureRequest) {
        let justNow = { (date: Date?) in date.map { $0.timeIntervalSince(.now) > -1 } ?? false }
        let previous: NSRunningApplication?
        if NSApp.isActive {
            // Openlist became active as the link opened, not before.
            previous = justNow(activatedAt) ? cameFromRegular : nil
        } else {
            // The link's activation may still be on its way. Should it never
            // come, close leaves focus where it is.
            let front = NSWorkspace.shared.frontmostApplication
            previous = Self.canReturn(to: front) ? front : lastRegularApp
        }
        let wasHidden = justNow(unhiddenAt)
        // Before the card opens, so it knows the app it opens over (the page
        // it attaches), and VoiceOver's pick doesn't take the widget's host.
        if Self.canReturn(to: previous), !Self.canReturn(to: returnTo) { returnTo = previous }
        show(request)
        guard panel?.isVisible == true else {
            returnTo = nil
            return
        }
        if wasHidden { hidesOnClose = true }
    }

    func close(_ dismissal: Dismissal) {
        guard let panel, panel.isVisible, !isClosing else { return }
        isClosing = true
        defer { isClosing = false }
        draft?.endPresentation()
        topLeft = nil
        if dismissal == .finished {
            draft = nil
            keptUntil = nil
        } else {
            keptUntil = .now + Self.keptDraftLifetime
        }
        panel.orderOut(nil)
        // The next card is a new view, over the kept draft or a new one. The
        // old one goes once the key press or click that closed it has
        // finished with it.
        DispatchQueue.main.async { [weak panel] in
            guard let panel, !panel.isVisible else { return }
            panel.contentView = NSView()
        }
        // Focus that moved to another Openlist window, or an alert, stays there.
        let movedWithin = dismissal == .resigned && NSApp.isActive
        let app = returnTo
        returnTo = nil
        if hidesOnClose, !movedWithin {
            NSApp.hide(nil)
        } else if dismissal != .resigned, NSApp.isActive, let app, !app.isTerminated {
            _ = app.activate()
        }
        hidesOnClose = false
    }

    private func activated(_ app: NSRunningApplication?) {
        if Self.isOpenlist(app) {
            cameFromRegular = lastRegularApp
            activatedAt = .now
        }
        if Self.isOpenlist(app) || app?.activationPolicy == .regular { lastRegularApp = app }
    }

    private static func isOpenlist(_ app: NSRunningApplication?) -> Bool {
        app?.processIdentifier == NSRunningApplication.current.processIdentifier
    }

    /// Another app with windows of its own: not Openlist, which you stay in,
    /// or a widget's host, which has no window to come back to.
    private static func canReturn(to app: NSRunningApplication?) -> Bool {
        guard let app else { return false }
        return app.activationPolicy == .regular && !isOpenlist(app)
    }

    /// Centred on the screen with the pointer, its card 140pt under the
    /// menu bar, as MacCapture places it (the panel's margin above the card
    /// holds its shadow).
    private func place(_ panel: NSPanel) {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let point = NSPoint(x: (visible.midX - panel.frame.width / 2).rounded(), y: (visible.maxY - 140 + 28).rounded())
        topLeft = point
        panel.setFrameTopLeftPoint(point)
    }

    private func makePanel() -> CapturePanel {
        let panel = CapturePanel(contentRect: NSRect(x: 0, y: 0, width: 712, height: 240),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.title = "Quick Capture"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The card draws the design's shadow inside the panel's margin.
        panel.hasShadow = false
        panel.delegate = self
        return panel
    }

    #if DEBUG
    /// A review session's typing, for photographs of the card with its tokens.
    /// "…|⌥" ends with ⌥ pressed, which takes the attached page off.
    func reviewType(_ typed: String) {
        let presses = typed.hasSuffix("|⌥")
        let text = presses ? String(typed.dropLast(2)) : typed
        Task { @MainActor [weak self] in
            for end in text.indices.dropFirst() + [text.endIndex] {
                self?.draft?.captureText = String(text[..<end])
                try? await Task.sleep(for: .milliseconds(70))
            }
            guard presses else { return }
            try? await Task.sleep(for: .seconds(1.2))
            self?.draft?.toggleFrontPage()
        }
    }
    #endif

    // MARK: NSWindowDelegate

    /// Clicking or switching away closes the card, as a click on the
    /// window's backdrop closes capture there, and keeps its draft.
    func windowDidResignKey(_ notification: Notification) {
        close(.resigned)
    }

    /// AppKit keeps a window's bottom edge as its content resizes it; the
    /// card keeps its top edge instead and grows downwards.
    func windowDidResize(_ notification: Notification) {
        guard let panel, let topLeft, panel.frame.minX != topLeft.x || panel.frame.maxY != topLeft.y else { return }
        panel.setFrameTopLeftPoint(topLeft)
    }
}

/// A borderless panel that still takes the keyboard.
private final class CapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
