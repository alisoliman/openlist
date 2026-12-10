//
//  MorningCard.swift
//  OpenlistiOS
//

import SwiftUI

/// The morning prompt (`PhoneMorning`): the first time Today opens on a new
/// day with open tasks planned for earlier days (`TodayTasks.leftovers`), a
/// white card drops in under the day's events, "Good morning. 3 left from
/// yesterday.", their titles, and two answers: Move all to today (one step,
/// Undo in the tray; the titles move into Today's rows) or One by one (each
/// in turn in the date sheet). Shown once a day: answering it, or leaving
/// Today, settles it until tomorrow. While it's up, the leftovers wait in it
/// rather than in Today's rows.
struct MorningCard: View {
    let leftovers: [Block]
    let now: Date
    /// Move all's beat: the titles hand over to their rows, which come in
    /// where they are.
    var handsOver = false
    /// Each title's middle in the window as it's laid out, for its row to
    /// come from on Move all.
    var titleMoved: (UUID, CGFloat) -> Void = { _, _ in }
    let moveAll: () -> Void
    let oneByOne: () -> Void
    @Environment(\.olStyle) private var style
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Self.greeting(count: leftovers.count, leftovers: leftovers, now: now, calendar: calendar))
                .font(.headline.weight(.semibold))
                .foregroundStyle(OL.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("morning.title")
            VStack(alignment: .leading, spacing: 6) {
                ForEach(leftovers.prefix(5)) { task in
                    Text(task.displayTitle)
                        .font(.subheadline)
                        .foregroundStyle(OL.mutedStrong)
                        .lineLimit(2)
                        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).midY }) { titleMoved(task.id, $0) }
                        .opacity(handsOver ? 0 : 1)
                }
                if leftovers.count > 5 {
                    Text("and \(leftovers.count - 5) more")
                        .font(.subheadline)
                        .foregroundStyle(OL.muted)
                }
            }
            .padding(.top, 10)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(spacing: 8) { buttons }
            }
            .padding(.top, 16)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(OL.card)
                .shadow(color: OL.Pair.warmShadow.color.opacity(0.08), radius: 17, y: 14)
        }
        .padding(.horizontal, OLMetrics.contentInset - 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.morning")
    }

    @ViewBuilder private var buttons: some View {
        Button("Move all to today", action: moveAll)
            .buttonStyle(.olPill(.ink, block: true, font: .subheadline.weight(.semibold)))
            .accessibilityIdentifier("morning.moveAll")
        Button("One by one", action: oneByOne)
            .buttonStyle(.olPill(.well, block: true, font: .subheadline.weight(.semibold)))
            .accessibilityIdentifier("morning.oneByOne")
    }

    /// "Good morning. 3 left from yesterday.", "Good afternoon. 1 left from
    /// earlier." (from before yesterday). Good morning from 5 until noon,
    /// afternoon until 18:00, evening until midnight; in the small hours,
    /// no greeting, just what's left.
    static func greeting(count: Int, leftovers: [Block], now: Date, calendar: Calendar) -> String {
        let yesterday = leftovers.allSatisfy { task in
            task.dueDate.map { TaskWhen.dayOffset(from: now, to: $0, calendar: calendar) == -1 } ?? false
        }
        let left = "\(count) left from \(yesterday ? "yesterday" : "earlier")."
        guard let hello = hello(at: now, calendar: calendar) else { return left }
        return "\(hello) \(left)"
    }

    /// The greeting for `now`'s hour, or nil in the small hours.
    static func hello(at now: Date, calendar: Calendar) -> String? {
        switch calendar.component(.hour, from: now) {
        case 5..<12: "Good morning."
        case 12..<18: "Good afternoon."
        case 18..<24: "Good evening."
        default: nil
        }
    }

    /// The day the prompt was last settled on, kept per device.
    static let settledKey = "today.morningSettled"

    /// "2026-12-09": the day a settled prompt is for.
    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Whether the prompt may show here. A review session's fixture has
    /// leftovers on every launch, which would greet every test: it shows
    /// there only when asked for (`OpenlistMorning=1`).
    static var isOffered: Bool {
        #if DEBUG
        if ReviewSession.identifier != nil {
            // The launch environment, or a launch argument (`-OpenlistMorning 1`).
            return (ProcessInfo.processInfo.environment["OpenlistMorning"]
                ?? UserDefaults.standard.string(forKey: "OpenlistMorning")) == "1"
        }
        #endif
        return true
    }
}

