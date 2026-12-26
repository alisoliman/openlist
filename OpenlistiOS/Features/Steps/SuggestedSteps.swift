//
//  SuggestedSteps.swift
//  OpenlistiOS
//

import SwiftUI

/// Steps suggested on this iPhone for a new list, or a new task whose title
/// reads like a small project (`PhoneDraft`): "✦ Suggested from the title ·
/// on this iPhone", each step on a dashed ring with × and ✓, then Keep all
/// and Dismiss. Made by Apple Intelligence on device (`StepSuggester`);
/// without it nothing is offered, and nothing ever leaves the iPhone. The
/// request is cancelled when the title changes or the offer goes, which
/// stops the model (`OnDeviceModel`).
@MainActor
enum StepSuggestions {
    /// How long after it's made a list or task still gets the offer.
    static let freshFor: TimeInterval = 10 * 60

    /// Whether steps can be suggested here: Apple Intelligence on this
    /// device, or a review session's canned steps.
    static var isAvailable: Bool {
        // A review session offers only canned steps, so tests and recordings
        // don't hang on whether this Mac's simulator has a model to ask.
        if canned != nil { return true }
        if ReviewSession.identifier != nil { return false }
        return StepSuggester.isAvailable()
    }

    /// Up to six steps for `title`, or none.
    static func suggest(title: String, note: String = "", existing: [String] = []) async -> [String] {
        if let canned {
            // As long as the model might take, so the offer's arrival shows.
            try? await Task.sleep(for: .milliseconds(700))
            return Task.isCancelled ? [] : StepSuggester.cleaned(canned, title: title, existing: existing)
        }
        return await StepSuggester().suggest(for: title, note: note, existing: existing)
    }

    /// A review session's steps (`OpenlistStepSuggestions`, `|`-separated),
    /// for the simulator, which has no Apple Intelligence. Debug only.
    private static var canned: [String]? {
        #if DEBUG
        // The launch environment, or a launch argument (`-OpenlistStepSuggestions …`).
        guard ReviewSession.identifier != nil,
              let value = ProcessInfo.processInfo.environment["OpenlistStepSuggestions"]
                ?? UserDefaults.standard.string(forKey: "OpenlistStepSuggestions"), !value.isEmpty else { return nil }
        // "_" stands for a space, for launchers that split arguments at spaces.
        return value.replacingOccurrences(of: "_", with: " ").split(separator: "|").map(String.init)
        #else
        return nil
        #endif
    }
}

/// The offers settled this run (kept or dismissed), so a page opened again
/// doesn't offer the same steps twice.
@MainActor
@Observable
final class StepOffers {
    static let shared = StepOffers()
    private(set) var settled: Set<UUID> = []

    func settle(_ id: UUID) { settled.insert(id) }
    func isSettled(_ id: UUID) -> Bool { settled.contains(id) }
}

/// The offer on a task's page: a task made in the last few minutes with no
/// steps yet, whose title reads like a small project.
struct TaskSuggestedSteps: View {
    let task: Block
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        let fresh = env.now.timeIntervalSince(env.appDate(task.createdAt)) < StepSuggestions.freshFor
        if fresh, !task.isCompleted, library.subtasks(of: task).isEmpty, !StepOffers.shared.isSettled(task.id),
           StepSuggester.suggestsSteps(forTask: task.displayTitle), StepSuggestions.isAvailable {
            SuggestedStepsOffer(id: task.id, title: task.displayTitle, note: task.note) { steps in
                let store = env.store
                env.actions.perform(steps.count == 1 ? "Added 1 step" : "Added \(steps.count) steps",
                                    icon: "text.badge.plus", tone: .accent) { changes in
                    guard let listID = task.listID else { return false }
                    store.undoableEditorEdit(in: listID, name: "Add Steps", undoManager: changes) {
                        for step in steps {
                            let child = store.insertChild(kind: .task, text: "", of: task, at: .last)
                            store.setPlainText(child, step)
                        }
                    }
                    return true
                }
            }
            .padding(.top, 16)
            .padding(.horizontal, 4)
        }
    }
}

/// The offer on a list's page: a list made in the last few minutes with no
/// tasks yet.
struct ListSuggestedSteps: View {
    let list: TaskList
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library

    /// Whether `list` is offered steps: made in the last few minutes, with
    /// nothing in it yet, and not offered already.
    static func offers(_ list: TaskList, env: PhoneEnvironment, library: NextLibrary) -> Bool {
        let fresh = env.now.timeIntervalSince(env.appDate(list.createdAt)) < StepSuggestions.freshFor
        return fresh && !list.isSystemInbox && !list.isEffectivelyArchived
            && library.tasks(in: list.id).isEmpty && !StepOffers.shared.isSettled(list.id)
            && StepSuggestions.isAvailable
    }

