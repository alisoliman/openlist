//
//  PhoneCommands.swift
//  OpenlistiOS
//

import SwiftUI
import UIKit

/// The iPad's menu bar: the keys the app answers, where people look for them
/// and see their shortcuts (The menu bar › Tablet (iPadOS)), and holding ⌘
/// lists them. New Task and Find in File and Edit, as the Mac has them; the
/// five destinations in View, ⌘1–⌘5, as on the Mac; the Task menu for
/// the row the arrow keys are on (`PadTaskKeys`) or the current No date card;
/// and the app's own settings as In-app settings…, beneath the system's
/// Openlist Settings…, which keeps ⌘, and opens the app's page in iPadOS
/// Settings ("Reserve the YourAppName > Settings menu item for opening your
/// app's page in iPadOS Settings"). Each runs what the scene's shell does
/// (`PhoneShortcuts`), and stands down where the shell's keys do.
struct PhoneCommands: Commands {
    /// The phone registers its shortcuts directly in the view. Giving the
    /// same shortcut to the main menu as well makes Find ambiguous.
    static let usesMenuBar = UIDevice.current.userInterfaceIdiom == .pad

    @FocusedValue(\.phoneShortcuts) private var shortcuts
    @FocusedValue(\.padTaskKeys) private var taskKeys
    @FocusedValue(\.undatedCard) private var undatedCard

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New task…") { shortcuts?.newTask() }
                .keyboardShortcut("n")
                .disabled(shortcuts?.isAvailable != true)
        }
        CommandGroup(after: .textEditing) {
            Button("Find") { shortcuts?.find() }
                .keyboardShortcut("f")
                .disabled(shortcuts?.isAvailable != true)
        }
        CommandGroup(before: .sidebar) {
            ForEach(PhoneShortcuts.places, id: \.key) { place in
                Button(place.title) { shortcuts?.select(place.route) }
                    .keyboardShortcut(KeyEquivalent(place.key))
                    .buttonRepeatBehavior(.disabled)
                    .disabled(shortcuts?.isAvailable != true)
            }
            Divider()
        }
        // The rows' actions, to choose from the menu bar. Their keys (the
        // arrows, Space, E, F, Return, ⌫) are the page's own (`PadKeyCatcher`),
        // listed in the ⌘ overlay from there: here they'd take the key from
        // a sheet, popover or alert over the page as well.
        CommandMenu("Task") {
            let keys = taskKeys
            let available = keys?.isAvailable == true
            let onRow = available && keys?.hasRow == true
            Button("Next task") { keys?.move(1) }
                .disabled(!available)
            Button("Previous task") { keys?.move(-1) }
                .disabled(!available)
            Divider()
            Button("Complete") { keys?.complete() }
                .disabled(!onRow)
            Button(keys?.flagTitle ?? "Flag") { keys?.flag() }
                .disabled(!onRow)
            Button("Open") { keys?.open() }
                .disabled(!onRow)
            Divider()
            if let undatedCard {
                Button("Move to Trash", role: .destructive, action: undatedCard.trash)
                    .keyboardShortcut(undatedCard.shortcut)
            } else {
                Button("Move to Trash") { keys?.trash() }
                    .disabled(!onRow)
            }
        }
        CommandGroup(after: .appSettings) {
            Button("In-app settings…") { shortcuts?.settings() }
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
    let select: (PhoneRoute) -> Void
    let settings: () -> Void
    static let places: [(key: Character, title: String, route: PhoneRoute)] = [
        ("1", "Today", .today), ("2", "Calendar", .calendar), ("3", "Inbox", .inbox), ("4", "Lists", .lists),
        ("5", "Upcoming", .upcoming),
    ]
}

/// The card offers the same shortcut through the iPad Task menu and
/// directly on its button on iPhone. Plain Delete stays with focused rows.
struct UndatedCardCommands {
    let shortcut = KeyboardShortcut("d", modifiers: [.command, .shift])
    let trash: () -> Void
}

extension FocusedValues {
    @Entry var phoneShortcuts: PhoneShortcuts?
    @Entry var undatedCard: UndatedCardCommands?
}
