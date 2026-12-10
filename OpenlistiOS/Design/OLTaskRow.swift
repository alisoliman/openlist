//
//  OLTaskRow.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C7 Checkbox

/// What a task's checkbox shows (`.cb`).
enum OLCheck: Equatable {
    case open
    /// Due on an earlier day: a `danger` ring.
    case late
    /// A `success` fill with a white tick.
    case done
    /// Picked in Select: an `accent` fill.
    case selected
    /// An open task with a priority: the plain open ring, as red means late
    /// and nothing else (round 3); the row's meter shows priority. VoiceOver
    /// hears it ("Open, high priority"), and with Differentiate Without
    /// Color the ring's dash still says it. Late wins over priority, as in
    /// the widgets.
    case priority(TaskPriority)

    var isFilled: Bool { self == .done || self == .selected }
}

/// A round checkbox: 22 pt with a 1.8 pt ring, or 28 on Task detail, inside
/// a 44 pt target. The tick fills in over 200 ms.
struct OLCheckbox: View {
    let state: OLCheck
    var size: CGFloat = 22
    /// The task's title, for VoiceOver: "Complete Pay the ryokan deposit".
    var title = ""
    let action: () -> Void

    init(_ state: OLCheck, size: CGFloat = 22, title: String = "", action: @escaping () -> Void) {
        self.state = state
        self.size = size
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            OLCheckmark(state: state, size: size)
                .frame(width: max(44, size + 22), height: max(44, size + 22))
                .contentShape(.circle)
                .contentShape(.hoverEffect, .circle)
        }
        .buttonStyle(OLPressStyle())
        .frame(width: size, height: size)
        .accessibilityLabel(state == .done ? "Reopen \(title)" : state == .selected ? "Deselect \(title)" : "Complete \(title)")
        .accessibilityValue(spokenValue)
    }

    /// "Completed", "Selected", or "Open" with what the ring says: late, or
    /// the task's priority.
    private var spokenValue: String {
        switch state {
        case .done: "Completed"
        case .selected: "Selected"
        case .open: "Open"
        case .late: "Open, late"
        case let .priority(priority): priority.spokenState
        }
    }
}

/// The checkbox's drawing alone, for rows that aren't buttons (Activity's
/// done rows) and for the checkbox itself.
struct OLCheckmark: View {
    let state: OLCheck
    var size: CGFloat = 22
    @Environment(\.olStyle) private var style
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiatesWithoutColor

    var body: some View {
        ZStack {
            Circle().fill(fill)
            Circle().strokeBorder(ring, style: StrokeStyle(lineWidth: 1.5, dash: ringDash))
            OLTick()
                .trim(from: 0, to: state.isFilled ? 1 : 0)
                .stroke(state == .selected ? OL.onAccent : OL.onSuccess,
                        style: StrokeStyle(lineWidth: 2.4 * tickSize / 24, lineCap: .round, lineJoin: .round))
                .frame(width: tickSize, height: tickSize)
                .opacity(state.isFilled ? 1 : 0)
        }
        .frame(width: size, height: size)
        // The tick draws in; under Reduce Motion it fades in as quickly.
        .animation(style.fading(OLStyle.snappy), value: state)
        // A tick lands (`PhoneComplete`'s step 2): the box gives under the
        // finger and springs past full size, to the artboard's 28 of 24,
        // inside a 6 pt halo of the ink at .08, then settles. Under Reduce
        // motion the tick draws as before, without the pop.
        .background {
            Circle()
                .fill(OL.ink.opacity(0.08))
                .keyframeAnimator(initialValue: Burst(), trigger: ticks) { ring, burst in
                    ring.scaleEffect(burst.scale).opacity(burst.opacity)
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        MoveKeyframe(1)
                        SpringKeyframe(40.0 / 24, duration: 0.22, spring: .snappy)
                        CubicKeyframe(40.0 / 24, duration: 0.18)
                    }
                    KeyframeTrack(\.opacity) {
                        MoveKeyframe(0)
                        CubicKeyframe(1, duration: 0.1)
                        CubicKeyframe(1, duration: 0.2)
                        CubicKeyframe(0, duration: 0.25)
                    }
                }
        }
        .keyframeAnimator(initialValue: 1.0, trigger: ticks) { box, scale in
            box.scaleEffect(scale)
        } keyframes: { _ in
            MoveKeyframe(0.86)
            SpringKeyframe(28.0 / 24, duration: 0.2, spring: .bouncy)
            SpringKeyframe(1, duration: 0.3, spring: .init(duration: 0.3, bounce: 0.3))
        }
        .onChange(of: state) { old, new in
            if new == .done, old != .done, !style.reduceMotion { ticks += 1 }
        }
        .accessibilityHidden(true)
    }

    /// Each tick of an open box, which plays the pop.
    @State private var ticks = 0

    private struct Burst {
        var scale = 1.0
        var opacity = 0.0
    }

    /// With Differentiate Without Color on, a priority shows in the ring's
    /// shape: high stays solid, medium dashes, low dots.
    private var ringDash: [CGFloat] {
        guard differentiatesWithoutColor, case let .priority(priority) = state else { return [] }
        return priority.ringDash(diameter: size)
    }

    /// 14 of 22, 17 of 28: the design's tick on a 24-unit square.
    private var tickSize: CGFloat { size >= 28 ? size * 17 / 28 : size * 14 / 22 }

    private var fill: Color {
        switch state {
        case .done: OL.success
        case .selected: OL.accent
        default: .clear
        }
    }

    private var ring: Color {
        switch state {
        // A planned day gone by is no reason for red (PLAN.md, "When").
        case .open, .late: OL.lineStrong
        case .done: OL.success
        case .selected: OL.accent
        // Priority never in the lateness red, nor any hue of its own.
        case .priority: OL.lineStrong
        }
    }
}

