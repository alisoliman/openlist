import Foundation

/// What a full swipe across a row does (`PhoneSwipeDate`, `PhoneSelect`):
/// by default right changes the date and left selects, as the canvas has
/// it; Settings can make either side Done or Trash instead.
enum TaskSwipeAction: String, CaseIterable, Identifiable {
    case date
    case select
    case complete
    case trash

    var id: String { rawValue }

    /// Its name in Settings and its summary: "Date · Select".
    var title: String {
        switch self {
        case .date: "Date"
        case .select: "Select"
        case .complete: "Done"
        case .trash: "Trash"
        }
    }

    /// What VoiceOver offers on a row: "Change date".
    var actionTitle: String {
        switch self {
        case .date: "Change date"
        case .select: "Select"
        case .complete: "Complete"
        case .trash: "Move to Trash"
        }
    }

    /// The glyph a swipe reveals.
    var symbol: String {
        switch self {
        case .date: "calendar"
        case .select: "checklist"
        case .complete: "checkmark"
        case .trash: "trash"
        }
    }
}
