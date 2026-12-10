//
//  PhoneOverlayRequests.swift
//  OpenlistiOS
//

import CoreGraphics
import Foundation

// What the navigator puts over the page on show, besides its sheets and
// covers: the date sheet, a held row lifted with its menu, and search.
// Foundation-only, so the voice checks build the navigator on the Mac.

/// The tasks the date sheet opened on: one row's, swiped right or its date
/// tapped, a selection's, or a task page's date or deadline.
struct DateSheetRequest: Identifiable, Equatable {
    let ids: [UUID]
    /// Opened from a page's selection, which ends once a date is set.
    var fromSelection = false
    /// Opened with its Deadline row on: a task page's deadline, or its +
    /// menu's Deadline.
    var picksDeadline = false
    let id = UUID()
}

/// A row held down (`PhoneLongPress`): where it was on screen, for the
/// lifted copy and its menu.
struct PhoneLift: Equatable {
    /// This lift, apart from a later one of the same row.
    var id = UUID()
    let taskID: UUID
    /// The row's frame in the window.
    let frame: CGRect
    /// Being put down: the card and menu fade and the page clears, before
    /// what was chosen changes the rows under them.
    var isLeaving = false
}

/// What search opens on: the words, and which of All, Open, Done and Notes.
struct SearchRequest: Identifiable, Equatable {
    var query = ""
    var filter: SearchFilter = .all
    let id = UUID()
}

/// Search's filters (`PhoneSearch`).
enum SearchFilter: String, CaseIterable, Identifiable {
    case all, open, done, notes
    var id: String { rawValue }
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}
