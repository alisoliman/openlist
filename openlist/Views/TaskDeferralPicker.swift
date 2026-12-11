import SwiftData
import SwiftUI

/// Moves a task's remaining work to a later day, from the details' Planning menu
/// card, through the workbench: one Undo step, with its tray.
struct TaskDeferralPicker: View {
    let block: Block
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.dismiss) private var dismiss
    @State private var date = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
    var body: some View {
        // SwiftUI may update this child after a saved deletion, before its
        // parent removes it. Never read persisted fields on that old model.
        if block.modelContext != nil, !block.isDeleted { liveContent }
    }

    private var liveContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Defer work")
                    .font(.system(size: NXType.body, weight: .semibold))
                    .foregroundStyle(NX.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(block.displayTitle)
                    .font(.system(size: NXType.caption, weight: .medium))
                    .foregroundStyle(NX.textTertiary)
                    .lineLimit(2)
            }
            VStack(alignment: .leading, spacing: 8) {
                NXCapsTitle(text: "Resume planning on")
                CalendarMonthPicker(selection: date, calendar: env.settings.calendar, earliest: .now) { date = $0 }
            }
            Text("Its slots come off the calendar until then.")
                .font(.system(size: NXType.callout))
                .foregroundStyle(NX.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Cancel") { dismiss() }
                    .buttonStyle(NXPanelButtonStyle(kind: .secondary, size: .small))
                Spacer()
                Button("Defer") { env.workbench.deferWork(block.id, to: date); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(NXPanelButtonStyle(kind: .primary, size: .small))
            }
        }
        .padding(16)
        .frame(width: 320)
        .presentationBackground(NX.card)
        .tint(style.controlTint)
    }
}
