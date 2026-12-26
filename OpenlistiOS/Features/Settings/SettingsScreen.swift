//
//  SettingsScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI
import UIKit

/// Settings (`PhoneSettings`), a sheet from Today's and Lists' ⋯ (the
/// detail column beside an iPad's sidebar): ✕ over "Settings", then three
/// cards of rows as the artboard groups them. How it looks and how rows
/// swipe; notifications, the app icon's badge, working hours, whether Today
/// shows the day's events, labels and whether spoken tasks save themselves; and iCloud, Spotlight and Siri,
/// exporting, backups, Trash and Activity. Settings that only mirrored the
/// system's (Reduce motion, haptics, the week's first day) are gone: the
/// system's own apply. Each row opens its own page in the same style, and
/// every change is kept as it's made.
struct SettingsScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.showsWorkspaceToolbar) private var showsWorkspaceToolbar
    @Query(filter: #Predicate<Block> { $0.trashID != nil }) private var trashedBlocks: [Block]
    @Query(filter: #Predicate<TaskList> { $0.trashID != nil }) private var trashedLists: [TaskList]
    @AppStorage(PhoneBadge.settingKey, store: ReviewSession.defaults) private var badge = PhoneBadge.defaultKind
    @AppStorage(TodayEvents.showsKey, store: ReviewSession.defaults) private var showsTodayEvents = true
    @State private var exporting: ShareItem?

    var body: some View {
        @Bindable var settings = env.settings
        let navigator = env.navigator
        OLScreen(identifier: PhoneRoute.settings.screenIdentifier) {
            VStack(alignment: .leading, spacing: 0) {
                OLPageBar {
                    if !showsWorkspaceToolbar {
                        OLRoundButton("xmark", label: "Close", identifier: "settings.done") { navigator.dismissSheet() }
                            .keyboardShortcut(.cancelAction)
                    }
                }
                OLTitle("Settings")
                    .padding(.horizontal, OLMetrics.contentInset)
                    .padding(.top, 4)
            }
        } content: {
            SettingsCard {
                SettingsLine("Appearance", symbol: "paintpalette", value: settings.appearance == .system ? "Auto" : settings.appearance.title,
                             identifier: "settings.appearance") { navigator.open(.settingsPage(.appearance)) }
                SettingsLine("Swipe actions", symbol: "hand.raised", value: swipeSummary, first: false,
                             identifier: "settings.swipes") { navigator.open(.settingsPage(.swipes)) }
            }
            .padding(.top, 14)
            SettingsCard {
                SettingsLine("Notifications", symbol: "bell", identifier: "settings.notifications") {
                    navigator.open(.settingsPage(.notifications))
                }
                SettingsLine("App icon badge", symbol: "app.badge", value: badge.title, first: false,
                             identifier: "settings.badge") { navigator.open(.settingsPage(.badge)) }
                SettingsLine("Working hours", symbol: "calendar", value: PlanHours.summary(env.calendar.preferences.work),
                             first: false, identifier: "settings.planHours") { navigator.open(.planHours) }
                WeekStartMenu(selection: $settings.firstWeekday)
                SettingsSwitchLine("Events on Today", symbol: "calendar.day.timeline.left", first: false,
                                   identifier: "settings.todayEvents", isOn: $showsTodayEvents)
                    .accessibilityHint("Your calendars’ events for the day, above Today’s tasks. A busy day folds after the next three.")
                SettingsLine("Labels", symbol: "tag", value: "\(library.labels.count)", first: false,
                             identifier: "settings.labels") { navigator.open(.settingsPage(.labels)) }
                SettingsSwitchLine("Auto-save voice tasks", symbol: "mic", first: false, identifier: "settings.afterVoiceCapture",
                                   isOn: Binding(get: { settings.afterVoiceCapture == .saveAutomatically },
                                                 set: { settings.afterVoiceCapture = $0 ? .saveAutomatically : .reviewBeforeSaving }))
                    .accessibilityHint("Tasks you say are added without a review first. Drafts already waiting stay for review.")
            }
            .padding(.top, 14)
            SettingsCard {
                let sync = SyncWords(env.sync.state, now: env.now)
                SettingsLine("iCloud", symbol: "cloud", value: sync.short, valueTint: sync.tint,
                             identifier: "settings.sync") { navigator.open(.settingsPage(.sync)) }
                SettingsSwitchLine("Spotlight and Siri", symbol: "magnifyingglass", first: false, identifier: "settings.spotlight",
                                   isOn: $settings.indexesTasksInSpotlight)
                    .accessibilityHint("Open tasks show in Spotlight and Siri’s suggestions, on this iPhone only.")
                SettingsLine("Export as Markdown", symbol: "square.and.arrow.up", first: false, identifier: "settings.export",
                             action: export)
                SettingsLine("Backups", symbol: "clock.arrow.circlepath", value: env.sync.state.isEnabled ? "iCloud" : "Off",
                             first: false, identifier: "settings.backups") { navigator.open(.settingsPage(.backups)) }
                SettingsLine("Trash", symbol: "trash", value: trashCount == 0 ? nil : "\(trashCount)", first: false,
                             identifier: "settings.trash") { navigator.open(.trash) }
                    .accessibilityValue(trashCount == 0 ? "Empty" : "\(trashCount) \(trashCount == 1 ? "item" : "items")")
                SettingsLine("Activity", symbol: "chart.bar", first: false, identifier: "settings.activity") {
                    navigator.open(.activity)
                }
                #if DEBUG
                SettingsLine("Component gallery", symbol: "square.grid.3x3", first: false) { navigator.showComponentGallery() }
                #endif
            }
            .padding(.top, 14)
            ChatGPTSettings(connection: env.chatGPT)
                .padding(.top, 14)
            footer
                .padding(.top, 18)
        }
        .sheet(item: $exporting) { ShareSheet(item: $0) }
        .task {
            env.store.refreshAllReminders()
            NotificationService.shared.reminders.refresh()
        }
    }

    /// "Date · Done": what each of a row's swipe shortcuts does.
    private var swipeSummary: String {
        env.taskSwipes.summary
    }

    private var trashCount: Int {
        trashedBlocks.count { $0.trashID == $0.id } + trashedLists.count { $0.trashID == $0.id }
    }

    /// "Openlist · open source", which opens the privacy policy, help
    /// and the source.
    private var footer: some View {
        Menu {
            Text(Self.versionNumber)
            Link(destination: ProjectLinks.privacy) { Label("Privacy policy", systemImage: "hand.raised") }
                .accessibilityIdentifier("settings.privacyPolicy")
            Link(destination: ProjectLinks.support) { Label("Help and support", systemImage: "questionmark.circle") }
                .accessibilityIdentifier("settings.support")
            Link(destination: ProjectLinks.repository) { Label("Source code", systemImage: "chevron.left.forwardslash.chevron.right") }
        } label: {
            Text("Openlist · open source")
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityHint("Privacy policy, help and the source")
        .accessibilityIdentifier("settings.about")
    }

    private func export() {
        exporting = ShareItem(text: Self.markdown(store: env.store))
    }

    /// Every list as Markdown, one after another, to share or save: each
    /// top-level list with those nested in it, archived lists and meetings'
    /// notes still waiting in the Inbox too, as the Mac's Export every list.
    static func markdown(store: Store) -> String {
        let text = MarkdownExporter.everyList(store: store)
            .map { MarkdownExporter.sharedText(for: $0.list, store: store) }
            .joined(separator: "\n\n")
        return text.isEmpty ? "# Openlist\n" : text
    }

    /// "Version 2.0 (214)".
    static var versionNumber: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "–"
        let build = info["CFBundleVersion"] as? String ?? "–"
        return "Version \(version) (\(build))"
    }
}

/// How iCloud stands, in a word for the row ("Synced" in green) and in a
/// sentence for its page.
struct SyncWords {
    let short: String
    let tint: Color?
    let detail: String

    @MainActor
    init(_ state: ICloudSyncState, now: Date) {
        guard state.isEnabled else {
            short = "Off"
            tint = nil
            detail = state.unavailableReason ?? "iCloud sync is off on this device."
            return
        }
        if state.isOffline {
            short = "Offline"
            tint = nil
        } else if state.hasProblem {
            short = "Needs attention"
            tint = OL.danger
        } else if !state.activeOperations.isEmpty {
            short = "Syncing…"
            tint = nil
        } else {
            short = "Synced"
            tint = OL.synced
        }
        let last = [state.lastUpload, state.lastDownload].compactMap(\.self).max()
        detail = [state.detail, last.map { "Last synced \(CompactText.ago($0, now: now))." }].compactMap(\.self)
            .joined(separator: " ")
    }
}

/// One of Settings' cards: white over the ground, 20 pt corners, its rows
/// a hairline apart.
struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(OL.Tint.settingsCard.color, in: .rect(cornerRadius: 20, style: .continuous))
            .clipShape(.rect(cornerRadius: 20, style: .continuous))
    }
}

