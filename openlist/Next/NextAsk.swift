//
//  NextAsk.swift
//  openlist
//
//  Ask Openlist, in ⌘K: where Apple Intelligence is here, ⌘K offers "Ask Openlist" for what's
//  typed (first when it reads as a question, otherwise last), and shows the
//  answer in its panel. Nothing leaves the device and nothing is changed.
//

import SwiftUI

/// A question asked of Openlist in ⌘K, and its answer: asked of the
/// on-device model (`AskOpenlist`) once chosen, cancelled when the person
/// types on, asks another, presses Esc or closes the panel.
@Observable @MainActor
final class NXAsk {
    struct Asked: Equatable {
        let question: String
        var answer: String?
        var failed = false
    }

    private(set) var asked: Asked?
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// How a question is answered: the on-device model, or a stand-in in the checks.
    @ObservationIgnored var answerer: @MainActor (String, [AskableTask]) async -> String? = { question, tasks in
        await AskOpenlist().answer(question, tasks: tasks)
    }

    var isShown: Bool { asked != nil }

    /// Whether ⌘K offers to ask `text`, and where: first for a question,
    /// last for anything else typed; nil with nothing typed or no Apple
    /// Intelligence to answer.
    static func offer(_ text: String, available: Bool) -> Offer? {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard available, !typed.isEmpty else { return nil }
        return AskOpenlist.isQuestion(typed) ? .first : .last
    }

    enum Offer: Equatable { case first, last }

    func ask(_ question: String, tasks: [AskableTask]) {
        asking?.cancel()
        asked = Asked(question: question)
        let answerer = answerer
        asking = Task { @MainActor [weak self] in
            let answer = await answerer(question, tasks)
            guard let self, !Task.isCancelled, self.asked?.question == question else { return }
            self.asked?.answer = answer ?? "Openlist couldn’t answer that just now. Try asking another way."
            self.asked?.failed = answer == nil
            self.asking = nil
        }
    }

    /// Puts the answer away, and stops the model if it's still thinking.
    func dismiss() {
        asking?.cancel()
        asking = nil
        asked = nil
    }

    /// The tasks the model may read: every open one, and those done in the
    /// last four weeks, with their lists, days, deadlines and flags.
    static func askable(_ library: NextLibrary, now: Date = .now, slots: [PlannedBlock] = []) -> [AskableTask] {
        let cutoff = now.addingTimeInterval(-28 * 86_400)
        let scheduled = slots.scheduledOccurrenceIDs
        return library.tasks.filter { !$0.isCompleted || ($0.completedAt ?? .distantPast) > cutoff }.map { task in
            AskableTask(title: task.displayTitle, list: library.list(task.listID)?.displayTitle ?? "Inbox",
                        when: task.dueDate, includesTime: task.includesTime, deadline: task.deadline,
                        isEvening: task.isEvening, inSomeday: task.belongsInSomeday(hasSlot: scheduled.contains(task.occurrenceID)),
                        isFlagged: task.isFlagged,
                        completedAt: task.isCompleted ? task.completedAt : nil, note: task.note)
        }
    }
}

/// The answer, under ⌘K's field: ✦ Openlist, the answer (a quiet wait
/// until it comes, then cross-faded in), "Add as task instead", and esc to
/// put it away. Everything stays on this Mac.
struct NXAnswerCard: View {
    let asked: NXAsk.Asked
    let addInstead: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkle").font(.system(size: NXGlyph.chip, weight: .semibold))
                Text("Openlist").font(.system(size: NXType.callout, weight: .semibold))
                Spacer(minLength: 8)
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: NXGlyph.chip, weight: .semibold))
                }
                .buttonStyle(NXIconButtonStyle(size: 26, radius: 8))
                .help("Put the answer away (esc)")
                .accessibilityLabel("Close")
            }
            .foregroundStyle(NX.textSecondary)
            ZStack(alignment: .topLeading) {
                if let answer = asked.answer {
                    Text(answer)
                        .font(.system(size: NXType.row))
                        .foregroundStyle(asked.failed ? NX.textSecondary : NX.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Looking through your tasks on this Mac…")
                            .font(.system(size: NXType.row))
                            .foregroundStyle(NX.textSecondary)
                    }
                    .transition(.opacity)
                }
            }
            .animation(NXMotion.fade, value: asked.answer)
            HStack {
                Button("Add as task instead", action: addInstead)
                    .font(.system(size: NXType.body, weight: .medium))
                    .buttonStyle(NXHoverButtonStyle(hover: NX.hoverWell, rest: NX.well, radius: 8,
                                                    padding: EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10),
                                                    foreground: NX.ink, hoverForeground: NX.ink))
                Spacer()
                Text("esc").font(.system(size: NXType.caption)).foregroundStyle(NX.textTertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Openlist's answer to \(asked.question)")
    }
}
