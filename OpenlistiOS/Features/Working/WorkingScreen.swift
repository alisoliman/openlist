//
//  WorkingScreen.swift
//  OpenlistiOS
//

import SwiftUI

/// Working (mockup 04), a full-screen cover: the task under way, minutes
/// left in its block, how far through it is, and Stop, Pause or Resume, and
/// Done. The Next card names what the day holds after it. The pause button
/// is its glyph alone; VoiceOver reads Pause or Resume.
struct WorkingScreen: View {
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let clock = env.clock
        GeometryReader { viewport in
            TimelineView(.periodic(from: .now, by: 10)) { _ in
                WorkingPage(now: clock.now, isShort: viewport.size.height < 560)
            }
        }
    }
}

private struct WorkingPage: View {
    let now: Date
    let isShort: Bool
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var timerSize: CGFloat = 52
    @ScaledMetric(relativeTo: .largeTitle) private var ringDiameter: CGFloat = 248

    /// The ring's size: smaller on a short screen, growing with Dynamic Type
    /// as the minutes inside it do, up to where the controls still fit.
    private var ringSize: CGFloat { isShort ? 196 : min(ringDiameter, 300) }

    var body: some View {
        let navigator = env.navigator
        let work = PhoneWork(env: env, now: now)
        let scrolls = isShort || dynamicTypeSize.isAccessibilitySize
        OLScreen(identifier: PhoneRoute.working.screenIdentifier, scrolls: scrolls) {
            OLTopBar {
                // ✕, as Triage's cover closes: one control for closing either
                // (Toolbars › Navigation). The timer runs on without it.
                OLIconButton("xmark", label: "Close", kind: .bare, iconSize: 22) { navigator.dismissCover() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("working.close")
            } trailing: {
                if let task = work.task {
                    // Pushed over the timer, as the Next card's task is: Back
                    // comes back to it.
                    OLIconButton("doc.text", label: "Task details", kind: .bare, iconSize: 22) {
                        navigator.open(.taskDetail(task.id))
                    }
                    .keyboardShortcut("i")
                }
            }
        } content: {
            if let task = work.task {
                session(task, work: work)
                    .frame(maxHeight: scrolls ? nil : .infinity)
                if let next = next(after: work) { nextCard(next) }
            } else {
                OLEmptyState(symbol: "timer", title: "Nothing on now",
                             message: "Start a task from Today or its page, and it runs here.",
                             actionTitle: "Close") { navigator.dismissCover() }
                    .frame(maxHeight: .infinity)
            }
        }
    }

    private func session(_ task: Block, work: PhoneWork) -> some View {
        let list = env.store.list(id: task.listID)
        let paused = work.state != .working
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(paused ? OL.muted : OL.success).frame(width: 8, height: 8)
                Text(work.state == .working ? "Working" : work.state == .paused ? "Paused" : "Up now")
            }
            .font(OLFont.eyebrow)
            .foregroundStyle(OL.accentText)
            .accessibilityElement(children: .combine)
            OLTitle(task.displayTitle)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            if let list {
                HStack(spacing: 4) {
                    OLListGlyph(icon: list.icon, accent: list.accent.color, size: 13)
                    Text(list.displayTitle)
                }
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
                .padding(.top, 4)
            }
            // The minutes left are what a glance comes for, so they lead at
            // the ring's centre and the ring shows how far through the block
            // the work is; paused, the arc greys and holds still. At the
            // accessibility text sizes the words outgrow any ring that fits,
            // so the minutes stand over a bar instead.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 14) {
                    remaining(work)
                    OLProgressBar(value: work.progress(now: now), tint: arcTint(work))
                        .frame(maxWidth: 220)
                }
                .padding(.top, 40)
            } else {
                OLProgressRing(value: work.progress(now: now), tint: arcTint(work), lineWidth: isShort ? 8 : 10) {
                    remaining(work)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(width: ringSize, height: ringSize)
                .padding(.top, isShort ? 24 : 40)
                .accessibilityElement(children: .combine)
                .accessibilityValue(Text(work.progress(now: now), format: .percent.precision(.fractionLength(0))))
            }
            HStack(spacing: 24) {
                // Before it starts there's nothing to stop: ✕ closes, as the
                // top bar's does. Once under way it's Stop's square, so ✕
                // means closing wherever it's seen.
                OLIconButton(work.state == .planned ? "xmark" : "stop.fill", label: work.state == .planned ? "Close" : "Stop",
                             size: .large) {
                    if work.state == .planned { env.navigator.dismissCover() } else { stop(task) }
                }
                .accessibilityIdentifier("working.stop")
                OLIconButton(paused ? "play.fill" : "pause.fill",
                             label: work.state == .planned ? "Start working" : paused ? "Resume" : "Pause", kind: .accent,
                             size: .extraLarge) { togglePause(task, work: work) }
                    .accessibilityIdentifier("working.pause")
                OLIconButton("checkmark", label: "Mark done", kind: .success, size: .large) { finish(task) }
                    .accessibilityIdentifier("working.done")
            }
            .padding(.top, isShort ? 28 : 40)
            .olFeedback(.impact, trigger: paused)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 24)
        .animation(style.animation(.snappy(duration: 0.25)), value: paused)
    }

    /// The minutes left, large, over "min left" and the block's times.
    private func remaining(_ work: PhoneWork) -> some View {
        VStack(spacing: 2) {
            Text("\(work.minutesLeft)")
                .font(OLFont.timer(size: min(timerSize, 72)))
                .tracking(OLFont.timerTracking)
                .contentTransition(.numericText(countsDown: true))
                .accessibilityLabel(work.leftText)
            Text("min left")
                .font(OLFont.eyebrow)
                .foregroundStyle(OL.muted)
                .accessibilityHidden(true)
            if let start = work.start, let end = work.end {
                Text(OLFormat.range(start, end, calendar: env.settings.calendar))
                    .font(OLFont.mono)
                    .foregroundStyle(OL.muted)
                    .padding(.top, 8)
            }
        }
    }

    /// Ink while the clock runs on the work, its own or its slot's; grey
    /// while paused, when the arc holds still.
    private func arcTint(_ work: PhoneWork) -> Color { work.state == .paused ? OL.lineStrong : OL.accent }

    private func nextCard(_ next: OLTimelineItem) -> some View {
        Button {
            if let id = next.taskID { env.navigator.open(.taskDetail(id)) }
        } label: {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("Next").font(OLFont.meta.weight(.semibold)).foregroundStyle(OL.muted)
                            Spacer(minLength: 0)
                            Text(CompactText.clock(next.start, calendar: env.settings.calendar))
                                .font(OLFont.trailing)
                                .foregroundStyle(OL.accentText)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        Text(next.title)
                            .font(OLFont.note)
                            .foregroundStyle(OL.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    HStack(spacing: 12) {
                        Text("Next").font(OLFont.meta.weight(.semibold)).foregroundStyle(OL.muted)
                        Text(next.title)
                            .font(OLFont.note)
                            .foregroundStyle(OL.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(CompactText.clock(next.start, calendar: env.settings.calendar))
                            .font(OLFont.trailing)
                            .foregroundStyle(OL.accentText)
                    }
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .olCard()
            .contentShape(.rect)
        }
        .buttonStyle(OLRowPressStyle())
        .disabled(next.taskID == nil)
        .accessibilityLabel("Next, \(next.title), \(CompactText.clock(next.start, calendar: env.settings.calendar))")
        .accessibilityIdentifier("working.next")
    }

    /// What today holds after this work: the first slot, meeting or timed due
    /// task from the end of its block, or from now.
    private func next(after work: PhoneWork) -> OLTimelineItem? {
        let calendar = env.settings.calendar
        let schedule = TimelineSchedule(env: env, library: library, day: calendar.startOfDay(for: now), now: now)
        let from = max(work.end ?? now, now)
        return schedule.items
            .first { $0.kind != .done && $0.kind != .working && $0.start >= from.addingTimeInterval(-60)
                && ($0.taskID == nil || $0.taskID != work.task?.id) }
    }

    // MARK: Controls

    private func togglePause(_ task: Block, work: PhoneWork) {
        if work.state == .working {
            env.calendar.pause(now: env.now)
        } else {
            env.actions.startWork(task)
        }
    }

    /// Stops recording and lets the work go, as the Mac's ✕: what ran is kept.
    /// Undo, beside Pause where a tap can land on ✕, picks it up again.
    private func stop(_ task: Block) {
        let minutes = Int(env.calendar.trackedMinutes(for: task, now: env.now).rounded())
        env.calendar.stopWorking(now: env.now)
        env.calendar.dismissResume()
        let env = env
        env.tray.show("Stopped · \(minutes) min recorded", icon: "stop.circle", tone: .neutral, seconds: 5) {
            env.calendar.restoreResume(WorkTaskReference(task))
            if env.actions.startWork(task) { env.navigator.show(.working) }
        }
        env.haptics.play(.soft)
        env.navigator.dismissCover()
    }

    private func finish(_ task: Block) {
        env.actions.complete([task])
        env.navigator.dismissCover()
    }
}
