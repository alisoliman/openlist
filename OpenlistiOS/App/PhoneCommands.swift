//
//  PhoneCommands.swift
//  OpenlistiOS
//

import SwiftUI

/// The iPad's menu bar: the keys the app answers, where people look for them
/// and see their shortcuts (The menu bar › Tablet (iPadOS)), and holding ⌘
/// lists them. New Task and Find in File and Edit, as the Mac has them; the
/// three places in View, ⌘1–⌘3, in the order the sidebar or the dock shows
/// them; the Task menu for the row the arrow keys are on (`PadTaskKeys`);
/// and the app's own settings as In-App Settings…, beneath the system's
/// Openlist Settings…, which keeps ⌘, and opens the app's page in iPadOS
/// Settings ("Reserve the YourAppName > Settings menu item for opening your
/// app's page in iPadOS Settings"). Each runs what the scene's shell does
/// (`PhoneShortcuts`), and stands down where the shell's keys do.
struct PhoneCommands: Commands {
    @FocusedValue(\.phoneShortcuts) private var shortcuts
    @FocusedValue(\.padTaskKeys) private var taskKeys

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
            ForEach(Array((shortcuts?.places ?? PhoneTab.allCases).enumerated()), id: \.element) { index, tab in
                Button(tab.title) { shortcuts?.select(tab) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                    .disabled(shortcuts?.isAvailable != true)
            }
            Divider()
        }
        CommandMenu("Task") {
            let keys = taskKeys
            let available = keys?.isAvailable == true
            let onRow = available && keys?.hasRow == true
            Button("Next Task") { keys?.move(1) }
                .keyboardShortcut(.downArrow, modifiers: [])
                .disabled(!available)
            Button("Previous Task") { keys?.move(-1) }
                .keyboardShortcut(.upArrow, modifiers: [])
                .disabled(!available)
            Divider()
            Button("Complete") { keys?.complete() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(!onRow)
            Button("Open") { keys?.open() }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(!onRow)
            Button("Change Date…") { keys?.changeDate?() }
                .keyboardShortcut("d", modifiers: [])
                .disabled(!onRow || keys?.changeDate == nil)
            Divider()
            Button("Move to Trash") { keys?.trash() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(!onRow)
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
    /// The places in the order on show, for ⌘1–⌘3: the sidebar's (Today,
    /// Calendar, Lists) or the dock's (Today, Lists, Calendar).
    var places: [PhoneTab] = PhoneTab.allCases
}

extension FocusedValues {
    @Entry var phoneShortcuts: PhoneShortcuts?
}
