//
//  ComponentGallery.swift
//  OpenlistiOS
//

#if DEBUG
import SwiftUI

/// Review the app's components in different appearances and text sizes.
/// Open from Settings in Debug, or set `OpenlistComponentGallery=1` in a review session.
struct ComponentGallery: View {
    let close: () -> Void
    @State private var atTime = false
    @State private var tab = PhoneTab.today
    @State private var day: Date?
    @State private var search = ""
    @State private var showsFilter = true
    @State private var foldOpen = false
    @State private var showDone = true
    @State private var showRepeat = true
    @Environment(\.appClock) private var clock
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        OLScreen(identifier: "screen.gallery") {
            OLTopBar {
                Text("Component gallery")
                    .font(OLFont.eyebrow)
                    .foregroundStyle(OL.muted)
                    .padding(.horizontal, 10)
            } trailing: {
                Button("Done", action: close).buttonStyle(.olLink(strong: true))
            }
        } content: {
            OLHeader("Components", sub: "docs/DESIGN.md")
            if page == nil || page == 0 { swatches; rows }
            if page == nil || page == 1 { controls }
            if page == nil || page == 2 { buttons }
            if page == nil || page == 3 { calendarPieces }
            if page == nil || page == 4 { bars }
            if page == nil || page == 5 { progress }
            if page == nil || page == 6 { hierarchy; emptyPages }
            if page == nil || page == 7 { lists }
        }
    }

    /// `OpenlistGalleryPage` 0–7 shows one part, for screenshots of each.
    private var page: Int? {
        ProcessInfo.processInfo.environment["OpenlistGalleryPage"].flatMap(Int.init)
    }

    // MARK: Tokens

    private var swatches: some View {
        OLGroup("Tokens") {
            OLFlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(Self.tokens, id: \.0) { name, color in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color)
                            .frame(width: 44, height: 32)
                            .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(OL.line) }
                        Text(name).font(.system(size: 9)).foregroundStyle(OL.muted)
                    }
                }
            }
            HStack(spacing: 4) {
                ForEach(0..<5) { level in
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(OL.heat(level)).frame(width: 23, height: 23)
                }
            }
            // The analogous collection: each fill with ink on it, then its words.
            HStack(spacing: 6) {
                ForEach(OL.collection, id: \.self) { colour in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(colour.fill)
                            .frame(height: 32)
                            .overlay { Text("Aa").font(OLFont.meta.weight(.semibold)).foregroundStyle(OL.ink) }
                        Text("item\(colour.index)").font(OLFont.meta.weight(.semibold)).foregroundStyle(colour.text)
                    }
                }
            }
        }
    }

    private static let tokens: [(String, Color)] = [
        ("ground", OL.ground), ("card", OL.card), ("canvas", OL.canvas), ("surface", OL.surface),
        ("sunken", OL.sunken), ("raised", OL.raised), ("line", OL.line), ("lineStrong", OL.lineStrong),
        ("ink", OL.ink), ("muted", OL.muted),
        ("accent", OL.accent), ("accentText", OL.accentText), ("accentSoft", OL.accentSoft),
        ("accentRing", OL.accentRing), ("highlight", OL.highlight), ("info", OL.info),
        ("danger", OL.danger), ("dangerSoft", OL.dangerSoft), ("success", OL.success), ("successText", OL.successText),
        ("successSoft", OL.successSoft), ("amber", OL.amber), ("tray", OL.tray),
    ]

    // MARK: Rows

    private var rows: some View {
        OLGroup("Task rows") {
            VStack(spacing: 0) {
                OLTaskChipRow<EmptyView>(title: "Write interview feedback for Priya", trailing: .text("11:30", tone: .due),
                                         onOpen: {})
                OLTaskChipRow<EmptyView>(title: "Reserve the Nishiki market tour", flagged: true, subtitle: "Weekend in Kyoto",
                                         trailing: .deadline("Due today"), onOpen: {})
                OLTaskChipRow<EmptyView>(title: "Renew passports", trailing: .text("Sat"), onOpen: {}, selectionMark: true)
            }
            OLQuietFold("Done today", count: 1, isExpanded: $foldOpen) {
                OLTaskChipRow<EmptyView>(title: "Reply to Kasuga about the tatami room", state: .done,
                                         trailing: .text("08:28"), onOpen: {})
            }
            OLLinkRow("View Activity", topSpacing: 4) {}
        }
    }

    // MARK: Controls

    private var controls: some View {
        OLGroup("Chips · switches · search") {
            OLFlowLayout {
                OLChip("Open", style: .on, small: true)
                OLChip("Weekend in Kyoto")
                OLChip("Fri 25, 18:00", small: true, tint: OL.accentText)
                OLChip("travel", small: true, dot: ListAccent.blue.color)
            }
            SettingsCard {
                SettingsSwitchLine("Show done in lists", symbol: "checkmark", isOn: $showDone)
                SettingsSwitchLine("Plan for today", symbol: "sun.max", first: false, isOn: .constant(true))
                    .disabled(true)
                SettingsSwitchLine("At a time", symbol: "clock", first: false, isOn: $atTime)
                SettingsMenuLabel(title: "Week starts on", symbol: "calendar.badge.clock", value: "Monday", first: false)
                SettingsLine("Trash", symbol: "trash", value: "3", first: false) {}
            }
            OLWellChip(OLEstimateSlider.label(90), symbol: "timer")
            OLSegments([(true, "Repeat"), (false, "Remind")], selection: $showRepeat)
            OLSearchField(text: $search, prompt: "Add words or filters", clearTokens: showsFilter ? { showsFilter = false } : nil) {
                if showsFilter {
                    OLChipButton(OLChip("#travel", style: .token, dot: ListAccent.blue.color)) { showsFilter = false }
                }
            }
        }
    }

    // MARK: Buttons

    private var buttons: some View {
        OLGroup("Buttons · icon buttons · links") {
            OLFlowLayout {
                Button("Add") {}.buttonStyle(OLSheetConfirmStyle())
                Button("Add") {}.buttonStyle(OLSheetConfirmStyle()).disabled(true)
                Button("Cancel") {}.buttonStyle(.olLink())
                Button("Done") {}.buttonStyle(.olLink(strong: true))
            }
            HStack(spacing: 12) {
                OLIconButton("chevron.backward", label: "Previous day", iconSize: 15) {}
                OLIconButton("folder", label: "Move to list", kind: .bare, iconSize: 17, tint: OL.muted) {}
            }
            HStack(spacing: 12) {
                OLCheckbox(.open, size: 28) {}
                OLCheckbox(.done, size: 28) {}
            }
        }
    }

    // MARK: Progress

    private var progress: some View {
        OLGroup("Progress") {
            HStack(spacing: 12) {
                ForEach([0.0, 0.44, 1.0], id: \.self) { fraction in
                    OLProgressGlyph(progress: fraction).frame(width: 28, height: 28)
                }
            }
            TodayAllDone(doneCount: 7, tomorrowCount: 4, fills: false) {}
                .padding(.vertical, 12)
        }
    }

    // MARK: Hierarchy

    private var hierarchy: some View {
        OLGroup("Primary and secondary actions") {
            Button("Try again") {}.olPrimaryButton(block: true)
            OLFlowLayout {
                Button("Add") {}.buttonStyle(.olPill(.ink))
                Button("Skip") {}.buttonStyle(.olPill(.well))
                Button("Cancel") {}.buttonStyle(.olLink())
            }
        }
    }

    private var emptyPages: some View {
        OLGroup("Empty pages") {
            EmptyPage.today(first: true) {}
            EmptyPage.inbox {}
            EmptyPage.lists {}
            EmptyPage.trashSearch {}
            EmptyPage.trash
        }
    }

    // MARK: Lists

    private var lists: some View {
        OLGroup("List cards and marks") {
            OLListTileCard(title: "Weekend in Kyoto", hex: ListAccent.violet.hex, symbol: .bolt, progress: 0, value: "7 open") {}
            OLListTileCard(title: "Home", hex: ListAccent.green.hex, symbol: nil, progress: 0.4, value: "3 open") {}
            OLFlowLayout {
                ForEach(ListAccent.allCases) { accent in
                    OLListMark(symbol: nil, hex: accent.hex, progress: 0.4)
                }
            }
        }
    }

    // MARK: Calendar

    private var calendarPieces: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: clock.now)
        func at(_ hour: Int, _ minute: Int = 0) -> Date { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today)! }
        let items: [OLTimelineItem] = [
            .init(id: "m", kind: .missed, title: "Close out Q2 retro actions", start: at(8, 30), end: at(9)),
            .init(id: "s", kind: .event, title: "Team standup", start: at(9), end: at(9, 15), isPast: true),
            .init(id: "a", kind: .done, title: "Standup notes", start: at(9, 15), end: at(9, 45)),
            .init(id: "b", kind: .working, title: "Draft Q3 OKRs", start: at(10), end: at(11, 30), detail: "Now · 50 min left"),
            .init(id: "c", kind: .planned, title: "Write interview feedback for Priya", start: at(11, 31), end: at(11, 50),
                  emphasis: .next),
            .init(id: "d", kind: .event, title: "Design sync", start: at(14), end: at(15), location: "Studio, 3rd floor",
                  calendarTitle: "Work"),
            .init(id: "e", kind: .timed, title: "Pay the ryokan deposit", start: at(18), end: at(18)),
        ]
        let selection = Binding(get: { day ?? today }, set: { day = $0 })
        return OLGroup("Week strip · timeline") {
            ViewThatFits(in: .horizontal) {
                if !typeSize.isAccessibilitySize {
                    OLWeekScale(days: OLWeekStrip.week(containing: today, calendar: calendar), selection: selection,
                                today: today, calendar: calendar)
                        .frame(minWidth: OLWeekScale.minimumWidth)
                }
                OLDayStepper(selection: selection, today: today, calendar: calendar)
            }
            OLGroupHeader("Schedule")
            if typeSize.isAccessibilitySize {
                OLDayAgenda(items: items, now: at(10, 40), calendar: calendar).olCard()
            } else {
                let hours = 8...19
                let scale = OLTimelineScale(items) {
                    OLDayTimeline.offset(of: $0, day: today, calendar: calendar, hours: hours, hourHeight: 44)
                }
                OLDayTimeline(items: items, hours: hours, now: at(10, 40), scale: scale, calendar: calendar, day: today)
                    .olCard()
            }
        }
    }

    // MARK: Bars

    private var bars: some View {
        OLGroup("Dock · tray · sheet header") {
            OLDock(tab: $tab, todayProgress: 0.44, capture: {})
                .padding(.horizontal, -OLMetrics.gutter)
            OLTrayView(message: TrayMessage(text: "Restored to Home", seconds: 60, actionTitle: "Undo"), action: {})
            VStack(alignment: .leading) {
                OLSheetHeader(confirmTitle: "Add", cancel: {}, confirm: {})
                Text("Buy yen for the trip fri 6pm ~15m #travel").font(OLFont.captureInput)
            }
            .padding(.horizontal, OLMetrics.gutter)
            .padding(.bottom, 16)
            .olCard(radius: 28)
        }
    }
}

/// Presents the gallery over the shell while the navigator asks for it.
struct ComponentGalleryPresenter: ViewModifier {
    @Environment(PhoneEnvironment.self) private var env

    func body(content: Content) -> some View {
        @Bindable var navigator = env.navigator
        content.fullScreenCover(isPresented: $navigator.showsComponentGallery) {
            ComponentGallery { navigator.showsComponentGallery = false }
                .environment(env)
        }
    }
}
#endif