extension OL.Tint {
    /// Settings' cards: white at .75 over the ground.
    static let settingsCard = OLTint(light: 0xFFFFFF, 0.75, dark: 0xFFFFFF, 0.07, increased: 0.95, 0.12)
}

/// A row of Settings (`PhoneSettings`): its glyph in the secondary grey,
/// its name, its value and a chevron; 48 pt at least. Where the words are
/// too large to sit beside each other, the value goes under the name.
struct SettingsLine: View {
    let title: String
    let symbol: String
    var value: String?
    var valueTint: Color?
    var first = true
    var identifier: String?
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: String, symbol: String, value: String? = nil, valueTint: Color? = nil, first: Bool = true,
         identifier: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.value = value
        self.valueTint = valueTint
        self.first = first
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                SettingsGlyph(symbol: symbol)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        name
                        valueText
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        name
                        valueText
                    }
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OL.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(.rect)
            .contentShape(.hoverEffect, OLTaskRowMetrics.cardHighlightShape)
            .overlay(alignment: .top) { if !first { Rectangle().fill(OL.line).frame(height: 1) } }
        }
        .buttonStyle(OLRowPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(identifier ?? "", isEnabled: identifier != nil)
    }

    private var name: some View {
        Text(title)
            .font(.callout)
            .foregroundStyle(OL.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var valueText: some View {
        if let value {
            Text(value)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(valueTint ?? OL.muted)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .contentTransition(.numericText())
        }
    }
}

/// The chosen day is the same boundary used by Upcoming and Activity.
private struct WeekStartMenu: View {
    @Binding var selection: Int

    var body: some View {
        let value = AppSettings.weekStartName(selection)
        Menu {
            Picker("Week starts on", selection: $selection) {
                ForEach(AppSettings.weekStartOptions, id: \.self) { day in
                    Text(AppSettings.weekStartName(day)).tag(day)
                }
            }
        } label: {
            HStack(spacing: 12) {
                SettingsGlyph(symbol: "calendar.badge.clock")
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text("Week starts on").foregroundStyle(OL.ink)
                        Spacer(minLength: 8)
                        Text(value).foregroundStyle(OL.muted)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Week starts on").foregroundStyle(OL.ink)
                        Text(value).foregroundStyle(OL.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OL.muted)
            }
            .font(.callout)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(.rect)
            .contentShape(.hoverEffect, OLTaskRowMetrics.cardHighlightShape)
            .overlay(alignment: .top) { Rectangle().fill(OL.line).frame(height: 1) }
        }
        .buttonStyle(OLRowPressStyle())
        .accessibilityLabel("Week starts on")
        .accessibilityValue(value)
        .accessibilityHint("Changes the first day of the week in Upcoming and Activity.")
        .accessibilityIdentifier("settings.weekStart")
        .olHaptic(.selection, trigger: selection)
    }
}

/// A row of Settings with the system's switch, in ink when on.
struct SettingsSwitchLine: View {
    let title: String
    let symbol: String
    var first = true
    var identifier: String?
    @Binding var isOn: Bool

    init(_ title: String, symbol: String, first: Bool = true, identifier: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.symbol = symbol
        self.first = first
        self.identifier = identifier
        _isOn = isOn
    }

    var body: some View {
        HStack(spacing: 12) {
            SettingsGlyph(symbol: symbol)
            Text(title)
                .font(.callout)
                .foregroundStyle(OL.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            OLSwitch(title, isOn: $isOn)
                .accessibilityIdentifier(identifier ?? "", isEnabled: identifier != nil)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .overlay(alignment: .top) { if !first { Rectangle().fill(OL.line).frame(height: 1) } }
    }
}

/// A Settings row's glyph: 18 pt in the secondary grey, in a 22 pt column.
struct SettingsGlyph: View {
    let symbol: String
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 18

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: min(size, 28), weight: .regular))
            .foregroundStyle(OL.muted)
            .frame(width: min(size, 28) + 4)
            .accessibilityHidden(true)
    }
}

