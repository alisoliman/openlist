import SwiftUI

/// Periods stay one tap away. The optional filter tools narrow the list,
/// while the separate date outline moves through it without filtering.
struct UpcomingControls: View {
    let plan: UpcomingTasks
    let library: NextLibrary
    @Binding var filters: UpcomingFilters
    @Binding var expanded: Bool
    let changePeriod: (PlanningPeriod) -> Void

    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var segment
    #if os(macOS)
    @Environment(\.nxNarrowPage) private var narrow
    #else
    private let narrow = false
    #endif

    private var period: PlanningPeriod { plan.period }
    private var motion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.16) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                periods
                Spacer(minLength: 4)
                Button {
                    withAnimation(motion) { expanded.toggle() }
                } label: {
                    icon("slider.horizontal.3", selected: expanded)
                }
                .accessibilityLabel("Filters")
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                .accessibilityIdentifier("upcoming.filters")
                .help(expanded ? "Hide filters" : "Filter tasks or browse dates")
            }
            if expanded {
                tools.transition(.opacity)
            }
            if plan.filters.isFiltering || plan.filters.offset > 0 {
                applied
            }
        }
        .buttonStyle(PlanPressStyle())
        .foregroundStyle(PlanStyle.ink)
        #if os(iOS)
        .olHaptic(.selection, trigger: filters)
        .olHaptic(.selection, trigger: period)
        #endif
        .onChange(of: plan.filters, initial: true) { _, valid in
            if filters != valid { filters = valid }
        }
    }

    // MARK: Period

    @ViewBuilder private var periods: some View {
        if type > .xLarge {
            Menu {
                ForEach(PlanningPeriod.allCases) { choice in
                    Button { choose(choice) } label: {
                        if choice == period { Label(choice.title, systemImage: "checkmark") }
                        else { Text(choice.title) }
                    }
                }
            } label: {
                HStack {
                    Text(segmentTitle(period))
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                }
                .font(PlanStyle.control.weight(.semibold))
                .frame(minHeight: PlanStyle.hit)
                .contentShape(.rect)
            }
            .accessibilityIdentifier("upcoming.period")
        } else {
            HStack(spacing: 0) {
                ForEach(PlanningPeriod.allCases) { choice in
                    let on = period == choice
                    Button { choose(choice) } label: {
                        Text(segmentTitle(choice))
                            .font(PlanStyle.tab.weight(on ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .foregroundStyle(on ? PlanStyle.ink : PlanStyle.secondary)
                            .frame(minHeight: PlanStyle.hit)
                            .overlay(alignment: .bottom) {
                                if on {
                                    Capsule().fill(PlanStyle.ink)
                                        .frame(height: 2)
                                        .matchedGeometryEffect(id: "period", in: segment)
                                }
                            }
                            .padding(.leading, choice == .week ? 4 : narrow ? 6 : 10)
                            .padding(.trailing, narrow ? 6 : 10)
                            .contentShape(.rect)
                    }
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("upcoming.period." + choice.rawValue)
                }
            }
            .animation(motion, value: period)
        }
    }

    private func segmentTitle(_ choice: PlanningPeriod) -> String {
        guard choice != .someday, narrow || (choice == period && plan.filters.offset > 0) else { return choice.title }
        return choice == .week ? "Week" : "Month"
    }

    private func choose(_ choice: PlanningPeriod) {
        filters.browse()
        if choice != period { changePeriod(choice) }
    }

    // MARK: Filters

    private var tools: some View {
        UpcomingLine(spacing: 6, lineSpacing: 2) {
            HStack(spacing: 0) {
                listMenu
                if !library.labels.isEmpty { labelMenu }
                toggle("Flagged", icon: filters.flagged ? "flag.fill" : "flag",
                       on: $filters.flagged, id: "flagged")
                toggle("Deadlines", icon: "calendar.badge.exclamationmark",
                       on: $filters.deadlines, id: "deadlines")
            }
            HStack(spacing: 0) {
                if period != .someday {
                    arrow(forward: false)
                    dateMenu
                    arrow(forward: true)
                }
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
    }

    private func icon(_ symbol: String, selected: Bool = false) -> some View {
        Image(systemName: symbol)
            .font(PlanStyle.icon)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(selected ? PlanStyle.inverse : PlanStyle.ink)
            .frame(width: PlanStyle.hit - 8, height: PlanStyle.hit - 8)
            .background(selected ? PlanStyle.ink : .clear, in: .circle)
            .frame(width: PlanStyle.hit, height: PlanStyle.hit)
            .contentShape(.rect)
    }

    private func toggle(_ title: String, icon symbol: String, on: Binding<Bool>, id: String) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            icon(symbol, selected: on.wrappedValue)
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(on.wrappedValue ? .isSelected : [])
        .accessibilityIdentifier("upcoming." + id)
        .help(title)
    }

    private var listMenu: some View {
        let label = library.list(filters.listID)?.displayTitle ?? "All lists"
        return Menu {
            Picker("List", selection: $filters.listID) {
                Text("All lists").tag(nil as UUID?)
                ForEach(library.lists) { list in
                    Text(library.hierarchy.path(for: list.id)).tag(Optional(list.id))
                }
            }
        } label: {
            icon("tray", selected: filters.listID != nil)
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier("upcoming.lists")
        .help(label)
    }

    private var labelMenu: some View {
        let label = filters.labelID.flatMap(library.label)?.name ?? "All labels"
        return Menu {
            Picker("Label", selection: $filters.labelID) {
                Text("All labels").tag(nil as UUID?)
                ForEach(library.labels) { label in
                    Text(label.name).tag(Optional(label.id))
                }
            }
        } label: {
            icon("tag", selected: filters.labelID != nil)
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier("upcoming.labels")
        .help(label)
    }

    private var dateMenu: some View {
        let all = period == .week ? "All days" : "All weeks"
        return Menu {
            Picker(plan.rangeTitle, selection: $filters.slice) {
                Text(all).tag(nil as Date?)
                ForEach(plan.slices) { slice in
                    Text(slice.label).tag(Optional(slice.id))
                }
            }
        } label: {
            icon("calendar", selected: filters.slice != nil)
        }
        .accessibilityLabel(plan.selected?.label ?? all)
        .accessibilityValue(plan.selected?.spoken ?? plan.rangeTitle)
        .accessibilityIdentifier("upcoming.date")
        .help(plan.selected?.spoken ?? "\(all) · \(plan.rangeTitle)")
    }

    private func arrow(forward: Bool) -> some View {
        let enabled = forward || plan.filters.offset > 0
        let title = (forward ? "Next " : "Previous ") + (period == .week ? "week" : "month")
        return Button {
            filters.browse(plan.filters.offset + (forward ? 1 : -1))
        } label: {
            icon(forward ? "chevron.forward" : "chevron.backward")
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.32)
        .accessibilityLabel(title)
        .help(title)
        .accessibilityIdentifier(forward ? "upcoming.next" : "upcoming.previous")
    }

    /// Never leave a filter or a future period hidden after closing the tools.
    private var applied: some View {
        HStack(spacing: 4) {
            if filters.offset > 0 {
                Button { filters.browse() } label: { icon("arrow.uturn.backward") }
                    .accessibilityLabel("Return to today")
                    .help("Return to today")
                    .accessibilityIdentifier("upcoming.today")
            }
            Button {
                withAnimation(motion) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    if filters.flagged { Image(systemName: "flag.fill") }
                    if filters.deadlines { Image(systemName: "calendar.badge.exclamationmark") }
                    Text(appliedText).lineLimit(type.isAccessibilitySize ? nil : 2)
                }
                .font(PlanStyle.detail.weight(.medium))
                .foregroundStyle(PlanStyle.secondary)
                .padding(.leading, 4)
                .frame(minHeight: PlanStyle.hit)
                .contentShape(.rect)
            }
            .accessibilityLabel([appliedText, filters.flagged ? "Flagged" : nil,
                                 filters.deadlines ? "Deadlines" : nil].compactMap { $0 }.joined(separator: ", "))
            .accessibilityIdentifier("upcoming.applied")
            .help(expanded ? "Hide filters" : "Edit filters")
            if filters.isFiltering {
                Button { filters.clear() } label: { icon("xmark.circle.fill") }
                    .accessibilityLabel("Clear filters")
                    .help("Clear filters")
                    .accessibilityIdentifier("upcoming.clear")
            }
        }
    }

    private var appliedText: String {
        let when = plan.selected?.label ?? (filters.offset > 0 ? plan.rangeTitle : nil)
        let list = library.list(filters.listID)?.displayTitle
        let label = filters.labelID.flatMap(library.label).map { "#" + $0.name }
        return [when, list, label, "\(plan.count) open"].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Floating date outline

private typealias DateSectionID = UpcomingTasks.Section.ID

/// Resolve the anchors in the viewport overlay. No per-pixel scroll state
/// or row geometry is published back to the task list.
private struct DateSectionBounds: PreferenceKey {
    static var defaultValue: [DateSectionID: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [DateSectionID: Anchor<CGRect>], nextValue: () -> [DateSectionID: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func upcomingSection(_ id: UpcomingTasks.Section.ID) -> some View {
        self.id(id)
            .anchorPreference(key: DateSectionBounds.self, value: .bounds) { [id: $0] }
    }

    func upcomingOutline(plan: UpcomingTasks, enabled: Bool,
                         jump: @escaping (UpcomingTasks.Section.ID) -> Void) -> some View {
        overlayPreferenceValue(DateSectionBounds.self) { bounds in
            if enabled, plan.period != .someday, plan.sections.count > 1 {
                GeometryReader { viewport in
                    let line = min(88, viewport.size.height / 4)
                    let current = plan.sections.last { section in
                        guard let anchor = bounds[section.id] else { return false }
                        return viewport[anchor].minY <= line
                    }?.id ?? plan.sections.first?.id
                    DateOutline(sections: plan.sections, current: current,
                                viewport: viewport.size, jump: jump)
                }
            }
        }
    }
}

/// The marks stay in the leading margin. The date list floats over the
/// page, so moving between it and the marks never changes a task's position.
private struct DateOutline: View {
    let sections: [UpcomingTasks.Section]
    let current: DateSectionID?
    let viewport: CGSize
    let jump: (DateSectionID) -> Void

    private struct OutlineRow: Hashable { let id: DateSectionID }
    @State private var overMarks = false
    @State private var overDates = false
    private var hovering: Bool { overMarks || overDates }
    @State private var hoveredRow: DateSectionID?
    @State private var pinned = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(macOS)
    @Environment(AppEnvironment.self) private var env
    private var expanded: Bool {
        get { env.workbench.showsUpcomingOutline }
        nonmutating set { env.workbench.showsUpcomingOutline = newValue }
    }
    private let margin: CGFloat = 36
    private let lineHeight: CGFloat = 32
    private let panelWidth: CGFloat = 246
    #else
    @State private var expanded = false
    private let margin: CGFloat = 44
    private let lineHeight: CGFloat = 44
    private let panelWidth: CGFloat = 280
    #endif

    var body: some View {
        ZStack(alignment: .leading) {
            if pinned {
                Color.clear.contentShape(.rect)
                    .onTapGesture { close() }
                    .accessibilityHidden(true)
            }
            HStack(spacing: 0) {
                marks.onHover { overMarks = $0 }
                if expanded {
                    dates
                        .onHover { overDates = $0 }
                        .transition(.opacity)
                }
            }
            .task(id: hovering) {
                guard !pinned, hovering != expanded else { return }
                // Ignore a quick pass over the margin and give the pointer
                // a little time to cross from the marks to the panel.
                try? await Task.sleep(for: .milliseconds(hovering ? 120 : 160))
                guard !Task.isCancelled, !pinned else { return }
                if hovering { expanded = true } else { close() }
            }
            .onKeyPress(.escape) {
                guard expanded else { return .ignored }
                close()
                return .handled
            }
            .accessibilityAction(.escape) { close() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: expanded)
        .onChange(of: sections.map(\.id)) { close() }
        .onChange(of: expanded) {
            if !expanded {
                pinned = false
                overDates = false
                hoveredRow = nil
            }
        }
        .onDisappear { close() }
    }

    private func close() {
        expanded = false
    }

    private var marks: some View {
        let step = max(4, min(13, (viewport.height - 100) / CGFloat(sections.count)))
        return Button {
            if pinned { close() }
            else { expanded = true; pinned = true }
        } label: {
            VStack(spacing: 0) {
                ForEach(sections) { section in
                    let active = section.id == current
                    Capsule().fill(PlanStyle.ink.opacity(active ? 0.9 : 0.24))
                        .frame(width: active ? 17 : 11, height: 2)
                        .frame(width: 18, height: step, alignment: .leading)
                }
            }
            .frame(width: margin)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(PlanPressStyle())
        .accessibilityLabel("Jump to date")
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .accessibilityIdentifier("upcoming.jump")
    }

    private var dates: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(sections) { section in
                        destination(section)
                    }
                }
                .padding(6)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: min(panelWidth, viewport.width - margin - 12),
                   height: min(max(lineHeight, viewport.height - 100), CGFloat(sections.count) * lineHeight + 12))
            .onAppear {
                if let current { reader.scrollTo(OutlineRow(id: current), anchor: .center) }
            }
        }
        .background(PlanStyle.floating, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(PlanStyle.ink.opacity(0.09)) }
        .shadow(color: Color.black.opacity(0.16), radius: 16, y: 6)
        .accessibilityIdentifier("upcoming.outline")
    }

    private func destination(_ section: UpcomingTasks.Section) -> some View {
        let active = section.id == current
        let count = section.tasks.count
        return Button {
            close()
            jump(section.id)
        } label: {
            HStack(spacing: 8) {
                Circle().fill(active ? PlanStyle.ink : .clear).frame(width: 5, height: 5)
                Text(section.title)
                    .font(PlanStyle.control.weight(active ? .semibold : .regular))
                    .foregroundStyle(PlanStyle.ink)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text("\(count)")
                    .font(PlanStyle.detail)
                    .monospacedDigit()
                    .foregroundStyle(PlanStyle.secondary)
            }
            .padding(.horizontal, 11)
            .frame(height: lineHeight)
            .background(hoveredRow == section.id ? PlanStyle.well : .clear, in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(PlanPressStyle())
        .onHover { inside in
            if inside { hoveredRow = section.id }
            else if hoveredRow == section.id { hoveredRow = nil }
        }
        .accessibilityLabel(section.title)
        .accessibilityValue(count == 1 ? "1 task" : "\(count) tasks")
        .accessibilityAddTraits(active ? .isSelected : [])
        .id(OutlineRow(id: section.id))
    }
}

/// Arrange two groups at opposite edges, or stack them when space is
/// tight. Each picker and the animated selection stay mounted exactly once,
/// including while an iPad detail column is changing width.
private nonisolated struct UpcomingLine: Layout {
    let spacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(width: proposal.width, subviews: subviews)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? frames.last?.maxX ?? 0
        return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(width: CGFloat?, subviews: Subviews) -> [CGRect] {
        guard subviews.count == 2 else { return [] }
        let left = subviews[0].sizeThatFits(.unspecified)
        let right = subviews[1].sizeThatFits(.unspecified)
        let required = left.width + spacing + right.width
        let available = width.flatMap { $0.isFinite ? $0 : nil } ?? required
        if required <= available {
            let mid = max(left.height, right.height) / 2
            return [
                CGRect(origin: CGPoint(x: 0, y: mid - left.height / 2), size: left),
                CGRect(origin: CGPoint(x: available - right.width, y: mid - right.height / 2), size: right),
            ]
        }
        let proposal = ProposedViewSize(width: available, height: nil)
        let first = subviews[0].sizeThatFits(proposal)
        let second = subviews[1].sizeThatFits(proposal)
        return [
            CGRect(origin: .zero, size: first),
            CGRect(origin: CGPoint(x: 0, y: first.height + lineSpacing), size: second),
        ]
    }
}

private struct PlanPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        #if os(macOS)
        NXPressable(.dim).makeBody(configuration: configuration)
        #else
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
        #endif
    }
}

private enum PlanStyle {
    #if os(iOS)
    static let ink = OL.ink
    static let inverse = OL.onAccent
    static let secondary = OL.muted
    static let floating = OL.Tint.panel.color
    static let well = OL.sunken
    static let hit: CGFloat = 44
    static let tab = OLFont.chip
    static let icon = OLFont.link
    static let control = OLFont.chip
    static let detail = OLFont.meta
    static let heading = OLFont.rowTitleStrong
    #else
    static let ink = NX.ink
    static let inverse = NX.onPrimary
    static let secondary = NX.textSecondary
    static let floating = NX.rowRaised
    static let well = NX.ink(0.06)
    static let hit: CGFloat = 34
    static let tab = Font.system(size: NXType.row)
    static let icon = Font.system(size: NXGlyph.row, weight: .medium)
    static let control = Font.system(size: NXType.body)
    static let detail = Font.system(size: NXType.callout)
    static let heading = Font.system(size: NXType.headline, weight: .semibold)
    #endif
}

/// Distinguish a quiet period from an empty intersection of filters.
struct UpcomingEmpty: View {
    let plan: UpcomingTasks
    @Binding var filters: UpcomingFilters
    let addTask: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(PlanStyle.heading)
                .foregroundStyle(PlanStyle.ink)
            if plan.filters.isFiltering {
                action("Clear filters") { filters.clear() }
                    .accessibilityIdentifier("upcoming.empty.clear")
            } else if plan.period == .someday {
                Text("Choose Someday in a task’s date picker to keep it here.")
                    .font(PlanStyle.control)
                    .foregroundStyle(PlanStyle.secondary)
                action("Add a Someday task", perform: addTask)
                    .accessibilityIdentifier("upcoming.empty.add")
            } else {
                action(plan.period == .week ? "Next week" : "Next month") { filters.browse(plan.filters.offset + 1) }
                    .accessibilityIdentifier("upcoming.empty.next")
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private func action(_ title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title)
                .font(PlanStyle.control.weight(.semibold))
                .foregroundStyle(PlanStyle.inverse)
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
                .frame(minHeight: PlanStyle.hit)
                .background(PlanStyle.ink, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(PlanPressStyle())
        .padding(.top, 6)
    }

    private var title: String {
        if plan.filters.isFiltering { return "No matching tasks" }
        if plan.filters.offset > 0 { return "No open tasks · \(plan.rangeTitle)" }
        switch plan.period {
        case .week: return "No open tasks this week"
        case .month: return "No open tasks this month"
        case .someday: return "Nothing saved for later"
        }
    }
}
