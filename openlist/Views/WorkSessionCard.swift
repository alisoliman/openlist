import SwiftUI
import SwiftData

/// The Work panel's task: its timer while it runs, else when it is planned and
/// how to start. Pause, Stop and Complete go through the workbench, as the
/// notch's buttons do.
struct WorkSessionCard: View {
    let task: Block
    let chooseTask: () -> Void
    let move: (PlannedBlock) -> Void
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style

    var body: some View {
        if task.modelContext != nil, !task.isDeleted {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let reference = WorkTaskReference(task)
            let session = env.calendar.activeSession.flatMap { $0.occurrenceID == reference.occurrenceID ? $0 : nil }
            let paused = env.calendar.resumableTask?.occurrenceID == reference.occurrenceID
            let plan = env.calendar.plannedWork(reference, now: context.now)
            let quiet = env.calendar.quietUntil[reference.occurrenceID.uuidString].map(Date.init(timeIntervalSince1970:))
            let estimate = env.calendar.estimatedMinutes(for: task)
            VStack(alignment: .leading, spacing: 0) {
                // Plain states, as the iPhone's Working: on now, paused, its slot now or later, or not started.
                Text(session != nil ? "Working now" : paused ? "Paused" : plan.map { $0.start > context.now ? "Planned for later" : "Up now" } ?? "Not started")
                    .font(.system(size: NXType.caption, weight: .semibold))
                    .kerning(0.74)
                    .textCase(.uppercase)
                    .foregroundStyle(NX.textTertiary)
                // A task on its own is a title, in the serif as the iPhone's
                // Working sets it, and the inspector and triage card here.
                Text(task.displayTitle)
                    .font(style.serifTitles ? NX.serif(26) : .system(size: NXType.headline, weight: .semibold))
                    .padding(.vertical, style.serifTitles ? NX.serifLeading(26, lineHeight: 1.1) : 0)
                    .foregroundStyle(NX.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                Text(env.store.list(id: task.listID)?.displayTitle ?? "Task")
                    .font(.system(size: NXType.callout, weight: .medium))
                    .foregroundStyle(NX.textTertiary)
                    .padding(.top, 2)

                if session != nil {
                    // Only the running timer needs every second.
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        let elapsed = env.calendar.trackedMinutes(for: task, now: tick.now) * 60
                        VStack(alignment: .leading, spacing: 0) {
                            Text(NXFormat.mmss(elapsed))
                                .font(NX.mono(NXType.timer, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(elapsed > estimate * 60 ? NX.amberText : style.accentText)
                                .padding(.top, 14)
                            // How much of the estimate the recording has used,
                            // drawn as well as said: full and amber once past it.
                            NXEstimateBar(fraction: estimate > 0 ? elapsed / (estimate * 60) : 0,
                                          accent: style.accentMark)
                                .padding(.top, 8)
                            Text("Recorded · \(minutes(estimate)) estimated")
                                .font(.system(size: NXType.caption, weight: .medium))
                                .foregroundStyle(NX.textTertiary)
                                .padding(.top, 6)
                            Group {
                                if let conflict = env.calendar.workConflict, conflict.occurrenceID == reference.occurrenceID {
                                    Text("Running into \(env.workbench.conflictLabel(conflict, inSentence: true)). Still recording.")
                                        .foregroundStyle(NX.redText)
                                } else if env.calendar.overrunNudge?.occurrenceID == reference.occurrenceID {
                                    Text("Estimate almost reached. Recording continues and the plan makes room.")
                                        .foregroundStyle(NX.textSecondary)
                                } else if elapsed >= estimate * 60 {
                                    Text("Past the estimate. Still recording.").foregroundStyle(NX.textSecondary)
                                }
                            }
                            .font(.system(size: NXType.callout))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 10)
                        }
                    }
                    HStack(spacing: 8) {
                        Button("Pause") { env.workbench.toggleWorkPause() }
                            .buttonStyle(NXPanelButtonStyle())
                            .fixedSize()
                        Button("Stop Working", action: stop)
                            .buttonStyle(NXPanelButtonStyle())
                            .fixedSize()
                        Spacer(minLength: 8)
                        Button("Complete Task", action: complete)
                            .buttonStyle(NXPanelButtonStyle(kind: .primary))
                            .fixedSize()
                    }
                    .padding(.top, 14)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        if paused, let previous = env.store.workSessions(taskID: task.id).first(where: { $0.occurrenceID == reference.occurrenceID && $0.endedAt != nil }) {
                            detail(Self.pausedDetail(previous.pauseReason), icon: "pause.circle")
                            caption("\(minutes(env.calendar.recordedMinutes(for: previous))) recorded in the last session")
                        }
                        if let plan {
                            // The Calendar's 24-hour times, as the inspector's slot line, "Today 10:00–11:30".
                            detail("\(NXFormat.moment(plan.start, now: context.now))–\(NXFormat.clock(plan.end)) · \(Int(plan.durationMinutes)) min",
                                   icon: "calendar")
                        } else {
                            caption("\(minutes(estimate)) estimated")
                        }
                        if let due = task.dueDate {
                            caption("Due \(NXFormat.moment(due, includesTime: task.includesTime, inSentence: true, now: context.now))")
                        }
                        // Hours and busy time shape the plan; they never stop you starting.
                        if !env.calendar.isWithinAvailability(reference, now: context.now) {
                            caption("Outside the list’s hours or during busy time. Time is still recorded.")
                        } else if !paused {
                            caption("Time is recorded only after you start.")
                        }
                        if let quiet, quiet > context.now {
                            HStack(spacing: 10) {
                                caption("Reminder quiet until \(NXFormat.clock(quiet))")
                                NXWorkLink("Undo") { env.calendar.undoQuietWork(reference) }
                            }
                        }
                    }
                    .padding(.top, 12)
                    HStack(spacing: 8) {
                        Button(paused ? "Resume Working" : plan.map { $0.start > context.now } == true ? "Start Now" : "Start Working",
                               action: start)
                            .buttonStyle(NXPanelButtonStyle(kind: .primary))
                            .fixedSize()
                            .accessibilityIdentifier("work.start")
                        Spacer(minLength: 8)
                        if paused {
                            Button("Complete Task", action: complete)
                                .buttonStyle(NXPanelButtonStyle())
                                .fixedSize()
                        } else {
                            Menu {
                                Button("Remind in 15 Minutes") { env.calendar.quietWork(reference) }
                                if let plan { Button("Move Planned Time…") { move(plan) } }
                            } label: {
                                Text("Later…")
                            }
                            .menuStyle(.button)
                            .buttonStyle(NXPanelButtonStyle())
                            .menuIndicator(.hidden)
                            .fixedSize()
                        }
                    }
                    .padding(.top, 14)
                }
                NXHairline(NX.ink(0.08)).padding(.top, 16)
                HStack(spacing: 14) {
                    NXWorkLink(session == nil ? "Choose Another Task" : "Switch Task…", action: chooseTask)
                    Spacer(minLength: 8)
                    NXWorkLink(session == nil ? "View Plan" : "Task Details", action: openContext)
                }
                .padding(.top, 10)
                if paused {
                    NXWorkLink("Stop Working", action: stop)
                        .padding(.top, 6)
                }
            }
        }
        }
    }

    private func detail(_ text: String, icon: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: icon).font(.system(size: NXType.callout)).foregroundStyle(NX.ink(0.45)).accessibilityHidden(true)
            Text(text).font(.system(size: NXType.body)).foregroundStyle(NX.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: NXType.caption)).foregroundStyle(NX.textTertiary).fixedSize(horizontal: false, vertical: true)
    }

    private func minutes(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(0)))) min" }

    /// Why the work paused, in a sentence, as Work history words it: plain
    /// for a Pause and for work that ended with its task, since this card
    /// offers to resume it (a completion's Undo, or its cancelled dwell,
    /// gives such work back paused); else what paused it.
    private static func pausedDetail(_ reason: String?) -> String {
        WorkSession.resumableStopText(reason) + ". No time is being recorded."
    }

    private func start() { env.calendar.requestWork(WorkTaskReference(task)) }

    /// As the notch's ✕, running or paused: ends the work with its "Stopped"
    /// tray, and the panel goes with it.
    private func stop() {
        env.calendar.isWorkPanelPresented = false
        env.workbench.stopWork()
    }

    /// As the notch's ✓ for the task it shows; any other task completes as its row would.
    private func complete() {
        env.calendar.isWorkPanelPresented = false
        if env.workbench.workTask?.id == task.id { env.workbench.finishWork() } else { env.workbench.complete([task.id]) }
    }

    /// Task details for the running work; View plan opens the Calendar on
    /// its slot's day, as the slot's nudge does.
    private func openContext() {
        env.calendar.isWorkPanelPresented = false
        if env.calendar.activeSession?.taskID == task.id { env.navigator.openTask(task.id) }
        else { env.workbench.showOnCalendar(slotOf: task.id, occurrenceID: task.occurrenceID) }
    }
}

/// A running session's recorded time against its estimate: a thin bar in the
/// accent that fills as the minutes go, amber and full once past.
private struct NXEstimateBar: View {
    let fraction: Double
    let accent: Color

    var body: some View {
        let over = fraction > 1
        let shown = min(1, max(0, fraction.isFinite ? fraction : 0))
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(NX.ink(0.08))
                Capsule().fill(over ? NX.amber : accent).frame(width: proxy.size.width * shown)
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel("Estimate used")
        .accessibilityValue(Text(min(fraction, 9.99), format: .percent.precision(.fractionLength(0))))
    }
}