    var body: some View {
        if Self.offers(list, env: env, library: library) {
            SuggestedStepsOffer(id: list.id, title: list.displayTitle, note: "") { steps in
                let store = env.store
                let listID = list.id
                env.actions.perform(steps.count == 1 ? "Added 1 task" : "Added \(steps.count) tasks",
                                    icon: "text.badge.plus", tone: .accent) { changes in
                    store.undoableEditorEdit(in: listID, name: "Add Tasks", undoManager: changes) {
                        for step in steps {
                            let block = store.appendBlock(kind: .task, text: "", to: DocumentContext(listID: listID))
                            store.setPlainText(block, step)
                        }
                    }
                    return true
                }
            }
            .padding(.horizontal, OLMetrics.contentInset)
            .padding(.top, 16)
        }
    }
}

/// Asks for the steps while it's on show (the request goes with it, or with
/// a new title) and offers them as they come.
struct SuggestedStepsOffer: View {
    let id: UUID
    let title: String
    let note: String
    let keep: ([String]) -> Void
    @Environment(\.olStyle) private var style
    @State private var steps: [String]?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let steps, !steps.isEmpty {
                SuggestedStepsCard(steps: steps, keep: { kept in
                    StepOffers.shared.settle(id)
                    keep(kept)
                }, dismiss: {
                    withAnimation(style.fading(OLStyle.snappy)) { StepOffers.shared.settle(id) }
                })
            } else {
                // While the model thinks: the offer's line, its ✦ pulsing.
                SuggestedStepsHeader(waiting: true)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: title) {
            withAnimation(style.fading(OLStyle.snappy)) { steps = nil }
            let suggested = await StepSuggestions.suggest(title: title, note: note)
            guard !Task.isCancelled else { return }
            // Nothing to offer: the page goes on as if none was asked for.
            if suggested.isEmpty { return StepOffers.shared.settle(id) }
            withAnimation(style.fading(OLStyle.smooth)) { steps = suggested }
        }
    }
}

/// What's picked on a suggested-steps card: the steps kept (✓) and let go
/// (×), and whether the card has settled, which it does once.
struct StepPicks: Equatable {
    let steps: [String]
    private(set) var kept: Set<String> = []
    private(set) var dropped: Set<String> = []
    private(set) var isSettled = false

    /// The steps not let go, in their order.
    var left: [String] { steps.filter { !dropped.contains($0) } }
    /// Every step left is kept, or none is left: the card settles by itself.
    var isDecided: Bool { left.allSatisfy(kept.contains) }

    mutating func toggle(_ step: String) {
        guard !isSettled else { return }
        if kept.contains(step) { kept.remove(step) } else { kept.insert(step) }
    }

    mutating func drop(_ step: String) {
        guard !isSettled else { return }
        dropped.insert(step)
        kept.remove(step)
    }

    /// Settles the card: the steps it keeps (those left, or none for
    /// Dismiss), or nil once it has settled already, so nothing is added twice.
    mutating func settle(keepingLeft: Bool) -> [String]? {
        guard !isSettled else { return nil }
        isSettled = true
        return keepingLeft ? left : []
    }
}

/// `PhoneDraft`'s steps: each arrives in turn (fading and rising), a ✓
/// keeps one (its dashed ring turns solid, and it's added once the rest are
/// settled), × lets one go (its row collapses); Keep all keeps those left.
struct SuggestedStepsCard: View {
    let steps: [String]
    let keep: ([String]) -> Void
    let dismiss: () -> Void
    @Environment(\.olStyle) private var style
    @State private var shown = 0
    @State private var picks: StepPicks
    /// The beat before a card whose every step is picked settles; any other
    /// tap, Keep all, Dismiss or the card going cancels it.
    @State private var settling: Task<Void, Never>?

    init(steps: [String], keep: @escaping ([String]) -> Void, dismiss: @escaping () -> Void) {
        self.steps = steps
        self.keep = keep
        self.dismiss = dismiss
        _picks = State(initialValue: StepPicks(steps: steps))
    }

