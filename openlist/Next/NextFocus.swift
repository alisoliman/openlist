//
//  NextFocus.swift
//  openlist
//
//  Focus (MacFocus): the work session's pomodoro, full window and dark.
//  The ring drains as the round runs, then a 5-minute break, four rounds,
//  counted from the time the work recorded as the widgets and the iPhone
//  count them; beside it the task's list, title and steps. Shrunk, it keeps
//  running in the menu bar.
//

import AppKit
import SwiftUI

/// Focus on a task: the work session's pomodoro, over the window or in the
/// menu bar. Its round, phase and time left are the work's, read as the
/// widgets and the iPhone read them (`Pomodoro`); this keeps only which task,
/// whether it's shrunk and where its page grows from.
struct NXFocus: Equatable {
    var taskID: UUID
    /// The work's pomodoro as last read from its session (`Workbench
    /// .syncFocusWithWork`), at each change to the work and each phase's
    /// end, and drawn on from there as the Live Activity is.
    var pomodoro: Pomodoro
    /// In the menu bar rather than over the window.
    var shrunk = false
    /// Where the page grows from, in the window; not kept across launches.
    var origin = UnitPoint.center

    /// The pomodoro at `now`.
    func clock(at now: Date) -> Pomodoro { pomodoro.advanced(to: now) }

    /// The work records, so Pause rather than Play. Paused, or on a break,
    /// Play sets it going again.
    var isRunning: Bool { pomodoro.phase == .focus && !pomodoro.isPaused }

    /// Skip has somewhere to go: a running round to its break, or a break
    /// to the round after it. Not while paused, nor once all four have run.
    func canSkip(at now: Date) -> Bool {
        let clock = clock(at: now)
        return clock.phase == .rest || (isRunning && !clock.isFinished(at: now))
    }

    /// Focus as kept across launches: its task, and when it was kept. Its
    /// round and time are the work session's, so a relaunch reads them there.
    /// Focus kept by earlier versions doesn't read, and is forgotten.
    struct Saved: Codable, Equatable {
        var taskID: UUID
        var savedAt: Date

        static let key = "focus.session"

        static func read(_ defaults: UserDefaults?) -> Saved? {
            defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        }

        static func write(_ focus: NXFocus?, to defaults: UserDefaults?, at now: Date = .now) {
            guard let focus else { return defaults?.removeObject(forKey: key) ?? () }
            defaults?.set(try? JSONEncoder().encode(Saved(taskID: focus.taskID, savedAt: now)), forKey: key)
        }
    }
}

extension Pomodoro {
    /// Under Focus's timer: what comes after this phase.
    func next(at now: Date) -> String {
        switch phase {
        case .rest: "break · then round \(min(Self.rounds, round + 1)) of \(Self.rounds)"
        case .focus where isFinished(at: now): "all \(Self.rounds) rounds done"
        case .focus: round < Self.rounds ? "then a 5-min break" : "last round"
        }
    }

    /// "18 minutes 42 seconds left of a 25-minute pomodoro".
    func spoken(at now: Date) -> String {
        if isFinished(at: now) { return "All \(Self.rounds) pomodoros done" }
        let whole = Int(remaining(at: now).rounded(.up))
        let minutes = whole / 60, seconds = whole % 60
        let left = "\(minutes) minute\(minutes == 1 ? "" : "s") \(seconds) second\(seconds == 1 ? "" : "s") left"
        return phase == .focus ? "\(left) of a 25-minute pomodoro" : "\(left) of a 5-minute break"
    }
}

// MARK: - Workbench

extension Workbench {
    /// Focus's pomodoro for `taskID` while it's the work (running, paused or
    /// on a break): the reading the widgets publish (`WidgetSnapshotSources.work`).
    func workPomodoro(for taskID: UUID, at now: Date = .now) -> Pomodoro? {
        guard let work = WidgetSnapshotSources.work(at: now, coordinator: calendar), work.taskID == taskID else { return nil }
        return work.pomodoro(at: now)
    }

