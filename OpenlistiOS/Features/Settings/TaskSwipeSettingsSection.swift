import SwiftUI

/// One menu per direction. The selected actions are the row values.
struct TaskSwipeSettingsSection: View {
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        SettingsCard {
            ForEach(TaskSwipePreferences.Side.allCases, id: \.self) { side in
                row(side)
            }
        }
        .padding(.top, 14)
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
            SettingsMenuLabel(title: side.title, symbol: side == .right ? "arrow.right" : "arrow.left",
                              value: action.title, first: side == .right)
        }
        .buttonStyle(OLRowPressStyle())
        .accessibilityLabel("\(side.title), \(action.title)")
        .accessibilityIdentifier("settings.swipe.\(side.rawValue)")
    }
}
