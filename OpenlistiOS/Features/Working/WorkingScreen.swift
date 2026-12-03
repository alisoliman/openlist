//
//  WorkingScreen.swift
//  OpenlistiOS
//

import SwiftUI

/// Working (mockup 04), a full-screen cover on the dashboard's ground: the
/// minutes worked on the task, large, in a ring of the brand's gradient that
/// fills toward its estimate, the minutes left and its block in a line
/// under it, and Stop, Pause or Resume, and Done, each named under its
/// disc, Pause the largest. A slot on now that hasn't started leads with
/// the minutes left in it instead. Nothing else competes: the task's name
/// and list over the ring, and one quiet Next line at the foot.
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
    @ScaledMetric(relativeTo: .largeTitle) private var timerSize: CGFloat = 76
    @ScaledMetric(relativeTo: .largeTitle) private var ringDiameter: CGFloat = 272

    /// The ring's size: smaller on a short screen, growing with Dynamic Type
    /// as the figure inside it does, up to where the controls still fit.
    private var ringSize: CGFloat { isShort ? 204 : min(ringDiameter, 312) }

    var body: some View {
        let navigator = env.navigator
        let work = PhoneWork(env: env, now: now)
        let scrolls = isShort || dynamicTypeSize.isAccessibilitySize
        OLScreen(identifier: PhoneRoute.working.screenIdentifier, mode: .dashboard, scrolls: scrolls) {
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
                if let next = next(after: work) { nextLine(next) }
            } else {
                OLSkeletonState(.ring, title: "Nothing on now",
                                message: "Start a task from Today or its page, and its minutes fill this ring.",
                                actionTitle: "Close") { navigator.dismissCover() }
                    .frame(maxHeight: .infinity)
            }
        }
    }

    private func session(_ task: Block, work: PhoneWork) -> some View {
        let list = env.store.list(id: task.listID)
        let paused = work.state == .paused
        let fraction = work.workedFraction(now: now)
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(work.state == .working ? OL.success : OL.lineStrong).frame(width: 8, height: 8)
                Text(work.state == .working ? "Working" : paused ? "Paused" : "Up now")
            }
            .font(OLFont.eyebrow)
            .foregroundStyle(OL.accentText)
            .accessibilityElement(children: .combine)
            OLTitle(task.displayTitle, size: 28, lineHeight: 32, style: .title)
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
            // The minutes worked are what a glance comes for, so they lead
            // at the ring's centre, and the ring fills toward the estimate;
            // paused, the arc greys and holds still. At the accessibility
            // text sizes the figure outgrows any ring that fits, so it
            // stands over a bar instead.
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 14) {
                        figure(work)
                        OLProgressBar(value: fraction, tint: paused ? OL.lineStrong : OL.accentRing, height: 8,
                                      turnsGreenWhenFull: false)
                            .frame(maxWidth: 260)
                    }
                    .padding(.top, 32)
                } else {
                    OLProgressRing(value: fraction, tint: paused ? OL.lineStrong : nil, lineWidth: isShort ? 10 : 14) {
                        figure(work)
                    }
                    .frame(width: ringSize, height: ringSize)
                    .padding(.top, isShort ? 20 : 32)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(work))
            .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
            Text(sentence(work))
                .font(OLFont.meta.monospacedDigit())
                .foregroundStyle(OL.muted)
                .multilineTextAlignment(.center)
                .padding(.top, 14)
            HStack(alignment: .top, spacing: 32) {
                // Before it starts there's nothing to stop: ✕ closes, as the
                // top bar's does. Once under way it's Stop's square, so ✕
                // means closing wherever it's seen.
                control(work.state == .planned ? "Close" : "Stop") {
                    OLIconButton(work.state == .planned ? "xmark" : "stop.fill", label: work.state == .planned ? "Close" : "Stop",
                                 size: .large) {
                        if work.state == .planned { env.navigator.dismissCover() } else { stop(task) }
                    }
                    .accessibilityIdentifier("working.stop")
                }
                control(work.state == .planned ? "Start" : paused ? "Resume" : "Pause") {
                    OLIconButton(work.state == .working ? "pause.fill" : "play.fill",
                                 label: work.state == .planned ? "Start working" : paused ? "Resume" : "Pause", kind: .accent,
                                 size: .extraLarge) { togglePause(task, work: work) }
                        .accessibilityIdentifier("working.pause")
                }
                control("Done") {
                    OLIconButton("checkmark", label: "Mark done", kind: .success, size: .large) { finish(task) }
                        .accessibilityIdentifier("working.done")
                }
            }
            .padding(.top, isShort ? 24 : 32)
            .olFeedback(.impact, trigger: paused)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 24)
        .animation(style.animation(.snappy(duration: 0.25)), value: paused)
    }

    /// A control's disc with its name under it, both centred on the 72 pt
    /// middle disc's line. The name is the disc's label, so VoiceOver
    /// hears it once, from the button.
    private func control(_ name: String, @ViewBuilder disc: () -> some View) -> some View {
        VStack(spacing: 8) {
            disc()
                .frame(height: OLIconButton.Size.extraLarge.rawValue)
            Text(name)
                .font(OLFont.meta.weight(.medium))
                .foregroundStyle(OL.muted)
                .accessibilityHidden(true)
        }
    }

    /// The minutes worked, large, over their unit: "40 min worked", or
    /// "1:05 worked" past the hour. A slot not yet started leads with the
    /// minutes left in it.
    private func figure(_ work: PhoneWork) -> some View {
        let planned = work.state == .planned
        let minutes = planned ? work.minutesLeft : work.minutesWorked
        let text = minutes < 60 ? "\(minutes)" : "\(minutes / 60):\(String(format: "%02d", minutes % 60))"
        let unit = planned ? "min left" : minutes < 60 ? "min worked" : "worked"
        return VStack(spacing: 2) {
            Text(text)
                .font(OLFont.timer(size: min(timerSize, 92)))
                .tracking(OLFont.timerTracking)
                .foregroundStyle(OL.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText(value: Double(minutes)))
            Text(unit)
                .font(OLFont.unit)
                .foregroundStyle(OL.muted)
        }
        .animation(style.animation(.snappy(duration: 0.35)), value: minutes)
    }

    /// The figure and ring for VoiceOver: "Worked 40 minutes, 50 left".
    private func spoken(_ work: PhoneWork) -> String {
        guard work.state != .planned else { return work.leftText }
        return "Worked \(OLEstimateSlider.spoken(max(1, work.minutesWorked))), \(work.leftText)"
    }

    /// What the figure doesn't say, in a line: the minutes left and the
    /// block's times, "50 min left · 10:00–11:30". At the accessibility
    /// sizes each has a line of its own, so the times never break at their dash.
    private func sentence(_ work: PhoneWork) -> String {
        let block = work.start.flatMap { start in work.end.map { OLFormat.range(start, $0, calendar: env.settings.calendar) } }
        let left = work.state == .planned ? nil : work.leftText
        return [left, block].compactMap(\.self).joined(separator: dynamicTypeSize.isAccessibilitySize ? "\n" : " · ")
    }

    private func nextLine(_ next: OLTimelineItem) -> some View {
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