/// The design's tick: `M5 12.5 l4.5 4.5 L19 7.5` on a 24-unit square.
nonisolated struct OLTick: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale) }
        var path = Path()
        path.move(to: point(5, 12.5))
        path.addLine(to: point(9.5, 17))
        path.addLine(to: point(19, 7.5))
        return path
    }
}

// MARK: - C8 Trailing meta

/// The one value a row shows at its end (`.tr`): "3d late", "11:30", "Sat",
/// a star, "1 of 3", "2h".
struct OLTrailing: Equatable {
    enum Tone: Equatable {
        case muted
        /// Due today, or a time today: the secondary grey, as any day.
        case due
        /// A planned day gone by: the secondary grey too, as the 2030 plan
        /// has it ("a when-date in the past is not red").
        case late
        /// A deadline today or past: red, after its flag, the only red in
        /// a row.
        case deadline
        /// The flag: the ink.
        case star
        /// When a task was done, on an earlier day: the secondary grey.
        case done
    }

    var text: String?
    var symbol: String?
    var tone: Tone = .muted
    /// Read instead of the text: "Repeats every Wednesday", "Starred".
    var accessibilityLabel: String?
    /// It's the task's due date, which a row can offer to change in place.
    var isDue = false
    /// A due date with a time ("18:00", "Fri 25, 18:00"): its chip wears a
    /// clock rather than a calendar, as the Mac's does. The bell is for
    /// reminders only.
    var hasTime = false

    static func text(_ text: String, tone: Tone = .muted) -> OLTrailing { OLTrailing(text: text, tone: tone) }
    static let star = OLTrailing(symbol: "flag.fill", tone: .star, accessibilityLabel: "Flagged")
    /// A deadline: "Today", "Mon", red when today or past (`isDue`), else the
    /// secondary grey, after the flag.
    /// A deadline: "⚑ Today", read "Deadline Today", unless its words say
    /// it themselves ("Due today").
    static func deadline(_ text: String, isDue: Bool, accessibilityLabel: String? = nil) -> OLTrailing {
        OLTrailing(text: text, symbol: "flag", tone: isDue ? .deadline : .muted,
                   accessibilityLabel: accessibilityLabel ?? "Deadline \(text)")
    }
    static func repeats(_ label: String, text: String? = nil, tone: Tone = .muted) -> OLTrailing {
        OLTrailing(text: text, symbol: "repeat", tone: tone, accessibilityLabel: text.map { "\(label), \($0)" } ?? label)
    }

    /// A due date as `CompactText` words it, in the secondary grey whatever
    /// the day: only a deadline is red.
    static func due(_ due: CompactText.Due, repeats: String? = nil, hasTime: Bool = false) -> OLTrailing {
        let tone: Tone = switch due.tone {
        case .late: .late
        case .today: .due
        case .upcoming: .muted
        }
        var trailing = repeats.map { OLTrailing.repeats($0, text: due.text, tone: tone) } ?? OLTrailing(text: due.text, tone: tone)
        trailing.isDue = true
        trailing.hasTime = hasTime
        return trailing
    }
}

struct OLTrailingView: View {
    let trailing: OLTrailing
    /// How far Dynamic Type has grown the value's text, which its glyph
    /// grows with: a star or a repeat says as much as the words beside it.
    @ScaledMetric(relativeTo: .footnote) private var scale: CGFloat = 1
    /// On an iPad's page, 14 pt, as `Pad` sets a row's time and deadline.
    @Environment(\.olPadMetrics) private var pad

    init(_ trailing: OLTrailing) { self.trailing = trailing }

