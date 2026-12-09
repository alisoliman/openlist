import SwiftUI

/// What swiping a task each way does: right Date and left Select unless
/// changed ("Date · Select"), either side Done or Trash instead.
struct TaskSwipeSettingsSection: View {
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        OLGroup("Swipe actions") {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 0) {
                    ForEach(TaskSwipePreferences.Side.allCases, id: \.self) { side in
                        row(side)
                    }
                }
                .olCard()
                Text("Swipe right on a task to change its date. Swipe left to select it, then tap others or drag down the right edge.")
                    .font(OLFont.meta)
                    .foregroundStyle(OL.muted)
                    .padding(.horizontal, 4)
            }
        }
        .accessibilityIdentifier("settings.swipe")
    }

    private func row(_ side: TaskSwipePreferences.Side) -> some View {
        let action = env.taskSwipes.action(for: side)
        return Menu {
            Picker(side.title, selection: Binding(get: { env.taskSwipes.action(for: side) },
                                                  set: { env.taskSwipes.set($0, for: side) })) {
                ForEach(TaskSwipeAction.allCases) { choice in
                    Label(choice.title, systemImage: choice.symbol).tag(choice)
                }
            }
        } label: {
            SettingsRow(side.title, tile: .symbol(side == .right ? "arrow.right" : "arrow.left"),
                        separator: side == .right ? .none : .settings) {
                OLRowValue(action.title)
            }
            .contentShape(.rect)
        }
        .buttonStyle(OLRowPressStyle())
        .accessibilityIdentifier("settings.swipe.\(side.rawValue)")
    }
}