    /// Opens Focus on `id`: work starts on it, if it isn't already under way,
    /// and Focus shows its round where the recorded time has it. The page
    /// grows from where the click was.
    func openFocus(on id: UUID, now: Date = .now) {
        guard let task = store.block(id: id), task.isTask, !task.isCompleted, task.trashID == nil else { return }
        // Already Focus's task: it comes back to the window as it is.
        if focus?.taskID == id { return expandFocus() }
        if calendar.activeSession?.taskID != id {
            startWork(id)
            // Work that couldn't start says why in the window's notices, and
            // Focus doesn't open without it.
            guard calendar.activeSession?.taskID == id else { return }
        }
        guard let pomodoro = workPomodoro(for: id, at: now) else { return }
        let origin = Self.pointerOrigin()
        withAnimation(NXMotion.panel(style)) {
            focus = NXFocus(taskID: id, pomodoro: pomodoro, origin: origin)
        }
        scheduleFocusPhaseEnd()
    }

    /// Space and the ring's Pause: the work stops, and Play sets it going
    /// again, which also ends a break early.
    func toggleFocusPause(now: Date = .now) {
        guard let current = focus else { return }
        if calendar.activeSession?.taskID == current.taskID {
            calendar.pause(reason: "Paused", now: now)
            reportFocusPauseFailure()
        } else {
            guard resumeFocusWork(current, now: now) else { return }
        }
        syncFocusWithWork(now: now)
    }

    /// Skip to break, which pauses the work for one, or past the break, which
    /// sets it going again.
    func skipFocusPhase(now: Date = .now) {
        guard let current = focus, current.canSkip(at: now) else { return }
        if current.clock(at: now).phase == .rest {
            guard resumeFocusWork(current, now: now) else { return }
        } else {
            takeFocusBreak(now: now)
        }
        syncFocusWithWork(now: now)
    }

    /// A running round's end, `ended` as it was read: the work pauses for its
    /// break, or after the fourth, for good, and Focus shows all four run.
    /// An end that went by a while before anyone was here (the Mac asleep)
    /// is the calendar's to settle, which knows how long the Mac was away:
    /// Focus only reads the work again.
    func focusRoundEnded(_ ended: Pomodoro, now: Date = .now) {
        guard let current = focus, calendar.activeSession?.taskID == current.taskID,
              now.timeIntervalSince(ended.end) < 60 else { return syncFocusWithWork(now: now) }
        // At least the whole round recorded, should the clock fire a hair
        // early, so the pause reads as the round's end.
        let end = max(now, ended.end)
        if ended.round < Pomodoro.rounds {
            takeFocusBreak(now: end)
        } else {
            calendar.pause(reason: "Paused", now: end)
            reportFocusPauseFailure()
            // Only once the work has paused: a failure says so in the tray instead.
            if calendar.activeSession == nil {
                showTray("Focus done · \(Pomodoro.rounds) rounds", icon: "checkmark.circle", tone: .accent)
            }
        }
        syncFocusWithWork(now: end)
    }

    /// A break's end: the work goes on, into the next round. Not when the
    /// break ran out a while before anyone was here (the Mac asleep), nor
    /// when work was recorded since, here or on another device: that round
    /// is then held, as the widgets show it, until Play.
    func focusBreakEnded(_ ended: Pomodoro, now: Date = .now) {
        guard let current = focus else { return }
        if now.timeIntervalSince(ended.end) < 60, calendar.activeSession == nil, isStillOnBreak(ended, taskID: current.taskID) {
            _ = resumeFocusWork(current, now: now)
        }
        syncFocusWithWork(now: now)
    }

    /// Whether `rest` is still the work's last pause: the task is still the
    /// work to resume (not stopped, switched, done or archived), no session
    /// is open on any device, and none closed since the break began.
    private func isStillOnBreak(_ rest: Pomodoro, taskID: UUID) -> Bool {
        guard let task = calendar.resumableTask, task.id == taskID else { return false }
        let sessions = store.workSessions(taskID: taskID).filter { $0.occurrenceID == task.occurrenceID }
        guard !sessions.contains(where: { $0.endedAt == nil }), let last = sessions.lastPause, let ended = last.endedAt
        else { return false }
        return last.pauseReason == Pomodoro.breakReason && abs(ended.timeIntervalSince(rest.start)) < 1
    }

    /// Stop: the work ends, with what was recorded in the tray, and Focus closes.
    func endFocus() {
        guard focus != nil else { return }
        stopWork()
        withAnimation(NXMotion.panel(style)) { focus = nil }
    }

    /// Shrink to menu bar: the page goes, the clock runs on in the menu bar.
    func shrinkFocus() {
        guard focus?.shrunk == false else { return }
        withAnimation(NXMotion.panel(style)) { focus?.shrunk = true }
    }

