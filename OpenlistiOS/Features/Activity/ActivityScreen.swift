//
//  ActivityScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// Activity (`PhoneActivity`), from the Today ring (a long press on the
/// Today tab) and Settings: back, "Activity" and the streak under it, the
/// last twelve weeks as an ink heatmap (a column a week, today outlined)
/// whose days pick the day below, "Search finished tasks", and the day's
/// card: "4 done", its date, and what was done with when. The heatmap
/// fades in a week at a time the first time it shows; the streak and the
/// day's count roll.
struct ActivityScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var type
    @State private var heatmap: ActivityHeatmap?
    @State private var heatmapCache = ActivityHeatmapCache()
    /// The saved history couldn't be read: the page says so, with Try
    /// Again, rather than look as if nothing was done.
    @State private var unreadable = false
    /// The picked day; nil for today.
    @State private var day: Date?
    @State private var query = ""
    @FocusState private var searching: Bool

    var body: some View {
        let navigator = env.navigator
        let now = env.now
        let calendar = env.settings.calendar
        let today = calendar.startOfDay(for: now)
        let selected = day ?? today
        OLScreen(identifier: PhoneRoute.activity.screenIdentifier) {
            VStack(alignment: .leading, spacing: 0) {
                OLPageBar {
                    OLRoundBackButton(env.backTitle(for: .activity)) { navigator.pop() }
                } trailing: {
                    if day != nil || !query.isEmpty {
                        Button { select(nil) } label: {
                            Text("Today")
                                .font(OLFont.buttonSmall)
                                .foregroundStyle(OL.ink)
                                .frame(minHeight: 44)
                                .contentShape(.rect)
                        }
                        .buttonStyle(OLPressStyle())
                        .accessibilityIdentifier("activity.today")
                    }
                }
                OLTitle("Activity")
                    .padding(.horizontal, OLMetrics.contentInset)
                    .padding(.top, 8)
                if let heatmap {
                    Text(summary(heatmap))
                        .font(.subheadline)
                        .foregroundStyle(OL.muted)
                        .contentTransition(.numericText(value: Double(heatmap.streak)))
                        .animation(style.fading(OLStyle.snappy), value: heatmap.streak)
                        .padding(.horizontal, OLMetrics.contentInset)
                        .padding(.top, 4)
                        .accessibilityIdentifier("activity.summary")
                }
            }
        } content: {
            if let heatmap {
                ActivityGrid(heatmap: heatmap, selection: selected, today: today) { picked in
                    select(picked == today ? nil : picked)
                }
                .padding(.top, 18)
                legend(heatmap)
                    .padding(.top, 10)
                searchField
                    .padding(.top, 16)
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    dayCard(heatmap: heatmap, day: selected, today: today, now: now)
                        .padding(.top, 12)
                } else {
                    results(heatmap: heatmap, now: now)
                        .padding(.top, 12)
                }
            } else if unreadable {
                OLLoadFailure("Couldn’t read saved activity.", retry: reload)
                    .padding(.top, 40)
                    .accessibilityIdentifier("activity.unreadable")
            }
        }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in reload() }
        .onChange(of: env.remoteChangeCount) { reload() }
        .onChange(of: env.settings.firstWeekday) { reload() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in reload() }
    }

    private func select(_ date: Date?) {
        searching = false
        withAnimation(style.fading(OLStyle.snappy)) {
            query = ""
            day = date
        }
    }

    private func legend(_ heatmap: ActivityHeatmap) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text("\(heatmap.total) done in 12 weeks")
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                Text("Fewer")
                ForEach(0..<5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(ActivityGrid.fill(level))
                        .frame(width: 10, height: 10)
                }
                Text("More")
            }
            .accessibilityHidden(true)
        }
        .font(.caption)
        .foregroundStyle(OL.muted)
        .padding(.horizontal, OLMetrics.contentInset)
    }

    /// A run of active days, or the period being shown.
    private func summary(_ heatmap: ActivityHeatmap) -> String {
        if heatmap.streak > 0 { return "\(heatmap.streak)-day streak" }
        return heatmap.total == 0 ? "No completions recorded" : "Last 12 weeks"
    }

    // MARK: Search

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(OL.muted)
            TextField("Search finished tasks", text: $query,
                      prompt: Text("Search finished tasks").foregroundStyle(OL.muted))
                .font(.subheadline)
                .foregroundStyle(OL.ink)
                .focused($searching)
                .submitLabel(.search)
                .accessibilityIdentifier("activity.search")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(OL.muted)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                        .contentShape(.hoverEffect, .circle)
                }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(OL.Tint.glass.color, in: .capsule)
        .contentShape(.capsule)
        .onTapGesture { searching = true }
    }

    /// Every finished task in the twelve weeks whose title has the words,
    /// newest first, with the day and time it was done.
    private func results(heatmap: ActivityHeatmap, now: Date) -> some View {
        let calendar = env.settings.calendar
        let found = Self.finished(matching: query, in: heatmap)
        return card {
            header(found.isEmpty ? "None found" : found.count == 1 ? "1 found" : "\(found.count) found",
                   count: found.count, detail: "in 12 weeks")
        } rows: {
            ForEach(found) { item in
                let offset = TaskWhen.dayOffset(from: now, to: item.date, calendar: calendar)
                doneRow(item, time: "\(TaskWhen.shortDay(item.date, offset: offset, now: now, calendar: calendar)) · \(CompactText.clock(item.date, calendar: calendar))")
            }
        }
        .accessibilityIdentifier("activity.results")
    }

    /// Search by task name, list or both.
    static func finished(matching query: String, in heatmap: ActivityHeatmap) -> [ActivityCompletion] {
        heatmap.finished(matching: query)
    }

    // MARK: The picked day

    private func dayCard(heatmap: ActivityHeatmap, day: Date, today: Date, now: Date) -> some View {
        let calendar = env.settings.calendar
        let entry = heatmap.days.first { calendar.isDate($0.id, inSameDayAs: day) }
        let done = (entry?.completions ?? []).sorted { $0.date < $1.date }
        let count = entry?.count ?? 0
        return card {
            header("\(count) done", count: count, detail: OLFormat.eyebrowDate(day, calendar: calendar))
        } rows: {
            if done.isEmpty {
                Text(day == today ? "No completions recorded yet today." : "No completions recorded for this day.")
                    .font(.subheadline)
                    .foregroundStyle(OL.muted)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .overlay(alignment: .top) { Rectangle().fill(OL.line).frame(height: 1) }
            } else {
                ForEach(done) { item in
                    doneRow(item, time: CompactText.clock(item.date, calendar: calendar))
                }
            }
        }
        .id(day)
        .transition(.opacity)
        .accessibilityIdentifier("activity.day")
    }

    private func card(@ViewBuilder header: () -> some View, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header()
            VStack(spacing: 0) { rows() }
                .padding(.top, 10)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(OL.Tint.panel.color, in: .rect(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, OLMetrics.contentInset - 4)
    }

    /// "4 done" over the day's name, "Saturday 5 December".
    private func header(_ title: String, count: Int, detail: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                headerTitle(title, count: count)
                Spacer(minLength: 8)
                headerDetail(detail)
            }
            VStack(alignment: .leading, spacing: 2) {
                headerTitle(title, count: count)
                headerDetail(detail)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func headerTitle(_ title: String, count: Int) -> some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .tracking(-0.3)
            .foregroundStyle(OL.ink)
            .contentTransition(.numericText(value: Double(count)))
    }

    private func headerDetail(_ text: String) -> some View {
        Text(text)
            .font(OLFont.meta)
            .foregroundStyle(OL.muted)
    }

    private func doneRow(_ item: ActivityCompletion, time: String) -> some View {
        let task = item.taskID.flatMap { env.store.block(id: $0) }
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        return Button {
            if let task { env.navigator.open(.taskDetail(task.id)) }
        } label: {
            HStack(spacing: 12) {
                OLCheckmark(state: .done, size: 20)
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(OLMatchHighlight.attributed(item.title.isEmpty ? "Untitled" : item.title, words: words))
                            .font(.subheadline)
                            .foregroundStyle(OL.ink)
                            .lineLimit(type.isAccessibilitySize ? nil : 3)
                        if !item.listTitle.isEmpty {
                            Text(OLMatchHighlight.attributed(item.listTitle, words: words))
                                .font(OLFont.meta)
                                .foregroundStyle(OL.muted)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(time)
                        .font(OLFont.trailing)
                        .foregroundStyle(OL.muted)
                }
            }
            .padding(.vertical, 8)
            .frame(minHeight: 48)
            .overlay(alignment: .top) { Rectangle().fill(OL.line).frame(height: 1) }
            .contentShape(.rect)
        }
        .olTaskRowButton()
        .olTaskHighlight(false)
        .disabled(task == nil)
        .accessibilityElement(children: .combine)
    }

    private func reload() {
        let now = env.now
        // Saves that leave the completion history alone keep the heatmap.
        do {
            if try heatmapCache.refresh(store: env.store, now: now, calendar: env.settings.calendar) {
                heatmap = heatmapCache.heatmap
            }
            unreadable = false
        } catch {
            heatmapCache = ActivityHeatmapCache()
            heatmap = nil
            unreadable = true
        }
    }
}

