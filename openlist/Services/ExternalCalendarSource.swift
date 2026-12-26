import CoreGraphics
import EventKit
import Foundation
import Observation

struct ExternalCalendarDescriptor: Identifiable, Equatable {
    var id: String
    var title: String
    var source: String
}

/// EventKit is used only to read calendars and events. There is deliberately no
/// event-writing API in this adapter. Access and calendar IDs remain per-Mac.
@Observable @MainActor
final class ExternalCalendarSource {
    private let eventStore = EKEventStore()
    private let defaults: UserDefaults
    private var observer: NSObjectProtocol?
    private var range: DateInterval?
    private var fixtureBusyTimes: [FixedBusyTime]?
    private(set) var calendars: [ExternalCalendarDescriptor] = []
    private(set) var selectedCalendarIDs: Set<String>
    private(set) var busyTimes: [FixedBusyTime] = []
    private(set) var isConnected: Bool
    private(set) var isAuthorized = false
    private(set) var authorizationDescription = "Plan around events without changing them."
    private(set) var error: String?
    var onChange: (() -> Void)?
    /// Bumped each time the calendars may have changed, so readers of
    /// `busyTimes(in:)` can keep what they read until then, and observers of
    /// it see changes `busyTimes` doesn't show, like a meeting earlier in the
    /// week. A `refresh` that finds nothing new leaves it alone.
    private(set) var revision = 0
    /// The week before the planner's days, only for `refresh` to compare: the
    /// widgets and the Calendar still show it.
    @ObservationIgnored private var weekBefore: [FixedBusyTime] = []

