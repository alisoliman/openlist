//
//  NextSettingsScreen.swift
//  openlist
//
//  Settings (MacSettings): its own window, a sidebar of panes beside the
//  pane's title and rows. General has the design's six rows; the other
//  panes keep everything else this Mac keeps, in the same language.
//

import AppKit
import SwiftUI

/// Settings' panes, the window's sidebar.
enum NXSettingsTab: String, CaseIterable, Identifiable {
    case general, hours, notifications, labels, agents, data

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .hours: "Hours"
        case .notifications: "Notifications"
        case .labels: "Labels"
        case .agents: "Agents"
        case .data: "Data and sync"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .hours: "clock"
        case .notifications: "bell"
        case .labels: "tag"
        case .agents: "bolt"
        case .data: "cloud"
        }
    }
}

/// Openlist ▸ Settings… (⌘,), and the sidebar's gear: the Mac's own
/// Settings window, 960 by 640, its panes in a sidebar beside the page you
/// were on rather than in place of it.
struct NextSettingsWindow: View {
    @Environment(AppEnvironment.self) private var env
    /// The pane last shown, which the window opens on again.
    @AppStorage("settings.pane", store: ReviewSession.defaults) private var tab: NXSettingsTab = .general
    @Namespace private var well

    var body: some View {
        let style = env.workbench.style
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                // The traffic lights' row.
                Color.clear.frame(height: 30)
                ForEach(NXSettingsTab.allCases) { pane in
                    paneRow(pane, style: style)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 16)
            .padding(.horizontal, 10)
            .frame(width: 220)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Settings")
            NXHairline(NX.ink(0.06), axis: .vertical)
            NextSettingsPane(tab: tab)
                .id(tab)
                // Sections change without jumping: the pane cross-fades.
                .transition(.opacity)
        }
        .animation(NXMotion.fade, value: tab)
        .frame(width: 960, height: 640)
        .background(NX.settingsWindow)
        .ignoresSafeArea()
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .background { NXSettingsWindowChrome() }
        .environment(\.nextStyle, style)
        .tint(style.controlTint)
        // A list's Edit Hours in Settings… opens on its hours; the snapshot
        // notice's Show in Settings on the backups.
        .onChange(of: env.workbench.settingsHours, initial: true) { _, category in
            if category != nil { tab = .hours }
        }
        .onChange(of: env.libraryMaintenance?.revealsSnapshotSetting, initial: true) { _, reveals in
            if reveals == true { tab = .data }
        }
        .onChange(of: env.workbench.settingsPane, initial: true) { _, pane in
            guard let pane else { return }
            tab = pane
            env.workbench.settingsPane = nil
        }
    }

    /// A pane in the sidebar: 34pt, its symbol and name, the one chosen on
    /// the ink's 12% well, which slides from row to row.
    private func paneRow(_ pane: NXSettingsTab, style: NextStyle) -> some View {
        let on = pane == tab
        return Button { tab = pane } label: {
            HStack(spacing: 10) {
                Image(systemName: pane.symbol).font(.system(size: NXGlyph.row))
                    .foregroundStyle(on ? NX.ink : NX.textSecondary)
                    .frame(width: 18)
                Text(pane.title).font(.system(size: NXType.body, weight: on ? .semibold : .regular)).foregroundStyle(NX.ink)
                Spacer(minLength: 0)
            }
            .frame(height: 34)
            .padding(.horizontal, 10)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(NX.chosenFill)
                        .matchedGeometryEffect(id: "pane", in: well)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(NXPressable(.well(9)))
        .animation(NXMotion.state(style), value: tab)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}

/// The window without its title bar: its traffic lights sit over the
/// sidebar, as the design draws them.
private struct NXSettingsWindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.toolbar = nil
            window.isMovableByWindowBackground = true
        }
    }
}

extension NX {
    /// The Settings window: white at 70% over the ground, as the design's
    /// glass window; the panels' #0E0F12 in dark mode.
    static let settingsWindow = dynamic(light: 0xFAF9F8, dark: 0x0E0F12, increasedLight: 0xFFFFFF, increasedDark: 0x16171B)
}

/// One of Settings' panes: its title and rows, scrolling in the pane.
struct NextSettingsPane: View {
    let tab: NXSettingsTab

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(tab.title)
                    .font(.system(size: NXType.display, weight: .bold))
                    .kerning(-NXType.display * 0.02)
                    .foregroundStyle(NX.ink)
                    .accessibilityAddTraits(.isHeader)
                NXSettingsGroups(tabs: [tab])
                    .padding(.top, 20)
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(.horizontal, 40)
            .padding(.top, 28)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
        .modifier(NXSettingsReveal())
    }
}

/// Settings as a page in the main window, every pane in turn, for the
/// checks that open the route with no Settings window to open.
struct NextSettingsScreen: View {
    var body: some View {
        NXPage {
            NXScreenHeader(tile: .icon("gearshape.fill"), title: "Settings", subtitle: "Preferences for this Mac")
            NXSettingsGroups(tabs: NXSettingsTab.allCases)
                .frame(maxWidth: 640, alignment: .leading)
                .padding(.top, 20)
        }
        .modifier(NXSettingsReveal())
    }
}

