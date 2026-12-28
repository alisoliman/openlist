//
//  NextMenuBar.swift
//  openlist
//
//  The menu bar (MacMenuBar): Openlist's item is the Today ring, filling
//  through the day, with Focus's time left beside it while Focus runs. A
//  click opens its panel under it: the ring and "Today" with Open Openlist
//  (⌘O); Up next with its ink ▶; today's open rows, whose checkboxes tick
//  them off; and "+ New task", which adds to Today. Settings › General's
//  Show in menu bar puts it there; shrunk Focus keeps it there regardless.
//

import AppKit
import SwiftData
import SwiftUI

// MARK: - The item

/// The status item, AppKit's own, so the app's scenes don't redraw with its
/// ring or each tick of Focus's clock; and its panel.
@MainActor
final class NXMenuBarItem: NSObject, NSWindowDelegate {
    static let shared = NXMenuBarItem()

    private weak var env: AppEnvironment?
    private var container: ModelContainer?
    private var item: NSStatusItem?
    private var dockIcon: NXDockProgress?
    private var panel: NXMenuBarWindow?
    /// What the panel's content reads to grow in and shrink away.
    let presentation = NXMenuBarPresentation()
    /// What its New task field holds, kept while it's closed.
    private(set) var draft: NXMenuBarDraft?
    /// The ring as drawn, and where it's heading.
    private(set) var drawnFraction = 0.0
    /// How many tasks agents have brought back, as last drawn.
    private var drawnCalls = 0
    private var targetFraction = 0.0
    private var tween: Timer?
    /// Focus's clock, each second while Focus is on.
    private var ticker: Timer?
    /// Midnight, and anything saved elsewhere, each minute.
    private var minuteTimer: Timer?
    private var pendingRefresh: DispatchWorkItem?
    private var clickMonitor: Any?
    /// Where the panel's top-right corner sits, kept as its rows come and go.
    private var anchor: NSPoint?
    /// When it last closed (the real clock, as clicks keep it).
    private var closedAt: Date?

    /// Hands the item the library at launch.
    func install(env: AppEnvironment, container: ModelContainer) {
        self.env = env
        self.container = container
        NSApplication.shared.dockTile.badgeLabel = nil
        observe()
    }

    /// Whether the item is in the menu bar.
    var isShown: Bool { item != nil }
    /// Whether its panel is open.
    var isPanelOpen: Bool { panel?.isVisible == true && presentation.shown }
    /// Whether the panel holds its content, and with it its queries and clock.
    var hasPanelContent: Bool { panel?.contentView != nil }

