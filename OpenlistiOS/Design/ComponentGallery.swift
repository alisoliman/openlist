//
//  ComponentGallery.swift
//  OpenlistiOS
//

#if DEBUG
import SwiftUI

/// Every design component on one page, for review in light and dark, with
/// Increase Contrast and at accessibility text sizes: the original C1–C30
/// and the ios-taste foundation (docs/design/IOS_TASTE.md). Debug builds only: open it
/// from Settings, or launch with `OpenlistComponentGallery=1`.
struct ComponentGallery: View {
    let close: () -> Void
    @State private var toggle = true
    @State private var estimate = 90
    @State private var segment = 1
    @State private var tab = PhoneTab.today
    @State private var day: Date?
    @State private var search = ""
    @State private var foldOpen = false
    @State private var pill = true
    @State private var progress = 0.62
    @State private var focused = 847
    @Environment(\.appClock) private var clock

    var body: some View {
        OLScreen(identifier: "screen.gallery") {
            OLTopBar {
                OLEyebrow("Component gallery")
            } trailing: {
                Button("Done", action: close).buttonStyle(.olLink(strong: true))
            }
        } content: {
            OLHeader("Components", sub: "docs/design/IOS_TASTE.md")
            if page == nil || page == 0 { swatches; rows }
            if page == nil || page == 1 { controls }
            if page == nil || page == 2 { buttons; cards }
            if page == nil || page == 3 { calendarPieces }
            if page == nil || page == 4 { bars }
            if page == nil || page == 5 { figures; tasteCards }
            if page == nil || page == 6 { hierarchy; skeletons }
            if page == nil || page == 7 { poster }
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
            HStack(spacing: 12) {
                ForEach(PhoneTab.allCases) { tab in
                    Label(tab.title, systemImage: tab.symbol).font(OLFont.meta.weight(.semibold))
                        .foregroundStyle(tab.identity.text)
                }
            }
        }
    }

    private static let tokens: [(String, Color)] = [
        ("ground", OL.ground), ("card", OL.card), ("canvas", OL.canvas), ("surface", OL.surface),
        ("sunken", OL.sunken), ("raised", OL.raised), ("line", OL.line), ("lineStrong", OL.lineStrong),
        ("ink", OL.ink), ("muted", OL.muted),
        ("accent", OL.accent), ("accentText", OL.accentText), ("accentSoft", OL.accentSoft),
        ("accentRing", OL.accentRing), ("highlight", OL.highlight), ("info", OL.info), ("star", OL.star),
        ("danger", OL.danger), ("dangerSoft", OL.dangerSoft), ("success", OL.success), ("successText", OL.successText),
        ("successSoft", OL.successSoft), ("amber", OL.amber), ("tray", OL.tray),
    ]

    // MARK: Rows

    private var rows: some View {
        OLGroup("Task rows · checkbox · trailing") {
            VStack(spacing: 0) {
                OLTaskRow(title: "Close out Q2 retro actions", state: .late, trailing: .text("3d late", tone: .late))
                OLTaskRow(title: "Write interview feedback for Priya", trailing: .text("11:30", tone: .due),
                          separator: .task(nested: false))
                OLTaskRow(title: "Ask Mika to water the planters", trailing: .repeats("Repeats every Wednesday"),
                          separator: .task(nested: false))
                OLTaskRow(title: "Book the ryokan", trailing: .star, separator: .task(nested: false))
                OLTaskRow(title: "Compare Gion vs Arashiyama", state: .done, depth: 1, separator: .task(nested: true))
                OLTaskRow(title: "Renew passports", state: .selected, trailing: .text("Sat"), separator: .task(nested: true),
                          isHighlighted: true)
                OLTaskRow(title: "Reserve the Nishiki market tour", state: .priority(.high), subtitle: "Weekend in Kyoto",
                          trailing: .text("2d late", tone: .late), separator: .task(nested: false))
            }
            .olCard()
            OLFold("done", count: 1, isExpanded: $foldOpen) {
                VStack(spacing: 0) {
                    OLTaskRow(title: "Reply to Kasuga about the tatami room", state: .done, trailing: .text("08:28"))
                }
                .olCard()
            }
            OLLinkRow("done today", count: 2) {}
        }
    }

    // MARK: Controls