/// The groups of the panes asked for.
private struct NXSettingsGroups: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let tabs: [NXSettingsTab]
    /// The row whose details are open beneath it.
    @State private var expanded: NXSettingsDetail?

    var body: some View {
        @Bindable var settings = env.settings
        VStack(alignment: .leading, spacing: 0) {
            if tabs.contains(.general) {
                // The design's General: nothing that only mirrors the system.
                NXSettingsGroup(title: tabs.count > 1 ? "General" : "") {
                    NXSettingRow(label: "Appearance", hint: "") {
                        NXAppearanceSegments(selection: $settings.appearance)
                    }
                    NXQuickCaptureSetting()
                    NXVoiceShortcutSetting()
                    NXSettingToggle(label: "Save spoken tasks without review", hint: "",
                                    isOn: Binding(get: { settings.afterVoiceCapture == .saveAutomatically },
                                                  set: { settings.afterVoiceCapture = $0 ? .saveAutomatically : .reviewBeforeSaving }))
                        .accessibilityIdentifier("settings.afterVoiceCapture")
                    NXSettingToggle(label: "Show in menu bar", hint: "", isOn: $settings.showsMenuBarExtra)
                    NXSettingToggle(label: "Show tasks in Spotlight and Siri",
                                    hint: "Indexed on this Mac only. Turn off to keep tasks out of system search",
                                    isOn: $settings.indexesTasksInSpotlight)
                }
                NXSettingsGroup(title: "Tasks") {
                    NXSettingMenu(label: "New tasks go to", hint: "Today makes an undated capture due today",
                                  value: settings.defaultDestination.title,
                                  entries: nxChoices(AppSettings.DefaultDestination.allCases, selection: $settings.defaultDestination,
                                                     title: \.title))
                    NXSettingToggle(label: "Read dates from what you type",
                                    hint: "“call mum tomorrow at 6pm” sets the day and trims the phrase from the task",
                                    isOn: $settings.parsesNaturalLanguageDates)
                    NXSettingToggle(label: "Show completed tasks", hint: "Lists and Today show what's done in place",
                                    isOn: $settings.showsCompletedTasks)
                    NXSettingToggle(label: "Confirm before deleting a list", hint: "Asks before a list and everything in it is deleted",
                                    isOn: $settings.confirmsBeforeDeletingLists)
                    NXSettingToggle(label: "Dock badge", hint: "Today's count on the Dock icon", isOn: $settings.showsDockBadge)
                }
                NXSettingsGroup(title: "Display") {
                    NXSettingMenu(label: "Density", hint: "Row spacing in lists", value: settings.density.title,
                                  entries: nxChoices(NextDensity.allCases, selection: $settings.density, title: \.title))
                    NXSettingToggle(label: "Serif titles", hint: "Older screens' titles in Instrument Serif", isOn: $settings.serifTitles)
                    NXSettingMenu(label: "Tasks filter", hint: "Type a query, or build a sentence from pills",
                                  value: settings.tasksFilterStyle.title,
                                  entries: nxChoices(TasksFilterStyle.allCases, selection: $settings.tasksFilterStyle, title: \.title))
                    NXSettingMenu(label: "Motion", hint: "How lively completions, filing and transitions feel",
                                  value: settings.motion.title,
                                  entries: nxChoices(NextMotion.allCases, selection: $settings.motion, title: \.title))
                    NXSettingMenu(label: "Undo window", hint: "How long a finished task stays in place",
                                  value: "\(settings.undoDwellSeconds) s",
                                  entries: nxChoices([2, 3, 5, 8], selection: $settings.undoDwellSeconds) { "\($0) seconds" })
                }
            }
            if tabs.contains(.hours) {
                // A list's Edit Hours in Settings… lands on its hours, open and in view.
                ScrollViewReader { proxy in
                    NXSettingsGroup(title: tabs.count > 1 ? "Hours" : "") {
                        let preferences = env.calendar.preferences
                        ForEach(AvailabilityCategory.allCases) { category in
                            let detail = NXSettingsDetail.hours(category)
                            NXSettingValue(label: "\(category.title) hours",
                                           hint: "Plan places \(category.title.lowercased()) tasks inside these hours",
                                           value: NXHours.summary(preferences.profile(for: category), calendar: settings.calendar),
                                           isExpanded: expanded == detail) { toggle(detail) }
                                .id(detail)
                            if expanded == detail { NXHoursEditor(category: category) }
                        }
                        NXSettingMenu(label: "Week starts on", hint: "Calendar and Activity", value: weekStartTitle,
                                      entries: nxChoices([0, 1, 2, 7], selection: $settings.firstWeekday) { weekday in
                                          switch weekday {
                                          case 1: "Sunday"
                                          case 2: "Monday"
                                          case 7: "Saturday"
                                          default: "As the Mac's region"
                                          }
                                      })
                        NXSettingMenu(label: "Default estimate", hint: "For tasks without their own",
                                      value: Self.estimate(env.workbench.defaultEstimate),
                                      entries: nxChoices(nxPresets([15, 30, 45, 60, 90], including: env.workbench.defaultEstimate),
                                                         selection: defaultEstimate, title: Self.estimate),
                                      custom: customEstimate)
                    }
                    .onChange(of: env.workbench.settingsHours, initial: true) { _, category in
                        guard let category else { return }
                        env.workbench.settingsHours = nil
                        expanded = .hours(category)
                        // Once the hours have laid out under their row.
                        DispatchQueue.main.async {
                            withAnimation(NXMotion.panel(style)) { proxy.scrollTo(NXSettingsDetail.hours(category), anchor: .top) }
                        }
                    }
                }
                NXPlanningSettings()
            }
            if tabs.contains(.notifications) {
                NXNotificationSettings()
            }
            if tabs.contains(.labels) {
                NXLabelSettings()
            }
            if tabs.contains(.agents) {
                NXAgentSettings()
            }
            if tabs.contains(.data) {
                NXSettingsGroup(title: "iCloud and backups") {
                    let sync = env.sync.state
                    // "Last synced …" keeps up while the page stays open, as Trash's times do.
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        NXSettingValue(label: "iCloud sync", hint: syncHint(sync, now: context.now), value: syncValue(sync),
                                       isExpanded: expanded == .iCloud) { toggle(.iCloud) }
                    }
                    if expanded == .iCloud { NXICloudDetails() }
                    if let maintenance = env.libraryMaintenance {
                        let daily = settings.takesDailySnapshots
                        NXSettingMenu(label: "Back up library",
                                      hint: maintenance.snapshotError
                                          ?? (daily ? "Keeps \(LibrarySnapshots.retained) daily snapshots" : "Daily snapshots are off"),
                                      isError: maintenance.snapshotError != nil,
                                      value: daily ? "Daily" : "Off",
                                      entries: nxChoices([true, false], selection: $settings.takesDailySnapshots) { $0 ? "Daily" : "Off" } + [
                                          .divider,
                                          // A one-off failure: the window's notices say it, not Data's row below.
                                          .command("Show Snapshots in Finder") {
                                              do { try maintenance.showSnapshots() } catch {
                                                  env.workbench.reportFailure(error.localizedDescription)
                                              }
                                          },
                                      ])
                            .onChange(of: settings.takesDailySnapshots) { _, daily in
                                if daily { Task { await maintenance.snapshotIfDue() } }
                            }
                    }
                }
                .id(NXSettingsReveal.library)
                NXDataSettings()
            }
        }
        .animation(NXMotion.state(style), value: expanded)
    }

    private func toggle(_ detail: NXSettingsDetail) {
        expanded = expanded == detail ? nil : detail
    }

    /// Planning's estimate for tasks without their own.
    private var defaultEstimate: Binding<Int> {
        Binding(get: { env.workbench.defaultEstimate }, set: { minutes in
            var updated = env.calendar.preferences
            updated.defaultEstimateMinutes = Double(minutes)
            env.calendar.updatePreferences(updated)
        })
    }

    /// Any whole number of minutes up to a day. Planning in the window treats
    /// less than 5 as 5, so that's the least that can be typed.
    private var customEstimate: NXCustomValue {
        NXCustomValue(label: "Default estimate in minutes", placeholder: "Minutes",
                      initial: "\(env.workbench.defaultEstimate)", unit: "min") { text in
            guard let minutes = Int(text.trimmingCharacters(in: .whitespaces)), (5...1440).contains(minutes) else { return false }
            defaultEstimate.wrappedValue = minutes
            return true
        }
    }

    /// "30 min", "1 h", "1 h 30 min": the design's roomy form for an estimate.
    private static func estimate(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        guard hours > 0 else { return "\(minutes) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    private var weekStartTitle: String {
        switch env.settings.firstWeekday {
        case 1: "Sunday"
        case 2: "Monday"
        case 7: "Saturday"
        default: "As the Mac's region (\(Calendar.current.weekdaySymbols[Calendar.current.firstWeekday - 1]))"
        }
    }

    private func syncValue(_ state: ICloudSyncState) -> String {
        guard state.isEnabled else { return "Off" }
        if state.hasProblem { return "Needs attention" }
        if case .available = state.account {
            return state.title == "Syncing with iCloud" ? "Syncing…" : "Up to date"
        }
        return state.title
    }

    private func syncHint(_ state: ICloudSyncState, now: Date) -> String {
        guard state.isEnabled, case .available = state.account, !state.hasProblem else { return state.title }
        let last = [state.lastUpload, state.lastDownload].compactMap { $0 }.max()
        return last.map { "Last synced \(NXFormat.relative($0, now: now))" } ?? "Syncs privately through your Apple Account"
    }
}