/// One by one: each leftover in turn in the date sheet (`PhoneSwipeDate`),
/// "2 of 3" over its title. A tap sets the day and closes, and the row
/// moves or its label rolls on Today before the next comes up. Swiped
/// away, the sheet leaves it as it was and goes on. However a step closes,
/// the walk goes on from it once. A task done or deleted meanwhile is
/// passed over, and a repeating one moved to another day asks how first
/// (`PhoneRepeatMove`): the walk waits for the answer before the next.
struct MorningWalk: ViewModifier {
    @Binding var queue: [UUID]
    @Binding var total: Int
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    /// A day picked, until it's made on Today once the sheet has gone: the
    /// next step waits for it, and so for a repeat's question.
    @State private var settling = false
    /// The step whose sheet is up, until it closes.
    @State private var onShow: UUID?
    /// The step whose sheet is going, until it has: no next step comes up
    /// in between.
    @State private var closing: UUID?
    /// The step's pick, made once its sheet has gone (`onDismiss`), after
    /// the walk has gone on from it: each step has its own.
    @State private var followUp = DateSheetFollowUp()

    /// The next of `queue` still to walk: an open task, not done or deleted.
    static func next(in queue: [UUID], store: Store) -> UUID? {
        queue.first { id in store.block(id: id).map { $0.isTask && !$0.isCompleted && $0.trashID == nil } ?? false }
    }

    /// `queue` once the step `shown` has gone: it, and any passed over
    /// before it. Read from the step that was on show, not worked out again,
    /// so a step that went while showing doesn't take the next one with it.
    static func after(_ shown: UUID, in queue: [UUID]) -> [UUID] {
        guard let index = queue.firstIndex(of: shown) else { return queue }
        return Array(queue.dropFirst(index + 1))
    }

    /// Where `shown` is in the walk, counting those passed over: "2 of 3".
    static func position(of shown: UUID, in queue: [UUID], total: Int) -> String {
        "\(total - queue.count + 1 + (queue.firstIndex(of: shown) ?? 0)) of \(total)"
    }

    /// Whether the next step must wait: a day picked and not yet made, or a
    /// repeat's question on its way or up.
    static func isPaused(settling: Bool, asksRepeatMove: Bool, repeatMoveIsUp: Bool) -> Bool {
        settling || asksRepeatMove || repeatMoveIsUp
    }

    func body(content: Content) -> some View {
        let actions = env.actions
        let paused = Self.isPaused(settling: settling, asksRepeatMove: actions.asksRepeatMove,
                                   repeatMoveIsUp: actions.pendingRepeatMove != nil)
        content.sheet(item: Binding(get: { paused || closing != nil ? nil : step() },
                                    // Closed from within (a pick, Cancel, its
                                    // tasks gone) or swiped away.
                                    set: { if $0 == nil, closing == nil { closing = onShow } }),
                      onDismiss: dismissed) { step in
            PhoneDateSheet(request: DateSheetRequest(ids: [step.id]), eyebrow: step.position, settling: $settling,
                           followUp: followUp)
                .environment(env)
                .environment(\.phoneLibrary, library)
                .environment(\.olStyle, style)
                .environment(\.appClock, env.clock)
                .symbolEffectsRemoved(style.reduceMotion)
                .onAppear { onShow = step.id }
        }
    }

    /// A step's sheet has gone, however it went (picked, swiped away, passed
    /// over while showing, put away for somewhere else): the walk goes on
    /// from it, then its pick is made, which lets the next step come.
    private func dismissed() {
        if let shown = closing ?? onShow { walkOn(from: shown) }
        closing = nil
        let done = followUp
        followUp = DateSheetFollowUp()
        done.run()
    }

    private func step() -> WalkStep? {
        Self.next(in: queue, store: env.store).map { id in
            WalkStep(id: id, position: Self.position(of: id, in: queue, total: total))
        }
    }

    /// Goes on from `id` once, whichever way its sheet closed first.
    private func walkOn(from id: UUID) {
        guard onShow == id else { return }
        onShow = nil
        queue = Self.after(id, in: queue)
    }

    private struct WalkStep: Identifiable {
        let id: UUID
        /// "2 of 3", fixed as the step comes up.
        let position: String
    }
}