    /// Back to the full window, from the menu bar.
    func expandFocus() {
        guard focus?.shrunk == true else { return }
        withAnimation(NXMotion.panel(style)) { focus?.shrunk = false }
    }

    /// Reads Focus again once the change under way has settled: the calendar
    /// reports the work or the plan changed, which also covers sessions it
    /// doesn't run itself (another device's, a correction). One read for a
    /// burst of reports.
    func scheduleFocusSync() {
        guard focus != nil else { return }
        after(0, key: "focusSync") { $0.syncFocusWithWork() }
    }

    /// Reads Focus's pomodoro from the work again, wherever the work changed:
    /// Focus's own controls, the notch, the menu bar, the Mac sleeping or
    /// locking, another device. Work that's no longer Focus's task closes it.
    func syncFocusWithWork(now: Date = .now) {
        guard var current = focus else { return }
        guard let pomodoro = workPomodoro(for: current.taskID, at: now) else { return checkFocus() }
        current.pomodoro = pomodoro
        if current != focus { withAnimation(NXMotion.state(style)) { focus = current } }
        scheduleFocusPhaseEnd()
    }

    /// Focus as it was when Openlist last quit, in the menu bar, on the
    /// round and time the work recorded. After the calendar has started,
    /// which knows the work the last run left. Kept Focus that no longer
    /// applies (its task done, gone, in an archived list, or no longer the
    /// work), or that an earlier version kept, is forgotten.
    func restoreFocus(from saved: NXFocus.Saved?, now: Date = .now) {
        guard focus == nil else { return }
        guard let saved, let task = store.block(id: saved.taskID),
              calendar.validWorkTask(WorkTaskReference(task)) != nil, workTask?.id == task.id,
              let pomodoro = workPomodoro(for: task.id, at: now) else {
            return forgetSavedFocus()
        }
        focus = NXFocus(taskID: task.id, pomodoro: pomodoro, shrunk: true)
        scheduleFocusPhaseEnd()
    }

    /// Closes Focus when its task is done, gone or no longer the work.
    func checkFocus() {
        guard let current = focus else { return }
        let task = store.block(id: current.taskID)
        if task == nil || task?.isCompleted == true || task?.trashID != nil || workTask?.id != current.taskID {
            withAnimation(NXMotion.panel(style)) { focus = nil }
        }
    }

    /// A break: the work pauses for it (`Pomodoro.breakReason`), which the
    /// widgets and the iPhone read as the break's five minutes from now.
    private func takeFocusBreak(now: Date) {
        calendar.pause(reason: Pomodoro.breakReason, now: now)
        reportFocusPauseFailure()
    }

    /// Sets Focus's work going again. False, with why in the tray, when it can't.
    private func resumeFocusWork(_ focus: NXFocus, now: Date) -> Bool {
        guard let task = store.block(id: focus.taskID) else { return false }
        guard calendar.start(task: task, now: now) else {
            reportFailure(calendar.notice ?? "Work could not be started.")
            calendar.notice = nil
            return false
        }
        return true
    }

    private func reportFocusPauseFailure() {
        guard calendar.activeSession != nil else { return }
        reportFailure(calendar.notice ?? "Work could not be paused. Try again.")
        calendar.notice = nil
    }

    /// Sets the end of the phase under way: a running round's, or a break's.
    /// Nothing while paused, or once all four rounds have run.
    private func scheduleFocusPhaseEnd() {
        let now = Date.now
        guard let current = focus, !current.pomodoro.isPaused, !current.pomodoro.isFinished(at: now) else {
            return cancelAfter(key: "focusPhase")
        }
        let phase = current.pomodoro
        after((max(0, phase.end.timeIntervalSince(now)) * 1000).rounded(.up), key: "focusPhase") { workbench in
            // Only the phase this was set for.
            guard let focus = workbench.focus, focus.taskID == current.taskID, focus.pomodoro.round == phase.round,
                  focus.pomodoro.phase == phase.phase, !focus.pomodoro.isPaused else { return }
            if phase.phase == .rest { workbench.focusBreakEnded(phase) } else { workbench.focusRoundEnded(phase) }
        }
    }

    /// The pointer in the key window, as a point of it, where Focus grows from.
    private static func pointerOrigin() -> UnitPoint {
        guard let window = NSApp.keyWindow, let view = window.contentView, view.bounds.width > 0, view.bounds.height > 0
        else { return .center }
        let point = window.mouseLocationOutsideOfEventStream
        return UnitPoint(x: min(1, max(0, point.x / view.bounds.width)),
                         y: min(1, max(0, 1 - point.y / view.bounds.height)))
    }
}