/// Light, Dark and Auto, the design's segments: the one chosen on white
/// with a shadow, sliding to the next.
private struct NXAppearanceSegments: View {
    @Environment(\.nextStyle) private var style
    @Binding var selection: AppSettings.Appearance
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 2) {
            ForEach([AppSettings.Appearance.light, .dark, .system], id: \.self) { option in
                let on = option == selection
                Button { selection = option } label: {
                    Text(option == .system ? "Auto" : option.title)
                        .font(.system(size: NXType.callout, weight: on ? .semibold : .medium))
                        .foregroundStyle(NX.ink)
                        .frame(height: 26)
                        .padding(.horizontal, 12)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(NX.segmentThumb)
                                    .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(NXPressable())
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(NXMotion.state(style), value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Appearance")
    }
}

extension NX {
    /// A segmented control's chosen segment: white, a raised grey in dark mode.
    static let segmentThumb = dynamic(light: 0xFFFFFF, dark: 0x3A3B41, increasedLight: 0xFFFFFF, increasedDark: 0x4A4B51)
}

/// A shortcut as the design's key cap: 28pt on a well, 600 13.
struct NXKeyCap: View {
    let text: String
    var dimmed = false

    var body: some View {
        Text(text)
            .font(.system(size: NXType.body, weight: .semibold))
            .foregroundStyle(dimmed ? NX.textSecondary : NX.ink)
            .lineLimit(1)
            .frame(height: 28)
            .padding(.horizontal, 10)
            .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Quick capture "From any app": its key cap, which turns the shortcut on
/// and off; on but not registered, it says why.
private struct NXQuickCaptureSetting: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        @Bindable var settings = env.settings
        let failure = settings.quickCaptureHotKeyEnabled ? QuickCaptureHotKey.shared.failure : nil
        let key = CaptureShortcut.typedQuickAdd.display
        NXSettingRow(label: "Quick capture", hint: Self.hint(failure), hintColor: failure != nil ? NX.redText : NX.textSecondary) {
            Menu {
                Toggle("On", isOn: $settings.quickCaptureHotKeyEnabled)
            } label: {
                NXKeyCap(text: settings.quickCaptureHotKeyEnabled ? key : "Off", dimmed: !settings.quickCaptureHotKeyEnabled)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(NXPressable(.dim))
            .fixedSize()
            .help(settings.quickCaptureHotKeyEnabled ? "\(key) opens capture over any app" : "Off")
            .accessibilityLabel("Quick capture shortcut")
            .accessibilityValue(settings.quickCaptureHotKeyEnabled ? key : "Off")
        }
        .onChange(of: settings.quickCaptureHotKeyEnabled) { _, enabled in
            if enabled { QuickCaptureHotKey.shared.register() } else { QuickCaptureHotKey.shared.unregister() }
        }
    }

    /// The design's "From any app", or why the key does nothing.
    private static func hint(_ failure: QuickCaptureHotKey.Failure?) -> String {
        let key = CaptureShortcut.typedQuickAdd.display
        switch failure {
        case nil: return "From any app"
        case .taken: return "\(key) is in use by another app. Free it there, then turn this off and on again."
        case .failed: return "\(key) could not be turned on. Turn this off and on again to retry."
        case let .invalid(reason): return reason.message
        }
    }
}

/// Rows whose details open beneath them.
private enum NXSettingsDetail: Hashable {
    case hours(AvailabilityCategory)
    case iCloud
}

/// Brings the Library group into view as Settings opens from the snapshot
/// notice's Show in Settings, its snapshot row saying what failed.
private struct NXSettingsReveal: ViewModifier {
    static let library = "settings.library"
    @Environment(AppEnvironment.self) private var env

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.task(id: env.libraryMaintenance?.revealsSnapshotSetting) {
                guard let maintenance = env.libraryMaintenance, maintenance.revealsSnapshotSetting else { return }
                maintenance.revealsSnapshotSetting = false
                // Once the page has laid out, as a list's reveal waits for it.
                await Task.yield()
                proxy.scrollTo(Self.library, anchor: .top)
            }
        }
    }
}

/// "Mon–Fri 09:00–17:00" for a weekly availability profile.
enum NXHours {
    static func summary(_ profile: AvailabilityProfile, calendar: Calendar) -> String {
        let days = weekdays(calendar)
        let active = days.filter { !(profile.weekly[$0] ?? []).isEmpty }
        guard let first = active.first, let windows = profile.weekly[first] else { return "Off" }
        let times = windows.map { "\(clock($0.startMinute))–\(clock($0.endMinute))" }.joined(separator: ", ")
        guard active.allSatisfy({ profile.weekly[$0] == windows }) else { return "Varies by day" }
        let symbols = calendar.shortWeekdaySymbols
        let positions = active.compactMap { days.firstIndex(of: $0) }
        let span: String
        if active.count == 7 {
            span = "Every day"
        } else if let low = positions.first, let high = positions.last, high - low + 1 == positions.count, positions.count > 2 {
            span = "\(symbols[days[low] - 1])–\(symbols[days[high] - 1])"
        } else {
            span = active.map { symbols[$0 - 1] }.joined(separator: ", ")
        }
        return "\(span) \(times)"
    }

    /// "09:00", and "24:00" for the end of the day.
    static func clock(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60 % 24 + (minute == 1440 ? 24 : 0), minute % 60)
    }

    /// The days of the week in the order `calendar` starts them, as weekday numbers.
    static func weekdays(_ calendar: Calendar) -> [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }

    /// A typed time as minutes after midnight: "8:50", "08.50", "0850" or
    /// "8". "24:00" is the end of the day.
    static func minute(from text: String) -> Int? {
        let typed = text.trimmingCharacters(in: .whitespaces)
        let parts = typed.split { $0 == ":" || $0 == "." }.map(String.init)
        let hour: Int?, minute: Int?
        if parts.count == 2, parts[1].count == 2 {
            (hour, minute) = (Int(parts[0]), Int(parts[1]))
        } else if (1...4).contains(typed.count), typed.allSatisfy({ $0.isASCII && $0.isNumber }) {
            (hour, minute) = typed.count <= 2 ? (Int(typed), 0) : (Int(typed.dropLast(2)), Int(typed.suffix(2)))
        } else {
            return nil
        }
        guard let hour, let minute, (0...24).contains(hour), (0...59).contains(minute), hour * 60 + minute <= 1440 else { return nil }
        return hour * 60 + minute
    }
}