    private func observe() {
        guard let env else { return }
        let (shows, dock, focus) = withObservationTracking {
            (env.settings.showsMenuBarExtra, env.settings.showsDockProgress, env.workbench.focus)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        // Shrink to menu bar needs the item, whatever the setting says.
        let hadItem = item != nil
        update(visible: shows || focus?.shrunk == true, focus: focus)
        let dockChanged = dock != (dockIcon != nil)
        if dockChanged {
            let tile = NSApp.dockTile
            dockIcon = dock ? NXDockProgress(frame: NSRect(origin: .zero, size: tile.size)) : nil
            tile.contentView = dockIcon
            tile.display()
        }
        // The same clock and save hook serve both rings, including when
        // the main window is closed or only one ring is switched on.
        if item == nil && dockIcon == nil {
            minuteTimer?.invalidate()
            minuteTimer = nil
            pendingRefresh?.cancel()
        } else {
            if minuteTimer == nil {
                let timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.refreshProgress(animated: true) }
                }
                timer.tolerance = 10
                minuteTimer = timer
            }
            if (!hadItem && item != nil) || dockChanged { refreshProgress(animated: false) }
        }
    }

    private func update(visible: Bool, focus: NXFocus?) {
        guard visible else {
            closePanel(animated: false)
            [ticker, tween].forEach { $0?.invalidate() }
            ticker = nil
            tween = nil
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        if item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.target = self
            item.button?.action = #selector(togglePanel)
            item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
            item.button?.imagePosition = .imageLeading
            item.button?.setAccessibilityHelp("Shows Today")
            self.item = item
        }
        draw()
        // Each second only while Focus's clock runs: a pause, the one kept
        // from the last launch included, shows its time still.
        if Self.ticks(focus, at: .now) {
            guard ticker == nil else { return }
            let ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let workbench = self.env?.workbench else { return }
                    // Work stopped or done from elsewhere ends Focus here too.
                    workbench.checkFocus()
                    self.draw()
                    // A round run down to 0:00 with nothing changed yet stops
                    // here, drawn once more so the last tick's 0:01 can't stay.
                    if !Self.ticks(workbench.focus, at: .now) {
                        self.ticker?.invalidate()
                        self.ticker = nil
                        self.draw()
                    }
                }
            }
            ticker.tolerance = 0.1
            self.ticker = ticker
        } else {
            ticker?.invalidate()
            ticker = nil
        }
    }

    /// Whether Focus's clock is counting down, a round or a break, at `now`.
    static func ticks(_ focus: NXFocus?, at now: Date) -> Bool {
        guard let clock = focus?.clock(at: now) else { return false }
        return !clock.isPaused && !clock.isFinished(at: now)
    }

    /// Whether the item redraws each second.
    var isTicking: Bool { ticker != nil }

    // MARK: The ring

    /// Something was saved: the ring reads Today again, once the burst of
    /// saves has settled.
    func storeDidChange() {
        guard item != nil || dockIcon != nil else { return }
        pendingRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshProgress(animated: true) }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// What's done of what Today holds, as the sidebar's ring counts it.
    func refreshProgress(animated: Bool) {
        guard let env, item != nil || dockIcon != nil else { return }
        let tasks = env.store.tasksInOutlineOrder(), today = TodayTasks(tasks: tasks, now: .now)
        let progress = env.handoffs.own(NXTodayProgress.of(today), day: (today.main + today.tonight).map(\.id), all: tasks)
        let fraction = progress.total == 0 ? 0 : Double(progress.done) / Double(progress.total)
        if let dockIcon, dockIcon.fraction != fraction {
            dockIcon.fraction = fraction
            NSApp.dockTile.display()
        }
        guard item != nil else { return }
        // Something an agent brought back shows as a dot, for when no window's open.
        let calls = env.handoffs.yours
        if calls != drawnCalls {
            drawnCalls = calls
            draw()
        }
        // Reinstalling the item can interrupt a tween. Always settle the
        // new image, even when the target itself hasn't changed.
        guard !animated || abs(fraction - targetFraction) > 0.0001 else { return }
        targetFraction = fraction
        tween?.invalidate()
        tween = nil
        // The ring's fill rolls on over a third of a second, or steps with Reduce Motion.
        guard animated, env.workbench.style.slides, item != nil else {
            drawnFraction = fraction
            return draw()
        }
        let from = drawnFraction, start = Date()
        tween = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let t = min(1, Date().timeIntervalSince(start) / 0.35)
                let eased = 1 - pow(1 - t, 3)
                self.drawnFraction = from + (self.targetFraction - from) * eased
                self.draw()
                if t >= 1 {
                    self.tween?.invalidate()
                    self.tween = nil
                }
            }
        }
    }

    /// The ring and, during Focus, the time left beside it.
    private func draw() {
        guard let button = item?.button, let env else { return }
        button.image = Self.ringImage(fraction: drawnFraction, calls: drawnCalls > 0)
        let percent = Int((targetFraction * 100).rounded())
        let agents = drawnCalls == 0 ? "" : drawnCalls == 1 ? ", 1 task back from an agent" : ", \(drawnCalls) tasks back from agents"
        if let focus = env.workbench.focus {
            let now = Date.now
            let clock = focus.clock(at: now)
            button.attributedTitle = NSAttributedString(string: " " + Self.timeLeft(clock, at: now), attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
            ])
            button.setAccessibilityLabel("Openlist, Today \(percent)% done\(agents), Focus \(clock.spoken(at: now))")
        } else {
            button.attributedTitle = NSAttributedString(string: "")
            button.setAccessibilityLabel("Openlist, Today \(percent)% done\(agents)")
        }
        #if DEBUG
        writeReviewFrame()
        #endif
    }

    /// Focus's time left as the menu bar shows it: "18:42".
    static func timeLeft(_ clock: Pomodoro, at now: Date) -> String {
        Pomodoro.clock(clock.remaining(at: now))
    }

    /// The Today ring at 15pt (MacMenuBar): a 2pt ring of radius 5.5 round a
    /// pie of radius 2.5 filled to `fraction` from twelve o'clock, as
    /// `NXProgressRing` draws every ring; a template, so the menu bar inks it.
    /// With `calls`, a dot at its corner says an agent needs the person.
    static func ringImage(fraction: Double, calls: Bool = false) -> NSImage {
        let fraction = min(1, max(0, fraction))
        let image = NSImage(size: NSSize(width: 15, height: 15), flipped: false) { rect in
            NSColor.black.set()
            let centre = NSPoint(x: rect.midX, y: rect.midY)
            let ring = NSBezierPath(ovalIn: NSRect(x: centre.x - 5.5, y: centre.y - 5.5, width: 11, height: 11))
            ring.lineWidth = 2
            ring.stroke()
            if calls {
                let dot = NSRect(x: rect.maxX - 6, y: rect.maxY - 6, width: 6, height: 6)
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSBezierPath(ovalIn: dot).fill()
            }
            guard fraction > 0 else { return true }
            if fraction >= 1 {
                NSBezierPath(ovalIn: NSRect(x: centre.x - 2.5, y: centre.y - 2.5, width: 5, height: 5)).fill()
                return true
            }
            let pie = NSBezierPath()
            pie.move(to: centre)
            // Clockwise from twelve o'clock, in AppKit's flipped-up angles.
            pie.appendArc(withCenter: centre, radius: 2.5, startAngle: 90, endAngle: 90 - 360 * fraction, clockwise: true)
            pie.close()
            pie.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Today"
        return image
    }

    // MARK: The panel

    @objc private func togglePanel() {
        // A click on the item that took the keyboard from the panel has
        // just closed it; that click doesn't open it again.
        if isPanelOpen || closedAt.map({ Date().timeIntervalSince($0) < 0.3 }) == true { closePanel() } else { openPanel() }
    }

    /// Opens the panel under the item, growing from it.
    func openPanel() {
        guard let env, let container, let button = item?.button, let itemWindow = button.window else { return }
        let panel = panel ?? makePanel()
        self.panel = panel
        let draft = draft ?? NXMenuBarDraft(store: env.store, settings: env.settings)
        self.draft = draft
        let host = NSHostingView(rootView: NXMenuBarRoot(presentation: presentation, draft: draft, actions: actions(env))
            .environment(env)
            .modelContainer(container)
            .environment(\.calendar, env.settings.calendar))
        host.sizingOptions = .standardBounds
        panel.contentView = host
        panel.appearance = env.settings.appearance.colorScheme.flatMap { NSAppearance(named: $0 == .dark ? .darkAqua : .aqua) }
        let size = host.fittingSize
        // 6pt under the menu bar, its right edge a little past the item's,
        // inside the screen; the card's shadow has the margin round it.
        let screen = (itemWindow.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let itemFrame = itemWindow.frame
        let margin = NXMenuBarPanel.shadowMargin
        let right = min(itemFrame.maxX + 14 + margin, screen.maxX - 8 + margin)
        let anchor = NSPoint(x: right, y: itemFrame.minY - 6 + NXMenuBarPanel.topMargin)
        self.anchor = anchor
        panel.setContentSize(size)
        panel.setFrameTopLeftPoint(NSPoint(x: anchor.x - size.width, y: anchor.y))
        presentation.shown = false
        // From the item, as a point of the card inside the window's margins.
        let cardLeft = anchor.x - margin - NXMenuBarPanel.width
        presentation.growsFrom = UnitPoint(x: min(1, max(0, (itemFrame.midX - cardLeft) / NXMenuBarPanel.width)), y: 0)
        button.highlight(true)
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            withAnimation(NXMotion.panel(env.workbench.style)) { self.presentation.shown = true }
        }
        // A click anywhere else closes it, as a menu does.
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor in self?.closePanel() }
            }
        }
    }

    /// Closes it, shrinking back into the item.
    func closePanel(animated: Bool = true) {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        item?.button?.highlight(false)
        guard let panel, panel.isVisible else { return }
        closedAt = Date()
        guard animated, let env else {
            presentation.shown = false
            panel.orderOut(nil)
            // Its queries and clock go with it.
            panel.contentView = nil
            return
        }
        withAnimation(NXMotion.panel(env.workbench.style)) { presentation.shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, !self.presentation.shown else { return }
            panel.orderOut(nil)
            panel.contentView = nil
        }
    }

    private func makePanel() -> NXMenuBarWindow {
        let panel = NXMenuBarWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: true)
        // Named for VoiceOver's window list, and for review captures.
        panel.title = "Openlist menu bar"
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.closePanel() }
        return panel
    }

    /// Rows coming and going change its height; its top stays under the item.
    func windowDidResize(_ notification: Notification) {
        guard let panel, let anchor else { return }
        let frame = panel.frame
        if frame.maxY != anchor.y || frame.maxX != anchor.x {
            panel.setFrameTopLeftPoint(NSPoint(x: anchor.x - frame.width, y: anchor.y))
        }
    }

    /// Another window or app took the keyboard.
    func windowDidResignKey(_ notification: Notification) {
        closePanel()
    }

    #if DEBUG
    // MARK: Review sessions

    /// A review script's words typed into the panel's New task, a key's
    /// pause apart.
    func reviewType(_ words: String) async {
        for character in words {
            draft?.captureText.append(character)
            try? await Task.sleep(for: .milliseconds(70))
        }
    }

    /// A review script's Return in the panel's New task.
    func reviewAdd() {
        guard let env else { return }
        draft?.add(to: env.workbench)
    }

    /// A review script's click into the panel's New task, which takes the keyboard.
    func reviewFocusField() {
        guard let panel, let content = panel.contentView, let field = Self.textField(in: content) else { return }
        panel.makeFirstResponder(field)
    }

    private static func textField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        for subview in view.subviews { if let field = textField(in: subview) { return field } }
        return nil
    }

    /// A review script's Esc, pressed in the panel as the keyboard would.
    func reviewEscape() {
        guard let panel, let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: panel.windowNumber, context: nil,
                                                       characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                                       isARepeat: false, keyCode: 53) else { return }
        panel.sendEvent(event)
    }

    /// A review script's note of whether the panel is open and what has the
    /// keyboard in it, added to `menubar-state.txt` in the temporary folder.
    func reviewNoteState(_ label: String) {
        let responder = panel?.firstResponder.map { String(describing: type(of: $0)) } ?? "none"
        let line = "\(label): \(isPanelOpen ? "open" : "closed"), keyboard in \(responder)\n"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("menubar-state.txt")
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + line).write(to: url, atomically: true, encoding: .utf8)
    }

    /// Status items' windows can't be captured, so a review session with
    /// `OpenlistReviewMenuBarFrames` writes the item as drawn, each time
    /// it's drawn, to `menubar-item/` in its temporary folder.
    private var reviewFrame = 0
    private func writeReviewFrame() {
        guard ReviewSession.identifier != nil, ProcessInfo.processInfo.environment["OpenlistReviewMenuBarFrames"] != nil,
              let button = item?.button, button.bounds.width > 0 else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("menubar-item", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // At three times its points, to be read beside the artboard's.
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(button.bounds.width * 3),
                                         pixelsHigh: Int(button.bounds.height * 3), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                                         bitsPerPixel: 0) else { return }
        rep.size = button.bounds.size
        button.cacheDisplay(in: button.bounds, to: rep)
        let stamp = String(format: "%04d-%.3f", reviewFrame, Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000))
        reviewFrame += 1
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(stamp).png"))
    }
    #endif

    // MARK: What the panel does

    private func actions(_ env: AppEnvironment) -> NXMenuBarActions {
        NXMenuBarActions(
            close: { [weak self] in self?.closePanel() },
            openApp: { [weak self] in
                self?.closePanel()
                self?.bringMainWindow(env)
            },
            openTask: { [weak self] id in
                self?.closePanel()
                self?.bringMainWindow(env)
                if env.chatGPT.handoffs[id] != nil { env.showAgentTask(id) }
                else { env.reminderNavigation.receive(id) }
            },
            openDeadline: { [weak self, env] id in
                self?.closePanel()
                self?.bringMainWindow(env)
                env.reminderNavigation.receive(id) { [weak env] id in
                    env?.workbench.openDatePanel([id], anchor: NXDatePanelAnchor.details(id, "deadline"),
                                                 hangsFromRow: false, deadline: true)
                }
            },
            openToday: { [weak self] in
                self?.closePanel()
                self?.bringMainWindow(env)
                env.prepareForArrival()
                env.workbench.go(.today)
            },
            openActivity: { [weak self] in
                self?.closePanel()
                self?.bringMainWindow(env)
                env.prepareForArrival()
                env.workbench.go(.activity)
            },
            startFocus: { [weak self] id in
                self?.closePanel()
                self?.bringMainWindow(env)
                env.prepareForArrival()
                // Focus zooms open over the window, as from Today's Up next.
                DispatchQueue.main.async { env.workbench.openFocus(on: id) }
            },
            openFocus: { [weak self] in
                self?.closePanel()
                self?.bringMainWindow(env)
                env.workbench.expandFocus()
            })
    }

    /// Brings the main window forward, out of the Dock, or opened again if
    /// it was closed.
    private func bringMainWindow(_ env: AppEnvironment) {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized) }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            env.openMainWindow()
        }
    }
}