// MARK: - The page

/// Focus over the whole window, grown from what opened it and shrinking
/// back to the menu bar; nothing while there's no Focus.
struct NXFocusLayer: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style

    var body: some View {
        let focus = env.workbench.focus
        ZStack {
            if let focus, !focus.shrunk {
                // Grows from what opened it, and shrinks away toward the
                // menu bar; with Reduce Motion it fades.
                NextFocusPage(focus: focus)
                    .transition(NXMotion.transition(.asymmetric(
                        insertion: .scale(scale: 0.86, anchor: focus.origin).combined(with: .opacity),
                        // Only shrinking flies to the menu bar; Stop fades from the centre.
                        removal: .modifier(active: NXFocusExit(active: true), identity: NXFocusExit(active: false))
                            .combined(with: .opacity)), style))
            }
        }
        .animation(NXMotion.panel(style), value: focus?.shrunk)
        .animation(NXMotion.panel(style), value: focus == nil)
        // Shrunk, its clock runs on in the menu bar.
    }
}

/// Focus leaving the window: toward the menu bar while it's shrunk, still
/// running there; in place, from the centre, once it has ended.
private struct NXFocusExit: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    let active: Bool

    func body(content: Content) -> some View {
        let toMenuBar = env.workbench.focus?.shrunk == true
        content.scaleEffect(active ? (toMenuBar ? 0.12 : 0.94) : 1, anchor: toMenuBar ? .topTrailing : .center)
    }
}

/// Focus's clock in the menu bar while it's shrunk: a timer and what's left,
/// which brings Focus back to the window on a click. AppKit's own status
/// item, so the app's scenes don't redraw with every tick of the clock.
@MainActor
final class NXFocusStatusItem: NSObject {
    static let shared = NXFocusStatusItem()
    private weak var workbench: Workbench?
    /// Opens the main window when it was closed (`AppEnvironment.openMainWindow`).
    var openMainWindow: () -> Void = {}
    private var item: NSStatusItem?
    private var ticker: Timer?

    func watch(_ workbench: Workbench) {
        guard self.workbench !== workbench else { return }
        self.workbench = workbench
        observe()
    }

    private func observe() {
        guard let workbench else { return }
        let focus = withObservationTracking { workbench.focus } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        update(focus)
    }

    private func update(_ focus: NXFocus?) {
        guard let focus, focus.shrunk else {
            ticker?.invalidate()
            ticker = nil
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        if item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.target = self
            item.button?.action = #selector(open)
            item.button?.imagePosition = .imageLeading
            item.button?.setAccessibilityHelp("Open Focus")
            self.item = item
        }
        draw(focus)
        if ticker == nil {
            ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let workbench = self.workbench else { return }
                    // Work stopped or done from elsewhere ends Focus here too.
                    workbench.checkFocus()
                    if let focus = workbench.focus { self.draw(focus) }
                }
            }
        }
    }

    private func draw(_ focus: NXFocus) {
        guard let button = item?.button else { return }
        let now = Date.now
        let clock = focus.clock(at: now)
        let symbol = clock.isPaused ? "pause.circle" : clock.phase == .focus ? "timer" : "cup.and.saucer"
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: clock.phase == .focus ? "Focus" : "Break")
        button.attributedTitle = NSAttributedString(string: " " + Pomodoro.clock(clock.remaining(at: now)), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium),
        ])
        button.setAccessibilityLabel(clock.spoken(at: now))
    }

    /// Brings the window back, out of the Dock or opened again if it was
    /// closed, and Focus into it.
    @objc private func open() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized) }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openMainWindow()
        }
        workbench?.expandFocus()
    }
}

/// Focus over the whole window: the ring and its controls, and the task's
/// list, title and steps. Dark whatever the appearance, as the design's.
/// Focus's controls, which keep the keyboard as Tab reaches them.
enum NXFocusControl: Hashable {
    case stop, pause, skip, shrink
    case step(UUID)
}