    var body: some View {
        let left = picks.left
        let kept = picks.kept
        VStack(alignment: .leading, spacing: 0) {
            SuggestedStepsHeader(waiting: false)
            VStack(spacing: 0) {
                ForEach(Array(left.enumerated()), id: \.element) { index, step in
                    if index < shown {
                        row(step)
                            .transition(style.reduceMotion ? .opacity
                                : .asymmetric(insertion: .opacity.combined(with: .offset(y: 8)),
                                              removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))))
                    }
                }
            }
            .padding(.top, 8)
            .clipped()
            HStack(spacing: 8) {
                Button("Keep all") { settle(all: true) }
                    .buttonStyle(.olPill(.ink))
                    .accessibilityIdentifier("draft.keepAll")
                Button("Dismiss") { settle(all: false) }
                    .buttonStyle(.olPill(.well))
                    .accessibilityIdentifier("draft.dismiss")
            }
            .padding(.top, 16)
            .opacity(shown > 0 ? 1 : 0)
        }
        .animation(style.fading(OLStyle.snappy), value: left)
        .animation(style.fading(OLStyle.snappy), value: kept)
        .olHaptic(.selection, trigger: kept)
        .disabled(picks.isSettled)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Suggested steps")
        .accessibilityIdentifier("draft.steps")
        .onDisappear { settling?.cancel() }
        .task {
            // One after another, 70 ms apart; all at once with Reduce Motion.
            for index in steps.indices {
                if !style.reduceMotion, index > 0 { try? await Task.sleep(for: .milliseconds(70)) }
                withAnimation(style.fading(OLStyle.smooth)) { shown = index + 1 }
            }
        }
    }

    private func row(_ step: String) -> some View {
        let isKept = picks.kept.contains(step)
        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .strokeBorder(isKept ? OL.ink : OL.lineStrong,
                                  style: StrokeStyle(lineWidth: 1.5, dash: isKept ? [] : [3, 3]))
                if isKept {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(OL.ink)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)
            Text(step)
                .font(.callout)
                .foregroundStyle(isKept ? OL.ink : OL.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                withAnimation(style.fading(OLStyle.snappy)) { picks.drop(step) }
                settleIfDone()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(OL.muted)
                    .frame(width: 32, height: 32)
                    .contentShape(.hoverEffect, .circle)
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
            .buttonStyle(OLPressStyle())
            .padding(.horizontal, -6)
            .accessibilityLabel("Dismiss \(step)")
            Button {
                withAnimation(style.fading(OLStyle.snappy)) { picks.toggle(step) }
                settleIfDone()
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OL.ink)
                    .frame(width: 32, height: 32)
                    .background(isKept ? OL.Tint.chipStrong.color : OL.Tint.wellSheet.color, in: .circle)
                    .contentShape(.hoverEffect, .circle)
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
            .buttonStyle(OLPressStyle())
            .padding(.trailing, -6)
            .accessibilityLabel(isKept ? "Don’t keep \(step)" : "Keep \(step)")
            .accessibilityAddTraits(isKept ? .isSelected : [])
        }
        .frame(minHeight: 50)
        .overlay(alignment: .top) { Rectangle().fill(OL.rowLine).frame(height: 1) }
        .accessibilityElement(children: .contain)
    }

    /// Every step kept or let go: after a beat, the kept ones are added and
    /// the offer goes. A tap in the beat starts it over.
    private func settleIfDone() {
        settling?.cancel()
        settling = nil
        guard picks.isDecided, !picks.isSettled else { return }
        settling = Task {
            // The ✓'s ring turns solid before the offer goes.
            try? await Task.sleep(for: .milliseconds(style.reduceMotion ? 0 : 250))
            guard !Task.isCancelled else { return }
            settle(all: true)
        }
    }

    /// Keep all (those left), or Dismiss: the card settles, once.
    private func settle(all: Bool) {
        settling?.cancel()
        settling = nil
        guard let kept = picks.settle(keepingLeft: all) else { return }
        if kept.isEmpty { dismiss() } else { keep(kept) }
    }
}

/// The sparkle pulses while the device is suggesting steps.
struct SuggestedStepsHeader: View {
    let waiting: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkle")
                .font(.system(size: 12, weight: .semibold))
                .symbolEffect(.pulse, isActive: waiting)
            Text("Suggested from the title · on this \(SyncConflictLog.currentDevice)")
        }
        .font(OLFont.meta.weight(.semibold))
        .foregroundStyle(OL.muted)
        .frame(minHeight: 20)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(waiting ? "Suggesting steps from the title, on this \(SyncConflictLog.currentDevice)"
                                    : "Suggested from the title, on this \(SyncConflictLog.currentDevice)")
        .accessibilityIdentifier("draft.header")
    }
}
