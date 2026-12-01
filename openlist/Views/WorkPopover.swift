import SwiftUI

/// The Work panel the notch, the Work menu and notifications open: the task in
/// hand or up next, and what the plan did around it, drawn like the rest of Next.
struct WorkPopover: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @State private var choosingTask = false
    @State private var movingBlock: PlannedBlock?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(choosingTask ? "Choose a task" : movingBlock != nil ? "Move planned work" : "Work")
                    .font(.system(size: NXType.body, weight: .semibold))
                    .foregroundStyle(NX.ink)
                Spacer(minLength: 8)
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: NXType.caption, weight: .semibold)).frame(width: 14, height: 14)
                }
                .buttonStyle(NXHoverButtonStyle(radius: 6, padding: EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4),
                                                foreground: NX.ink(0.45), hoverForeground: NX.ink))
                // While a move is picked, Esc is its Cancel, back to the work.
                .keyboardShortcut(movingBlock == nil ? .cancelAction : nil)
                .help(movingBlock == nil ? "Close (Esc)" : "Close")
                .accessibilityLabel("Close work details")
            }
            if let notice = env.calendar.notice {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "info.circle").font(.system(size: NXType.callout)).foregroundStyle(NX.ink(0.45))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(notice)
                            .font(.system(size: NXType.callout))
                            .foregroundStyle(NX.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        NXWorkLink("Dismiss notice") { env.calendar.notice = nil }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(NX.ink(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityElement(children: .contain)
            }
            if choosingTask {
                WorkTaskChooser { reference in
                    env.calendar.selectWork(reference)
                    choosingTask = false
                }
            } else if let movingBlock {
                // In the panel, as Choose a task is, rather than a sheet over it,
                // which a click in the window would take away with it.
                WorkMovePicker(block: movingBlock, showsTitle: false) { self.movingBlock = nil }
            } else if let summary = env.calendar.workCompletion {
                WorkCompletionView(summary: summary, chooseNext: chooseTask)
            } else if let task = env.calendar.selectedWorkTask {
                WorkSessionCard(task: task, chooseTask: chooseTask, move: { movingBlock = $0 })
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Image(systemName: "timer")
                        .font(.system(size: NXType.title, weight: .medium))
                        .foregroundStyle(NX.ink(0.55))
                        .frame(width: 36, height: 36)
                        .background(NX.ink(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("Nothing on now")
                        .font(.system(size: NXType.headline, weight: .semibold))
                        .foregroundStyle(NX.ink)
                        .padding(.top, 12)
                    Text("Choose a task, and its time is recorded here.")
                        .font(.system(size: NXType.body))
                        .foregroundStyle(NX.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                    HStack(spacing: 8) {
                        Button("Choose a task", action: chooseTask)
                            .buttonStyle(NXPanelButtonStyle(kind: .primary))
                            .fixedSize()
                        Button("Open calendar", action: openCalendar)
                            .buttonStyle(NXPanelButtonStyle())
                            .fixedSize()
                    }
                    .padding(.top, 14)
                }
            }

            if let summary = env.calendar.rescheduleSummary {
                NXHairline(NX.ink(0.08))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "calendar.badge.clock").font(.system(size: NXType.callout)).foregroundStyle(NX.ink(0.45))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(summary.message).font(.system(size: NXType.callout, weight: .medium)).foregroundStyle(NX.textSecondary)
                        if let reason = summary.reason {
                            Text(reason).font(.system(size: NXType.callout)).foregroundStyle(NX.textTertiary)
                        }
                        HStack(spacing: 14) {
                            NXWorkLink("Review plan", action: openCalendar)
                            NXWorkLink("Dismiss update") { env.calendar.dismissRescheduleSummary() }
                        }
                        .padding(.top, 2)
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
        .presentationBackground(NX.card)
        .tint(style.controlTint)
        .onChange(of: env.calendar.workSelection) { _, _ in movingBlock = nil }
    }

    private func close() { env.calendar.isWorkPanelPresented = false }
    private func chooseTask() { env.calendar.dismissWorkCompletion(); choosingTask = true }
    /// Open calendar and Review plan: today's range, where the moves the
    /// panel reports and the work in hand are, whichever range was left.
    private func openCalendar() { close(); env.workbench.showOnCalendar() }
}

/// A quiet text action in the accent's words, for the Work panel's secondary
/// choices: the panels' link button, its text lined up with the copy above.
struct NXWorkLink: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(title, action: action)
            .buttonStyle(NXPanelButtonStyle(kind: .link))
            // The hover fill reaches past the text.
            .padding(.horizontal, -5)
            .fixedSize()
    }
}