struct NextFocusPage: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let focus: NXFocus
    @FocusState private var control: NXFocusControl?

    var body: some View {
        let workbench = env.workbench
        let task = env.store.block(id: focus.taskID)
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            HStack(alignment: .center, spacing: 96) {
                VStack(spacing: 36) {
                    NXFocusRing360(focus: focus)
                    NXFocusControls(focus: focus, control: $control)
                }
                if let task { NXFocusTask(task: task, list: task.listID.flatMap { env.store.list(id: $0) }, control: $control) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Button { workbench.shrinkFocus() } label: {
                Image(systemName: "chevron.down").font(.system(size: NXGlyph.bar, weight: .semibold))
                    .foregroundStyle(NXFocusInk.text)
                    .frame(width: 36, height: 36)
                    .background(NXFocusInk.well, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(NXPressable(.dim))
            .focused($control, equals: .shrink)
            .help("Shrink to menu bar  esc")
            .accessibilityLabel("Shrink to menu bar")
            .padding(.top, 14)
            .padding(.trailing, 20)
        }
        .environment(\.colorScheme, .dark)
        // Space goes to a control with the keyboard rather than to Pause.
        .onChange(of: control) { _, now in workbench.focusControlHasKeyboard = now != nil }
        .onDisappear { workbench.focusControlHasKeyboard = false }
        .onChange(of: task?.isCompleted) { workbench.checkFocus() }
        .onChange(of: workbench.workTask?.id) { workbench.checkFocus() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Focus")
        .accessibilityAddTraits(.isModal)
    }
}

/// Focus's own dark tokens (PLAN.md, dark): #F4F4F6 on black.
enum NXFocusInk {
    static let text = Color(nsColor: NSColor(hex: 0xF4F4F6))
    static let secondary = Color(nsColor: NSColor(hex: 0xF4F4F6)).opacity(0.6)
    static let dim = Color(nsColor: NSColor(hex: 0xF4F4F6)).opacity(0.45)
    static let well = Color.white.opacity(0.08)
    static let track = Color.white.opacity(0.08)
    static let dot = Color.white.opacity(0.18)
    static let onLight = Color(nsColor: NSColor(hex: 0x0E0F12))
}

/// The 360pt ring: what's left of the round drains from the top, the
/// timer rolls each second, and the pomodoro dots under it.
private struct NXFocusRing360: View {
    @Environment(\.nextStyle) private var style
    let focus: NXFocus

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.now
            let clock = focus.clock(at: now)
            let left = clock.remaining(at: now)
            let fraction = clock.remainingFraction(at: now)
            ZStack {
                Circle().stroke(NXFocusInk.track, lineWidth: 6)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(NXFocusInk.text, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    // Linear, as timers are: it drains on between the seconds.
                    // With Reduce Motion it steps each second instead.
                    .animation(clock.isPaused ? NXMotion.fade : style.slides ? .linear(duration: 1) : nil, value: fraction)
                VStack(spacing: 0) {
                    Text(Pomodoro.clock(left))
                        .font(.system(size: NXType.focusTimer, weight: .light))
                        .kerning(-NXType.focusTimer * 0.045)
                        .monospacedDigit()
                        .foregroundStyle(NXFocusInk.text)
                        .contentTransition(style.slides ? .numericText(countsDown: true) : .opacity)
                        .animation(NXMotion.state(style), value: Int(left.rounded(.up)))
                    Text(clock.next(at: now))
                        .font(.system(size: NXType.subhead))
                        .foregroundStyle(NXFocusInk.secondary)
                        .contentTransition(.opacity)
                    NXPomodoroDots(clock: clock, finished: clock.isFinished(at: now))
                        .padding(.top, 14)
                }
            }
            .frame(width: 320, height: 320)
            .frame(width: 360, height: 360)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(clock.spoken(at: now))
            .accessibilityValue(clock.phase == .rest ? "Break" : "Pomodoro \(clock.round) of \(Pomodoro.rounds)" + (clock.isPaused ? ", paused" : ""))
        }
    }
}

/// Four dots: rounds done filled, the one under way long, the rest faint.
private struct NXPomodoroDots: View {
    @Environment(\.nextStyle) private var style
    let clock: Pomodoro
    /// All four rounds run.
    let finished: Bool

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...Pomodoro.rounds, id: \.self) { round in
                let current = round == clock.round && clock.phase == .focus && !finished
                let done = round < clock.round || (round == clock.round && (clock.phase == .rest || finished))
                Capsule()
                    .fill(done || current ? NXFocusInk.text : NXFocusInk.dot)
                    .frame(width: current ? 18 : 8, height: 8)
            }
        }
        .animation(NXMotion.tick(style), value: [clock.round, clock.phase == .focus ? 0 : 1, finished ? 1 : 0])
        .accessibilityHidden(true)
    }
}

