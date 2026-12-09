import Foundation

/// What a full swipe across a row does (`PhoneSwipeDate`, `PhoneSelect`):
/// by default right changes the date and left selects, as the canvas has
/// it; Settings can make either side Done, Flag or Trash instead.
enum TaskSwipeAction: String, CaseIterable, Identifiable {
    case date
    case select
    case complete
    /// Flag (kept as `star` for the choice saved by earlier versions).
    case star
    case trash

    var id: String { rawValue }

    /// Its name in Settings and its summary: "Date · Select".
    var title: String {
        switch self {
        case .date: "Date"
        case .select: "Select"
        case .complete: "Done"
        case .star: "Flag"
        case .trash: "Trash"
        }
    }

    /// What VoiceOver offers on a row: "Change date". A flagged task's Flag
    /// says "Unflag" (`actionTitle(flagged:)`).
    var actionTitle: String { actionTitle(flagged: false) }

    func actionTitle(flagged: Bool) -> String {
        switch self {
        case .date: "Change date"
        case .select: "Select"
        case .complete: "Complete"
        case .star: flagged ? "Unflag" : "Flag"
        case .trash: "Move to Trash"
        }
    }

    /// The glyph a swipe reveals.
    var symbol: String {
        switch self {
        case .date: "calendar"
        case .select: "checklist"
        case .complete: "checkmark"
        case .star: "flag"
        case .trash: "trash"
        }
    }
}
