//
//  NextStepOffer.swift
//  openlist
//
//  Suggested steps on the Mac (PhoneDraft): for a new list, or a task whose
//  title reads like a small project, Apple Intelligence on this Mac offers
//  four to six steps with dashed rings, each kept (✓) or dismissed (×),
//  or all at once.
//

import SwiftUI

/// The steps on offer for one list or task, and the request for them.
/// Typing on in the title asks again; dismissing, or leaving, stops the
/// model (`OnDeviceModel` cancels its work with the waiting task).
@Observable
@MainActor
final class NXStepOffer {
    enum Target: Hashable {
        case list(UUID)
        case task(UUID)
    }

    struct Step: Identifiable, Equatable {
        let id = UUID()
        let text: String
        var kept = false
    }

    private(set) var target: Target?
    private(set) var title = ""
    private(set) var steps: [Step] = []
    private(set) var isThinking = false
    /// Kept steps whose rings are going solid, which the offer waits for.
    private var settling: Set<UUID> = []
    @ObservationIgnored private var request: Task<Void, Never>?
    /// Like the phone, remember settled tasks for this run.
    private var settledTasks: Set<UUID> = []
    /// Titles turned down, so the same offer doesn't come back.
    @ObservationIgnored private var declined: Set<String> = []
    @ObservationIgnored private let suggester = StepSuggester()
    /// What asks the model; a stand-in for checks and review sessions.
    @ObservationIgnored var suggest: ((String, [String]) async -> [String])?
    /// Offers even without Apple Intelligence, for checks and review sessions
    /// whose `suggest` stands in for it.
    @ObservationIgnored var assumesAvailable = false

    var isAvailable: Bool { assumesAvailable || StepSuggester.isAvailable() }

    func offersSteps(for task: Block, now: Date = .now) -> Bool {
        !task.isCompleted && now.timeIntervalSince(task.createdAt) < 10 * 60
            && !settledTasks.contains(task.id) && StepSuggester.suggestsSteps(forTask: task.displayTitle) && isAvailable
    }

    /// The person asked, even if they dismissed the automatic offer before.
    func requestSteps(for task: Block) {
        let target = Target.task(task.id)
        declined.remove(Self.key(target, task.displayTitle))
        ask(target, title: task.displayTitle, after: 0)
    }

    /// Whether the offer is for `target` and has something to show.
    func shows(_ target: Target) -> Bool { self.target == target && (isThinking || !steps.isEmpty) }

    /// Asks for steps for `title` once typing pauses, in place of whatever
    /// was asked before.
    func ask(_ target: Target, title: String, existing: [String] = [], after delay: Double = 0.8) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard self.target != target || self.title != title || (steps.isEmpty && !isThinking) else { return }
        request?.cancel()
        self.target = target
        self.title = title
        steps = []
        settling = []
        isThinking = false
        guard isAvailable, !title.isEmpty, !declined.contains(Self.key(target, title)) else { return }
        if suggest == nil { suggester.prepare() }
        request = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.isThinking = true
            let found = await (self.suggest ?? { [suggester] title, existing in
                await suggester.suggest(for: title, existing: existing)
            })(title, existing)
            guard !Task.isCancelled, self.target == target, self.title == title else { return }
            self.isThinking = false
            self.steps = found.map { Step(text: $0) }
        }
    }

    /// The title went, or the page did: the request stops and the offer goes.
    func cancel(_ target: Target) {
        guard self.target == target else { return }
        request?.cancel()
        request = nil
        self.target = nil
        steps = []
        settling = []
        isThinking = false
    }

    /// ✓: the step is added, its ring goes solid; the offer ends once every
    /// step is kept or gone.
    func keep(_ id: UUID, add: (String) -> Void) {
        guard let index = steps.firstIndex(where: { $0.id == id }), !steps[index].kept else { return }
        add(steps[index].text)
        steps[index].kept = true
        // The offer ends in `settle`, once even the last ring has gone solid.
        settling.insert(id)
    }

    /// A kept step leaves the offer once its ring has gone solid: it's a
    /// task of its own by then.
    func settle(_ id: UUID) {
        guard settling.remove(id) != nil else { return }
        steps.removeAll { $0.id == id }
        finishIfDone()
    }

    /// ×: the step goes; one already kept stays for its beat.
    func dismiss(_ id: UUID) {
        guard !settling.contains(id), steps.first(where: { $0.id == id })?.kept != true else { return }
        steps.removeAll { $0.id == id }
        finishIfDone()
    }

    /// Keep all: every step still on offer is added, in order.
    func keepAll(add: (String) -> Void) {
        for index in steps.indices where !steps[index].kept {
            add(steps[index].text)
            steps[index].kept = true
        }
        finish()
    }

    /// Dismiss: none of them, and not again for this title; kept steps
    /// still going solid stay for their beat.
    func dismissAll() {
        if let target { declined.insert(Self.key(target, title)) }
        steps.removeAll { !$0.kept }
        finishIfDone()
    }

    /// Ends the offer once nothing's left to decide and every kept ring has settled.
    private func finishIfDone() {
        if steps.allSatisfy(\.kept), settling.isEmpty { finish() }
    }

    private func finish() {
        if case let .task(id) = target { settledTasks.insert(id) }
        request?.cancel()
        request = nil
        settling = []
        target = nil
        steps = []
        isThinking = false
    }

    private static func key(_ target: Target, _ title: String) -> String {
        "\(target)|\(title.lowercased())"
    }
}

