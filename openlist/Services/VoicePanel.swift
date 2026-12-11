//
//  VoicePanel.swift
//  openlist
//

import AppKit
import SwiftData
import SwiftUI

/// MacVoice's floating panel: the "Heard so far" card and the listening
/// pill near the bottom of the screen, over whatever app is in front, for
/// every Mac voice route. Hold fn and the voice shortcut start it from any
/// app, as the Say Tasks control, Siri and the menu bar do; ⌥⌘R and a mic
/// in Openlist start it over the main window, anchored to its bottom edge,
/// filing into the page on show.
///
/// A non-activating panel: it takes ↵ and esc without making Openlist the
/// active app, and the app you were in keeps its place.
@MainActor
final class VoicePanel: NSObject, NSWindowDelegate {
    static let shared = VoicePanel()

    /// Where the card and pill sit.
    enum Anchor {
        /// Near the bottom of the screen with the pointer.
        case screen
        /// Near the bottom of Openlist's window.
        case window(NSWindow)
    }

    private var env: AppEnvironment?
    private var container: ModelContainer?
    private(set) var draft: NXVoiceDraft?
    private var panel: VoiceHostPanel?
    private var anchor = Anchor.screen
    private var keys: Any?
    private var closing: DispatchWorkItem?
    /// The window that had the keyboard when the panel took it, given back on close.
    private weak var returnWindow: NSWindow?
    /// The app in front when VoiceOver made Openlist active to show the card.
    private var returnTo: NSRunningApplication?
    private var activation: NSObjectProtocol?

    /// The panel's size: wide enough for the card's shadow, tall enough
    /// for the card to grow up to a screenful of tasks.
    private static let size = NSSize(width: 760, height: 620)
    /// The pill's bottom edge above the bottom of the screen or window.
    private static let pillInset: CGFloat = 48

    /// Hands the panel the library once it has opened at launch, and wires
    /// the routes that start it from any app.
    func install(env: AppEnvironment, container: ModelContainer) {
        self.env = env
        self.container = container
        let draft = NXVoiceDraft(store: env.store, settings: env.settings)
        draft.workbench = env.workbench
        draft.onListeningEnded = { FnHoldMonitor.shared.listeningEnded() }
        draft.onTypeInstead = { [weak self] typing, destination in self?.typeInstead(typing, destination: destination) }
        self.draft = draft
        QuickCaptureHotKey.voice.onTrigger = { [weak self] in
            self?.start(.key(env.settings.voiceCaptureShortcut.display), destination: Self.anywhere(env))
        }
        FnHoldMonitor.shared.onStart = { [weak self] in
            self?.start(.fn, destination: Self.anywhere(env)) ?? false
        }
        FnHoldMonitor.shared.onStop = { [weak self] in self?.draft?.releaseFn() }
        FnHoldMonitor.shared.refresh(enabled: env.settings.voiceHoldsFn)
        NXVoiceStatusItem.shared.watch(draft)
        observe()
    }

    /// From another app, as Quick capture files: into Inbox, due today
    /// only while new tasks go to Today.
    static func anywhere(_ env: AppEnvironment) -> NXVoiceDraft.Destination {
        NXVoiceDraft.Destination(listID: env.store.inboxList()?.id, forToday: env.settings.defaultDestination == .today)
    }

    /// Starts listening for `trigger`, or answers it while listening (the
    /// key that started it stops it). Returns whether it started.
    @discardableResult
    func start(_ trigger: NXVoiceDraft.Trigger, destination: NXVoiceDraft.Destination, anchor: Anchor = .screen,
               typing: NXVoiceDraft.Typing = .quickCapture, source: VoiceListener.Source = .capture) -> Bool {
        guard let draft else { return false }
        let wasOpen = draft.isOpen && draft.added == nil
        guard draft.start(trigger, destination: destination, typing: typing, source: source) else { return false }
        if !wasOpen || panel?.isVisible != true { self.anchor = anchor }
        show()
        return true
    }

    /// ⌥⌘R and File ▸ New Tasks by Voice… (`AppEnvironment.presentVoiceCapture`),
    /// and a mic in the window: over the main window, filing into the page
    /// on show; again while listening, stops.
    func startInWindow(source: VoiceListener.Source = .capture, destination: NXVoiceDraft.Destination? = nil) {
        guard let env else { return }
        start(.key("⌥⌘R"), destination: destination ?? env.workbench.voiceDestination(),
              anchor: Self.mainWindow().map { .window($0) } ?? .screen, typing: .window, source: source)
    }