    private var controls: some View {
        OLGroup("Chips · segmented · toggle · stepper · field") {
            OLFlowLayout {
                OLChip("Inbox", symbol: "tray", style: .on)
                OLChip("Weekend in Kyoto", glyph: "🗻")
                OLChip("Fri 25, 18:00", small: true, tint: OL.accentText)
                OLChip("travel", small: true, dot: ListAccent.blue.color)
                OLChip("Later", style: .ink)
                OLChip("", symbol: "calendar")
                OLChip("#travel", style: .token, dot: ListAccent.blue.color)
            }
            OLSegmented([(0, "System"), (1, "Monday"), (2, "Sunday")], selection: $segment)
            VStack(spacing: 0) {
                OLSettingsRow("Show done in lists", tile: .symbol("checkmark")) {
                    OLPillToggle("Show done in lists", isOn: $pill)
                }
                // Set and locked: still readable, an outline where it's raised.
                OLSettingsRow("Plan for today", tile: .symbol("sun.max"), separator: .settings) {
                    OLPillToggle("Plan for today", isOn: .constant(true)).disabled(true)
                }
                OLSettingsRow("At a time", tile: .symbol("clock"), separator: .settings) {
                    Toggle("At a time", isOn: $toggle).labelsHidden().olToggle()
                }
                OLSettingsRow("Week starts on", tile: .symbol("calendar"), separator: .settings) { OLRowValue("Monday") }
                OLSettingsRow("Reduce motion", tile: .symbol("water.waves"), separator: .settings) { OLRowValue(nil) }
                OLSettingsRow("Calendar access", tile: .symbol("calendar"), separator: .settings) {
                    OLRowValue("On", color: OL.successText, showsChevron: false)
                }
                OLSettingsRow("Trash", tile: .symbol("trash"), separator: .settings) { OLRowValue("3") }
                OLEstimateSlider(value: estimate) { estimate = $0 }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .overlay(alignment: .top) { OLSeparatorLine(separator: .inset(16)) }
            }
            .olCard()
            VStack(spacing: 0) {
                OLFieldRow("When") { Text("Today, 10:00–11:30").foregroundStyle(OL.accentText) }
                OLFieldRow("List", separator: .inset(16)) { Text("💼 Q3 planning") }
            }
            .olCard()
            OLSearchLink {}
            OLSearchField(text: $search, prompt: "Add words or filters") {
                OLChip("#travel", style: .token, dot: ListAccent.blue.color)
            }
            OLProgressBar(value: 0.44)
            OLProgressBar(value: 1 / 6, turnsGreenWhenFull: false)
        }
    }

    // MARK: Buttons

    private var buttons: some View {
        OLGroup("Buttons · icon buttons · links") {
            Button("Triage one by one") {}.buttonStyle(.ol(.primary, block: true))
            HStack(spacing: 12) {
                Button("Add") {}.buttonStyle(.ol(.primary, size: .small))
                Button("Later") {}.buttonStyle(.ol(.ink, size: .large))
                Button("Cancel") {}.buttonStyle(.olLink())
                Button("Done") {}.buttonStyle(.olLink(strong: true))
            }
            Button("Hold to empty Trash") {}.buttonStyle(.ol(.danger, block: true))
            HStack(spacing: 12) {
                OLIconButton("calendar", label: "Timeline", kind: .bare, iconSize: 22) {}
                OLIconButton("play.fill", label: "Play", kind: .accent, iconSize: 16) {}
                OLIconButton("checkmark", label: "Done", kind: .ok, size: .large) {}
                OLIconButton("trash", label: "Move to Trash", kind: .bad, size: .large) {}
                OLIconButton("trash", label: "Trash", kind: .raised, size: .large) {}
            }
            HStack(spacing: 24) {
                OLIconButton("xmark", label: "Stop", size: .large) {}
                OLIconButton("pause.fill", label: "Pause", kind: .accent, size: .extraLarge) {}
                OLIconButton("checkmark", label: "Done", kind: .success, size: .large) {}
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 12) {
                OLTile(icon: "🗻", fill: OL.sunken)
                OLTile(icon: "🗻", size: 60, raised: true)
                OLTile(icon: "tray", fill: OL.sunken)
                OLCheckbox(.open, size: 28) {}
                OLCheckbox(.done, size: 28) {}
            }
        }
    }

    // MARK: Cards

