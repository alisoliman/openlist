import SwiftUI
import UIKit

/// The iPad's sidebar (`Pad`, the Mac's `Main` without its traffic lights):
/// a white card with Search, Today and its progress ring, Upcoming, Inbox
/// and its count to file, Calendar, then Lists. Each list
/// appears as a ring in its own colour, section by
/// section. The place on show sits on the ink's well, which slides from
/// row to row (`PadSelectionWell`); under the pointer a row takes the
/// Mac's faint hover well. Rows dragged from a page drop onto a list to
/// move there, onto Today to plan them for today, and onto Calendar to
/// date them (`PadRowDrop`).
struct PadSidebar: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    /// The Inbox's count: 14 pt semibold, as drawn.
    @ScaledMetric(relativeTo: .subheadline) private var countSize: CGFloat = 14
    /// The rows' glyphs: 20 pt, growing with the text to 30.
    @ScaledMetric(relativeTo: .callout) private var scaledGlyph: CGFloat = 20
    @Environment(\.dynamicTypeSize) private var typeSize
    private var glyph: CGFloat { min(PadLayout.sidebarGlyphLimit, scaledGlyph) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PadSearchField(isOn: selection == .search) { env.navigator.show(.find("")) }
                .padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    todayRow
                    placeRow(.upcoming, title: "Upcoming") {
                        Image(systemName: PhoneTab.upcoming.symbol)
                            .font(.system(size: glyph * 0.85, weight: .medium))
                    }
                    inboxRow
                    placeRow(.calendar, title: "Calendar") {
                        OLCalendarGlyph().frame(width: glyph, height: glyph)
                    }
                    if env.chatGPT.showsHandoffs {
                        PadSidebarRow(item: .handoffs, title: "Handoffs", value: env.chatGPT.statusSummary,
                                      identifier: "sidebar.handoffs") {
                            Image(systemName: "paperplane").font(.system(size: glyph * 0.85, weight: .medium))
                                .foregroundStyle(OL.muted).frame(width: glyph)
                            Text("Handoffs").font(PadSidebarItem.titleFont(on: selection == .handoffs)).foregroundStyle(OL.ink)
                            Spacer(minLength: 4)
                            HandoffBadge(connection: env.chatGPT)
                        } action: { env.navigator.show(.handoffs) }
                    }
                    listsHeader
                    listRows
                }
                .modifier(PadSelectionWell())
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.top, 16)
        .padding(.horizontal, PadLayout.sidebarSpacing)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(OL.Tint.panel.color)
        .clipShape(.rect(cornerRadius: PadLayout.sidebarRadius))
        .overlay { PadSidebarEdge() }
        .environment(\.padSidebarSelection, selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sidebar")
        .accessibilityIdentifier("ipad.sidebar")
    }

    // MARK: Places

    /// Today with the day's ring. The ring opens Activity, the row Today; it
    /// starts over with the day.
    private var todayRow: some View {
        let clock = env.clock
        return PadDayView {
            let progress = TodayAgenda(tasks: library.tasks, closing: env.actions.closing, now: clock.now,
                                       calendar: env.settings.calendar).progress
            let fraction = progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0
            let on = selection == .place(.today)
            placeRow(.today, title: "Today", value: "\(Int((fraction * 100).rounded()))% done") {
                PadTodayRing(progress: fraction, isOn: on, size: glyph) { env.navigator.show(.activity) }
            }
            .accessibilityAction(named: "Show Activity") { env.navigator.show(.activity) }
        }
    }

    private func placeRow<Icon: View>(_ tab: PhoneTab, title: String, value: String = "",
                                      @ViewBuilder icon: () -> Icon) -> some View {
        let icon = icon()
        let on = selection == .place(tab)
        return PadSidebarRow(item: .place(tab), title: title, value: value, identifier: "sidebar.\(tab.rawValue)") {
            icon
                .foregroundStyle(on && tab == .today ? OL.ink : OL.muted)
                .frame(width: glyph)
            Text(title)
                .font(PadSidebarItem.titleFont(on: on))
                .foregroundStyle(OL.ink)
                .allowsTightening(true)
            Spacer(minLength: 4)
        } action: {
            open(tab)
        }
        .modifier(PadRowDrop(target: tab == .today ? .today : tab == .calendar ? .calendar : nil))
    }

    /// The place on show tapped again goes back to its root, and at its
    /// root to the page's top, as the dock's tabs do.
    private func open(_ tab: PhoneTab) {
        let navigator = env.navigator
        if navigator.tab == tab {
            navigator.select(tab)
        } else {
            navigator.open(tab == .calendar ? .calendar : navigator.root(of: tab))
        }
    }

    // MARK: Lists

    /// "Lists", which opens Lists' page of tiles: the header the canvas
    /// draws, on a 32 pt well when on show with its words centred in it,
    /// in a 44 pt target that heads the lists under it (18 pt above, about
    /// 6 below, as drawn).
    private var listsHeader: some View {
        PadSidebarRow(item: .place(.lists), title: "Lists", identifier: "sidebar.lists", wellHeight: 32) {
            Text("Lists")
                .font(.footnote.weight(selection == .place(.lists) ? .bold : .semibold))
                .foregroundStyle(selection == .place(.lists) ? OL.ink : OL.muted)
            Spacer(minLength: 4)
        } action: {
            open(.lists)
        }
        .padding(.top, 6)
        .padding(.bottom, -4)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint("Shows all your lists")
    }

    /// The Inbox’s tray in the secondary ink and
    /// what waits to be filed.
    private var inboxRow: some View {
        let count = library.inboxQueue(triage: env.triage, closing: env.actions.closing, now: env.now).count
        return PadSidebarRow(item: .place(.inbox), title: "Inbox", value: count > 0 ? "\(count) to file" : "",
                             identifier: "sidebar.inbox") {
            Image(systemName: "tray")
                .font(.system(size: glyph * 0.85, weight: .medium))
                .foregroundStyle(OL.muted)
                .frame(width: glyph)
            Text("Inbox")
                .font(PadSidebarItem.titleFont(on: selection == .place(.inbox)))
                .foregroundStyle(OL.ink)
            Spacer(minLength: 4)
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: countSize, weight: .semibold).monospacedDigit())
                    .foregroundStyle(OL.ink)
                    .contentTransition(.numericText(value: Double(count)))
                    .animation(style.fading(OLStyle.snappy), value: count)
            }
        } action: {
            open(.inbox)
        }
        .modifier(PadRowDrop(target: library.inbox.map { .list($0.id) }))
    }

    /// Each section's lists, the first under "Lists" and the
    /// rest under their own quiet headers, nested lists after their parent.
    @ViewBuilder private var listRows: some View {
        ForEach(Array(library.sections.enumerated()), id: \.element.id) { index, section in
            let lists = library.lists(in: section)
            if !lists.isEmpty {
                if index > 0 { sectionHeader(section.displayTitle) }
                listOutline(lists)
            }
        }
        if !library.unsectioned.isEmpty {
            if !library.sections.isEmpty { sectionHeader("Other lists") }
            listOutline(library.unsectioned)
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(OL.muted)
            .padding(.horizontal, 12)
            .padding(.top, 18)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func listOutline(_ lists: [TaskList]) -> some View {
        ForEach(library.outline(lists)) { row in
            let list = row.list
            let open = library.openCount(in: list.id)
            PadSidebarRow(item: .list(list.id), title: list.displayTitle,
                          value: "\(open) open \(open == 1 ? "task" : "tasks")",
                          identifier: "sidebar.list.\(list.id.uuidString)") {
                OLListRowMark(list: list, size: glyph)
                Text(list.displayTitle)
                    .font(PadSidebarItem.titleFont(on: selection == .list(list.id)))
                    .foregroundStyle(OL.ink)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if open > 0, !typeSize.isAccessibilitySize {
                    Text(open, format: .number)
                        .font(OLFont.trailing)
                        .foregroundStyle(OL.muted)
                        .fixedSize()
                        .contentTransition(.numericText(value: Double(open)))
                        .animation(style.animation(OLStyle.snappy), value: open)
                }
            } action: {
                env.navigator.show(.list(list.id))
            }
            .padding(.leading, CGFloat(min(row.depth, 3)) * 14)
            .contextMenu { ListMenuItems(list: list) }
            .modifier(PadRowDrop(target: .list(list.id)))
        }
    }

    // MARK: Selection

    /// What's on show, as the sidebar lights it: the deepest of its places
    /// in the stack on show (a list, the Inbox, Search), else the stack's
    /// place. Activity opens from Today's ring, so Today stays lit over it.
    private var selection: PadSidebarItem? {
        let navigator = env.navigator
        for route in navigator.path(for: navigator.tab).reversed() {
            switch route {
            case .find: return .search
            case .handoffs: return .handoffs
            case .triage: return .place(.inbox)
            case let .list(id):
                if let list = library.list(id), !list.isEffectivelyArchived {
                    return list.isSystemInbox ? .place(.inbox) : .list(id)
                }
            default: break
            }
        }
        return .place(navigator.tab)
    }
}

/// `content`, drawn again when the day may have changed: at midnight, told on
/// waking to an iPad that slept through it, in another time zone or clock
/// setting, and on coming to the front. A change to something `content` reads
/// draws only `content` again, not the sidebar.
private struct PadDayView<Content: View>: View {
    @State private var dayChanges = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        let _ = dayChanges
        content()
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in dayChanges += 1 }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                dayChanges += 1
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                dayChanges += 1
            }
    }
}