    /// Type instead, from "Openlist can't hear you": the typed field of
    /// where voice was started. Quick capture over the app in front, aimed
    /// at the list and day voice would have filed into; or the window's
    /// new-task row where you are, with what it held. Nothing is given the
    /// keyboard back as the card goes: the field takes it.
    private func typeInstead(_ typing: NXVoiceDraft.Typing, destination: NXVoiceDraft.Destination) {
        returnWindow = nil
        returnTo = nil
        switch typing {
        case .quickCapture:
            QuickCapturePanel.shared.show(QuickCaptureRequest(listID: destination.listID, dueToday: destination.forToday))
        case .window:
            guard let env else { return }
            NSApp.activate()
            Self.mainWindow()?.makeKeyAndOrderFront(nil)
            env.workbench.newTask()
        }
    }

    /// Openlist's own window (`WindowID.main`), never Settings or the
    /// keyboard shortcuts beside it.
    static func mainWindow() -> NSWindow? {
        let windows = NSApp.windows.filter { $0.isVisible && !($0 is NSPanel) }
        return windows.first { window in
            let id = window.identifier?.rawValue ?? ""
            return id == WindowID.main || id.hasPrefix(WindowID.main + "-")
        } ?? NSApp.mainWindow.flatMap { windows.contains($0) ? $0 : nil }
    }

    // MARK: Showing

    private func show() {
        guard let env, let container, let draft else { return }
        closing?.cancel()
        closing = nil
        let panel = panel ?? makePanel()
        self.panel = panel
        if panel.contentView as? NSHostingView<AnyView> == nil {
            let host = NSHostingView(rootView: AnyView(VoicePanelRoot(draft: draft).environment(env).modelContainer(container)))
            host.sizingOptions = []
            panel.contentView = host
        }
        panel.appearance = env.settings.appearance.colorScheme.flatMap { NSAppearance(named: $0 == .dark ? .darkAqua : .aqua) }
        place(panel)
        if !panel.isVisible {
            let key = NSApp.keyWindow
            returnWindow = key === panel ? returnWindow : key
        }
        // VoiceOver reads the active app, so with it on Openlist activates to
        // put the card in front of it, and gives the app back on close, as
        // Quick capture does.
        if NSWorkspace.shared.isVoiceOverEnabled, !NSApp.isActive {
            returnTo = returnTo ?? NSWorkspace.shared.frontmostApplication
            panel.orderFrontRegardless()
            keyOnActivation()
            NSApp.activate()
        } else {
            panel.orderFrontRegardless()
            panel.makeKey()
        }
        installKeys()
    }

