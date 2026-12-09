//
//  NextAsk.swift
//  openlist
//
//  "New task, or ask Openlist…": when what's typed into a composer is a
//  question (`AskOpenlist.isQuestion`) and Apple Intelligence is here,
//  Return asks instead of adding. The answer, from the on-device model
//  reading a copy of the library, shows in a quiet card above the
//  composer with "Add as task instead"; esc dismisses it. Nothing leaves
//  the device and nothing is changed.
//

import SwiftUI

/// One question and its answer, as a composer asks it.
@Observable @MainActor
final class NXAsker {
    enum Phase: Equatable {
        case thinking
        case answered(String)
        /// No answer: the model gave none, or took too long.
        case unanswered
    }

    private(set) var question: String?
    private(set) var phase: Phase?
    /// Where the question was asked, so only that composer shows the card.
    private(set) var place: String?
    @ObservationIgnored private var work: Task<Void, Never>?

    var isShowing: Bool { phase != nil }

    /// Whether Return on `text` asks rather than adds.
    static func asks(_ text: String) -> Bool {
        AskOpenlist.isQuestion(text) && AskOpenlist.isAvailable()
    }

    /// Asks `question` about the library's open tasks and the last four
    /// weeks' done ones, from the composer at `place`.
    func ask(_ question: String, library: NextLibrary, place: String, now: Date = .now) {
        work?.cancel()
        self.question = question
        self.place = place
        phase = .thinking
        let tasks = Self.askable(library, now: now)
        work = Task { [weak self] in
            let answer = await AskOpenlist().answer(question, tasks: tasks, now: now)
            guard !Task.isCancelled, let self, self.question == question else { return }
            self.phase = answer.map { .answered($0) } ?? .unanswered
        }
    }

    func dismiss() {
        work?.cancel()
        work = nil
        question = nil
        phase = nil
        place = nil
    }

    /// The tasks the model may read: every open one, and those done in the
    /// last four weeks.
    static func askable(_ library: NextLibrary, now: Date) -> [AskableTask] {
        let since = Calendar.current.date(byAdding: .day, value: -28, to: now) ?? now
        return library.tasks.compactMap { task in
            if task.isCompleted, (task.completedAt ?? .distantPast) < since { return nil }
            return AskableTask(title: task.displayTitle, list: library.list(task.listID)?.displayTitle ?? "",
                               when: task.dueDate, includesTime: task.includesTime, deadline: task.deadline,
                               isEvening: task.isEvening, isSomeday: task.isSomeday, isFlagged: task.isFlagged,
                               completedAt: task.isCompleted ? task.completedAt : nil,
                               note: String(NoteMarkdown.plainText(task.note).prefix(200)))
        }
    }
}

/// The quiet card above a composer: ✦ "Openlist", the answer (or a soft
/// progress while it thinks), and "Add as task instead". It cross-fades in
/// and out; esc dismisses it.
struct NXAskCard: View {
    @Environment(\.nextStyle) private var style
    let asker: NXAsker
    let addAsTask: (String) -> Void

    var body: some View {
        if let phase = asker.phase, let question = asker.question {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkle")
                        .font(.system(size: NXGlyph.sparkle, weight: .semibold))
                        .symbolEffect(.pulse, options: .repeating, isActive: phase == .thinking && style.slides)
                    Text("Openlist").font(.system(size: NXType.callout, weight: .semibold))
                    Spacer(minLength: 8)
                    Button { asker.dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: NXType.caption, weight: .semibold))
                    }
                    .buttonStyle(NXIconButtonStyle(size: 24, radius: 12, foreground: NX.textSecondary))
                    .help("Dismiss  esc")
                    .accessibilityLabel("Dismiss")
                }
                .foregroundStyle(NX.textSecondary)
                Group {
                    switch phase {
                    case .thinking:
                        NXThinking()
                            .accessibilityLabel("Thinking")
                    case let .answered(answer):
                        Text(answer)
                            .font(.system(size: NXType.row))
                            .foregroundStyle(NX.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    case .unanswered:
                        Text("No answer this time. Try asking another way.")
                            .font(.system(size: NXType.row))
                            .foregroundStyle(NX.textSecondary)
                    }
                }
                .transition(.opacity)
                Button { addAsTask(question); asker.dismiss() } label: {
                    Text("Add as task instead").font(.system(size: NXType.body, weight: .medium))
                        .foregroundStyle(NX.ink)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(NX.well, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(NXPressable(.dim))
                .help("Add “\(question)” as a task")
            }
            .animation(NXMotion.state(style), value: phase)
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NX.rowRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: NX.edgeShadow, radius: 1, y: 1)
            .shadow(color: NX.cardShadow, radius: 15, y: 10)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Openlist’s answer to “\(question)”")
            .onAppear { AccessibilityNotification.Announcement("Asking Openlist").post() }
            .onChange(of: phase) { _, phase in
                if case let .answered(answer) = phase { AccessibilityNotification.Announcement(answer).post() }
            }
        }
    }
}

/// Three soft dots that breathe in turn while the model thinks; still with
/// Reduce Motion.
private struct NXThinking: View {
    @Environment(\.nextStyle) private var style

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !style.slides)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(NX.textTertiary)
                        .frame(width: 6, height: 6)
                        .opacity(style.slides ? 0.35 + 0.65 * max(0, sin((t * 4) - Double(index) * 0.7)) : 0.6)
                }
            }
            .frame(height: 22)
        }
    }
}
