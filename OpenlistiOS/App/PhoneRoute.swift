//
//  PhoneRoute.swift
//  OpenlistiOS
//

import Foundation

/// The main places. Each one owns its navigation stack.
enum PhoneTab: String, CaseIterable, Identifiable, Hashable, Codable {
    case today, upcoming, inbox, calendar, lists

    var id: String { rawValue }

    /// Work moved to Today. Older Inbox tabs are Inbox again.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "work": self = .today
        default:
            guard let tab = PhoneTab(rawValue: raw) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: raw))
            }
            self = tab
        }
    }

    var title: String {
        switch self {
        case .today: "Today"
        case .inbox: "Inbox"
        case .upcoming: "Upcoming"
        case .lists: "Lists"
        case .calendar: "Calendar"
        }
    }

    /// Where a symbol stands for the place (the iPad's menu, the Large
    /// Content Viewer); the dock draws Today as its progress ring.
    var symbol: String {
        switch self {
        case .today: "circle.lefthalf.filled"
        case .inbox: "tray"
        case .upcoming: "arrow.forward.circle"
        case .lists: "list.bullet"
        case .calendar: "calendar"
        }
    }
}

/// What the Capture sheet starts with: a list (the Inbox when nil), a default
/// due day for undated tasks, and whether to start listening for tasks.
struct CaptureRequest: Hashable, Identifiable, Codable {
    var listID: UUID?
    var dueToday = false
    var dueDay: Date?
    /// Optional for places saved before Upcoming.
    var someday: Bool?
    var labelID: UUID?
    var listens = false
    /// Where the + was dropped (`PhoneMagicPlus`): the task goes after this
    /// one, or before `placeBefore`, in its list.
    var placeAfter: UUID?
    var placeBefore: UUID?
    /// Dropped on a list's left edge: a heading rather than a task.
    var makesHeading: Bool?
    /// Two requests for the same list are still two presentations.
    var id = UUID()

    init(listID: UUID? = nil, dueToday: Bool = false, dueDay: Date? = nil, someday: Bool? = nil,
         labelID: UUID? = nil, listens: Bool = false) {
        self.listID = listID
        self.dueToday = dueToday
        self.dueDay = dueDay
        self.someday = someday
        self.labelID = labelID
        self.listens = listens
    }

    init(_ request: QuickCaptureRequest) {
        self.init(listID: request.listID, dueToday: request.dueToday, listens: request.listens)
    }

    func defaultDay(now: Date) -> Date? { dueDay ?? (dueToday ? now : nil) }
}

/// What triage deals: the Inbox, to file and date, or the tasks in the lists
/// that have no date yet.
enum TriageMode: String, CaseIterable, Identifiable, Hashable, Codable {
    case inbox, undated

    var id: String { rawValue }
}

/// Every screen of the iPhone app, and how each is presented.
enum PhoneRoute: Hashable, Identifiable, Codable {
    case today
    /// The next seven days, Calendar's root.
    case calendar
    /// A day's hours as a timeline, in Calendar's place (pinched in).
    case timeline
    case activity
    case handoffs
    case upcoming
    case taskDetail(UUID)
    /// A task's own history, pushed from its page.
    case taskHistory(UUID)
    case inbox
    /// Triage, opening on the cards of one mode: the Inbox's or No date's.
    case triage(TriageMode)
    case lists
    case list(UUID)
    /// Find, starting from `query` ("" for none, "#travel" from a label chip).
    case find(String)
    case settings
    case trash
    /// The hours planning fills, pushed inside Settings.
    case planHours
    /// One of Settings' own pages (`PhoneSettings`'s rows), inside Settings.
    case settingsPage(SettingsPage)
    case working
    case capture(CaptureRequest)

    var id: Self { self }

    enum Presentation: Equatable {
        /// A tab's root screen.
        case tab(PhoneTab)
        /// Shown in its tab's root in place of another: the hours in Calendar's.
        case mode(PhoneTab)
        /// Pushed on the stack in front: a tab's, the Settings sheet's, or a
        /// cover's.
        case push
        /// A sheet over everything: Settings, with its own stack, and Capture.
        case sheet
        /// Covers the dock and tabs: Working, Triage, each a mode with its
        /// own stack.
        case fullScreenCover
        /// Pushed inside the Settings sheet, opening it first if needed.
        case settingsStack
    }

    var presentation: Presentation {
        switch self {
        case .today: .tab(.today)
        case .inbox: .tab(.inbox)
        case .upcoming: .tab(.upcoming)
        case .lists: .tab(.lists)
        case .calendar: .tab(.calendar)
        case .timeline: .mode(.calendar)
        case .activity, .handoffs, .taskDetail, .taskHistory, .list, .find: .push
        case .settings, .capture: .sheet
        case .working, .triage: .fullScreenCover
        case .trash, .planHours, .settingsPage: .settingsStack
        }
    }

    /// The tab a link lands the screen on when nothing else decides.
    var home: PhoneTab {
        switch self {
        case .today, .activity, .handoffs, .working, .taskDetail, .taskHistory: .today
        case .calendar, .timeline: .calendar
        case .inbox, .triage: .inbox
        case .upcoming: .upcoming
        case .lists, .list, .find, .settings, .trash, .planHours, .settingsPage: .lists
        case .capture: .today
        }
    }

    /// For UI tests and VoiceOver: the identifier the screen's root carries.
    var screenIdentifier: String {
        switch self {
        case .today: "screen.today"
        case .calendar: "screen.calendar"
        case .timeline: "screen.timeline"
        case .activity: "screen.activity"
        case .handoffs: "screen.handoffs"
        case .upcoming: "screen.upcoming"
        case .taskDetail: "screen.taskDetail"
        case .taskHistory: "screen.taskHistory"
        case .inbox: "screen.inbox"
        case .triage: "screen.triage"
        case .lists: "screen.lists"
        case .list: "screen.list"
        case .find: "screen.find"
        case .settings: "screen.settings"
        case .trash: "screen.trash"
        case .planHours: "screen.planHours"
        case let .settingsPage(page): "screen.settings.\(page.rawValue)"
        case .working: "screen.working"
        case .capture: "screen.capture"
        }
    }
}

/// Settings' own pages, each pushed from its row (`PhoneSettings`).
enum SettingsPage: String, Hashable, Codable, CaseIterable {
    case appearance, swipes, notifications, badge, labels, sync, backups
}

/// A sheet on the root.
enum PhoneSheet: Identifiable, Hashable, Codable {
    case settings
    case capture(CaptureRequest)

    var id: String {
        switch self {
        case .settings: "settings"
        case let .capture(request): "capture-\(request.id)"
        }
    }
}

/// A full-screen cover on the root.
enum PhoneCover: String, Identifiable, Hashable, Codable {
    case working, triage
    var id: String { rawValue }
}
