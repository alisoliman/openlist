//
//  OLTaskRowParts.swift
//  OpenlistiOS
//

import SwiftUI

// Session C's task row (docs/design/ios-taste/C.md): the row every screen's
// `PhoneTaskRow` draws. A candidate to replace `OLTaskRow` once the Inbox
// and Select rows move to it.

// MARK: - Metadata chips

/// A row's value as a small capsule (`OLTrailing`'s chip form): a date on a
/// tinted well (late in `dangerSoft`, today in `accentSoft`, done in
/// `successSoft`, any other day in `sunken`) with a calendar glyph, so the
/// chip says "date" by its shape as well as its colour; a star or a repeat
/// alone as a bare glyph. 21 pt high at the default text size.
struct OLTaskChip: View {
    let trailing: OLTrailing
    @ScaledMetric(relativeTo: .caption) private var glyphSize: CGFloat = 10.5
    @ScaledMetric(relativeTo: .caption) private var bareGlyphSize: CGFloat = 12

    init(_ trailing: OLTrailing) { self.trailing = trailing }

    var body: some View {
        HStack(spacing: 3) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: isBare ? bareGlyphSize : glyphSize, weight: .semibold))
            }
            if let text = trailing.text { Text(text) }
        }
        .font(OLTaskRowMetrics.chipFont)
        .foregroundStyle(foreground)
        .lineLimit(1)
        .padding(.horizontal, isBare ? 0 : 7)
        .padding(.vertical, 2.5)
        .background { if !isBare { Capsule().fill(fill) } }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(trailing.accessibilityLabel ?? trailing.text ?? "")
    }

    /// A glyph with no words: a star, a repeat.
    private var isBare: Bool { trailing.text == nil }

    private var symbol: String? {
        if let symbol = trailing.symbol { return symbol }
        guard trailing.text != nil else { return nil }
        if trailing.isDue { return trailing.tone == .late ? "calendar.badge.exclamationmark" : "calendar" }
        switch trailing.tone {
        case .due: return "clock"
        case .done: return "checkmark"
        default: return nil
        }
    }

    private var foreground: Color {
        switch trailing.tone {
        case .muted: OL.muted
        case .due: OL.accentText
        case .late: OL.danger
        case .star: OL.star
        case .done: OL.successText
        }
    }

    private var fill: Color {
        switch trailing.tone {
        case .late: OL.dangerSoft
        case .due: OL.accentSoft
        case .done: OL.successSoft
        case .muted, .star: OL.sunken
        }
    }
}

/// Where a task comes from, as a row's metadata: its list's glyph and name
/// (or a parent's), quiet and unboxed beside the chips.
struct OLTaskSource: View {
    let text: String
    var icon: String?
    var accent: Color = OL.muted
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 4) {
            if let icon { OLListGlyph(icon: icon, accent: accent, size: 12) }
            Text(text)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .truncationMode(.middle)
        }
        .font(OLTaskRowMetrics.chipFont)
        .foregroundStyle(OL.muted)
        .padding(.vertical, 2.5)
    }
}

/// A row's chips, left to right, wrapping onto another line when they
/// don't fit; an item wider than the line (a long list path) is offered the
/// line's width, so it truncates rather than spilling out of the card.
nonisolated struct OLTaskMetaFlow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, lines.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for (index, size) in zip(line.indices, line.sizes) {
                subviews[index].place(at: CGPoint(x: x, y: y + (line.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private struct Line {
        var indices: [Int] = []
        var sizes: [CGSize] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width limit: CGFloat, subviews: Subviews) -> [Line] {
        var lines: [Line] = []
        var line = Line()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: limit.isFinite ? limit : nil, height: nil))
            let needed = line.indices.isEmpty ? size.width : line.width + spacing + size.width
            if needed > limit, !line.indices.isEmpty {
                lines.append(line)
                line = Line()
            }
            line.width = line.indices.isEmpty ? size.width : line.width + spacing + size.width
            line.height = max(line.height, size.height)
            line.indices.append(index)
            line.sizes.append(CGSize(width: min(size.width, limit), height: size.height))
        }
        if !line.indices.isEmpty { lines.append(line) }
        return lines
    }
}