/// The presets, with `value` among them in order when it isn't one, so a
/// value set elsewhere still shows as the current choice.
func nxPresets(_ presets: [Int], including value: Int) -> [Int] {
    presets.contains(value) ? presets : (presets + [value]).sorted()
}

// MARK: - Groups and rows

/// A group of settings rows (MacSettings): an optional 600 12 label, then
/// rows parted by hairlines, the first under one too, straight on the window.
struct NXSettingsGroup<Content: View>: View {
    let title: String
    /// A note under the rows, in the hints' type.
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !title.isEmpty {
                Text(title)
                    .font(.system(size: NXType.callout, weight: .semibold))
                    .foregroundStyle(NX.textSecondary)
                    .padding(.top, 26)
                    .padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in row }
                }
            }
            .buttonStyle(NXSettingButtonStyle())
            if let footer {
                let leading = NXSettingType.hintLeading
                Text(footer)
                    .font(.system(size: NXType.callout))
                    .lineSpacing(leading)
                    .foregroundStyle(NX.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, leading / 2)
                    .padding(.top, 10)
            }
        }
    }
}

/// One line of settings: at least 52pt, a hairline above it.
struct NXSettingLine<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        HStack(spacing: 16) { content }
            .environment(\.nxSettingLineTints, true)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .overlay(alignment: .top) {
                Rectangle().fill(NX.ink(0.06)).frame(height: 1 / displayScale)
            }
            .contentShape(Rectangle())
    }
}