/// A row of the sidebar, by what it shows.
enum PadSidebarItem: Hashable {
    case search
    case handoffs
    case place(PhoneTab)
    case list(UUID)

    /// A row's name: 16 pt, semibold on show.
    static func titleFont(on: Bool) -> Font { Font.callout.weight(on ? .semibold : .regular) }
}

extension EnvironmentValues {
    /// The sidebar's row on show, for its rows to light themselves.
    @Entry var padSidebarSelection: PadSidebarItem?
}

// MARK: - Rows

/// A sidebar row as the canvas draws it: 44 pt, 12 pt in, its glyph 12 pt
/// from its name in 16 pt (semibold on show), on the sliding well while on
/// show and a faint well under the pointer. To VoiceOver it's one button
/// named `title`, selected while on show.
struct PadSidebarRow<Content: View>: View {
    let item: PadSidebarItem
    let title: String
    var value = ""
    var identifier: String
    /// A header's smaller well, inside the row's 44 pt target.
    var wellHeight: CGFloat?
    @ViewBuilder var content: () -> Content
    var action: () -> Void
    @Environment(\.padSidebarSelection) private var selection
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovering = false
    @Environment(\.dynamicTypeSize) private var typeSize

    init(item: PadSidebarItem, title: String, value: String = "", identifier: String, wellHeight: CGFloat? = nil,
         @ViewBuilder content: @escaping () -> Content, action: @escaping () -> Void) {
        self.item = item
        self.title = title
        self.value = value
        self.identifier = identifier
        self.wellHeight = wellHeight
        self.content = content
        self.action = action
    }