/// A neutral glyph tile that scales with its row's text.
struct SettingsTile: View {
    let symbol: String
    var icon: OLIcon?
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 30

    static func symbol(_ symbol: String) -> SettingsTile { SettingsTile(symbol: symbol) }

    var body: some View {
        let side = min(self.side, 44)
        Group {
            if let icon { OLIconView(icon: icon, size: side * 0.6) }
            else { Image(systemName: symbol).font(.system(size: side * 0.5, weight: .semibold)) }
        }
        .foregroundStyle(OL.ink)
        .frame(width: side, height: side)
        .background(OL.sunken, in: RoundedRectangle(cornerRadius: side * 0.27, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// A row of Settings: its tile, the title and its value or control, 52 pt
/// at least; a value too long to sit beside the title goes under it whole,
/// as it does at the accessibility sizes.
struct SettingsRow<Trailing: View>: View {
    let title: String
    let tile: SettingsTile
    var separator: OLSeparator
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: String, tile: SettingsTile, separator: OLSeparator = .none, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.tile = tile
        self.separator = separator
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            tile
            if dynamicTypeSize.isAccessibilitySize {
                stacked(spacing: 8)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        titleLabel
                        trailing
                    }
                    stacked(spacing: 4)
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .overlay(alignment: .top) { OLSeparatorLine(separator: separator) }
    }

    private func stacked(spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            titleLabel
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleLabel: some View {
        Text(title)
            .font(OLFont.rowTitle)
            .foregroundStyle(OL.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The hours the calendar plans work and personal tasks into.
enum PlanHours {
    /// "09–17 · 18–21": each profile's hours when every day it plans shares
    /// them, "varies" when they don't.
    static func summary(_ preferences: CalendarPreferences) -> String {
        [preferences.work, preferences.personal].map(summary).joined(separator: " · ")
    }

    static func summary(_ profile: AvailabilityProfile) -> String {
        let windows = Set(profile.weekly.values.flatMap(\.self))
        guard let window = windows.first else { return "Off" }
        guard windows.count == 1 else { return "Varies" }
        return "\(clock(window.startMinute))–\(clock(window.endMinute))"
    }

    /// "09", or "09:30" off the hour.
    static func clock(_ minute: Int) -> String {
        minute % 60 == 0 ? String(format: "%02d", minute / 60) : String(format: "%02d:%02d", minute / 60, minute % 60)
    }
}

/// Plan hours: when work and personal tasks may be planned, on the days each
/// plans, pushed inside Settings and kept as it's changed, as Settings' other
/// options are. Saved per device, as the Mac keeps its own. It edits each
/// profile's usual hours, the ones most of its days have; days with hours of
/// their own, and breaks, stay as they are, and a time left alone is saved as
/// it was.
struct PlanHoursScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @State private var work = PlanHoursDraft()
    @State private var personal = PlanHoursDraft()
    /// The hours as the page found them, which every change is made from.
    @State private var original: CalendarPreferences?

    var body: some View {
        OLScreen(identifier: PhoneRoute.planHours.screenIdentifier) {
            SettingsPageHeader(title: "Working hours", route: .planHours)
        } content: {
            section("Work", hours: $work)
                .padding(.top, 14)
            section("Personal", hours: $personal)
                .padding(.top, 20)
            Text("Planning puts work tasks in work hours on weekdays, and personal ones in personal hours.")
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.top, 8)
        }
        .onAppear {
            guard original == nil else { return }
            let preferences = env.calendar.preferences
            original = preferences
            work = PlanHoursDraft(preferences.work, default: AvailabilityWindow(startMinute: 9 * 60, endMinute: 17 * 60))
            personal = PlanHoursDraft(preferences.personal, default: AvailabilityWindow(startMinute: 18 * 60, endMinute: 21 * 60))
        }
        .onChange(of: [work.start, work.end, personal.start, personal.end]) { save() }
    }

    private func section(_ title: String, hours: Binding<PlanHoursDraft>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            OLSheetLabel(title)
                .padding(.horizontal, 16)
            SettingsCard {
                row("From", selection: hours.start, first: true)
                row("To", selection: hours.end, first: false)
            }
        }
    }

    private func row(_ title: String, selection: Binding<Date>, first: Bool) -> some View {
        HStack {
            Text(title)
                .font(.callout)
                .foregroundStyle(OL.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            DatePicker(title, selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .overlay(alignment: .top) { if !first { Rectangle().fill(OL.line).frame(height: 1) } }
    }

    private func save() {
        guard let original else { return }
        var preferences = env.calendar.preferences
        preferences.work = work.applied(to: original.work, days: Array(2...6))
        preferences.personal = personal.applied(to: original.personal, days: Array(1...7))
        if preferences != env.calendar.preferences {
            env.calendar.updatePreferences(preferences, now: env.now)
        }
    }
}

/// One profile's usual hours as the sheet edits them.
struct PlanHoursDraft {
    /// The hours most of the profile's days have, or the default when none do.
    private(set) var usual = AvailabilityWindow(startMinute: 9 * 60, endMinute: 17 * 60)
    /// Whether any day plans at all.
    private(set) var plans = false
    var start = Date.now
    var end = Date.now

    init() {}

    init(_ profile: AvailabilityProfile, default fallback: AvailabilityWindow) {
        let windows = profile.weekly.keys.sorted().flatMap { profile.weekly[$0] ?? [] }
        let counts = Dictionary(windows.map { ($0, 1) }, uniquingKeysWith: +)
        // The most common, the earliest in the week on a tie.
        usual = windows.max { counts[$0]! < counts[$1]! || counts[$0]! == counts[$1]! && windows.firstIndex(of: $0)! > windows.firstIndex(of: $1)! }
            ?? fallback
        plans = !windows.isEmpty
        start = Self.date(usual.startMinute)
        // 24:00 shows as the last minute of the day.
        end = Self.date(min(usual.endMinute, 24 * 60 - 1))
    }

    /// The profile with the usual hours changed where it had them, or on
    /// `days` if it planned none. A time left alone keeps its minute, 24:00
    /// included.
    func applied(to profile: AvailabilityProfile, days: [Int]) -> AvailabilityProfile {
        let startChanged = Self.minute(start) != usual.startMinute
        let endChanged = Self.minute(end) != min(usual.endMinute, 24 * 60 - 1)
        guard startChanged || endChanged || !plans else { return profile }
        let startMinute = startChanged ? Self.minute(start) : usual.startMinute
        var endMinute = endChanged ? Self.minute(end) : usual.endMinute
        if endMinute <= startMinute { endMinute = min(24 * 60, startMinute + 15) }
        let window = AvailabilityWindow(startMinute: startMinute, endMinute: endMinute)
        var profile = profile
        if plans {
            for (day, windows) in profile.weekly {
                profile.weekly[day] = windows.map { $0 == usual ? window : $0 }
            }
        } else {
            for day in days { profile.weekly[day] = [window] }
        }
        return profile
    }

    private static func date(_ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0,
                              of: Calendar.current.startOfDay(for: .now)) ?? .now
    }

    private static func minute(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
