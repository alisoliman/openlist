import SwiftData
import SwiftUI

struct UpcomingScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.showsWorkspaceToolbar) private var workspace
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]
    private let scope = PhoneRoute.upcoming.screenIdentifier
    @State private var folded: Set<UpcomingTasks.Section.ID> = []
    @State private var showsFilters = false
    @State private var destination: OLPageJump?

    var body: some View {
        let tasks = library.tasksInOutlineOrder(blocks: blocks)
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let current = env.navigator.plan
            let plan = UpcomingTasks(period: current.period, filters: current.filters, library: library, tasks: tasks,
                                     slots: env.calendar.visibleBlocks, closing: env.actions.closing,
                                     now: env.now, calendar: env.settings.calendar)
            GeometryReader { column in
                page(plan, wide: workspace && column.size.width >= 600)
            }
        }
    }

    private func page(_ plan: UpcomingTasks, wide: Bool) -> some View {
        @Bindable var navigator = env.navigator
        let canJump = plan.period != .someday && plan.sections.count > 1
        let outline = wide && canJump
        // Keyboard navigation and selection only visit rows on screen.
        let ids = plan.sections.filter { !folded.contains($0.id) }.flatMap { $0.tasks.map(\.id) }
        return OLScreen(identifier: scope, jump: destination) {
            OLPageBar {
                if type <= .xLarge { OLPageTitle("Upcoming") }
            } trailing: {
                if canJump && !wide { dateMenu(plan) }
                Menu {
                    Button("Select tasks", systemImage: "checkmark.circle") { env.selection.begin(in: scope) }
                        .disabled(ids.isEmpty)
                    Button("Search", systemImage: "magnifyingglass") { navigator.openSearch() }
                } label: {
                    OLRoundGlyph(symbol: "ellipsis")
                }
                .accessibilityLabel("Upcoming options")
                .accessibilityIdentifier("upcoming.more")
            }
            if type > .xLarge { OLPageTitle("Upcoming") }
        } content: {
            UpcomingControls(plan: plan, library: library, filters: $navigator.plan.filters,
                             expanded: $showsFilters) { navigator.plan.period = $0 }
                .padding(.top, 8)
            if env.awaitsFirstImport(library) {
                OLLoadingState("Getting your tasks from iCloud…")
                    .padding(.top, 28)
            } else if plan.sections.isEmpty {
                UpcomingEmpty(plan: plan, filters: $navigator.plan.filters, first: library.tasks.isEmpty) {
                    navigator.open(.capture(navigator.captureRequest))
                }
                .padding(.top, 28)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(plan.sections) { section in
                        OLQuietFold(section.title, identifier: section.id == .earlier ? "upcoming.earlier" : nil,
                                    count: section.tasks.count, showsCountWhenExpanded: false,
                                    isExpanded: expanded(section.id)) {
                            // A nested lazy stack can leave the landing row out
                            // of the accessibility tree after a date jump. Keep
                            // short sections mounted and virtualize long lists.
                            OLPageRows(section.tasks, lazy: section.tasks.count > 24) { task, separator in
                                let timing = plan.timing[task.id]
                                let detail = Self.planDetail(for: task, timing: timing, now: env.now, calendar: env.settings.calendar)
                                let needsList = plan.period != .someday && (plan.filters.listID == nil || detail != nil)
                                let list = needsList ? library.list(task.listID)?.displayTitle : nil
                                PhoneTaskRow(task: task, context: timing?.coversPlannedDay == true ? .calendar : .list,
                                             subtitle: list.map { [$0, detail].compactMap(\.self).joined(separator: " · ") } ?? detail,
                                             separator: separator, slot: timing?.time, agendaDay: timing?.day)
                            }
                        }
                        .padding(.top, 8)
                        // Leave the destination's heading just below the pinned bar.
                        // Only the scroll target includes this space.
                        .padding(.top, OLCompactBar.height)
                        .upcomingSection(section.id)
                        .padding(.top, -OLCompactBar.height)
                    }
                }
                .padRowOrder(ids.map { PadRowEntry(task: $0, scrollID: $0) })
            }
        }
        .padding(.leading, outline ? 44 - PadLayout.pageLeading : 0)
        .upcomingOutline(plan: plan, enabled: outline && !env.selection.isSelecting(in: scope), jump: jump)
        .olSelectionScope(scope)
        .olPullToSearch { navigator.openSearch() }
        .onChange(of: plan.period) { folded.removeAll() }
        .onChange(of: plan.filters) { folded.removeAll() }
        .onChange(of: ids) { _, visible in
            if navigator.tab == .upcoming, env.selection.isSelecting(in: scope) {
                env.selection.keep(Set(visible))
            }
        }
    }

    /// The compact bar repeats this menu while the dates scroll offscreen.
    /// Jumping to a heading leaves the filters untouched.
    private func dateMenu(_ plan: UpcomingTasks) -> some View {
        Menu {
            ForEach(plan.sections) { section in
                let count = section.tasks.count
                Button(section.title) { jump(section.id) }
                    .accessibilityValue(count == 1 ? "1 task" : "\(count) tasks")
            }
            Divider()
            Button("Back to top", systemImage: "arrow.up.to.line") {
                destination = OLPageJump(target: nil)
            }
        } label: {
            OLRoundGlyph(symbol: "list.bullet")
        }
        .accessibilityLabel("Jump to date")
        .accessibilityHint("Scroll to a day without changing filters.")
        .accessibilityIdentifier("upcoming.jump")
    }

    private func jump(_ id: UpcomingTasks.Section.ID) {
        // Let a folded section lay out its rows before scrolling.
        folded.remove(id)
        destination = OLPageJump(target: id)
    }

    /// The row's trailing position holds the deadline first, otherwise
    /// the time or planned day. Preserve a different plan beside the list.
    static func planDetail(for task: Block, timing: UpcomingTasks.Timing?, now: Date, calendar: Calendar) -> String? {
        let headingShowsPlan = timing?.coversPlannedDay == true
        if !headingShowsPlan, let deadline = task.deadline, task.when.hasDay,
           !task.when.repeatsDeadline(deadline, calendar: calendar) {
            return "Planned \(task.when.label(now: now, calendar: calendar))"
        }
        if let time = timing?.time, task.deadline != nil || !headingShowsPlan {
            return CompactText.clock(time, calendar: calendar)
        }
        if headingShowsPlan, task.isEvening, timing?.time == nil { return "Evening" }
        return nil
    }

    private func expanded(_ id: UpcomingTasks.Section.ID) -> Binding<Bool> {
        Binding(get: { !folded.contains(id) }, set: { open in
            if open { folded.remove(id) } else { folded.insert(id) }
        })
    }
}