    var body: some View {
        let on = selection == item
        Button(action: action) {
            HStack(spacing: PadLayout.sidebarSpacing) { content() }
                .padding(.horizontal, PadLayout.sidebarSpacing)
                .padding(.vertical, typeSize.isAccessibilitySize ? 6 : 0)
                .frame(maxWidth: .infinity, minHeight: wellHeight ?? 44, alignment: .leading)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                    shape.fill(hovering && !on ? OL.Tint.hairline.color : .clear)
                        .anchorPreference(key: PadSelectionKey.self, value: .bounds) { on ? PadSelectionAnchor(item: item, bounds: $0) : nil }
                        .overlay {
                            if on && contrast == .increased { shape.strokeBorder(OL.ink.opacity(0.3), lineWidth: 1) }
                        }
                }
                .padding(.vertical, wellHeight.map { max(0, (44 - $0) / 2) } ?? 0)
                .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle(hover: nil))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(identifier)
    }
}

/// The search field on top (`Pad`'s "Search"): a 40 pt well that opens
/// Search in the main column, its field focused, as the Mac's opens ⌘K.
/// Lit while Search is on show.
private struct PadSearchField: View {
    let isOn: Bool
    let action: () -> Void
    @State private var hovering = false
    /// The magnifier, growing with the text.
    @ScaledMetric(relativeTo: .subheadline) private var glyph: CGFloat = 15

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: min(glyph, 26), weight: .semibold))
                Text("Search")
                    .font(.subheadline)
                Spacer(minLength: 4)
            }
            .foregroundStyle(isOn ? OL.ink : OL.muted)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .background((isOn || hovering ? OL.Tint.wellStrong : OL.Tint.well).color,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            // The drawn field is 40 pt; its target is 44.
            .padding(.vertical, 2)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle(hover: nil))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel("Search")
        .accessibilityHint("Opens Search")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("sidebar.find")
    }
}