/// A borderless panel that still takes the keyboard, for its New task
/// field, without making Openlist the active app.
final class NXMenuBarWindow: NSPanel {
    /// Esc, wherever the keyboard is in it: the New task field passes it up
    /// the responder chain to here.
    var onCancel: () -> Void = {}

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel()
    }
}

/// Whether the panel is in, and where it grows from: the item above it.
@Observable @MainActor
final class NXMenuBarPresentation {
    var shown = false
    var growsFrom = UnitPoint.topTrailing
}

/// What the panel's buttons do, which the item supplies.
struct NXMenuBarActions {
    var close: () -> Void
    var openApp: () -> Void
    var openTask: (UUID) -> Void
    var openDeadline: (UUID) -> Void
    var openToday: () -> Void
    var openActivity: () -> Void
    var startFocus: (UUID) -> Void
    var openFocus: () -> Void
}

// MARK: - The panel

/// The panel with the app's style and calendar, read as they change.
private struct NXMenuBarRoot: View {
    @Environment(AppEnvironment.self) private var env
    let presentation: NXMenuBarPresentation
    let draft: NXMenuBarDraft
    let actions: NXMenuBarActions

    var body: some View {
        let style = env.workbench.style
        NXMenuBarPanel(presentation: presentation, draft: draft, actions: actions)
            .environment(\.nextStyle, style)
            .tint(style.controlTint)
    }
}