private struct NXSettingLineTintsKey: EnvironmentKey {
    static let defaultValue = false
}

private struct NXSettingLineDividesKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// Set within a settings line, whose own hover tint stands for its pills'
    /// and buttons', as the design's row does for its value pill.
    var nxSettingLineTints: Bool {
        get { self[NXSettingLineTintsKey.self] }
        set { self[NXSettingLineTintsKey.self] = newValue }
    }

    /// Whether a settings line draws the hairline above it: not the card's
    /// first, whose top is the card's edge.
    var nxSettingLineDivides: Bool {
        get { self[NXSettingLineDividesKey.self] }
        set { self[NXSettingLineDividesKey.self] = newValue }
    }
}

/// The settings type, a 400 14 label over a 400 12/1.35 hint, over
/// SwiftUI's lines: the extra leading goes between lines and, halved,
/// above the first and below the last, as CSS places it.
private enum NXSettingType {
    static let labelLeading = max(0, NXType.subhead * 1.25 - NX.lineHeight(NXType.subhead))
    static let hintLeading = max(0, NXType.callout * 1.35 - NX.lineHeight(NXType.callout))
}

/// A label and its hint, with the row's control on the trailing edge.
struct NXSettingRow<Accessory: View>: View {
    let label: String
    let hint: String
    var hintColor = NX.textSecondary
    /// Lets the hint be selected and copied, for errors and addresses.
    var selectable = false
    @ViewBuilder var accessory: Accessory

    var body: some View {
        NXSettingLine {
            NXSettingRowLayout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.system(size: NXType.subhead)).lineSpacing(NXSettingType.labelLeading).foregroundStyle(NX.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, NXSettingType.labelLeading / 2)
                    if !hint.isEmpty {
                        let text = Text(hint).font(.system(size: NXType.callout)).lineSpacing(NXSettingType.hintLeading).foregroundStyle(hintColor)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, NXSettingType.hintLeading / 2)
                        if selectable { text.textSelection(.enabled) } else { text }
                    }
                }
                HStack(spacing: 6) { accessory }
            }
        }
    }
}

/// The label beside its control, as the design lays a row out, or the
/// control beneath the label when a narrow window leaves the label too little
/// room beside a wide control.
private struct NXSettingRowLayout: Layout {
    var spacing: CGFloat = 12
    var minimumTextWidth: CGFloat = 170

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (text, accessory, sideBySide) = measure(proposal.width, subviews)
        let width = proposal.width ?? (text.width + (sideBySide ? spacing + accessory.width : 0))
        let height = sideBySide ? max(text.height, accessory.height) : text.height + (accessory == .zero ? 0 : 8 + accessory.height)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let first = subviews.first else { return }
        let (text, accessory, sideBySide) = measure(bounds.width, subviews)
        if sideBySide {
            first.place(at: CGPoint(x: bounds.minX, y: bounds.midY - text.height / 2),
                        proposal: ProposedViewSize(width: text.width, height: text.height))
            if subviews.count > 1 {
                subviews[1].place(at: CGPoint(x: bounds.maxX - accessory.width, y: bounds.midY - accessory.height / 2),
                                  proposal: ProposedViewSize(accessory))
            }
        } else {
            first.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: text.height))
            if subviews.count > 1 {
                subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + text.height + 8), proposal: ProposedViewSize(accessory))
            }
        }
    }

    /// The text's and control's sizes, and whether they share the line.
    private func measure(_ width: CGFloat?, _ subviews: Subviews) -> (CGSize, CGSize, Bool) {
        guard let first = subviews.first else { return (.zero, .zero, true) }
        let accessory = subviews.count > 1 ? subviews[1].sizeThatFits(.unspecified) : .zero
        let gap = accessory.width > 0 ? spacing : 0
        guard let width, width.isFinite else {
            return (first.sizeThatFits(.unspecified), accessory, true)
        }
        let textWidth = width - accessory.width - gap
        if textWidth >= min(minimumTextWidth, first.sizeThatFits(.unspecified).width) {
            return (first.sizeThatFits(ProposedViewSize(width: max(0, textWidth), height: nil)), accessory, true)
        }
        return (first.sizeThatFits(ProposedViewSize(width: width, height: nil)), accessory, false)
    }
}

extension NXSettingRow where Accessory == EmptyView {
    init(label: String, hint: String, hintColor: Color = NX.textSecondary, selectable: Bool = false) {
        self.init(label: label, hint: hint, hintColor: hintColor, selectable: selectable) { EmptyView() }
    }
}