    var body: some View {
        HStack(spacing: 4) {
            if let symbol = trailing.symbol {
                // A star alone fills the design's 16 pt box (a glyph of about
                // 11 pt, which SF draws from a 10 pt star); a repeat alone 15;
                // beside a date, 13. All at the default text size.
                if trailing.tone == .star && trailing.text == nil {
                    Image(systemName: symbol)
                        .font(.system(size: 10 * scale, weight: .medium))
                        .frame(width: 16 * scale, height: 16 * scale)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: (trailing.text == nil ? 15 : 11) * scale, weight: .semibold))
                }
            }
            if let text = trailing.text { Text(text) }
        }
        .font(pad ? .system(size: 14 * scale).monospacedDigit() : OLFont.trailing)
        .foregroundStyle(color)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(trailing.accessibilityLabel ?? trailing.text ?? "")
    }

    private var color: Color {
        switch trailing.tone {
        case .muted, .due, .late, .done: OL.muted
        case .deadline: OL.danger
        case .star: OL.star
        }
    }
}

// MARK: - C6 Task row

/// A task in a card (`.li`): checkbox, title up to two lines, one trailing
/// value. 52 pt at least, 16 pt sides, 14 pt between. A subtask (`depth` 1)
/// sits 36 pt in. With a subtitle (`.two`) it's 62 pt, the subtitle 13/18.
///
/// The checkbox and the title are separate targets: the checkbox acts, and
/// the rest of the row, above, below and after the text too, opens the
/// task. A `trailingControl` makes the trailing value a third.
struct OLTaskRow<TrailingControl: View>: View {
    let title: String
    var state: OLCheck = .open
    var depth = 0
    var subtitle: String?
    var subtitleIcon: String?
    var subtitleAccent: Color = OL.muted
    var emphasizesTitle = false
    var trailing: OLTrailing?
    /// Draws the hairline above, from the checkbox's right edge.
    var separator: OLSeparator = .none
    /// Picked in Select: the `accentSoft` row.
    var isHighlighted = false
    var onToggle: () -> Void = {}
    var onOpen: (() -> Void)?
    /// Drawn in the trailing value's place, outside the target that opens
    /// the task, so the value acts on its own: a due date's menu. It draws
    /// the value itself at the top of a target of its own, 44 pt tall, that
    /// reaches down from the value rather than up over the title.
    var trailingControl: TrailingControl?

    /// Where the trailing value sits in the row's text, for its control.
    @State private var trailingFrame: CGRect?
    @ScaledMetric(relativeTo: .callout) private var minHeight: CGFloat = 52
    @ScaledMetric(relativeTo: .callout) private var twoLineHeight: CGFloat = 62
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // The checkbox centres on the row's text, whose padding is the open
        // target's own.
        HStack(spacing: 14) {
            OLCheckbox(state, title: title, action: onToggle)
            content
        }
        .padding(.leading, 16 + OLMetrics.taskIndent(depth))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isHighlighted ? OL.accentSoft : .clear)
        .overlay(alignment: .top) { OLSeparatorLine(separator: separator) }
    }

    @ViewBuilder private var content: some View {
        let oneLine = subtitle == nil && trailing == nil
        let label = VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(emphasizesTitle && state != .done ? OLFont.rowTitle.weight(.medium) : OLFont.rowTitle)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .strikethrough(state == .done, color: OL.muted)
                .foregroundStyle(state == .done ? OL.muted : OL.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            if subtitle != nil || trailing != nil {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 3) {
                            sourceLabel.fixedSize(horizontal: false, vertical: true)
                            trailingValue
                        }
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                sourceLabel.lineLimit(1)
                                trailingValue
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                sourceLabel.lineLimit(2)
                                trailingValue
                            }
                        }
                    }
                }
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
            }
        }
        .padding(.vertical, oneLine ? 13 : 11)
        .padding(.trailing, 16)
        .frame(maxWidth: .infinity, minHeight: oneLine ? minHeight : twoLineHeight, alignment: .leading)
        .contentShape(.rect)
        // The control sits over the button, not in it, covering only the
        // value it draws: the rest of the row still opens the task.
        ZStack(alignment: .topLeading) {
            if let onOpen {
                Button(action: onOpen) { label }
                    .buttonStyle(OLRowPressStyle())
                    .accessibilityLabel(title)
                    .accessibilityValue([subtitle, trailing.map { $0.accessibilityLabel ?? $0.text ?? "" }]
                        .compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", "))
                    .accessibilityHint("Opens the task")
            } else {
                label.accessibilityElement(children: .combine)
            }
            if let trailingControl, let trailingFrame, trailing != nil {
                // On the value it draws, its target hanging below it.
                trailingControl
                    .frame(width: trailingFrame.width, height: trailingFrame.height, alignment: .top)
                    .offset(x: trailingFrame.minX, y: trailingFrame.minY)
            }
        }
        .coordinateSpace(.named(OLTrailingSpace.name))
    }

    /// The trailing value; held in place but undrawn under a control that
    /// draws it instead.
    @ViewBuilder private var trailingValue: some View {
        if let trailing {
            OLTrailingView(trailing)
                .opacity(trailingControl == nil ? 1 : 0)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(OLTrailingSpace.name)) } action: { trailingFrame = $0 }
        }
    }

    @ViewBuilder private var sourceLabel: some View {
        if let subtitle {
            HStack(spacing: 4) {
                if let subtitleIcon {
                    OLListGlyph(icon: subtitleIcon, accent: subtitleAccent, size: 13)
                }
                Text(subtitle).font(emphasizesTitle ? .caption : OLFont.meta)
            }
        }
    }
}

