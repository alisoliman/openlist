//
//  OLTaskRowParts.swift
//  OpenlistiOS
//

import SwiftUI
import UIKit

/// Shared by a task row and a filing card. The ring follows the finger
/// directly. Only the change to the filled, ready-to-release state animates.
/// A choice that needs more information has no progress ring.
struct OLSwipeCue<Glyph: View>: View {
    let progress: CGFloat?
    let armed: Bool
    var destructive = false
    @ViewBuilder var glyph: Glyph
    @Environment(\.olStyle) private var style

    var body: some View {
        let reach = progress ?? 1
        glyph
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(armed ? (destructive ? OL.onDanger : OL.onAccent) : OL.icon)
            .frame(width: 44, height: 44)
            .background(armed ? (destructive ? OL.danger : OL.accent) : OL.sunken, in: .circle)
            .scaleEffect(style.reduceMotion || armed ? 1 : 0.6 + 0.25 * reach)
            .opacity(style.reduceMotion ? (armed ? 1 : 0.6) : 0.4 + 0.6 * reach)
            .animation(style.fading(OLStyle.snappy), value: armed)
            .overlay {
                if let progress, !style.reduceMotion, !armed {
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(destructive ? OL.danger : OL.icon, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(1)
                        .opacity(0.65)
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Metadata chips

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
        .font(OLFont.meta)
        .foregroundStyle(OL.muted)
    }
}

// MARK: - Highlight

/// Words found in a title or note, lit where they occur: bold, in ink, on
/// the ink at a fifth (`fill`), so a match reads by weight as well as by its
/// well. A fifth of the ink is a mid grey on a white card and a lift on a
/// dark one, where `accentSoft` sank into the card; with Increase Contrast
/// the ink is pure black or white, so the well deepens with it.
enum OLMatchHighlight {
    static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
    /// The well behind a match.
    static var fill: Color { OL.accent.opacity(0.2) }

    static func attributed(_ text: String, words: [String]) -> AttributedString {
        var attributed = AttributedString(text)
        for word in words where !word.isEmpty {
            var start = attributed.startIndex
            while start < attributed.endIndex, let range = attributed[start...].range(of: word, options: options) {
                attributed[range].inlinePresentationIntent = .stronglyEmphasized
                attributed[range].foregroundColor = OL.accentText
                attributed[range].backgroundColor = fill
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
    static let highlightOutset: CGFloat = 10
    static let highlightShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    static let highlightInsets = EdgeInsets(top: 2, leading: -highlightOutset, bottom: 2, trailing: -highlightOutset)
    /// A grouped row already includes its side padding. Leave room inside the card's rounded ends.
    static var cardHighlightShape: some InsettableShape {
        RoundedRectangle(cornerRadius: OLMetrics.cardRadius, style: .continuous).inset(by: 4)
    }
    /// The date chip's target: the HIG's 44 pt and a point to spare, so it
    /// still measures 44 wherever the row lands. A row under a header of
    /// fractional height sits between points, where a 44 pt frame turned to
    /// screen coordinates measured a hair under 44.
    static let dueTarget: CGFloat = 45
}

/// The title owns the pointer interaction, but the entire row draws the
/// highlight. The checkbox, date and other controls have their own effects.
private struct OLTaskRowHover: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

private struct OLTaskRowButton: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .buttonStyle(OLRowPressStyle())
            .hoverEffectDisabled()
            .onHover { hovering = $0 }
            .preference(key: OLTaskRowHover.self, value: isEnabled && hovering)
    }
}

extension View {
    func olTaskRowButton() -> some View { modifier(OLTaskRowButton()) }

    /// Selection or an open task takes precedence over the pointer.
    func olTaskHighlight(_ shown: Bool) -> some View {
        backgroundPreferenceValue(OLTaskRowHover.self) { hovering in
            Group {
                if shown || hovering {
                    OLTaskRowMetrics.highlightShape
                        .fill(shown ? OL.selectionWash : OL.Tint.well.color)
                        .padding(OLTaskRowMetrics.highlightInsets)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(OLStyle.press, value: hovering)
        }
    }
}

/// A task on the page, as the design canvas draws it: the open ring (24 pt on
/// Today, 22 in a list), the title in 16 pt, under it where it came from or
/// a matched note, and at the row's end one quiet value: a time or a day in
/// the secondary grey, or a deadline in red. A flagged
/// task's flag ends the title. At the accessibility text sizes the value
/// goes under the title, which keeps the row's width.
///
/// The checkbox ticks; the rest of the row opens the task. A `dueControl`
/// draws the value itself, as a target of its own at least 44 pt tall over
/// it (the row's date menu), outside the button that opens the task.
struct OLTaskChipRow<DueControl: View>: View {
    let title: String
    var state: OLCheck = .open
    /// Flagged: the flag at the title's end.
    var flagged = false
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
    /// What VoiceOver says a tap on the row does.
    var openHint = "Opens the task"
    var dueControl: DueControl?
    /// Its task is open beside the row (an iPad's task column): the row's
    /// button reads as selected.
    var isOpen = false
    /// Ticked and dwelling until written (`PhoneComplete`'s step 3): the row
    /// dims and its value gives way to the undo countdown, which takes the
    /// tick back.
    var dwell: ClosedRange<Date>?
    /// In a page's selection (`PhoneSelect`): whether it's picked, drawn in
    /// the checkbox's place; nil out of selection.
    var selectionMark: Bool?

    @State private var valueFrame: CGRect?
    /// The dwell is ending: the row slides away (`PhoneComplete`'s step 4).
    @State private var leaving = false
    /// Done, the row stays where it is, struck through (the iPad's Today,
    /// `Pad`): no slide away.
    @Environment(\.olDoneStaysInPlace) private var staysInPlace
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.olRowDensity) private var density
    @Environment(\.olStyle) private var style

    private var showsFlag: Bool { Self.showsFlag(state: state, flagged: flagged) }

    static func showsFlag(state: OLCheck, flagged: Bool) -> Bool { state != .done && flagged }

    private var under: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        // At the largest text sizes the ring sits on the title's first line,
        // a little larger, rather than centred on a row of several lines.
        let ring = density.ring(at: dynamicTypeSize)
        HStack(alignment: under ? .top : .center, spacing: density.gap) {
            Group {
                if let selectionMark {
                    // The mark picks as the rest of the row does.
                    Button(action: onToggle) {
                        OLSelectionMark(isOn: selectionMark, size: ring)
                            .frame(width: max(44, ring + 22), height: max(44, ring + 22))
                            .contentShape([.interaction, .hoverEffect], .circle)
                    }
                    .buttonStyle(OLPressStyle())
                    .frame(width: ring, height: ring)
                    .accessibilityHidden(true)
                } else {
                    OLCheckbox(state, size: ring, title: title, action: onToggle)
                }
            }
            .padding(.top, under ? Self.labelPadding + density.ringInset(at: dynamicTypeSize) : 0)
            content
            if let dwell {
                OLUndoCountdown(window: dwell, title: title, action: onToggle)
                    // Grows in; under Reduce Motion it only fades.
                    .transition(style.reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .padding(.leading, OLMetrics.taskIndent(depth))
        .frame(maxWidth: .infinity, alignment: .leading)
        // Step 3: the row stays, dimmed, while its tick can be undone; step
        // 4: as the window closes it slides right 70 pt fading to .35, and
        // goes into Done today. Under Reduce Motion it only fades.
        .opacity(leaving ? 0.35 : dwell == nil ? 1 : 0.85)
        .offset(x: leaving && !style.reduceMotion ? 70 : 0)
        .overlay(alignment: .top) { OLSeparatorLine(separator: separator).opacity(leaving ? 0 : 1) }
        .olTaskHighlight(selectionMark ?? isOpen)
        .environment(\.olRowSelected, selectionMark ?? isOpen)
        .task(id: dwell) { await leave(at: dwell) }
    }

    /// Slides the row away just before its dwell ends and the tick is
    /// written, when the row leaves for Done today.
    private func leave(at window: ClosedRange<Date>?) async {
        guard let window, !staysInPlace else {
            // Written, it stays slid away as it goes, not snapping back for
            // its last frames; a page that keeps done rows brings it home
            // once it's plainly staying. Taken back (Undo), it comes home now.
            if state == .done, leaving, !staysInPlace {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                withAnimation(style.fading(OLStyle.snappy)) { leaving = false }
            } else {
                leaving = false
            }
            return
        }
        let wait = window.upperBound.timeIntervalSinceNow - Self.leaveDuration
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        guard !Task.isCancelled else { return }
        withAnimation(style.fading(OLStyle.snappy)) { leaving = true }
    }

    /// How long before the write the row starts to slide away.
    static var leaveDuration: Double { 0.3 }

    /// Above and below the title and what's under it.
    static var labelPadding: CGFloat { 8 }

    private var content: some View {
        let label = HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    titleText
                    if showsFlag {
                        // 11 pt at the default size, growing with the title.
                        Image(systemName: "flag.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(OL.ink)
                            .accessibilityHidden(true)
                    }
                }
                if let note {
                    Text(OLMatchHighlight.attributed(note, words: highlight))
                        .font(OLFont.meta)
                        .foregroundStyle(OL.muted)
                        .lineLimit(under ? nil : 2)
                }
                if let subtitle {
                    OLTaskSource(text: subtitle, icon: subtitleIcon, accent: subtitleAccent)
                }
                // The countdown takes the value's place at every size.
                if under, dwell == nil, let trailing { valueView(trailing) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !under, dwell == nil, let trailing { valueView(trailing) }
        }
        .padding(.vertical, Self.labelPadding)
        .frame(maxWidth: .infinity, minHeight: density.rowHeight, alignment: .leading)
        .contentShape(.rect)

        return ZStack(alignment: .topLeading) {
            Button(action: onOpen) { label }
                .olTaskRowButton()
                .accessibilityLabel(title)
                .accessibilityValue(spokenMeta)
                .accessibilityHint(openHint)
                .accessibilityAddTraits((selectionMark ?? isOpen) ? .isSelected : [])
            if let dueControl, let valueFrame, trailing != nil, dwell == nil {
                // Centred on the value it draws, at least the target's size.
                let target = OLTaskRowMetrics.dueTarget
                let height = max(target, valueFrame.height)
                let width = max(target, valueFrame.width)
                if under {
                    dueControl
                        .frame(width: width, height: height)
                        .offset(x: valueFrame.minX - max(0, target - valueFrame.width) / 2,
                                y: valueFrame.midY - height / 2)
                } else {
                    // At the row's trailing edge, centred, laid out with the
                    // row rather than placed from a measure, so it moves
                    // with it when the rows above change.
                    dueControl
                        .frame(width: width, height: height)
                        .padding(.trailing, -(width - valueFrame.width) / 2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                }
            }
        }
        .coordinateSpace(.named(OLTaskChipSpace.name))
    }

    private func valueView(_ value: OLTrailing) -> some View {
        OLTrailingView(value)
            .opacity(dueControl == nil ? 1 : 0)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(OLTaskChipSpace.name)) } action: { valueFrame = $0 }
    }

    /// The title, the matched words lit.
    private var titleText: some View {
        let done = state == .done
        return Text(highlight.isEmpty ? AttributedString(title) : OLMatchHighlight.attributed(title, words: highlight))
            .font(emphasizesTitle && !done ? density.titleFont.weight(.medium) : density.titleFont)
            .lineLimit(under ? nil : 2)
            .strikethrough(done, color: OL.muted)
            .foregroundStyle(done ? OL.muted : OL.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Read after the title: its flag, where it's from, the note's match,
    /// the value.
    private var spokenMeta: String {
        [showsFlag ? "Flagged" : nil, subtitle, note, trailing.map { $0.accessibilityLabel ?? $0.text ?? "" }]
            .compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// A dwelling tick's way back (`PhoneComplete`'s step 3): ✕ in a ring that
/// drains over the undo window, linearly, as a timer does, in the row's
/// trailing place. Tapping it takes the tick back.
struct OLUndoCountdown: View {
    @Environment(\.olStyle) private var style
    let window: ClosedRange<Date>
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            TimelineView(.animation(minimumInterval: 1.0 / 24, paused: style.reduceMotion)) { context in
                let left = style.reduceMotion ? 1 : Self.left(of: window, at: context.date)
                // PhoneComplete's ring: 26 pt across a 30 pt box, 2.5 pt on
                // the ink at a tenth, the time left in ink round it.
                ZStack {
                    Circle().stroke(OL.Tint.wellStrong.color, lineWidth: 2.5)
                    Circle()
                        .trim(from: 0, to: left)
                        .stroke(OL.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(OL.ink)
                }
                .frame(width: 26, height: 26)
                .frame(width: 30, height: 30)
            }
            .frame(width: 44, height: 44)
            .contentShape([.interaction, .hoverEffect], .circle)
        }
        .buttonStyle(OLPressStyle())
        .padding(.vertical, -8)
        .accessibilityLabel("Undo completing \(title)")
        .accessibilityIdentifier("row.undo")
    }

    /// How much of the undo window is left at `date`, 1 to 0: the ring
    /// drains as the tick nears its write.
    static func left(of window: ClosedRange<Date>, at date: Date) -> Double {
        let total = max(0.1, window.upperBound.timeIntervalSince(window.lowerBound))
        return min(1, max(0, window.upperBound.timeIntervalSince(date) / total))
    }
}

/// How dense a page's task rows are: Today's (a 24 pt ring 14 pt from the
/// title, 52 pt rows), a list's (22 pt, 12 pt, 44 pt rows) or Calendar's
/// (20 pt, 12 pt, 44 pt rows, 15 pt titles); on an iPad's Today (`Pad`), a
/// 22 pt ring 14 pt from a 17 pt title, 52 pt rows.
enum OLRowDensity: Hashable, Sendable {
    case today, list, calendar, padToday

    var ring: CGFloat {
        switch self {
        case .today: 24
        case .list, .padToday: 22
        case .calendar: 20
        }
    }
    var gap: CGFloat { self == .today || self == .padToday ? 14 : 12 }

    /// The title's text style, which `titleFont` is.
    var textStyle: UIFont.TextStyle {
        switch self {
        case .calendar: .subheadline
        case .padToday: .body
        case .today, .list: .callout
        }
    }

    /// The ring at `size`: as drawn up to the accessibility sizes; at them
    /// it grows a little with the text, as the system's own controls do,
    /// at most a third larger.
    func ring(at size: DynamicTypeSize) -> CGFloat {
        guard size.isAccessibilitySize else { return ring }
        let scaled = UIFontMetrics(forTextStyle: textStyle).scaledValue(for: ring, compatibleWith: traits(size))
        return min(ring * 4 / 3, max(ring, scaled))
    }

    /// How far below the title's top the ring sits at `size` so it centres
    /// on the first line.
    func ringInset(at size: DynamicTypeSize) -> CGFloat {
        let line = UIFont.preferredFont(forTextStyle: textStyle, compatibleWith: traits(size)).lineHeight
        return max(0, (line - ring(at: size)) / 2)
    }

    private func traits(_ size: DynamicTypeSize) -> UITraitCollection {
        UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
    }
    var rowHeight: CGFloat { self == .today || self == .padToday ? 52 : 44 }
    var titleFont: Font {
        switch self {
        case .calendar: OLFont.note
        case .padToday: Font.body
        case .today, .list: OLFont.rowTitle
        }
    }
}

extension EnvironmentValues {
    @Entry var olRowDensity: OLRowDensity = .list
}

/// The row's words, where its date chip is measured for the control drawn
/// in its place.
nonisolated private enum OLTaskChipSpace {
    static let name = "OLTaskChipRow.content"
}

// MARK: - Selection

/// A row's mark in a page's selection (`PhoneSelect`): the open ring, or
/// picked, a 2 pt ink ring round a dot of the ink half its size, which
/// springs in.
struct OLSelectionMark: View {
    let isOn: Bool
    var size: CGFloat = 24
    @Environment(\.olStyle) private var style

    var body: some View {
        ZStack {
            Circle().strokeBorder(isOn ? OL.ink : OL.lineStrong, lineWidth: isOn ? 2 : 1.5)
            Circle()
                .fill(OL.ink)
                .frame(width: size / 2, height: size / 2)
                .scaleEffect(isOn || style.reduceMotion ? 1 : 0.7)
                .opacity(isOn ? 1 : 0)
        }
        .frame(width: size, height: size)
        .animation(style.fading(OLStyle.snappy), value: isOn)
        .accessibilityHidden(true)
    }
}

extension EnvironmentValues {
    /// A row done stays where it was, struck through, rather than sliding
    /// away into Done today (the iPad's Today, `Pad`).
    @Entry var olDoneStaysInPlace = false
}