/// MacMenuBar's panel: 340 wide, radius 18, on the panels' glass (white,
/// or #0E0F12 in dark) with its rim and shadow.
struct NXMenuBarPanel: View {
    /// Room round the card for its shadow, which the window's clear margin holds.
    static let shadowMargin: CGFloat = 40
    /// The card's top sits this far into the window.
    static let topMargin: CGFloat = 0
    /// Today's rows it lists at most; the rest are a line that opens Today.
    static let rowLimit = 6
    /// The card's width, as drawn.
    static let width: CGFloat = 340

    /// What VoiceOver says of a row's title: "Open Pay the deposit, 18:00",
    /// with the time it shows.
    static func openLabel(_ task: Block) -> String {
        let time = task.includesTime ? task.dueDate.map { ", \(NXFormat.clock($0))" } ?? "" : ""
        return "Open \(task.displayTitle)\(time)"
    }

    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Query(filter: #Predicate<Block> { $0.trashID == nil && $0.kindRaw == "task" }) private var tasks: [Block]
    @Query(filter: TaskList.availablePredicate) private var lists: [TaskList]
    @Query private var sections: [SidebarSection]
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    let presentation: NXMenuBarPresentation
    let draft: NXMenuBarDraft
    let actions: NXMenuBarActions

    var body: some View {
        // A 20s clock, as Today's: Up next and the rows move on with it.
        TimelineView(.periodic(from: .now, by: 20)) { context in
            card(now: context.now)
        }
        .padding(.horizontal, Self.shadowMargin)
        .padding(.bottom, Self.shadowMargin)
        .padding(.top, Self.topMargin)
        // Esc closes it; ⌘O opens Openlist.
        .background {
            Button("Close", action: actions.close).keyboardShortcut(.cancelAction).hidden()
        }
    }

    private func card(now: Date) -> some View {
        let content = NXMenuBarContent.make(tasks: tasks, lists: lists, sections: sections,
                                            schedule: NXUpNext.schedule(env: env, meetings: meetings, now: now),
                                            workbench: env.workbench, now: now)
        let fraction = content.fraction, upNext = content.upNext, shown = content.rows
        return VStack(alignment: .leading, spacing: 0) {
            NXMenuBarHeader(fraction: fraction, actions: actions)
            if let upNext {
                NXMenuBarUpNext(item: upNext, now: now, actions: actions)
                    .padding(EdgeInsets(top: 12, leading: 4, bottom: 6, trailing: 4))
            } else {
                Color.clear.frame(height: 8)
            }
            VStack(spacing: 0) {
                ForEach(shown) { task in
                    NXMenuBarRow(task: task, now: now, actions: actions)
                        .transition(NXMotion.row(style))
                }
                if content.more > 0 {
                    Button(action: actions.openToday) {
                        Text("\(content.more) more in Today")
                            .font(.system(size: NXType.callout))
                            .foregroundStyle(NX.textSecondary)
                            .contentTransition(NXMotion.number(style))
                            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                            .padding(.leading, 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(NXPressable(.well(9)))
                } else if shown.isEmpty, upNext == nil {
                    Text("Nothing left for today")
                        .font(.system(size: NXType.subhead))
                        .foregroundStyle(NX.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                        .padding(.leading, 8)
                        .transition(.opacity)
                }
            }
            .animation(NXMotion.state(style), value: shown.map(\.id))
            if !NXAgentsCorner.ids(env, inPanel: true).isEmpty {
                NXAgentsCorner(open: actions.openTask).padding(.horizontal, -2).padding(.top, 10)
            }
            NXMenuBarNewTask(draft: draft) { draft.add(to: env.workbench) }
                .padding(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 4))
        }
        .padding(EdgeInsets(top: 14, leading: 10, bottom: 10, trailing: 10))
        .frame(width: Self.width, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(NX.panel)
                shape.strokeBorder(NX.panelRim, lineWidth: 1)
            }
            .shadow(color: NX.commandShadow, radius: 32, y: 24)
        }
        // Grows from the item, or fades with Reduce Motion.
        .scaleEffect(presentation.shown || !style.slides ? 1 : 0.96, anchor: presentation.growsFrom)
        .offset(y: presentation.shown || !style.slides ? 0 : -6)
        .opacity(presentation.shown ? 1 : 0)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Openlist in the menu bar")
    }
}

/// What the panel shows: Today's ring, Up next, and the day's open rows
/// (Tonight's after them, the Up next task left out) up to `rowLimit`, the
/// rest counted.
struct NXMenuBarContent {
    var fraction: Double
    var upNext: NXUpNext?
    var rows: [Block]
    var more: Int

    @MainActor
    static func make(tasks: [Block], lists: [TaskList], sections: [SidebarSection], schedule: TodaySchedule,
                     workbench: Workbench, now: Date) -> NXMenuBarContent {
        let library = NextLibrary(lists: lists, sections: sections, labels: [], tasks: tasks)
        let today = TodayTasks(tasks: library.tasksInOutlineOrder(blocks: tasks), now: now)
        let day = NXTodayProgress.of(today)
        let progress = workbench.handoffs?.own(day, day: (today.main + today.tonight).map(\.id), all: library.tasks) ?? day
        let upNext = NXUpNext.make(schedule: schedule, tasks: library.tasks, workbench: workbench, now: now)
        // What's back first, and what agents have apart, under Agents.
        let handoffs = workbench.handoffs
        let back = handoffs?.back(among: library.tasks).filter { $0.id != upNext?.taskID } ?? []
        let backIDs = Set(back.map(\.id))
        let rows = back + (today.main + today.tonight).filter { $0.id != upNext?.taskID && handoffs?.isAway($0.id) != true && !backIDs.contains($0.id) }
        return NXMenuBarContent(fraction: progress.total == 0 ? 0 : Double(progress.done) / Double(progress.total),
                                upNext: upNext, rows: Array(rows.prefix(NXMenuBarPanel.rowLimit)),
                                more: max(0, rows.count - NXMenuBarPanel.rowLimit))
    }
}

/// The ring and "Today", and Open Openlist (⌘O).
private struct NXMenuBarHeader: View {
    @Environment(\.nextStyle) private var style
    let fraction: Double
    let actions: NXMenuBarActions

    var body: some View {
        HStack(spacing: 10) {
            // Activity opens from the Today ring.
            Button(action: actions.openActivity) {
                NXProgressRing(progress: fraction, color: NX.ink, size: 22)
                    .animation(NXMotion.state(style), value: fraction)
            }
            .buttonStyle(NXPressable())
            .help("Activity")
            .accessibilityLabel("Today \(Int((fraction * 100).rounded()))% done, Activity")
            Text("Today")
                .font(.system(size: NXType.title, weight: .bold))
                .kerning(-NXType.title * 0.01)
                .foregroundStyle(NX.ink)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: actions.openApp) {
                Image(systemName: "square.and.arrow.up").font(.system(size: NXGlyph.chip, weight: .medium))
            }
            .buttonStyle(NXIconButtonStyle(size: 28, radius: 8))
            .keyboardShortcut("o", modifiers: .command)
            .help("Open Openlist  ⌘O")
            .accessibilityLabel("Open Openlist")
        }
        .padding(.horizontal, 8)
    }
}

/// Up next: "Next · 14:00 · 90 min", its title, and the ink ▶ that starts
/// Focus; work under way reads "Now · 50 min left" with Pause, and its title
/// opens Focus while Focus is on it.
private struct NXMenuBarUpNext: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let item: NXUpNext
    let now: Date
    let actions: NXMenuBarActions