// MARK: - Highlight

/// Words found in a title or note, lit where they occur: semibold, in the
/// accent's words on its soft well, so a match reads by weight as well as
/// colour.
enum OLMatchHighlight {
    static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    static func attributed(_ text: String, words: [String]) -> AttributedString {
        var attributed = AttributedString(text)
        for word in words where !word.isEmpty {
            var start = attributed.startIndex
            while start < attributed.endIndex, let range = attributed[start...].range(of: word, options: options) {
                attributed[range].inlinePresentationIntent = .stronglyEmphasized
                attributed[range].foregroundColor = OL.accentText
                attributed[range].backgroundColor = OL.accentSoft
                start = range.upperBound
            }
        }
        return attributed
    }

    /// The part of `note` around the first of `words` it holds, about a
    /// line's worth, cut at word boundaries: "…the tatami room before…".
    static func snippet(of note: String, words: [String], radius: Int = 28) -> String? {
        let flat = note.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard let hit = words.lazy.compactMap({ flat.range(of: $0, options: options) }).first else { return nil }
        var lower = flat.index(hit.lowerBound, offsetBy: -radius, limitedBy: flat.startIndex) ?? flat.startIndex
        var upper = flat.index(hit.upperBound, offsetBy: radius, limitedBy: flat.endIndex) ?? flat.endIndex
        // Out to whole words: a cut already at a space stays.
        if lower > flat.startIndex, flat[flat.index(before: lower)] != " ",
           let space = flat[lower..<hit.lowerBound].firstIndex(of: " ") {
            lower = flat.index(after: space)
        }
        if upper < flat.endIndex, flat[upper] != " ", let space = flat[hit.upperBound..<upper].lastIndex(of: " ") {
            upper = space
        }
        let body = flat[lower..<upper].trimmingCharacters(in: .whitespaces)
        return (lower > flat.startIndex ? "…" : "") + body + (upper < flat.endIndex ? "…" : "")
    }
}

// MARK: - The row

enum OLTaskRowMetrics {
    /// The DNA's list row: 54 pt with one line.
    static let rowHeight = OLMetrics.rowHeight
    static let checkbox: CGFloat = 24
    /// Beside the checkbox: 16 to its left, 12 between it and the words,
    /// which keeps the row hairline's 52 pt inset (`OLSeparator.task`).
    static let side: CGFloat = 16
    static let gap: CGFloat = 12
    /// A chip's words: 12 pt medium, tabular.
    static let chipFont = Font.caption.weight(.medium).monospacedDigit()
    /// The date chip's target: the HIG's 44 pt and a point to spare, so it
    /// still measures 44 wherever the row lands. A row under a header of
    /// fractional height sits between points, where a 44 pt frame turned to
    /// screen coordinates measured a hair under 44.
    static let dueTarget: CGFloat = 45
}

/// A task in a card: a 24 pt checkbox in its 44 pt target, the title, and
/// under it the row's metadata: an open task's priority first, as Task
/// detail's bars (`OLPriorityMeter`, as many filled as it's urgent, so it
/// reads without colour), then chips: its date, where it comes from, a
/// matched note.
/// 54 pt with one line, 66 with chips.
///
/// The checkbox ticks; the rest of the row opens the task. A `dueControl`
/// draws the date chip itself, as a target of its own at least 44 pt tall
/// over the chip (the row's date menu), outside the button that opens the task.
struct OLTaskChipRow<DueControl: View>: View {
    let title: String
    var state: OLCheck = .open
    var priority: TaskPriority = .none
    var depth = 0
    /// Words to light in the title and note (Find).
    var highlight: [String] = []
    var subtitle: String?
    var subtitleIcon: String?
    var subtitleAccent: Color = OL.muted
    /// A matched passage of the task's note, shown under the title.
    var note: String?
    var emphasizesTitle = false
    var trailing: OLTrailing?
    var separator: OLSeparator = .none
    var onToggle: () -> Void = {}
    let onOpen: () -> Void
    var dueControl: DueControl?
    /// Its task is open beside the row (an iPad's task column): the row's
    /// button reads as selected.
    var isOpen = false

