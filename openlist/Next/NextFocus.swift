//
//  NextFocus.swift
//  openlist
//
//  Focus (MacFocus): a pomodoro over the work session, full window and
//  dark. The ring drains as the round runs, then a 5-minute break, four
//  rounds; beside it the task's list, title and steps. Shrunk, it keeps
//  running in the menu bar.
//

import AppKit
import SwiftUI

/// A pomodoro under way: which round, focus or break, and its clock. The
/// work session records the time; this only counts the rounds.
struct NXFocus: Equatable, Codable {
    enum Phase: String, Equatable, Codable { case focus, rest }

    static let focusLength: TimeInterval = 25 * 60
    static let restLength: TimeInterval = 5 * 60
    static let rounds = 4

    var taskID: UUID
    var round = 1
    var phase = Phase.focus
    /// When the phase's clock last started; nil while paused.
    var runningSince: Date?
    /// The phase's time run before `runningSince`.
    var banked: TimeInterval = 0
    /// In the menu bar rather than over the window.
    var shrunk = false
    /// Where the page grows from, in the window; not kept across launches.
    var origin = UnitPoint.center

    private enum CodingKeys: String, CodingKey { case taskID, round, phase, runningSince, banked, shrunk }

    var length: TimeInterval { phase == .focus ? Self.focusLength : Self.restLength }
    var isPaused: Bool { runningSince == nil }

    func elapsed(at now: Date) -> TimeInterval {
        min(length, banked + (runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0))
    }

    func remaining(at now: Date) -> TimeInterval { max(0, length - elapsed(at: now)) }

    /// When the phase ends, while it runs.
    var end: Date? { runningSince.map { $0.addingTimeInterval(length - banked) } }

    /// Under the timer: what comes after this phase.
    var next: String {
        switch phase {
        case .focus: round < Self.rounds ? "then a 5-min break" : "last round"
        case .rest: "break · then round \(round + 1) of \(Self.rounds)"
        }
    }

    /// Focus as kept across launches, with when it was kept.
    struct Saved: Codable, Equatable {
        var focus: NXFocus
        var savedAt: Date

        static let key = "focus.session"

        static func read(_ defaults: UserDefaults?) -> Saved? {
            defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        }

        static func write(_ focus: NXFocus?, to defaults: UserDefaults?, at now: Date = .now) {
            guard let focus else { return defaults?.removeObject(forKey: key) ?? () }
            defaults?.set(try? JSONEncoder().encode(Saved(focus: focus, savedAt: now)), forKey: key)
        }
    }

    /// "18:42" for what's left, rounded up so 0:00 is the end.
    static func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    /// "18 minutes 42 seconds left of a 25-minute pomodoro".
    func spoken(at now: Date) -> String {
        let whole = Int(remaining(at: now).rounded(.up))
        let minutes = whole / 60, seconds = whole % 60
        let left = "\(minutes) minute\(minutes == 1 ? "" : "s") \(seconds) second\(seconds == 1 ? "" : "s") left"
        return phase == .focus ? "\(left) of a 25-minute pomodoro" : "\(left) of a 5-minute break"
    }
}

// MARK: - Workbench

extension Workbench {
    /// Opens Focus on `id`: work starts on it, if it isn't already under way,
    /// and the first round's clock runs. The page grows from where the click was.
    func openFocus(on id: UUID) {
        guard let task = store.block(id: id), task.isTask, !task.isCompleted, task.trashID == nil else { return }
        // Already Focus's task: it comes back to the window as it is.
        if focus?.taskID == id { return expandFocus() }
        if calendar.activeSession?.taskID != id {
            startWork(id)
            // Work that couldn't start says why in the window's notices, and
            // Focus doesn't open without it.
            guard calendar.activeSession?.taskID == id else { return }
        }
        let origin = Self.pointerOrigin()
        withAnimation(NXMotion.panel(style)) {
            focus = NXFocus(taskID: id, runningSince: .now, origin: origin)
        }
        scheduleFocusPhaseEnd()
    }

    /// Space and the ring's Pause: the clock and the work stop together,
    /// and go on together.
    func toggleFocusPause(now: Date = .now) {
        guard var current = focus else { return }
        if current.isPaused {
            if current.phase == .focus, calendar.activeSession == nil, let task = store.block(id: current.taskID) {
                guard calendar.start(task: task) else { return reportFailure(calendar.notice ?? "Work could not be started.") }
            }
            current.runningSince = now
        } else {
            current.banked = current.elapsed(at: now)
            current.runningSince = nil
            if current.phase == .focus, calendar.activeSession != nil { calendar.pause(reason: "Paused") }
        }
        focus = current
        scheduleFocusPhaseEnd()
    }

    /// Skip to break, or past the break to the next round.
    func skipFocusPhase(now: Date = .now) {
        guard focus != nil else { return }
        advanceFocus(now: now)
    }