/// End session, Pause (Space) and Skip to break.
private struct NXFocusControls: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let focus: NXFocus
    var control: FocusState<NXFocusControl?>.Binding

    var body: some View {
        let workbench = env.workbench
        // Paused, or on a break: Play sets the work going again.
        let paused = !focus.isRunning
        HStack(spacing: 20) {
            round("stop.fill", label: "End session", size: 52, id: .stop) { workbench.endFocus() }
            Button { workbench.toggleFocusPause() } label: {
                Image(systemName: paused ? "play.fill" : "pause.fill")
                    .font(.system(size: NXGlyph.tile, weight: .semibold))
                    .foregroundStyle(NXFocusInk.onLight)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffectsRemoved(!style.slides)
                    .frame(width: 76, height: 76)
                    .background(NXFocusInk.text, in: Circle())
                    .contentShape(Circle())
                    // Space presses it as a click does.
                    .nxPress(workbench.focusSpacePressed)
            }
            .buttonStyle(NXPressable(.lift))
            .focused(control, equals: .pause)
            .help(paused ? "Resume  Space" : "Pause  Space")
            .accessibilityLabel(paused ? "Resume" : "Pause")
            round("forward.end.fill", label: focus.pomodoro.phase == .focus ? "Skip to break" : "Skip break", size: 52, id: .skip,
                  enabled: focus.canSkip(at: .now)) {
                workbench.skipFocusPhase()
            }
        }
    }

    private func round(_ symbol: String, label: String, size: CGFloat, id: NXFocusControl, enabled: Bool = true,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: NXGlyph.row, weight: .semibold))
                .foregroundStyle(NXFocusInk.text)
                .frame(width: size, height: size)
                .background(NXFocusInk.well, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(NXPressable(.dim))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .focused(control, equals: id)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The list, the task's title and its steps, done ones dimmed and the next
/// one in bold.
private struct NXFocusTask: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let task: Block
    let list: TaskList?
    var control: FocusState<NXFocusControl?>.Binding

    var body: some View {
        let steps = task.listID.map { env.store.children(of: task.id, listID: $0).filter(\.isTask) } ?? []
        let current = steps.first { !$0.isCompleted }?.id
        VStack(alignment: .leading, spacing: 0) {
            if let list {
                Text(list.displayTitle)
                    .font(.system(size: NXType.subhead))
                    .foregroundStyle(NXFocusInk.secondary)
            }
            Text(task.displayTitle)
                .font(.system(size: NXType.focusTitle, weight: .semibold))
                .kerning(-NXType.focusTitle * 0.02)
                .lineSpacing(NXType.focusTitle * 1.2 - NX.lineHeight(NXType.focusTitle))
                .foregroundStyle(NXFocusInk.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
            if !steps.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(steps) { step in
                        NXFocusStep(step: step, isCurrent: step.id == current)
                            .focused(control, equals: .step(step.id))
                    }
                }
                .padding(.top, 26)
                .animation(NXMotion.state(style), value: current)
            }
        }
        .frame(width: 340, alignment: .leading)
    }
}

private struct NXFocusStep: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let step: Block
    let isCurrent: Bool

    var body: some View {
        let done = step.isCompleted
        Button { env.workbench.toggle(step.id) } label: {
            HStack(spacing: 12) {
                ZStack {
                    if done {
                        Circle().fill(Color.white.opacity(0.9))
                        Image(systemName: "checkmark").font(.system(size: NXGlyph.check, weight: .bold))
                            .foregroundStyle(NXFocusInk.onLight)
                            .transition(NXMotion.transition(.scale(scale: 0.4).combined(with: .opacity), style))
                    } else {
                        Circle().strokeBorder(isCurrent ? NXFocusInk.text : NXFocusInk.text.opacity(0.35), lineWidth: 1.5)
                    }
                }
                .frame(width: 18, height: 18)
                .animation(NXMotion.tick(style), value: done)
                Text(step.displayTitle)
                    .font(.system(size: isCurrent ? NXType.row + 1 : NXType.row, weight: isCurrent ? .semibold : .regular))
                    .foregroundStyle(done ? NXFocusInk.dim : isCurrent ? NXFocusInk.text : NXFocusInk.secondary)
                    .lineLimit(1)
            }
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(NXPressable())
        .accessibilityLabel(step.displayTitle)
        .accessibilityValue(done ? "done" : isCurrent ? "next" : "")
        .accessibilityHint(done ? "Reopen" : "Mark as done")
    }
}