    var body: some View {
        let workbench = env.workbench
        let eyebrow = item.eyebrow
        let task = item.taskID.flatMap { env.store.block(id: $0) }
        let startable = !item.working && task.flatMap { env.calendar.validWorkTask(WorkTaskReference($0)) } != nil
        HStack(spacing: 10) {
            Button {
                guard let id = item.taskID else { return }
                if workbench.focus?.taskID == id { actions.openFocus() } else { actions.openTask(id) }
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(eyebrow)
                        .font(.system(size: NXType.callout, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(NX.textSecondary)
                        .contentTransition(NXMotion.number(style))
                    Text(item.title)
                        .font(.system(size: NXType.subhead, weight: .semibold))
                        .foregroundStyle(NX.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(NXPressable())
            .accessibilityLabel("Up next, \(item.title), \(eyebrow)")
            if let task { NXMenuBarDeadline(task: task, now: now, actions: actions) }
            if item.working {
                let running = env.calendar.activeSession != nil
                Button { workbench.toggleWorkPause() } label: {
                    Image(systemName: running ? "pause.fill" : "play.fill")
                        .font(.system(size: NXGlyph.chip, weight: .bold))
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffectsRemoved(!style.slides)
                }
                .buttonStyle(NXMenuBarPlayStyle())
                .help(running ? "Pause" : "Resume")
                .accessibilityLabel(running ? "Pause" : "Resume")
            } else if let id = item.taskID {
                Button { actions.startFocus(id) } label: {
                    Image(systemName: "play.fill").font(.system(size: NXGlyph.chip, weight: .bold))
                }
                .buttonStyle(NXMenuBarPlayStyle())
                .disabled(!startable)
                .help("Start focus")
                .accessibilityLabel("Start focus")
            }
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .background(NX.ink(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// The ink ▶: a 30pt circle, the press and the ink's hover lift.
private struct NXMenuBarPlayStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PlayBody(configuration: configuration)
    }

    private struct PlayBody: View {
        @Environment(\.isEnabled) private var isEnabled
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(NX.onPrimary)
                .frame(width: 30, height: 30)
                .background(hovering && isEnabled ? NX.primaryButtonHover : NX.primaryButton, in: Circle())
                .animation(NXMotion.hover, value: hovering)
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(Circle())
                .nxPress(configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

/// A row of Today: its checkbox, which ticks it off with the row's motion
/// and Undo, its title, which opens it, and its time.
private struct NXMenuBarRow: View {
    @Environment(AppEnvironment.self) private var env
    let task: Block
    let now: Date
    let actions: NXMenuBarActions

    var body: some View {
        // SwiftUI may update a row after a saved deletion, before the list
        // drops it; never read persisted fields on that old model.
        if task.modelContext != nil, !task.isDeleted { row }
    }

    private var row: some View {
        let workbench = env.workbench
        let closing = workbench.closing[task.id]
        let draft = env.handoffs.draft(of: task)
        let lines: CGFloat = env.handoffs.item(of: task)?.isYours == true || draft != nil ? 1 : 0
        return HStack(alignment: lines > 0 ? .top : .center, spacing: 10) {
            // The window's own completion: the dwell, in which a second
            // click takes it back, then Undo. Made outside the window, it
            // leaves the window's selection as it was.
            NXCheckbox(filled: task.isCompleted || closing != nil, closing: closing,
                       title: task.displayTitle, size: 16, agent: env.handoffs.item(of: task), draft: draft) {
                if closing != nil { workbench.cancelClosing([task.id]) }
                else { workbench.complete([task.id], clearsSelection: false) }
            }
            .padding(.top, lines * 7)
            Button { actions.openTask(task.id) } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(task.displayTitle)
                            .font(.system(size: NXType.subhead))
                            .foregroundStyle(closing != nil ? NX.textTertiary : NX.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if let handoff = env.handoffs.item(of: task) { NXHandoffSaid(handoff: handoff) }
                        else if let draft { NXDraftSaid(job: draft) }
                    }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if task.includesTime, let due = task.dueDate {
                        Text(NXFormat.clock(due))
                            .font(.system(size: NXType.callout))
                            .monospacedDigit()
                            .foregroundStyle(NX.textSecondary)
                    }
                }
                .frame(height: lines > 0 ? 46 : 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NXMenuBarPanel.openLabel(task))
            NXMenuBarDeadline(task: task, now: now, actions: actions)
        }
        .padding(.horizontal, 8)
        .background {
            NXMenuBarRowHover(reviewLit: workbench.isReviewHovered(task.id))
        }
    }
}

/// The date panel belongs to the task's details in the main window.
private struct NXMenuBarDeadline: View {
    let task: Block
    let now: Date
    let actions: NXMenuBarActions

    var body: some View {
        if let day = task.deadline, !task.isCompleted {
            Button { actions.openDeadline(task.id) } label: {
                Text(TaskDeadline.label(day, now: now))
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.deadline)
                    .fixedSize()
            }
            .buttonStyle(NXPressable(.dim))
            .help("Change the deadline")
        }
    }
}

/// A row's hover well (120 ms), which a review script's pointer lights too.
private struct NXMenuBarRowHover: View {
    var reviewLit = false
    @State private var hovering = false

    var body: some View {
        let lit = hovering || reviewLit
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(lit ? NX.hoverWell : .clear)
            .animation(NXMotion.hover, value: lit)
            .onHover { hovering = $0 }
    }
}

extension Workbench {
    /// Whether a review script's pointer rests on `id`'s row (`hover <title>`).
    func isReviewHovered(_ id: UUID) -> Bool {
        #if DEBUG
        reviewHoverID == id
        #else
        false
        #endif
    }
}

/// "+ New task" with its ⌃Space cap: Return adds what's typed to Today,
/// read as capture reads it, and the row comes in above.
private struct NXMenuBarNewTask: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Bindable var draft: NXMenuBarDraft
    let add: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: NXGlyph.chip, weight: .medium))
                    .foregroundStyle(NX.textSecondary)
                    .accessibilityHidden(true)
                // The placeholder in the secondary ink, as drawn.
                TextField("New task", text: $draft.captureText,
                          prompt: Text("New task").foregroundStyle(NX.textSecondary))
                    .textFieldStyle(.plain)
                    .font(.system(size: NXType.subhead))
                    .foregroundStyle(NX.ink)
                    .focused($focused)
                    .onSubmit(add)
                    .accessibilityLabel("New task for Today")
                // The key only while it opens capture from any app: off, or
                // held by another app, it would promise a key that does nothing.
                if capturesFromAnyApp {
                    NXCap("⌃Space", height: 20)
                        .help("Quick capture from any app  ⌃Space")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(focused ? NX.ink(0.07) : NX.well, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .animation(NXMotion.hover, value: focused)
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
            if let failure = draft.failure {
                Text(failure)
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.deadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .transition(.opacity)
            }
        }
        .animation(NXMotion.state(style), value: draft.failure)
    }

    private var capturesFromAnyApp: Bool { QuickCaptureHotKey.capturesFromAnyApp(env.settings) }
}

/// What the panel's New task types into, kept while the panel is closed:
/// due today unless it says when, filed where its words say or in Inbox.
@Observable @MainActor
final class NXMenuBarDraft: NXCaptureDraft {
    @ObservationIgnored let store: Store
    @ObservationIgnored let settings: AppSettings
    var captureText = "" {
        didSet {
            if captureText != oldValue { failure = nil }
            keepPastedAgents(from: oldValue)
        }
    }
    var captureReadsAgents: Bool { settings.handsOffTasks }
    var captureListID: UUID?
    let captureLabelID: UUID? = nil
    var spokenTasks: [SpokenTask] = []
    var captureNote = ""
    var captureAssist = CaptureAssist()
    var captureForToday: Bool { true }
    var captureSource: TaskSource? { .quickCapture }
    /// Why the last Return added nothing, under the field.
    var failure: String?

    init(store: Store, settings: AppSettings) {
        self.store = store
        self.settings = settings
    }

    /// Return: adds what's typed, which the window takes in as its own
    /// captures, with Undo; the field empties for the next.
    func add(to workbench: Workbench) {
        let agent = captureParse().first(.agent).flatMap { HandoffAgent(token: $0.raw) }
        switch addCapture() {
        case .untitled:
            return
        case let .failed(notice):
            failure = notice.text
        case let .saved(block, opened):
            workbench.didQuickAdd(block, opened: opened)
            workbench.onScheduleReminders?([block.id])
            if let agent { workbench.handoffs?.handOffFromOutside(block.id, to: agent) }
            clearCaptureText()
            // A typed date can send it past today.
            let isToday = block.dueDate.map { NXFormat.dayOffset($0, now: .now) == 0 } ?? false
            let place = isToday ? "Today" : store.list(id: block.listID)?.displayTitle ?? "Inbox"
            AccessibilityNotification.Announcement("Added to \(place)").post()
        case let .savedSeveral(blocks, opened, notice):
            workbench.didAddSpoken(blocks, opened: opened)
            clearCaptureText()
            failure = notice?.text
        }
    }
}