    private func keyOnActivation() {
        if let activation { NotificationCenter.default.removeObserver(activation) }
        activation = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.keyAfterActivation() }
        }
        // In case activation is refused.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.keyAfterActivation() }
    }

    private func keyAfterActivation() {
        guard let activation else { return }
        NotificationCenter.default.removeObserver(activation)
        self.activation = nil
        if let panel, panel.isVisible { panel.makeKey() }
    }

    /// Centred on the screen with the pointer, or on the window, the pill
    /// 48 pt above its bottom edge, as MacVoice places it.
    private func place(_ panel: NSPanel) {
        let frame: NSRect
        switch anchor {
        case let .window(window) where window.isVisible:
            frame = window.frame
        default:
            let pointer = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
            frame = screen?.visibleFrame ?? .zero
        }
        let origin = NSPoint(x: (frame.midX - Self.size.width / 2).rounded(),
                             y: (frame.minY + Self.pillInset - NXVoiceOverlay.bottomInset).rounded())
        panel.setFrame(NSRect(origin: origin, size: Self.size), display: true)
    }

    private func makePanel() -> VoiceHostPanel {
        let panel = VoiceHostPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.title = "Voice capture"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.delegate = self
        return panel
    }

    /// Orders the panel out once the card has faded, as the draft closes.
    private func observe() {
        guard let draft else { return }
        let open = withObservationTracking { draft.isOpen } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        guard !open, let panel, panel.isVisible else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.draft?.isOpen == false else { return }
            self.panel?.orderOut(nil)
            self.removeKeys()
            if let app = self.returnTo, NSApp.isActive, !app.isTerminated {
                _ = app.activate()
            } else if let window = self.returnWindow, window.isVisible, NSApp.isActive {
                window.makeKey()
            }
            self.returnWindow = nil
            self.returnTo = nil
        }
        closing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    // MARK: Keys

    /// ↵ adds every task, esc discards, ⌘Z undoes what ↵ added, and ⌥⌘R
    /// stops what it started, while the panel has the keyboard.
    private func installKeys() {
        guard keys == nil else { return }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, event.window === panel else { return event }
            return MainActor.assumeIsolated { self.handle(event) } ? nil : event
        }
    }

    private func removeKeys() {
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
    }

    func handle(_ event: NSEvent) -> Bool {
        guard let draft, let key = Self.key(for: event) else { return false }
        return perform(key, on: draft)
    }

    /// The panel's keys, by what they do.
    enum Key: Equatable { case add, discard, undo, stopInApp }

    nonisolated static func key(for event: NSEvent) -> Key? {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch event.keyCode {
        case 36 where flags.isEmpty, 76 where flags.isEmpty: return .add
        case 53: return .discard
        default:
            let chars = event.charactersIgnoringModifiers?.lowercased()
            if flags == .command, chars == "z" { return .undo }
            if flags == [.command, .option], chars == "r" { return .stopInApp }
            return nil
        }
    }

    @discardableResult
    func perform(_ key: Key, on draft: NXVoiceDraft) -> Bool {
        switch key {
        case .add:
            guard draft.isOpen, draft.added == nil else { return false }
            draft.addAll()
        case .discard:
            guard draft.isOpen else { return false }
            draft.discard()
        case .undo:
            guard draft.canUndo else { return false }
            draft.undo()
        case .stopInApp:
            guard draft.isListening else { return false }
            draft.stop()
        }
        return true
    }

    // MARK: NSWindowDelegate

    /// A click on the card gives it the keyboard back.
    func windowDidBecomeKey(_ notification: Notification) {
        installKeys()
    }
}

/// The voice card with the app's style and calendar read as they change,
/// so Reduce Motion or the first weekday changed in Settings reach it.
private struct VoicePanelRoot: View {
    @Environment(AppEnvironment.self) private var env
    let draft: NXVoiceDraft

    var body: some View {
        let style = env.workbench.style
        NXVoiceOverlay(draft: draft)
            .environment(\.nextStyle, style)
            .environment(\.calendar, env.settings.calendar)
            .tint(style.controlTint)
    }
}

/// A borderless panel that still takes the keyboard, and lets clicks on
/// its clear margin through to the app below.
private final class VoiceHostPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// The menu bar's dot and mic while voice capture listens, which a click
/// stops. AppKit's own status item, so the scenes don't redraw as it pulses.
@MainActor
final class NXVoiceStatusItem: NSObject {
    static let shared = NXVoiceStatusItem()
    private weak var draft: NXVoiceDraft?
    private var item: NSStatusItem?
    private var pulse: Timer?
    private var dim = false

    func watch(_ draft: NXVoiceDraft) {
        self.draft = draft
        observe()
    }

    private func observe() {
        guard let draft else { return }
        let listening = withObservationTracking { draft.isListening } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        update(listening)
    }

    private func update(_ listening: Bool) {
        guard listening else {
            pulse?.invalidate()
            pulse = nil
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        if item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.target = self
            item.button?.action = #selector(stop)
            item.button?.setAccessibilityLabel("Openlist is listening")
            item.button?.setAccessibilityHelp("Stop listening")
            item.button?.toolTip = "Listening · click to stop"
            self.item = item
        }
        dim = false
        draw()
        // The dot pulses while listening; with Reduce Motion it stays lit.
        if pulse == nil, draft?.workbench?.style.slides != false {
            pulse = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.dim.toggle()
                    self.draw()
                }
            }
        }
    }

    /// MacVoice's menu bar: a 6 pt dot, then the mic.
    private func draw() {
        guard let button = item?.button else { return }
        let mic = NSImage(systemSymbolName: "mic", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
        let size = NSSize(width: 6 + 5 + (mic?.size.width ?? 12), height: 16)
        let dim = dim
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.withAlphaComponent(dim ? 0.35 : 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 0, y: rect.midY - 3, width: 6, height: 6)).fill()
            if let mic {
                mic.draw(in: NSRect(x: 11, y: rect.midY - mic.size.height / 2, width: mic.size.width, height: mic.size.height))
            }
            return true
        }
        image.isTemplate = true
        button.image = image
    }

    @objc private func stop() {
        draft?.stop()
    }
}
