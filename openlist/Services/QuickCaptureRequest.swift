//
//  QuickCaptureRequest.swift
//  openlist
//

import Foundation

/// What a widget asks of Quick Add: a list, or today, or neither for Inbox
/// with no date. The hot key, the menu bar and File ▸ Quick Add ask nothing.
struct QuickCaptureRequest: Equatable {
    /// The list the card starts on; Inbox when nil.
    var listID: UUID?
    /// Makes a task with no date of its own due today, as Today's add row
    /// does, so it shows in the Today widget that asked.
    var dueToday = false
    /// Listening for tasks to be said, as the Say Tasks control asks: the
    /// iPhone's New task listens, and the Mac's voice card (`VoicePanel`)
    /// takes it instead of Quick Add.
    var listens = false
    /// Words another app shared, through Services or the Share sheet, and
    /// a note to go with them, such as the link they came from.
    var text: String?
    var note: String?

    /// Whether Quick Add resumes the draft a click away put aside: for a
    /// few minutes (`QuickCapturePanel.keptDraftLifetime`).
    func keepsDraft(keptUntil: Date?, now: Date) -> Bool {
        keptUntil.map { $0 > now } == true
    }
}