    @State private var chipFrame: CGRect?
    /// The chips beside the title rather than under it, as `OLTaskRowLine`
    /// laid them out.
    @State private var chipsBeside = false
    /// A line of the title, at the default size 21 pt (callout's 16 on 21).
    @ScaledMetric(relativeTo: .callout) private var lineHeight: CGFloat = 21
    @ScaledMetric(relativeTo: .callout) private var rowHeight: CGFloat = OLTaskRowMetrics.rowHeight
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var hasMeta: Bool { showsPriority || trailing != nil || subtitle != nil || note != nil }

    /// With chips under it the words sit 10 pt in; alone, or with the chips
    /// beside it, the title centres in 54.
    private var verticalPadding: CGFloat {
        hasMeta && !(chipsBeside && !dynamicTypeSize.isAccessibilitySize) ? 10 : max(10, (rowHeight - lineHeight) / 2)
    }

    var body: some View {
        HStack(alignment: .top, spacing: OLTaskRowMetrics.gap) {
            OLCheckbox(state, size: OLTaskRowMetrics.checkbox, title: title, action: onToggle)
                // On the title's first line, however many lines follow.
                .padding(.top, verticalPadding + (lineHeight - OLTaskRowMetrics.checkbox) / 2)
            content
        }
        .padding(.leading, OLTaskRowMetrics.side + OLMetrics.taskIndent(depth))
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { OLSeparatorLine(separator: separator) }
    }