    /// The phase's end: a round gives way to its break (the work pauses),
    /// a break to the next round (the work goes on), and the last round ends Focus.
    func advanceFocus(now: Date = .now) {
        guard var current = focus else { return }
        switch current.phase {
        case .focus:
            if calendar.activeSession != nil { calendar.pause(reason: "Break") }
            guard current.round < NXFocus.rounds else {
                withAnimation(NXMotion.panel(style)) { focus = nil }
                showTray("Focus done · \(NXFocus.rounds) rounds", icon: "checkmark.circle", tone: .accent)
                return
            }
            current.phase = .rest
        case .rest:
            if calendar.activeSession == nil, let task = store.block(id: current.taskID), !task.isCompleted {
                guard calendar.start(task: task) else { return reportFailure(calendar.notice ?? "Work could not be started.") }
            }
            current.round += 1
            current.phase = .focus
        }
        current.banked = 0
        current.runningSince = now
        withAnimation(NXMotion.state(style)) { focus = current }
        scheduleFocusPhaseEnd()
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

    /// Keeps the clock with the work: a pause made elsewhere (the notch, the
    /// menu bar, the Mac sleeping or locking) stops it, and work going on
    /// again on the task starts it. Breaks keep their own clock.
    func syncFocusWithWork(now: Date = .now) {
        guard var current = focus, current.phase == .focus else { return }
        let working = calendar.activeSession?.taskID == current.taskID
        if !working, !current.isPaused {
            current.banked = current.elapsed(at: now)
            current.runningSince = nil
        } else if working, current.isPaused {
            current.runningSince = now
        } else {
            return
        }
        focus = current
        scheduleFocusPhaseEnd()
    }

    /// Focus as it was when Openlist last quit: its round, phase and time
    /// run, held paused in the menu bar until it's opened again.
    /// After the calendar has started, which knows the work the last run
    /// left. Kept Focus that no longer applies (its task done, gone, in an
    /// archived list, or no longer the work) is forgotten.
    func restoreFocus(from saved: NXFocus.Saved?) {
        guard focus == nil, let saved else { return }
        guard let task = store.block(id: saved.focus.taskID),
              calendar.validWorkTask(WorkTaskReference(task)) != nil, workTask?.id == task.id else {
            return forgetSavedFocus()
        }
        var restored = saved.focus
        restored.banked = restored.elapsed(at: saved.savedAt)
        restored.runningSince = nil
        restored.shrunk = true
        focus = restored
    }

    /// Closes Focus when its task is done, gone or no longer the work.
    func checkFocus() {
        guard let current = focus else { return }
        let task = store.block(id: current.taskID)
        if task == nil || task?.isCompleted == true || task?.trashID != nil || workTask?.id != current.taskID {
            withAnimation(NXMotion.panel(style)) { focus = nil }
        }
    }

    private func scheduleFocusPhaseEnd() {
        guard let current = focus, let end = current.end else {
            cancelAfter(key: "focusPhase")
            return
        }
        after(max(0, end.timeIntervalSince(.now)) * 1000, key: "focusPhase") { workbench in
            // Only the phase this was set for.
            guard let now = workbench.focus, now.round == current.round, now.phase == current.phase,
                  now.runningSince == current.runningSince else { return }
            workbench.advanceFocus()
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
        let symbol = focus.isPaused ? "pause.circle" : focus.phase == .focus ? "timer" : "cup.and.saucer"
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: focus.phase == .focus ? "Focus" : "Break")
        button.attributedTitle = NSAttributedString(string: " " + NXFocus.clock(focus.remaining(at: .now)), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium),
        ])
        button.setAccessibilityLabel(focus.spoken(at: .now))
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
            let left = focus.remaining(at: now)
            let fraction = focus.length > 0 ? left / focus.length : 0
            ZStack {
                Circle().stroke(NXFocusInk.track, lineWidth: 6)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(NXFocusInk.text, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    // Linear, as timers are: it drains on between the seconds.
                    // With Reduce Motion it steps each second instead.
                    .animation(focus.isPaused ? NXMotion.fade : style.slides ? .linear(duration: 1) : nil, value: fraction)
                VStack(spacing: 0) {
                    Text(NXFocus.clock(left))
                        .font(.system(size: NXType.focusTimer, weight: .light))
                        .kerning(-NXType.focusTimer * 0.045)
                        .monospacedDigit()
                        .foregroundStyle(NXFocusInk.text)
                        .contentTransition(style.slides ? .numericText(countsDown: true) : .opacity)
                        .animation(NXMotion.state(style), value: Int(left.rounded(.up)))
                    Text(focus.next)
                        .font(.system(size: NXType.subhead))
                        .foregroundStyle(NXFocusInk.secondary)
                        .contentTransition(.opacity)
                    NXPomodoroDots(focus: focus)
                        .padding(.top, 14)
                }
            }
            .frame(width: 320, height: 320)
            .frame(width: 360, height: 360)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(focus.spoken(at: now))
            .accessibilityValue("Pomodoro \(focus.round) of \(NXFocus.rounds)" + (focus.isPaused ? ", paused" : ""))
        }
    }
}

/// Four dots: rounds done filled, the one under way long, the rest faint.
private struct NXPomodoroDots: View {
    @Environment(\.nextStyle) private var style
    let focus: NXFocus

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...NXFocus.rounds, id: \.self) { round in
                let current = round == focus.round && focus.phase == .focus
                let done = round < focus.round || (round == focus.round && focus.phase == .rest)
                Capsule()
                    .fill(done || current ? NXFocusInk.text : NXFocusInk.dot)
                    .frame(width: current ? 18 : 8, height: 8)
            }
        }
        .animation(NXMotion.tick(style), value: [focus.round, focus.phase == .focus ? 0 : 1])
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
        let paused = focus.isPaused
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
            .buttonStyle(NXPressable(.dim))
            .focused(control, equals: .pause)
            .help(paused ? "Resume  Space" : "Pause  Space")
            .accessibilityLabel(paused ? "Resume" : "Pause")
            round("forward.end.fill", label: focus.phase == .focus ? "Skip to break" : "Skip break", size: 52, id: .skip) {
                workbench.skipFocusPhase()
            }
        }
    }

    private func round(_ symbol: String, label: String, size: CGFloat, id: NXFocusControl,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: NXGlyph.row, weight: .semibold))
                .foregroundStyle(NXFocusInk.text)
                .frame(width: size, height: size)
                .background(NXFocusInk.well, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(NXPressable(.dim))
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
