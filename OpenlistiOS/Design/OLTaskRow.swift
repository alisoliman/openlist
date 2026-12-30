//
//  OLTaskRow.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C7 Checkbox

/// What a task's checkbox shows (`.cb`).
enum OLCheck: Equatable {
    case open
    case late
    /// A `success` fill with a white tick.
    case done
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
        .accessibilityLabel(state == .done ? "Reopen \(title)" : "Complete \(title)")
        .accessibilityValue(spokenValue)
    }

    private var spokenValue: String {
        switch state {
        case .done: "Completed"
        case .open: "Open"
        case .late: "Open, late"
        }
    }
}

/// The checkbox's drawing alone, for rows that aren't buttons (Activity's
/// done rows) and for the checkbox itself.
struct OLCheckmark: View {
    let state: OLCheck
    var size: CGFloat = 22
    @Environment(\.olStyle) private var style

    var body: some View {
        let showBurst = state == .done && !style.reduceMotion
        ZStack {
            Circle().fill(fill)
            Circle().strokeBorder(ring, lineWidth: 1.5)
            OLTick()
                .trim(from: 0, to: state == .done || style.reduceMotion ? 1 : 0)
                .stroke(OL.onSuccess,
                        style: StrokeStyle(lineWidth: 2.4 * tickSize / 24, lineCap: .round, lineJoin: .round))
                .frame(width: tickSize, height: tickSize)
                .opacity(state == .done ? 1 : 0)
        }
        .frame(width: size, height: size)
        // The tick draws in; under Reduce Motion it fades in as quickly.
        .animation(style.fading(OLStyle.snappy), value: state)
        // A tick lands (`PhoneComplete`'s step 2): the box gives under the
        // finger and springs past full size, to the artboard's 28 of 24,
        // inside a 6 pt halo of the ink at .08, then settles. Under Reduce
        // motion the tick and fill only fade.
        .background {
            Circle()
                .fill(OL.ink.opacity(0.08))
                .keyframeAnimator(initialValue: Burst(), trigger: ticks) { ring, burst in
                    ring.scaleEffect(burst.scale).opacity(showBurst ? burst.opacity : 0)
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
            box.scaleEffect(showBurst ? scale : 1)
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

    /// 14 of 22, 17 of 28: the design's tick on a 24-unit square.
    private var tickSize: CGFloat { size >= 28 ? size * 17 / 28 : size * 14 / 22 }

    private var fill: Color { state == .done ? OL.success : .clear }
    private var ring: Color { state == .done ? OL.success : OL.lineStrong }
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
/// "Due Mon", "1 of 3", "2h".
struct OLTrailing: Equatable {
    enum Tone: Equatable {
        case muted
        /// Due today, or a time today: the secondary grey, as any day.
        case due
        /// A planned day gone by: the secondary grey too, as the design
        /// has it ("a when-date in the past is not red").
        case late
        /// A deadline is the only red in a row.
        case deadline
        /// When a task was done, on an earlier day: the secondary grey.
        case done
    }

    var text: String?
    var symbol: String?
    var tone: Tone = .muted
    /// Read instead of the text: "Repeats every Wednesday".
    var accessibilityLabel: String?
    /// It's the task's due date, which a row can offer to change in place.
    var isDue = false
    /// A due date with a time ("18:00", "Fri 25, 18:00"): its chip wears a
    /// clock rather than a calendar, as the Mac's does. The bell is for
    /// reminders only.
    var hasTime = false

    static func text(_ text: String, tone: Tone = .muted) -> OLTrailing { OLTrailing(text: text, tone: tone) }
    static func deadline(_ text: String) -> OLTrailing {
        OLTrailing(text: text, tone: .deadline)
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
    /// grows with.
    @ScaledMetric(relativeTo: .footnote) private var scale: CGFloat = 1
    /// On an iPad's page, 14 pt, as `Pad` sets a row's time and deadline.
    @Environment(\.olPadMetrics) private var pad

    @Environment(\.olRowSelected) private var selected
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ trailing: OLTrailing) { self.trailing = trailing }

    var body: some View {
        HStack(spacing: 4) {
            if let symbol = trailing.symbol {
                Image(systemName: symbol)
                    .font(.system(size: (trailing.text == nil ? 15 : 11) * scale, weight: .semibold))
            }
            if let text = trailing.text { Text(text) }
        }
        .font(pad ? .system(size: 14 * scale).monospacedDigit() : OLFont.trailing)
        .foregroundStyle(color)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: !typeSize.isAccessibilitySize || trailing.tone != .deadline, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(trailing.accessibilityLabel ?? trailing.text ?? "")
    }

    private var color: Color {
        switch trailing.tone {
        case .muted, .due, .late, .done: OL.muted
        case .deadline: selected ? OL.selectedDeadline : OL.danger
        }
    }
}

// MARK: - Row separators

/// The hairline between rows in a card: from `inset`, to the card's edge.
enum OLSeparator: Equatable {
    case none
    /// A plain card's rows (Recent changes, Trash): 16.
    case plain
    case inset(CGFloat)

    var inset: CGFloat? {
        switch self {
        case .none: nil
        case .plain: 16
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
            .opacity(isEnabled ? 1 : 0.4)
            .olPress(configuration.isPressed && isEnabled, scale: 1, opacity: 0.6)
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