/// The offer as PhoneDraft draws it, on the Mac: "✦ Suggested from the
/// title · on this Mac", each step with its dashed ring, × and ✓, then
/// Keep all and Dismiss. Steps arrive one after another; ✓ turns the ring
/// solid and × collapses the row.
struct NXStepOfferCard: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let target: NXStepOffer.Target
    let title: String
    var existing: [String] = []
    /// Adds a kept step where it belongs.
    let add: (String) -> Void

    var body: some View {
        let offer = env.workbench.stepOffer
        VStack(alignment: .leading, spacing: 0) {
            if offer.shows(target) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkle").font(.system(size: NXGlyph.chip, weight: .semibold))
                        .symbolEffect(.pulse, isActive: offer.isThinking && style.slides)
                    Text(offer.isThinking ? "Suggesting steps from the title…" : "Suggested from the title · on this Mac")
                        .contentTransition(.opacity)
                }
                .font(.system(size: NXType.body, weight: .semibold))
                .foregroundStyle(NX.textSecondary)
                .padding(.bottom, 8)
                .transition(.opacity)
                VStack(spacing: 0) {
                    ForEach(Array(offer.steps.enumerated()), id: \.element.id) { index, step in
                        NXStepOfferRow(step: step, index: index) {
                            withAnimation(NXMotion.state(style)) { offer.keep(step.id, add: add) }
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(500))
                                withAnimation(NXMotion.state(style)) { offer.settle(step.id) }
                            }
                        } dismiss: {
                            withAnimation(NXMotion.state(style)) { offer.dismiss(step.id) }
                        }
                        .transition(NXMotion.transition(.asymmetric(insertion: .opacity,
                                                                     removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))),
                                                        style))
                    }
                }
                .clipped()
                // Only while something's left to decide, so neither cuts a kept step's beat short.
                if offer.steps.contains(where: { !$0.kept }) {
                    HStack(spacing: 8) {
                        Button {
                            withAnimation(NXMotion.state(style)) { offer.keepAll(add: add) }
                        } label: {
                            Text("Keep all").font(.system(size: NXType.body, weight: .semibold)).foregroundStyle(NX.onPrimary)
                                .frame(height: 34).padding(.horizontal, 16)
                                .background(NX.primaryButton, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(NXPressable(.lift))
                        Button {
                            withAnimation(NXMotion.state(style)) { offer.dismissAll() }
                        } label: {
                            Text("Dismiss").font(.system(size: NXType.body, weight: .semibold)).foregroundStyle(NX.ink)
                                .frame(height: 34).padding(.horizontal, 16)
                                .background(NX.ink(0.06), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(NXPressable(.dim))
                    }
                    .padding(.top, 14)
                    .transition(.opacity)
                }
            }
        }
        .animation(NXMotion.state(style), value: offer.shows(target))
        .animation(NXMotion.state(style), value: offer.steps.map(\.id))
        .onChange(of: title, initial: true) { _, title in offer.ask(target, title: title, existing: existing) }
        // Leaving stops the model's work for it.
        .onDisappear { offer.cancel(target) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Suggested steps")
    }
}

private struct NXStepOfferRow: View {
    @Environment(\.nextStyle) private var style
    let step: NXStepOffer.Step
    let index: Int
    let keep: () -> Void
    let dismiss: () -> Void
    @State private var arrived = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().strokeBorder(NX.textTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [2.6, 2.2]))
                    .opacity(step.kept ? 0 : 1)
                Circle().strokeBorder(NX.ink, lineWidth: 1.5)
                    .opacity(step.kept ? 1 : 0)
                    .scaleEffect(step.kept || !style.slides ? 1 : 0.7)
            }
            .frame(width: 20, height: 20)
            .animation(NXMotion.tick(style), value: step.kept)
            Text(step.text)
                .font(.system(size: NXType.row))
                .foregroundStyle(step.kept ? NX.ink : NX.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !step.kept {
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: NXGlyph.chip, weight: .semibold))
                }
                .buttonStyle(NXIconButtonStyle(size: 30, radius: 15, foreground: NX.textTertiary))
                .help("Dismiss")
                .accessibilityLabel("Dismiss \(step.text)")
                Button(action: keep) {
                    Image(systemName: "checkmark").font(.system(size: NXGlyph.chip, weight: .semibold))
                        .foregroundStyle(NX.ink)
                        .frame(width: 30, height: 30)
                        .background(NX.ink(0.06), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(NXPressable(.dim))
                .help("Keep")
                .accessibilityLabel("Keep \(step.text)")
            }
        }
        .frame(minHeight: 44)
        .overlay(alignment: .top) { NXHairline(NX.ink(0.07)) }
        // One after another as they arrive: a fade and a short rise.
        .opacity(arrived ? 1 : 0)
        .offset(y: arrived || !style.slides ? 0 : 6)
        .onAppear {
            withAnimation((style.slides ? NXMotion.smooth : NXMotion.fade).delay(Double(index) * 0.08)) { arrived = true }
        }
        .accessibilityElement(children: .contain)
    }
}

extension Workbench {
    /// A kept suggestion, added as a task at the end of the list, or as the
    /// task's last step.
    func addSuggestedStep(_ text: String, to target: NXStepOffer.Target) {
        switch target {
        case let .list(id):
            guard store.list(id: id) != nil else { return }
            store.appendBlock(kind: .task, text: text, to: DocumentContext(listID: id))
        case let .task(id):
            guard let task = store.block(id: id), task.isTask else { return }
            _ = store.insertChild(kind: .task, text: text, of: task, at: .last)
        }
        store.save()
    }
}