extension OLTaskRow where TrailingControl == EmptyView {
    init(title: String, state: OLCheck = .open, depth: Int = 0, subtitle: String? = nil, subtitleIcon: String? = nil,
         subtitleAccent: Color = OL.muted, trailing: OLTrailing? = nil, separator: OLSeparator = .none,
         isHighlighted: Bool = false, onToggle: @escaping () -> Void = {}, onOpen: (() -> Void)? = nil) {
        self.init(title: title, state: state, depth: depth, subtitle: subtitle, subtitleIcon: subtitleIcon,
                  subtitleAccent: subtitleAccent, trailing: trailing, separator: separator, isHighlighted: isHighlighted,
                  onToggle: onToggle, onOpen: onOpen, trailingControl: nil)
    }
}

/// The row's text, where its trailing value is measured for the control
/// drawn in its place.
private enum OLTrailingSpace {
    static let name = "OLTaskRow.text"
}

/// The hairline between rows in a card: from `inset`, to the card's edge.
enum OLSeparator: Equatable {
    case none
    /// After a task row's checkbox: 52, or 88 beside a subtask.
    case task(nested: Bool)
    /// A plain card's rows (Recent changes, Trash): 16.
    case plain
    /// A settings row, after its tile: 58.
    case settings
    case inset(CGFloat)

    var inset: CGFloat? {
        switch self {
        case .none: nil
        case let .task(nested): nested ? 88 : 52
        case .plain: 16
        case .settings: 58
        case let .inset(value): value
        }
    }

    /// Between a row at `depth` and the one above it at `previous`, as
    /// `.li.nest + .li` and `.li + .li.nest` set it.
    static func task(depth: Int, previousDepth: Int?) -> OLSeparator {
        guard let previousDepth else { return .none }
        return .inset(52 + OLMetrics.taskIndent(max(depth, previousDepth)))
    }
}

struct OLSeparatorLine: View {
    let separator: OLSeparator

    var body: some View {
        if let inset = separator.inset {
            Rectangle()
                .fill(OL.rowLine)
                .frame(height: 1)
                .padding(.leading, inset)
                .accessibilityHidden(true)
        }
    }
}

/// A row's press: it dims, and doesn't shrink. Disabled, it dims to 0.4.
/// Under an iPad's pointer it takes the highlight, which doesn't grow it
/// either: a row has no room to grow into (Pointing devices › Customizing
/// pointers).
struct OLRowPressStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .hoverEffect(.highlight, isEnabled: isEnabled)
    }
}

/// Rows in a card, each separated from the one above as the design draws it.
struct OLCardRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder var row: (Item, _ separator: OLSeparator) -> Row
    var depth: (Item) -> Int = { _ in 0 }
    /// Builds only the rows on screen, for cards that can hold every open
    /// task (Lists' Tasks view, Find, Select, the Inbox) or every done one
    /// (a list's done fold). A screen of short cards, as Today's, stays
    /// eager, so its first layout is exact and the page opens at its top.
    var lazy = false
    let shadow: OLShadow

    init(_ items: [Item], lazy: Bool = false, depth: @escaping (Item) -> Int = { _ in 0 }, shadow: OLShadow = .card,
         @ViewBuilder row: @escaping (Item, _ separator: OLSeparator) -> Row) {
        self.items = items
        self.lazy = lazy
        self.depth = depth
        self.shadow = shadow
        self.row = row
    }

    var body: some View {
        Group {
            if lazy {
                LazyVStack(spacing: 0) { rows }
            } else {
                VStack(spacing: 0) { rows }
            }
        }
        .olCard(shadow: shadow)
    }

    private var rows: some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            row(item, .task(depth: depth(item), previousDepth: index > 0 ? depth(items[index - 1]) : nil))
        }
    }
}