struct NXSettingToggle: View {
    @Environment(\.isEnabled) private var isEnabled
    let label: String
    let hint: String
    /// Shows the hint as a failure, like a hot key another app holds.
    var isError = false
    @Binding var isOn: Bool

    var body: some View {
        // The system's switch, in the ink (PLAN.md: Toggles).
        NXSettingRow(label: label, hint: hint, hintColor: isError ? NX.redText : NX.textSecondary) {
            Toggle(label, isOn: $isOn)
                .toggleStyle(.switch)
                .tint(NX.ink)
                .labelsHidden()
        }
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityElement(children: .ignore)
        .accessibilityRepresentation { Toggle(label, isOn: $isOn).accessibilityHint(hint) }
    }
}

/// The design's value pill: `500 12px/1`, `6px 9px`, radius 7 on ink 0.05.
/// In a settings line it has no hover of its own, as the design's: the line
/// tints instead. Elsewhere, as in a details panel or a popover, it darkens.
/// What it does shows at its end, as AppKit's controls show it: a pop-up
/// menu's up-and-down chevrons, or details' chevron that turns as they open.
struct NXValuePill: View {
    @Environment(\.nxSettingLineTints) private var lineTints
    let text: String
    var swatch: Color?
    /// Shows a chevron that turns up while the row's details are open.
    var isExpanded: Bool?
    /// Pops up a menu of values, as a pop-up button does.
    var popsUp = false
    var monospacedDigits = false
    var hovering = false

    /// Where the text starts, from the pill's leading edge: its padding, then
    /// the swatch and its gap.
    static func textInset(hasSwatch: Bool) -> CGFloat { hasSwatch ? 9 + 9 + 6 : 9 }

    var body: some View {
        HStack(spacing: 6) {
            if let swatch { Circle().fill(swatch).frame(width: 9, height: 9) }
            Text(text).monospacedDigit(monospacedDigits)
            if let isExpanded {
                Image(systemName: "chevron.down")
                    .font(.system(size: NXGlyph.disclosure, weight: .bold))
                    .foregroundStyle(NX.ink(0.4))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            } else if popsUp {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: NXGlyph.disclosure, weight: .bold))
                    .foregroundStyle(NX.ink(0.4))
                    .accessibilityHidden(true)
            }
        }
        // The design's `12px/1` line box, so the pill is 24pt tall.
        .frame(height: 12)
        .font(.system(size: NXType.callout, weight: .medium))
        .foregroundStyle(NX.textSecondary)
        .lineLimit(1)
        .padding(.vertical, 6)
        .padding(.horizontal, 9)
        .background(NX.ink(hovering && !lineTints ? 0.09 : 0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

private extension Text {
    func monospacedDigit(_ enabled: Bool) -> Text { enabled ? monospacedDigit() : self }
}

/// A value a row only reports, like a server's state: the pill's type with
/// no pill, so it isn't taken for something to press.
struct NXSettingStatus: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: NXType.callout, weight: .medium))
            .foregroundStyle(NX.textSecondary)
            .lineLimit(1)
    }
}

struct NXSettingValue: View {
    let label: String
    let hint: String
    let value: String
    /// Set when the row opens details beneath it rather than acting.
    var isExpanded: Bool?
    let action: () -> Void

    var body: some View {
        NXSettingRow(label: label, hint: hint) {
            Button(action: action) { NXValuePill(text: value, isExpanded: isExpanded) }
                .buttonStyle(NXBareButtonStyle())
        }
        .onTapGesture(perform: action)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isExpanded.map { "\(value), \($0 ? "expanded" : "collapsed")" } ?? value)
        .accessibilityAction { action() }
    }
}

/// Details that open beneath a row, on the design's inset panel.
struct NXSettingDetail<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.vertical, 4)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NX.inspector, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(NXHairlineBorder(RoundedRectangle(cornerRadius: 10, style: .continuous), NX.border))
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
            .transition(.opacity)
    }
}

// MARK: - Buttons and fields

/// A settings action drawn as the row's value pill, and like it darker on
/// hover only outside a settings line. The fill changes at once, with no
/// pressed dim, as the other Next buttons' do. A destructive button is red.
struct NXSettingButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Pill(configuration: configuration)
    }

    private struct Pill: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.nxSettingLineTints) private var lineTints
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            let destructive = configuration.role == .destructive
            let active = (hovering || configuration.isPressed) && isEnabled && !lineTints
            configuration.label
                .frame(height: 12)
                .font(.system(size: NXType.callout, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(destructive ? NX.redText : active ? NX.ink : NX.textSecondary)
                .padding(.vertical, 6)
                .padding(.horizontal, 9)
                .background(destructive ? NX.red.opacity(active ? 0.16 : 0.1) : NX.ink(active ? 0.09 : 0.05),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .opacity(isEnabled ? 1 : 0.45)
                .fixedSize()
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

/// A control drawn only as its label, like a value pill or a swatch, which
/// shows its own hover and disabled look. As a button, Tab reaches it with
/// keyboard navigation on and Space presses it; its focus ring follows `radius`.
struct NXBareButtonStyle: ButtonStyle {
    var radius: CGFloat = 7

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: radius, style: .continuous))
            // The shared press, as every custom tappable's (NXMotion).
            .nxPress(configuration.isPressed)
    }
}