    private var cards: some View {
        OLGroup("Now card · list cards · empty state") {
            OLNowCard {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        OLNowCardLine(role: .now, title: "Draft Q3 OKRs", detail: "Working · 50 min left · Q3 planning",
                                      listColor: ListAccent.blue.color)
                        OLIconButton("timer", label: "Open Working", kind: .accent, iconSize: 16) {}
                    }
                    OLNowCardLine(role: .next, title: "Design sync", detail: "14:00 · in 3h 20m · Studio, 3rd floor")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                Rectangle().fill(OL.line).frame(height: 1)
                OLNowNote("4 tasks have no time yet", actionTitle: "Fit") {}
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
            }
            // Folded to one line, as Today's chevron leaves it.
            OLNowCard {
                HStack(spacing: 0) {
                    OLNowCardSummary(role: .next, title: "Design sync", time: "14:00")
                    OLNowCardFold(isFolded: true) {}
                        .padding(.trailing, -14)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            OLListGrid {
                OLListCard(title: "Weekend in Kyoto", icon: "🗻", accent: .violet, detail: "7 open") {}
                OLListCard(title: "Home", icon: "🏡", accent: .green, detail: "3 open") {}
                OLListCard(title: "Hiring loop", icon: "🎯", accent: .pink, detail: "3 open") {}
                OLNewListCard {}
            }
            OLEmptyState(symbol: "sun.max", title: "Today is clear",
                         message: "1 finished today. Nothing is overdue, due, planned or starred.",
                         actionTitle: "Look at tomorrow") {}
                .padding(.vertical, 12)
        }
    }

    // MARK: Figures

    private var figures: some View {
        OLGroup("Hero metric · ring · sparkline · composition") {
            OLCard {
                OLModuleLabel("Focus this week", symbol: "timer", tint: PhoneTab.work.identity.text)
                OLHeroMetric(focused, unit: "min", label: "Across 14 sessions", tint: OL.accentText)
                OLSparkline([35, 80, 52, 0, 120, 95, 140], label: "Minutes focused per day")
                Button("Add 25 minutes") { focused += 25 }.buttonStyle(.olLink(small: true))
            }
            OLCardGrid {
                OLCard {
                    OLModuleLabel("Today", symbol: "sun.max", tint: PhoneTab.today.identity.text)
                    OLProgressRing(value: progress, lineWidth: 12) {
                        OLHeroMetric(Int(progress * 8), unit: "of 8", scale: .stat, alignment: .center)
                    }
                    .frame(width: 132, height: 132)
                    .frame(maxWidth: .infinity)
                    Button("Tick one") { progress = min(1, progress + 0.125) }.buttonStyle(.olLink(small: true))
                }
                OLCard {
                    OLModuleLabel("Streak", symbol: "flame")
                    OLHeroMetric(12, unit: "days", scale: .stat)
                    Text("Your longest since March.").font(OLFont.meta).foregroundStyle(OL.muted)
                }
            }
            OLCard {
                OLModuleLabel("Time by list")
                OLCompositionBar([
                    .init("Q3 planning", value: 160, color: OL.collection[2].text),
                    .init("Hiring loop", value: 95, color: OL.collection[3].text),
                    .init("Home", value: 40, color: OL.collection[5].text),
                    .init("Kyoto", value: 25, color: OL.collection[1].text),
                ], label: "Time by list")
            }
            OLProgressBar(value: progress)
        }
    }

    // MARK: Cards

    private var tasteCards: some View {
        OLGroup("Cards: plain · material · gradient · brand") {
            OLCardStack {
                OLCard {
                    Text("Plain").font(OLFont.rowTitleStrong)
                    Text("The mode's card: surface on a utility page, card on a dashboard.")
                        .font(OLFont.meta).foregroundStyle(OL.muted)
                }
                ZStack {
                    OLMeshFill(PhoneTab.lists.identity)
                        .clipShape(.rect(cornerRadius: OLMetrics.cardRadius, style: .continuous))
                    OLCard(.material) {
                        Text("Material").font(OLFont.rowTitleStrong)
                        Text("Regular material over a gradient: glass on gradient.").font(OLFont.meta)
                    }
                    .padding(18)
                }
                ForEach(OL.collection, id: \.self) { colour in
                    OLCard(.gradient(colour)) {
                        Text("Gradient \(colour.index)").font(OLFont.rowTitleStrong)
                        Text("Ink on every point of the mesh.").font(OLFont.meta)
                    }
                }
                OLCard(.brand) {
                    OLHeroMetric(42, unit: "done", label: "This week", scale: .stat)
                }
            }
        }
    }

    // MARK: Hierarchy

    private var hierarchy: some View {
        OLGroup("Buttons: primary · secondary · destructive") {
            Button("Start working") {}.olPrimaryButton(block: true)
            Button("Plan for later") {}.buttonStyle(.olOutline(block: true))
            HStack(spacing: 12) {
                Button("Add") {}.olPrimaryButton()
                Button("Skip") {}.buttonStyle(.olOutline())
                Button("Cancel") {}.buttonStyle(.olLink())
            }
            OLDestructiveAction("Delete list", symbol: "trash") {}
        }
    }

    private var skeletons: some View {
        OLGroup("Skeleton empty states") {
            OLSkeletonState(.ring, title: "No goal yet", message: "Set a daily goal and the ring fills as you tick tasks.",
                            actionTitle: "Set a goal") {}
            OLSkeletonState(.chart, title: "Nothing to chart",
                            message: "A week of finished tasks draws your trend here.")
            OLSkeletonState(.rows(3), title: "Nothing captured", message: "Tasks you capture wait here.")
            OLSkeletonState(.cards(4), title: "No lists yet", actionTitle: "New list") {}
        }
    }

    // MARK: Poster

    private var poster: some View {
        OLGroup("Entity poster") {
            VStack(spacing: 14) {
                OLGlassMonogram("🗻", accent: ListAccent.violet.hex)
                OLTitle("Weekend in Kyoto")
                HStack(spacing: 24) {
                    OLGlassAction("Add", symbol: "plus") {}
                    OLGlassAction("Share", symbol: "square.and.arrow.up") {}
                    OLGlassAction("Pin", symbol: "pin") {}
                }
                OLCard(.material) {
                    Text("7 open · 3 done this week").font(OLFont.note)
                }
            }
            .padding(.vertical, 28)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background { OLPosterBackground(accent: ListAccent.violet.hex) }
            .clipShape(.rect(cornerRadius: OLMetrics.cardRadius, style: .continuous))
            HStack(spacing: 10) {
                ForEach(ListAccent.allCases) { accent in
                    OLGlassMonogram(String(accent.title.prefix(1)), accent: accent.hex, size: OLMetrics.monogram)
                }
            }
        }
    }

    // MARK: Calendar

    private var calendarPieces: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: clock.now)
        func at(_ hour: Int, _ minute: Int = 0) -> Date { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today)! }
        return OLGroup("Week strip · timeline") {
            OLWeekStrip(days: OLWeekStrip.week(containing: today, calendar: calendar),
                        selection: Binding(get: { day ?? today }, set: { day = $0 }), today: today, calendar: calendar)
            OLGroupHeader("Schedule") { OLGroupAction("3 to plan") {} }
            OLTimeline(items: [
                .init(id: "s", kind: .event, title: "Team standup", start: at(9), end: at(9, 15), isPast: true),
                .init(id: "m", kind: .missed, title: "Close out Q2 retro actions", start: at(8, 30), end: at(9),
                      listColor: ListAccent.blue.color),
                .init(id: "a", kind: .done, title: "Standup notes", start: at(9, 15), end: at(9, 45)),
                .init(id: "b", kind: .working, title: "Draft Q3 OKRs", start: at(10), end: at(11, 30), detail: "Now · 50 min left"),
                .init(id: "c", kind: .planned, title: "Write interview feedback for Priya", start: at(11, 31), end: at(11, 50),
                      emphasis: .next, listColor: ListAccent.pink.color),
                .init(id: "d", kind: .event, title: "Design sync", start: at(14), end: at(15), location: "Studio, 3rd floor",
                      calendarTitle: "Work"),
                .init(id: "e", kind: .due, title: "Pay the ryokan deposit", start: at(18), end: at(18),
                      listColor: ListAccent.violet.color),
            ], hours: 8...19, now: at(10, 40), calendar: calendar)
            .olCard()
        }
    }

    // MARK: Bars

    private var bars: some View {
        OLGroup("Dock · bulk bar · tray · sheet header") {
            OLDock(tab: $tab, inboxCount: 6, capture: {})
                .padding(.horizontal, -OLMetrics.gutter)
            OLBulkBar(actions: [
                .init(symbol: "checkmark", label: "Mark done") {},
                .init(symbol: "sun.max", label: "Move to today") {},
                .init(symbol: "arrow.right", label: "Move to tomorrow") {},
                .init(symbol: "square.grid.2x2", label: "Move to another list") {},
                .init(symbol: "trash", label: "Move to Trash") {},
            ])
            .padding(.horizontal, -OLMetrics.gutter)
            OLTrayView(message: TrayMessage(text: "Restored to Home", seconds: 60, actionTitle: "Undo"), action: {},
                       announces: false)
            VStack(alignment: .leading) {
                OLSheetHeader(confirmTitle: "Add", cancel: {}, confirm: {})
                Text("Buy yen for the trip fri 6pm ~15m #travel").font(OLFont.captureInput)
            }
            .padding(.horizontal, OLMetrics.gutter)
            .padding(.bottom, 16)
            .olCard(radius: 28)
            OLActionDock {
                OLIconButton("trash", label: "Move to Trash", kind: .raised, size: .large) {}
                Button {} label: { Label("Start working", systemImage: "play.fill") }
                    .buttonStyle(.ol(.primary, size: .large, block: true, glows: true))
            }
            .padding(.horizontal, -OLMetrics.gutter)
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
