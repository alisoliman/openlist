import SwiftData
import SwiftUI

extension AppRoute {
    var planningPeriod: PlanningPeriod? {
        switch self {
        case .thisWeek: .week
        case .thisMonth: .month
        case .someday: .someday
        default: nil
        }
    }

    static func upcoming(_ period: PlanningPeriod) -> Self {
        switch period {
        case .week: .thisWeek
        case .month: .thisMonth
        case .someday: .someday
        }
    }
}

struct NextUpcomingScreen: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Environment(\.nextStyle) private var style
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]

    var body: some View {
        let tasks = library.tasksInOutlineOrder(blocks: blocks)
        TimelineView(.periodic(from: .now, by: 60)) { context in
            page(tasks: tasks, now: context.now)
        }
    }

    private func page(tasks: [Block], now: Date) -> some View {
        @Bindable var workbench = env.workbench
        let period = env.navigator.route.planningPeriod ?? .week
        let plan = UpcomingTasks(period: period, filters: workbench.upcomingFilters, library: library, tasks: tasks,
                                 slots: env.calendar.visibleBlocks, closing: Set(workbench.closing.keys),
                                 now: now, calendar: env.settings.calendar)
        let groups = plan.sections.map { section in
            var group = NXGroup(id: "upcoming-\(section.id)", title: section.title, rows: section.tasks,
                                showsCountWhenExpanded: false, collapsible: true)
            if case .someday(let id) = section.id { group.glyph = library.list(id) }
            if case .earlier = section.id { group.icon = "clock.arrow.circlepath" }
            return group
        }
        let ids = NXGroupsStack.rowIDs(groups, workbench: workbench)
        let showLists = period != .someday && Set(plan.sections.flatMap(\.tasks).compactMap(\.listID)).count > 1
        let options = NXRowOptions(showList: showLists, listID: plan.filters.listID,
                                   filteredLabelID: plan.filters.labelID, now: now, timing: plan.timing)
        return ScrollViewReader { proxy in
            NXPageScroll(rowIDs: ids) {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id(ContentReveal.Anchor.pageHeader)
                    NXBarePageHeader(title: "Upcoming") { NXNewTaskButton() }
                    UpcomingControls(plan: plan, library: library, filters: $workbench.upcomingFilters,
                                     expanded: $workbench.showsUpcomingFilters) {
                        workbench.go(.upcoming($0))
                    }
                    .padding(.top, 10)
                    NXNewTaskSlot(top: 16, card: NXNewTaskCard(ring: 16, gap: 10))
                    if groups.isEmpty {
                        if workbench.shownNewTask == nil {
                            UpcomingEmpty(plan: plan, filters: $workbench.upcomingFilters, first: library.tasks.isEmpty) { workbench.newTask() }
                                .modifier(NXWaitForFirstImport())
                                .padding(.top, 28)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(zip(plan.sections, groups)), id: \.0.id) { section, group in
                                NXGroupView(group: group, options: options)
                                    .upcomingSection(section.id)
                            }
                        }
                        .padding(.top, 6)
                    }
                }
                .nxPartsForNewTask(workbench, style: style)
                .nxBarePage()
            }
            .nxNewTaskHints(leading: NXShellMetrics.pageSide, trailing: NXShellMetrics.inset + NXShellMetrics.pageSide)
            .upcomingOutline(plan: plan, enabled: workbench.shownNewTask == nil) { id in
                guard let i = plan.sections.firstIndex(where: { $0.id == id }) else { return }
                if !groups[i].isOpen(in: workbench) { groups[i].toggle(in: workbench) }
                withAnimation(style.ease(220)) { proxy.scrollTo(id, anchor: .top) }
            }
        }
        .modifier(NXPageEntrance())
    }
}