/// A short value typed into a pill, like a port or a new label's name.
struct NXSettingField: View {
    @Environment(\.nextStyle) private var style
    let placeholder: String
    @Binding var text: String
    var width: CGFloat?
    var monospaced = false
    var onSubmit: () -> Void = {}
    /// What VoiceOver calls the field, when the placeholder says too little.
    var label: String?
    /// Takes focus as it appears, like a value typed in place of a pill.
    var focusesOnAppear = false
    /// Runs when focus leaves the field.
    var onBlur: (() -> Void)?
    /// Runs on Escape.
    var onCancel: (() -> Void)?
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(monospaced ? .system(size: NXType.callout).monospacedDigit() : .system(size: NXType.body))
            .foregroundStyle(NX.ink)
            .focused($focused)
            .onSubmit(onSubmit)
            .onExitCommand(perform: onCancel)
            // Focus once the field is on screen; set as it's inserted, it can miss.
            .onAppear { if focusesOnAppear { DispatchQueue.main.async { focused = true } } }
            .onChange(of: focused) { _, isFocused in if !isFocused { onBlur?() } }
            .padding(.vertical, 5)
            .padding(.horizontal, 9)
            .frame(width: width)
            .background(NX.ink(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(focused ? style.focusRing : .clear, lineWidth: 2))
            .accessibilityLabel(label ?? placeholder)
    }
}

/// A value a menu doesn't list, offered as its "Custom…" entry and typed in
/// place of the pill.
struct NXCustomValue {
    /// What VoiceOver calls the field.
    let label: String
    let placeholder: String
    /// The field's text as it opens: the current value.
    let initial: String
    /// Shown after the field, like "min".
    var unit: String?
    var width: CGFloat = 56
    var monospaced = false
    /// Sets the value from the typed text; false when the text isn't one.
    let commit: (String) -> Bool
}

/// A "Custom…" value being typed under a view, which a sheet's default
/// button sets before it acts: Return there, or a click on it, would
/// otherwise act on the value the pill had.
struct NXPendingCustomValue: Equatable {
    let id: UUID
    /// Sets the value typed so far and puts the pill back; false when the
    /// text isn't one.
    let commit: () -> Bool

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

struct NXPendingCustomValueKey: PreferenceKey {
    static var defaultValue: NXPendingCustomValue? { nil }
    static func reduce(value: inout NXPendingCustomValue?, nextValue: () -> NXPendingCustomValue?) {
        value = value ?? nextValue()
    }
}

/// The field a "Custom…" entry opens in place of its pill. Return sets the
/// value, or beeps when the text isn't one; leaving the field sets a valid
/// value and closes it; Escape puts the pill back as it was.
private struct NXCustomValueField: View {
    let custom: NXCustomValue
    /// The text being typed; nil puts the pill back.
    @Binding var text: String?
    @State private var id = UUID()

    var body: some View {
        HStack(spacing: 5) {
            NXSettingField(placeholder: custom.placeholder, text: Binding(get: { text ?? "" }, set: { text = $0 }),
                           width: custom.width, monospaced: custom.monospaced, onSubmit: submit, label: custom.label,
                           focusesOnAppear: true, onBlur: finish, onCancel: { text = nil })
            if let unit = custom.unit {
                Text(unit).font(.system(size: NXType.callout, weight: .medium)).foregroundStyle(NX.textTertiary)
            }
        }
        .preference(key: NXPendingCustomValueKey.self, value: NXPendingCustomValue(id: id, commit: commit))
    }

    private func submit() {
        if !commit() { NSSound.beep() }
    }

    private func commit() -> Bool {
        guard let typed = text else { return true }
        guard custom.commit(typed) else { return false }
        text = nil
        return true
    }

    private func finish() {
        guard let typed = text else { return }
        _ = custom.commit(typed)
        text = nil
    }
}

// MARK: - Menus

/// One line in a setting's pop-up menu.
enum NXMenuEntry {
    /// A value to pick; the current one is checked and opens over the pill.
    /// A `swatch` is a label colour, drawn as the label's mark.
    case choice(String, isSelected: Bool, swatch: Color? = nil, action: () -> Void)
    case command(String, isEnabled: Bool = true, action: () -> Void)
    case divider
}

/// A choice for each value, checked for the one `selection` holds.
func nxChoices<Value: Hashable>(_ values: [Value], selection: Binding<Value>,
                                title: (Value) -> String) -> [NXMenuEntry] {
    values.map { value in
        .choice(title(value), isSelected: selection.wrappedValue == value) { selection.wrappedValue = value }
    }
}

/// A row whose value pill pops up a menu, the way a pop-up button does:
/// the current choice opens over the pill. Pressing anywhere on the row opens
/// it, and so does Space once Tab has reached the pill.
struct NXSettingMenu: View {
    let label: String
    let hint: String
    /// Shows the hint as a failure, like a backup that could not be written.
    var isError = false
    let value: String
    var swatch: Color?
    let entries: [NXMenuEntry]
    /// Adds "Custom…", for a value the menu doesn't list.
    var custom: NXCustomValue?
    @State private var anchor = NXMenuAnchor()
    /// The custom value being typed in place of the pill.
    @State private var customText: String?

