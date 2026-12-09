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
/// in turn with the date sheet). Shown once a day: answering it, or leaving
/// Today, settles it until tomorrow. While it's up, the leftovers wait in it
/// rather than in Today's rows.
struct MorningCard: View {
    let leftovers: [Block]
    let now: Date
    /// Where the titles go when they move into Today (`matchedGeometryEffect`).
    let namespace: Namespace.ID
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
                        .matchedGeometryEffect(id: task.id, in: namespace, properties: .position, anchor: .leading)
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
    /// earlier." (from before yesterday).
    static func greeting(count: Int, leftovers: [Block], now: Date, calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: now)
        let hello = hour < 12 ? "Good morning." : hour < 18 ? "Good afternoon." : "Good evening."
        let yesterday = leftovers.allSatisfy { task in
            task.dueDate.map { TaskWhen.dayOffset(from: now, to: $0, calendar: calendar) == -1 } ?? false
        }
        return "\(hello) \(count) left from \(yesterday ? "yesterday" : "earlier")."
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

/// One by one: each leftover in turn with the date sheet (iPhone milestone
/// 2's date sheet takes this place once it lands), its title in the sheet's
/// title, "1 of 3". Cancelling one leaves it as it was and goes on. A task
/// done or deleted meanwhile is passed over, and a repeating one moved to
/// another day asks how first (`PhoneRepeatMove`): the walk waits for the
/// answer before the next.
struct MorningWalk: ViewModifier {
    @Binding var queue: [UUID]
    @Binding var total: Int
    @Environment(PhoneEnvironment.self) private var env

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

    func body(content: Content) -> some View {
        let actions = env.actions
        let paused = actions.asksRepeatMove || actions.pendingRepeatMove != nil
        content.sheet(item: Binding(get: { paused ? nil : Self.next(in: queue, store: env.store).map(WalkStep.init) },
                                    // The step that went leaves the queue as its sheet does.
                                    set: { _ in })) { step in
            Group {
                if let task = env.store.block(id: step.id) {
                // Those passed over still count toward where the walk is.
                let position = total - queue.count + 1 + (queue.firstIndex(of: step.id) ?? 0)
                DuePickerSheet(title: "\(position) of \(total) · \(task.displayTitle)", date: task.dueDate,
                               includesTime: task.includesTime, now: env.now,
                               onTonight: { env.actions.scheduleTonight([task]) }) { date, timed in
                    env.actions.schedule([task], on: date, includesTime: timed)
                }
                .environment(env)
                }
            }
            // However it went (picked, cancelled, gone while showing, or put
            // away for a repeat's question), and whatever was passed over.
            .onDisappear { queue = Self.after(step.id, in: queue) }
        }
    }

    private struct WalkStep: Identifiable {
        let id: UUID
    }
}