/// Increase Contrast edges the sidebar card.
private struct PadSidebarEdge: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if contrast == .increased {
            RoundedRectangle(cornerRadius: PadLayout.sidebarRadius, style: .continuous)
                .strokeBorder(OL.line, lineWidth: 1)
        }
    }
}

// MARK: - The sliding well

/// The row on show and where it is, for the one well that slides between
/// rows.
private struct PadSelectionAnchor {
    let item: PadSidebarItem
    let bounds: Anchor<CGRect>
}

private struct PadSelectionKey: PreferenceKey {
    static let defaultValue: PadSelectionAnchor? = nil
    static func reduce(value: inout PadSelectionAnchor?, nextValue: () -> PadSelectionAnchor?) {
        value = value ?? nextValue()
    }
}

/// The selection well: one rounded well (the ink at .12) under the row on
/// show, which slides to the next one (`OLStyle.snappy`), or with Reduce
/// Motion fades out of one row and into the next, by the row it's under, so
/// lists coming or going above it only move it.
private struct PadSelectionWell: ViewModifier {
    @Environment(\.olStyle) private var style

    func body(content: Content) -> some View {
        content.backgroundPreferenceValue(PadSelectionKey.self) { selection in
            GeometryReader { geo in
                if let selection {
                    let rect = geo[selection.bounds]
                    let well = RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(OL.Tint.tabSelected.color)
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                    if style.reduceMotion {
                        ZStack(alignment: .topLeading) {
                            well.id(selection.item).transition(.opacity)
                        }
                        .animation(OLStyle.crossFade, value: selection.item)
                    } else {
                        well.animation(OLStyle.snappy, value: rect)
                    }
                }
            }
        }
    }
}

/// Today's ring in the sidebar, which opens Activity: a 44 pt target round
/// the 20 pt ring, with a round well under the pointer.
private struct PadTodayRing: View {
    let progress: Double
    let isOn: Bool
    let size: CGFloat
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        OLProgressGlyph(progress: progress)
            .foregroundStyle(isOn ? OL.ink : OL.muted)
            .frame(width: size, height: size)
            .padding(max(0, (44 - size) / 2))
            .background {
                Circle()
                    .fill(hovering ? OL.Tint.hairline.color : .clear)
                    .padding(4)
            }
            .contentShape(.circle)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .highPriorityGesture(TapGesture().onEnded(action))
            .padding(-max(0, (44 - size) / 2))
    }
}
