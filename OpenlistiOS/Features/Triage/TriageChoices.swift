//
//  TriageChoices.swift
//  OpenlistiOS
//

import SwiftUI

/// How a triage card's choices are set out, by the room their card has:
/// chips that wrap (a phone), a list of rows whose names wrap (the
/// accessibility text sizes, where a chip would cut a list's name short), or
/// two columns, the lists on the left and the days on the right, as the
/// Mac's triage card sets them (a wide window: an iPad's).
enum TriageChoiceArrangement: Equatable {
    case chips
    case rows
    case columns

    /// The choices' card wide enough for two columns of rows and day tiles.
    static let columnsWidth: CGFloat = 560

    init(width: CGFloat, dynamicTypeSize: DynamicTypeSize) {
        if dynamicTypeSize.isAccessibilitySize {
            self = .rows
        } else if width >= Self.columnsWidth {
            self = .columns
        } else {
            self = .chips
        }
    }
}

/// A choice's name on the card under the task: "Move to", "When", in a
/// module's small capitals.
struct TriageChoiceLabel: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(OLFont.unit)
            .foregroundStyle(OL.muted)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A choice as a row the width of its column: a list with its glyph and how
/// many are open in it, or a day. Its name wraps rather than being cut short,
/// so at the accessibility sizes "Weekend in Kyoto" reads whole. Picked, it
/// takes the accent, as a picked chip does.
struct TriageChoiceRow: View {
    let title: String
    var glyph: String?
    var symbol: String?
    /// Open tasks in the list, trailing in grey.
    var count: Int?
    var isOn = false
    let action: () -> Void
    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                // On the first line's baseline, beside a name that wraps.
                if let glyph = OLListSymbol.drawn(glyph) {
                    Text(Image(systemName: glyph)).font(.system(size: 17 * scale, weight: .medium))
                } else if let symbol {
                    Text(Image(systemName: symbol)).font(.system(size: 17 * scale, weight: .medium))
                }
                Text(title)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isOn {
                    Image(systemName: "checkmark").font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                if let count {
                    Text(count.formatted())
                        .monospacedDigit()
                        .foregroundStyle(isOn ? OL.onAccent : OL.muted)
                }
            }
            .font(OLFont.chip)
            .foregroundStyle(isOn ? OL.onAccent : OL.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(isOn ? OL.accent : OL.sunken, in: .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.hoverEffect, .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .olFeedback(.selection, trigger: isOn)
        .accessibilityValue(count.map { $0 == 1 ? "1 open" : "\($0) open" } ?? "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The days ahead as tiles, today first, each with a dot for every task
/// already due that day (up to four), as the Mac's triage card offers them:
/// which day to give it, and how full each is. Today and tomorrow are named
/// for VoiceOver as the chips name them.
struct TriageDayGrid: View {
    let now: Date
    let calendar: Calendar
    /// How many days it offers, a week and a day.
    var days = 8
    /// Tiles a row: four beside the lists, all eight across a card of its own.
    var columns = 4
    /// Open tasks due on each day, by its start.
    let load: [Date: Int]
    let isOn: (Date) -> Bool
    /// What a tile does, where it does more than pick: dates the card.
    var hint: String?
    let pick: (Date) -> Void

    var body: some View {
        let today = calendar.startOfDay(for: now)
        let dates = (0..<days).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(Array(dates.enumerated()), id: \.element) { offset, day in
                TriageDayTile(day: day, offset: offset, load: load[day] ?? 0, isOn: isOn(day), hint: hint) { pick(day) }
            }
        }
    }

    /// Open tasks due on each day from today, by the day's start.
    static func load(of tasks: [Block], now: Date, calendar: Calendar) -> [Date: Int] {
        let today = calendar.startOfDay(for: now)
        var load: [Date: Int] = [:]
        for task in tasks where !task.isCompleted {
            guard let due = task.dueDate else { continue }
            let day = calendar.startOfDay(for: due)
            if day >= today { load[day, default: 0] += 1 }
        }
        return load
    }
}

private struct TriageDayTile: View {
    let day: Date
    let offset: Int
    let load: Int
    let isOn: Bool
    var hint: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                // Every tile but today's by its weekday, so the row reads as a week.
                Text(offset == 0 ? "Today" : day.formatted(.dateTime.weekday(.abbreviated)))
                    .font(OLFont.unit)
                    .foregroundStyle(isOn ? OL.onAccent : OL.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 2) {
                    if isOn {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    Text(day.formatted(.dateTime.day()))
                        .font(.title3.weight(.medium))
                        .monospacedDigit()
                }
                .foregroundStyle(isOn ? OL.onAccent : OL.ink)
                HStack(spacing: 3) {
                    ForEach(0..<min(load, 4), id: \.self) { _ in
                        Circle().fill(isOn ? OL.onAccent : OL.muted).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(isOn ? OL.accent : OL.sunken, in: .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.hoverEffect, .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .olFeedback(.selection, trigger: isOn)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue([offset < 2 ? day.formatted(.dateTime.weekday(.wide).day().month(.wide)) : nil,
                             load == 0 ? "nothing due" : "\(load) due"].compactMap(\.self).joined(separator: ", "))
        .accessibilityHint(hint ?? "")
        .accessibilityInputLabels([name, day.formatted(.dateTime.weekday(.wide))])
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    /// "Today", "Tomorrow", then "Saturday 26 September".
    private var name: String {
        switch offset {
        case 0: "Today"
        case 1: "Tomorrow"
        default: day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
    }
}

/// Holds a chip to the width of the card it's on, its words shortened, where
/// the flow it's in would let it run past the card's edge. Before the card is
/// measured, it lets the chip be.
struct TriageChipFit: Layout {
    let width: CGFloat

    private func limit(_ proposed: CGFloat?) -> CGFloat? {
        guard width > 0 else { return proposed }
        return min(proposed ?? width, width)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: limit(proposal.width), height: proposal.height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

extension View {
    func triageChipFit(_ width: CGFloat) -> some View {
        TriageChipFit(width: width) { self }
    }
}

/// Chips in rows that wrap, as `OLFlowLayout` sets them, except that a last
/// row never holds one chip alone under a row of three or more: the row
/// above gives it its last chip, so "Next week" keeps the calendar company
/// rather than the calendar standing on a row of its own.
struct TriageFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let rows = arrange(sizes, limit: proposal.width ?? .infinity)
        let width = rows.map { width(of: $0, sizes) }.max() ?? 0
        let height = rows.map { height(of: $0, sizes) }.reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var y = bounds.minY
        for row in arrange(sizes, limit: bounds.width) {
            let rowHeight = height(of: row, sizes)
            var x = bounds.minX
            for index in row {
                let size = CGSize(width: min(sizes[index].width, bounds.width), height: sizes[index].height)
                subviews[index].place(at: CGPoint(x: x, y: y + (rowHeight - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += rowHeight + lineSpacing
        }
    }

    private func width(of row: [Int], _ sizes: [CGSize]) -> CGFloat {
        row.map { sizes[$0].width }.reduce(0, +) + spacing * CGFloat(max(0, row.count - 1))
    }

    private func height(of row: [Int], _ sizes: [CGSize]) -> CGFloat {
        row.map { sizes[$0].height }.max() ?? 0
    }

    private func arrange(_ sizes: [CGSize], limit: CGFloat) -> [[Int]] {
        var rows: [[Int]] = []
        var row: [Int] = []
        for index in sizes.indices {
            if !row.isEmpty, width(of: row + [index], sizes) > limit {
                rows.append(row)
                row = []
            }
            row.append(index)
        }
        if !row.isEmpty { rows.append(row) }
        // One chip alone under three or more: the row above gives it its last.
        if rows.count > 1, rows[rows.count - 1].count == 1, rows[rows.count - 2].count >= 3,
           let moved = rows[rows.count - 2].last,
           width(of: [moved] + rows[rows.count - 1], sizes) <= limit {
            rows[rows.count - 2].removeLast()
            rows[rows.count - 1].insert(moved, at: 0)
        }
        return rows
    }
}
