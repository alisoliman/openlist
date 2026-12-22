import SwiftUI

/// A clear tray is the resting state. Import has a separate progress view.
struct InboxEmptyState: View {
    let capture: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "tray")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(OL.ink)
                .frame(width: 88, height: 88)
                .background(OL.Tint.panel.color, in: .circle)
                .accessibilityHidden(true)
            Text("Inbox is empty")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 20)
            Text("Add a task now. Pick a list or a date later.")
                .font(OLFont.note)
                .foregroundStyle(OL.muted)
                .padding(.top, 6)
                .frame(maxWidth: 280)
            Button("Add a task", systemImage: "plus", action: capture)
                .buttonStyle(.olPill(.ink))
                .accessibilityIdentifier("inbox.capture")
                .padding(.top, 20)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, type.isAccessibilitySize ? OLMetrics.headerGap : 48)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox.empty")
    }
}
