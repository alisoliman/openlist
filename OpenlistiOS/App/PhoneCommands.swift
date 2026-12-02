//
//  PhoneCommands.swift
//  OpenlistiOS
//

import SwiftUI

/// The iPad's menu bar: the keys the app answers, where people look for them
/// and see their shortcuts (The menu bar › Tablet (iPadOS)). New Task and
/// Find in File and Edit, as the Mac has them; the four tabs in View, ⌘1–⌘4;
/// and the app's own settings as In-App Settings…, beneath the system's
/// Openlist Settings…, which keeps ⌘, and opens the app's page in iPadOS
/// Settings ("Reserve the YourAppName > Settings menu item for opening your
/// app's page in iPadOS Settings"). Each runs what the scene's shell does
/// (`PhoneShortcuts`), and stands down where the shell's keys do.
struct PhoneCommands: Commands {
    @FocusedValue(\.phoneShortcuts) private var shortcuts

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Task…") { shortcuts?.newTask() }
                .keyboardShortcut("n")
                .disabled(shortcuts?.isAvailable != true)
        }
        CommandGroup(after: .textEditing) {
            Button("Find") { shortcuts?.find() }
                .keyboardShortcut("f")
                .disabled(shortcuts?.isAvailable != true)
        }
        CommandGroup(before: .sidebar) {
            ForEach(Array(PhoneTab.allCases.enumerated()), id: \.element) { index, tab in
                Button(tab.title) { shortcuts?.select(tab) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                    .disabled(shortcuts?.isAvailable != true)
            }
            Divider()
        }
        CommandGroup(after: .appSettings) {
            Button("In-App Settings…") { shortcuts?.settings() }
                .disabled(shortcuts?.isAvailable != true)
        }
    }
}

/// What the scene's keyboard shortcuts do, from its shell, for the menu bar.
struct PhoneShortcuts {
    /// Off while a sheet or cover is up, whose own keys (Esc, ⌘↩) work,
    /// and while a mode such as Select has the dock's place.
    let isAvailable: Bool
    let newTask: () -> Void
    let find: () -> Void
    let select: (PhoneTab) -> Void
    let settings: () -> Void
}

extension FocusedValues {
    @Entry var phoneShortcuts: PhoneShortcuts?
}