    init(defaults: UserDefaults = ReviewSession.defaults, fixtureBusyTimes: [FixedBusyTime]? = nil) {
        self.fixtureBusyTimes = fixtureBusyTimes
        self.defaults = defaults
        selectedCalendarIDs = Set(defaults.stringArray(forKey: "calendar.selectedIDs") ?? [])
        isConnected = defaults.bool(forKey: "calendar.connected")
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: eventStore, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reload() }
        }
    }

    func requestAccess() async {
        do {
            guard try await eventStore.requestFullAccessToEvents() else {
                updateAuthorization()
                error = "Calendar access was not granted. Enable it in System Settings > Privacy & Security > Calendars."
                return
            }
            isConnected = true
            defaults.set(true, forKey: "calendar.connected")
            // An explicit empty selection must survive relaunch and reconnect.
            if defaults.object(forKey: "calendar.selectedIDs") == nil {
                selectedCalendarIDs = Set(eventStore.calendars(for: .event).map(\.calendarIdentifier))
                persistSelection()
            }
            reload()
        } catch {
            self.error = error.localizedDescription
            updateAuthorization()
        }
    }

    /// Whether events can show (MacStates' Calendar not allowed yet).
    enum Access: Equatable {
        /// Connected with full access, or a review session's fixture.
        case allowed
        /// Not asked yet, or allowed by the system but not connected here:
        /// Allow calendar asks, or connects.
        case notYet
        /// Turned down, restricted, or write-only, which can't read events:
        /// Allow calendar opens Settings.
        case denied
    }

    var access: Access {
        if isFixture || isAuthorized { return .allowed }
        switch EKEventStore.authorizationStatus(for: .event) {
        case .denied, .restricted, .writeOnly: return .denied
        default: return .notYet
        }
    }

    /// Allow calendar: asks for access and connects this device's calendars,
    /// or just connects them where access was given before. Returns whether
    /// the calendar can show now; turned down, the caller opens Settings.
    @discardableResult
    func allow() async -> Bool {
        guard access != .allowed else { return true }
        guard access != .denied else { return false }
        await requestAccess()
        return access == .allowed
    }

    /// A fixture's meetings edited, as in Calendar, for the checks. Like an
    /// edit there, it leaves `revision` alone until the calendars are read
    /// again, so readers that keep what they read see it only then.
    func editFixture(_ busyTimes: [FixedBusyTime]) {
        guard fixtureBusyTimes != nil else { return }
        fixtureBusyTimes = busyTimes
    }

    /// Whether the meetings are a fixture's, as in the checks and a review
    /// session, rather than the Mac's calendars: Today shows them as connected.
    var isFixture: Bool { fixtureBusyTimes != nil }

    /// Looks at the calendars again, over the planner's days. When they are as
    /// they were, nothing is published and `revision` stays, so whoever shows
    /// them has nothing to read or draw again.
    func refresh(start: Date, end: Date) {
        range = DateInterval(start: start, end: end)
        let found = read()
        if found != published { publish(found) }
    }

    func setCalendarEnabled(_ id: String, enabled: Bool) {
        if enabled { selectedCalendarIDs.insert(id) } else { selectedCalendarIDs.remove(id) }
        persistSelection()
        reload()
    }

    func disconnect() {
        revision &+= 1
        isConnected = false
        defaults.set(false, forKey: "calendar.connected")
        calendars = []
        busyTimes = []
        weekBefore = []
        error = nil
        updateAuthorization()
        onChange?()
    }

    /// The Mac's Settings › Hours chooses which calendars count. iPhone and
    /// iPad have no such choice, so every calendar does, ones added later too.
    #if os(macOS)
    private static let choosesCalendars = true
    #else
    private static let choosesCalendars = false
    #endif

    private func isSelected(_ calendar: EKCalendar) -> Bool {
        !Self.choosesCalendars || selectedCalendarIDs.contains(calendar.calendarIdentifier)
    }

    private func persistSelection() {
        defaults.set(selectedCalendarIDs.sorted(), forKey: "calendar.selectedIDs")
    }

    private func authorization() -> (isAuthorized: Bool, description: String) {
        guard isConnected else { return (false, "Plan around events without changing them.") }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            return (false, "Calendar access is off. Planning ignores events.")
        }
        return (true, "Events block time and stay read-only.")
    }

    private func updateAuthorization() {
        (isAuthorized, authorizationDescription) = authorization()
    }

    /// Everything one look at the calendars finds, to tell whether it differs
    /// from what's published.
    private struct Reading: Equatable {
        var isAuthorized = false
        var authorizationDescription: String
        var error: String?
        var calendars: [ExternalCalendarDescriptor] = []
        var busyTimes: [FixedBusyTime] = []
        var weekBefore: [FixedBusyTime] = []
    }

    private var published: Reading {
        Reading(isAuthorized: isAuthorized, authorizationDescription: authorizationDescription, error: error,
                calendars: calendars, busyTimes: busyTimes, weekBefore: weekBefore)
    }

    /// Reads the calendars again and always counts as a change. EventKit says
    /// that something changed, not what, so it may be on a day `refresh`
    /// doesn't look at; and ticking a calendar changes every day.
    func reload() { publish(read()) }

    private func publish(_ found: Reading) {
        revision &+= 1
        isAuthorized = found.isAuthorized
        authorizationDescription = found.authorizationDescription
        error = found.error
        calendars = found.calendars
        busyTimes = found.busyTimes
        weekBefore = found.weekBefore
        onChange?()
    }

    private func read() -> Reading {
        if let fixtureBusyTimes {
            return Reading(authorizationDescription: "Isolated calendar fixture", busyTimes: fixtureBusyTimes)
        }
        let access = authorization()
        var found = Reading(isAuthorized: access.isAuthorized, authorizationDescription: access.description)
        guard access.isAuthorized else {
            if isConnected { found.error = "Calendar access is unavailable. Allow access in System Settings to include meetings in this plan." }
            return found
        }
        let sources = eventStore.calendars(for: .event)
        found.calendars = sources.map { ExternalCalendarDescriptor(id: $0.calendarIdentifier, title: $0.title, source: $0.source.title) }
            .sorted { ($0.source, $0.title, $0.id) < ($1.source, $1.title, $1.id) }
        let selected = sources.filter(isSelected)
        let unavailable = Self.choosesCalendars ? selectedCalendarIDs.subtracting(Set(sources.map(\.calendarIdentifier))) : []
        if !unavailable.isEmpty { found.error = "Some selected calendars are unavailable. Check the connected calendar selection; their busy time is missing from this plan." }
        guard let range, !selected.isEmpty else { return found }
        let predicate = eventStore.predicateForEvents(withStart: range.start.addingTimeInterval(-7 * 86_400), end: range.end, calendars: selected)
        let events = busy(eventStore.events(matching: predicate))
        found.busyTimes = events.filter { $0.end > range.start }
        found.weekBefore = events.filter { $0.end <= range.start }
        return found
    }

    /// The selected calendars' busy time in `interval`, read without changing
    /// what the planner uses. The widget's week starts before today, where the
    /// planner's range doesn't reach.
    func busyTimes(in interval: DateInterval) -> [FixedBusyTime] {
        if let fixtureBusyTimes { return fixtureBusyTimes.filter { $0.end > interval.start && $0.start < interval.end } }
        guard isConnected, EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let selected = eventStore.calendars(for: .event).filter(isSelected)
        guard !selected.isEmpty else { return [] }
        return busy(eventStore.events(matching: eventStore.predicateForEvents(withStart: interval.start, end: interval.end, calendars: selected)))
    }

    /// Events that hold time: not cancelled, not free, not declined.
    private func busy(_ events: [EKEvent]) -> [FixedBusyTime] {
        events.compactMap { event in
            guard event.status != .canceled, event.availability != .free,
                  !(event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false),
                  let start = event.startDate, let end = event.endDate, end > start else { return nil }
            let location = event.location?.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = event.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return FixedBusyTime(id: "\(event.calendarItemIdentifier)-\(start.timeIntervalSinceReferenceDate)",
                                 title: title.isEmpty ? "Busy" : title, start: start, end: end,
                                 location: location?.isEmpty == false ? location : nil, calendarTitle: event.calendar?.title,
                                 colorHex: event.calendar?.cgColor.flatMap(Self.hex),
                                 // A free/busy calendar shares no title, or only "Busy".
                                 isBusyOnly: title.isEmpty || title.caseInsensitiveCompare("Busy") == .orderedSame)
        // Ties by id: EventKit returns events in no set order, and the same
        // events have to read the same each time.
        }.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
    }

    /// A calendar's colour as 0xRRGGBB in sRGB.
    private nonisolated static func hex(_ color: CGColor) -> UInt32? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let parts = color.converted(to: space, intent: .defaultIntent, options: nil)?.components, parts.count >= 3
        else { return nil }
        func byte(_ value: CGFloat) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        return byte(parts[0]) << 16 | byte(parts[1]) << 8 | byte(parts[2])
    }
}