    var body: some View {
        let hintColor = isError ? NX.redText : NX.textTertiary
        if let custom, customText != nil {
            NXSettingRow(label: label, hint: hint, hintColor: hintColor) {
                NXCustomValueField(custom: custom, text: $customText)
            }
        } else {
            NXSettingRow(label: label, hint: hint, hintColor: hintColor) {
                Button(action: popUp) { NXValuePill(text: value, swatch: swatch, popsUp: true) }
                    .buttonStyle(NXBareButtonStyle())
                    .background { NXMenuAnchorView(anchor: anchor) }
            }
            .overlay { NXMenuPress(action: popUp) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { popUp() }
        }
    }

    private func popUp() {
        let more: [NXMenuEntry] = custom.map { custom in [.divider, .command("Custom…") { customText = custom.initial }] } ?? []
        anchor.popUp(entries + more, titleInset: NXValuePill.textInset(hasSwatch: swatch != nil))
    }
}

/// A value pill on its own that pops up its menu, like a time in the hours
/// editor. Space opens it too, once Tab has reached it.
struct NXPopUpPill: View {
    @Environment(\.isEnabled) private var isEnabled
    let value: String
    /// What VoiceOver calls the pill; it reads the value after it.
    let label: String
    var swatch: Color?
    var monospacedDigits = false
    /// Lets the pill shrink, truncating its text, rather than overflow a
    /// narrow row.
    var truncates = false
    /// Adds "Custom…", for a value the menu doesn't list.
    var custom: NXCustomValue?
    let entries: [NXMenuEntry]
    @State private var anchor = NXMenuAnchor()
    @State private var hovering = false
    /// The custom value being typed in place of the pill.
    @State private var customText: String?

    var body: some View {
        if let custom, customText != nil {
            NXCustomValueField(custom: custom, text: $customText)
        } else {
            Button(action: popUp) {
                NXValuePill(text: value, swatch: swatch, popsUp: true, monospacedDigits: monospacedDigits,
                            hovering: hovering && isEnabled)
            }
            .buttonStyle(NXBareButtonStyle())
            .background { NXMenuAnchorView(anchor: anchor) }
            .overlay { NXMenuPress(action: popUp) }
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { hovering = $0 }
            .fixedSize(horizontal: !truncates, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(value)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { popUp() }
        }
    }

    private func popUp() {
        guard isEnabled else { return }
        let more: [NXMenuEntry] = custom.map { custom in [.divider, .command("Custom…") { customText = custom.initial }] } ?? []
        anchor.popUp(entries + more, titleInset: NXValuePill.textInset(hasSwatch: swatch != nil))
    }
}

/// Pops an AppKit menu from the view it's attached to.
@MainActor
final class NXMenuAnchor: NSObject {
    weak var view: NSView?
    /// The open menu's actions, by item tag.
    private var actions: [() -> Void] = []

    /// `titleInset` is where the pill's text starts, from its leading edge.
    /// `dropsDown` opens the menu below the view even when it has a current
    /// choice, for anchors with no title to line it up with.
    func popUp(_ entries: [NXMenuEntry], titleInset: CGFloat, dropsDown: Bool = false) {
        guard let view else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.appearance = view.effectiveAppearance
        actions = []
        var current: NSMenuItem?
        func add(_ title: String, _ action: @escaping () -> Void) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: #selector(run(_:)), keyEquivalent: "")
            item.target = self
            item.tag = actions.count
            actions.append(action)
            return item
        }
        for entry in entries {
            switch entry {
            case let .choice(title, isSelected, swatch, action):
                let item = add(title, action)
                item.state = isSelected ? .on : .off
                if let swatch { item.image = Self.swatchImage(NSColor(swatch)) }
                if isSelected { current = item }
            case let .command(title, isEnabled, action):
                add(title, action).isEnabled = isEnabled
            case .divider:
                menu.addItem(.separator())
            }
        }
        guard let current, !dropsDown else {
            // With no current choice, the menu drops from the pill's bottom edge.
            menu.minimumWidth = view.bounds.width
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.height : 0), in: view)
            return
        }
        // A pop-up button's cell opens the menu with the current choice's title
        // over its own and at least as wide as the button. Its frame is moved so
        // that title sits where the pill's text does.
        let cell = NSPopUpButtonCell(textCell: "", pullsDown: false)
        cell.menu = menu
        cell.select(current)
        var frame = view.bounds
        frame.origin.x += titleInset - cell.titleRect(forBounds: frame).minX
        cell.performClick(withFrame: frame, in: view)
    }

    /// A label colour for a menu item, as the label's own mark: the design's
    /// 8pt rounded square.
    private static func swatchImage(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            color.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3).fill()
            return true
        }
        return image
    }

    @objc private func run(_ item: NSMenuItem) {
        guard actions.indices.contains(item.tag) else { return }
        actions[item.tag]()
    }
}

/// Gives the anchor the pill's frame in AppKit; clicks pass through to the row.
struct NXMenuAnchorView: NSViewRepresentable {
    let anchor: NXMenuAnchor

    func makeNSView(context: Context) -> Anchor {
        let view = Anchor()
        anchor.view = view
        return view
    }

    func updateNSView(_ nsView: Anchor, context: Context) {
        anchor.view = nsView
    }

    final class Anchor: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Opens the row's menu on mouse-down, as a pop-up button does, so a press
/// can drag to a choice and release on it.
struct NXMenuPress: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> Press {
        let view = Press()
        view.action = action
        return view
    }

    func updateNSView(_ nsView: Press, context: Context) {
        nsView.action = action
    }

    final class Press: NSView {
        var action: (() -> Void)?

        override func mouseDown(with event: NSEvent) { action?() }
    }
}