    private var content: some View {
        // The chips under the title, or at the row's end on a wide one.
        let label = OLTaskRowLine(firstLine: lineHeight, allowsSideBySide: !dynamicTypeSize.isAccessibilitySize) {
            VStack(alignment: .leading, spacing: 5) {
                titleText
                if let note {
                    Text(OLMatchHighlight.attributed(note, words: highlight))
                        .font(.footnote)
                        .foregroundStyle(OL.muted)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                }
            }
            if showsPriority || trailing != nil || subtitle != nil {
                OLTaskMetaFlow(spacing: 8, lineSpacing: 4) {
                    // First among the row's facts, as the Mac's row has it.
                    if showsPriority {
                        OLPriorityMeter(priority, unit: 3, relativeTo: .footnote)
                    }
                    if let trailing {
                        OLTaskChip(trailing)
                            .opacity(dueControl == nil ? 1 : 0)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(OLTaskChipSpace.name)) } action: {
                                chipFrame = $0
                            }
                    }
                    if let subtitle {
                        OLTaskSource(text: subtitle, icon: subtitleIcon, accent: subtitleAccent)
                    }
                }
                // Beside, they start on the title's first line; under, below it.
                .onGeometryChange(for: Bool.self) { $0.frame(in: .named(OLTaskRowLine.space)).minY < lineHeight } action: {
                    chipsBeside = $0
                }
            }
        }
        .coordinateSpace(.named(OLTaskRowLine.space))
        .padding(.vertical, verticalPadding)
        .padding(.trailing, OLTaskRowMetrics.side)
        .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
        .contentShape(.rect)

        return ZStack(alignment: .topLeading) {
            Button(action: onOpen) { label }
                .buttonStyle(OLRowPressStyle())
                .accessibilityLabel(title)
                .accessibilityValue(spokenMeta)
                .accessibilityHint("Opens the task")
                .accessibilityAddTraits(isOpen ? .isSelected : [])
            if let dueControl, let chipFrame, trailing != nil {
                // Centred on the chip it draws, at least the target's size.
                let target = OLTaskRowMetrics.dueTarget
                let height = max(target, chipFrame.height)
                dueControl
                    .frame(width: max(target, chipFrame.width), height: height)
                    .offset(x: chipFrame.minX - max(0, target - chipFrame.width) / 2,
                            y: chipFrame.midY - height / 2)
            }
        }
        .coordinateSpace(.named(OLTaskChipSpace.name))
    }

    /// The title, the matched words lit.
    private var titleText: some View {
        let done = state == .done
        return Text(highlight.isEmpty ? AttributedString(title) : OLMatchHighlight.attributed(title, words: highlight))
            .font(emphasizesTitle && !done ? OLFont.rowTitle.weight(.medium) : OLFont.rowTitle)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            .strikethrough(done, color: OL.muted)
            .foregroundStyle(done ? OL.muted : OL.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// An open task's priority, picked for Select or not; a done one's has
    /// stopped mattering.
    private var showsPriority: Bool { priority != .none && state != .done }

    /// Read after the title: its priority (the bars VoiceOver doesn't
    /// read), where it's from, the note's match, the date.
    private var spokenMeta: String {
        let marked = showsPriority ? "\(priority.title) priority" : nil
        return [marked, subtitle, note, trailing.map { $0.accessibilityLabel ?? $0.text ?? "" }]
            .compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// A row's title and its chips. Under the title, as a phone has room for;
/// on a row 560 pt wide or more (an iPad's column), at the row's end on
/// the title's first line, as a Mac's task rows hold them, so the words
/// keep a reading width and the row's facts line up down the card. Back
/// under the title when they'd take more than two fifths of the row, and
/// at the accessibility text sizes. A narrower row, from 360 pt (an iPad's
/// portrait column, not a phone's), keeps short chips beside the title too,
/// a quarter of the row at most: the Inbox's age, a date.
nonisolated struct OLTaskRowLine: Layout {
    /// The title's first line, which the chips centre on beside it.
    var firstLine: CGFloat
    var allowsSideBySide = true
    /// Under the title.
    var spacing: CGFloat = 5
    /// Between the title and the chips beside it.
    var gap: CGFloat = 16
    static let wideWidth: CGFloat = 560
    /// Where a row's parts are measured, to know where its chips went.
    static let space = "OLTaskRowLine"

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return subviews.first?.sizeThatFits(proposal) ?? .zero }
        if let width = proposal.width, let side = sideWidth(width, subviews) {
            let title = subviews[0].sizeThatFits(ProposedViewSize(width: width - side.width - gap, height: nil))
            return CGSize(width: width, height: max(title.height, top(of: side) + side.height))
        }
        let title = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let meta = subviews[1].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? max(title.width, meta.width), height: title.height + spacing + meta.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
            return
        }
        if let side = sideWidth(bounds.width, subviews) {
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width - side.width - gap, height: nil))
            subviews[1].place(at: CGPoint(x: bounds.maxX - side.width, y: bounds.minY + top(of: side)),
                              proposal: ProposedViewSize(side))
            return
        }
        let width = ProposedViewSize(width: bounds.width, height: nil)
        let title = subviews[0].sizeThatFits(width)
        subviews[0].place(at: bounds.origin, proposal: width)
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + title.height + spacing), proposal: width)
    }

    /// The chips' size on one line beside the title, when the row has room.
    private func sideWidth(_ width: CGFloat, _ subviews: Subviews) -> CGSize? {
        guard allowsSideBySide, width.isFinite, width >= 360 else { return nil }
        let meta = subviews[1].sizeThatFits(.unspecified)
        return meta.width <= width * (width >= Self.wideWidth ? 0.4 : 0.25) ? meta : nil
    }

    private func top(of side: CGSize) -> CGFloat { max(0, (firstLine - side.height) / 2) }
}

extension OLTaskChipRow where DueControl == EmptyView {
    init(title: String, state: OLCheck = .open, priority: TaskPriority = .none, depth: Int = 0,
         highlight: [String] = [], subtitle: String? = nil, subtitleIcon: String? = nil,
         subtitleAccent: Color = OL.muted, note: String? = nil, emphasizesTitle: Bool = false,
         trailing: OLTrailing? = nil, separator: OLSeparator = .none, onToggle: @escaping () -> Void = {},
         onOpen: @escaping () -> Void) {
        self.init(title: title, state: state, priority: priority, depth: depth, highlight: highlight,
                  subtitle: subtitle, subtitleIcon: subtitleIcon, subtitleAccent: subtitleAccent, note: note,
                  emphasizesTitle: emphasizesTitle, trailing: trailing, separator: separator, onToggle: onToggle,
                  onOpen: onOpen, dueControl: nil)
    }
}

/// The row's words, where its date chip is measured for the control drawn
/// in its place.
nonisolated private enum OLTaskChipSpace {
    static let name = "OLTaskChipRow.content"
}