/// `PhoneActivity`'s heatmap: twelve columns of weeks, their days down
/// them, each a rounded square shaded in ink by how many were done
/// (`ActivityBand`), today outlined in ink, the picked day ringed. No labels:
/// to VoiceOver each day is a button ("Saturday 5 December, 4 done"). It
/// fades in a week at a time the first time it shows (at once with Reduce
/// Motion).
struct ActivityGrid: View {
    let heatmap: ActivityHeatmap
    let selection: Date
    let today: Date
    let pick: (Date) -> Void
    @Environment(\.olStyle) private var style
    @State private var shownWeeks = 0

    static let gap: CGFloat = 5

    private var weeks: Int { Int((Double(heatmap.days.count) / 7).rounded(.up)) }

    var body: some View {
        Grid(horizontalSpacing: Self.gap, verticalSpacing: Self.gap) {
            ForEach(0..<7, id: \.self) { row in
                GridRow {
                    ForEach(0..<weeks, id: \.self) { week in
                        let index = week * 7 + row
                        Group {
                            if index < heatmap.days.count {
                                cell(heatmap.days[index])
                            } else {
                                Color.clear.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
                            }
                        }
                        .opacity(week < shownWeeks ? 1 : 0)
                    }
                }
            }
        }
        .padding(.horizontal, OLMetrics.contentInset - 4)
        .olFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Completions over the last 12 weeks")
        .accessibilityIdentifier("activity.heatmap")
        .task {
            guard shownWeeks == 0 else { return }
            if style.reduceMotion {
                withAnimation(OLStyle.crossFade) { shownWeeks = weeks }
                return
            }
            for week in 1...max(1, weeks) {
                withAnimation(.easeOut(duration: 0.25)) { shownWeeks = week }
                try? await Task.sleep(for: .milliseconds(45))
            }
        }
    }

    private func cell(_ day: ActivityHeatmapDay) -> some View {
        let isToday = day.id == today
        let picked = day.id == selection && !isToday
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Button { pick(day.id) } label: {
            shape
                .fill(Self.fill(ActivityBand.level(day.count)))
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if picked || (isToday && selection == today) {
                        shape.strokeBorder(OL.ink, lineWidth: 2).padding(-3)
                    } else if isToday {
                        Circle().fill(ActivityBand.level(day.count) > 2 ? OL.onAccent : OL.ink).frame(width: 5, height: 5)
                    }
                }
                .contentShape([.interaction, .hoverEffect], shape)
        }
        .buttonStyle(OLPressStyle(scale: 0.9))
        .accessibilityLabel("\(day.id.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(day.count) done")
        .accessibilityAddTraits(day.id == selection ? .isSelected : [])
    }

    /// The canvas's five inks: .06, .18, .38, .65 and full.
    static func fill(_ level: Int) -> Color {
        switch level {
        case 0: OL.ink.opacity(0.06)
        case 1: OL.ink.opacity(0.18)
        case 2: OL.ink.opacity(0.38)
        case 3: OL.ink.opacity(0.65)
        default: OL.ink
        }
    }
}
