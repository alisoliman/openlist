import SwiftUI

/// A resting page, once we know it is empty. Loading, failed reads and
/// completed work have their own states. Keep the next step beside the reason.
struct EmptyPage: View {
    struct Action {
        let title: String
        var id: String?
        var addsItem = false
        let perform: () -> Void
    }

    let scene: PaperIllustration.Scene
    let title: String
    var message: String?
    var titleID: String?
    var action: Action?
    var compact = false

    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var type
    private var small: Bool { compact || type.isAccessibilitySize }
    private var heading: Font { compact ? OLFont.rowTitleStrong : .title2.bold() }
    private let detail = OLFont.note
    private let ink = OL.ink
    private let muted = OL.muted
    #else
    private var small: Bool { compact }
    private let heading = Font.system(size: NXType.headline, weight: .semibold)
    private let detail = Font.system(size: NXType.body)
    private let ink = NX.ink
    private let muted = NX.textSecondary
    #endif

    var body: some View {
        VStack(spacing: 0) {
            PaperIllustration(scene: scene)
                .frame(maxWidth: small ? 124 : 190)
                .padding(.bottom, small ? 8 : 16)
            Text(title)
                .font(heading)
                .foregroundStyle(ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(titleID ?? "", isEnabled: titleID != nil)
            if let message {
                Text(message)
                    .font(detail)
                    .foregroundStyle(muted)
                    .lineSpacing(2)
                    .frame(maxWidth: 288)
                    .padding(.top, 6)
            }
            if let action {
                Button(action: action.perform) {
                    if action.addsItem {
                        Label(action.title, systemImage: "plus")
                    } else {
                        Text(action.title)
                    }
                }
                #if os(iOS)
                .buttonStyle(.olPill(.ink))
                #else
                .buttonStyle(NXPanelButtonStyle(kind: .primary))
                #endif
                .accessibilityIdentifier(action.id ?? "", isEnabled: action.id != nil)
                .padding(.top, small ? 14 : 20)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 12)
        .padding(.vertical, small ? 8 : 24)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}

extension EmptyPage {
    #if os(iOS)
    static let addTask = "Add a task"
    private static let newList = "New list"
    private static let clearSearch = "Clear search"
    #else
    static let addTask = "Add a Task"
    private static let newList = "New List"
    private static let clearSearch = "Clear Search"
    #endif

    static func today(first: Bool, add: @escaping () -> Void) -> Self {
        Self(scene: .today, title: first ? "Your day is open" : "No tasks for today",
             message: first ? "Start with one thing you’d like to get done today." : "Tasks appear here on the day you plan to do them or when they’re due.",
             titleID: "today.clear", action: Action(title: addTask, id: "today.add", addsItem: true, perform: add))
    }

    static func inbox(compact: Bool = false, add: @escaping () -> Void) -> Self {
        Self(scene: .inbox, title: "Inbox is clear",
             message: "Save a thought here. Choose a list or a day when you’re ready.",
             action: Action(title: addTask, id: "inbox.capture", addsItem: true, perform: add), compact: compact)
    }

    static func lists(hasArchived: Bool = false, add: @escaping () -> Void) -> Self {
        Self(scene: .lists, title: hasArchived ? "No active lists" : "Make your first list",
             message: hasArchived ? "Open Done to find your archived lists."
                 : "Keep related tasks and notes together, like groceries or plans for a trip.",
             action: Action(title: newList, id: "lists.create", addsItem: true, perform: add))
    }

    static func list(add: @escaping () -> Void) -> Self {
        Self(scene: .today, title: "Your list is ready",
             message: "Add a task, then break it into smaller steps if you like.", titleID: "list.empty",
             action: Action(title: addTask, id: "list.newTask", addsItem: true, perform: add))
    }

    static func archivedList(unarchive: (() -> Void)? = nil) -> Self {
        Self(scene: .lists, title: "This list is archived",
             message: unarchive == nil ? "Unarchive its parent list to add tasks here." : "Unarchive it to add tasks here.",
             action: unarchive.map { Action(title: "Unarchive", perform: $0) })
    }

    static var trash: Self {
        Self(scene: .trash, title: "Trash is empty",
             message: "You can restore deleted tasks and lists here until you empty Trash.", titleID: "trash.empty")
    }

    static func trashSearch(clear: @escaping () -> Void) -> Self {
        Self(scene: .search, title: "No matches in Trash", message: "Try the task name or its original list.",
             action: Action(title: clearSearch, perform: clear), compact: true)
    }
}
