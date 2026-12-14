//
//  NextKit.swift
//  openlist
//

import SwiftUI

// MARK: - Chips

/// The tint families a chip can use. Chips at rest are the ink's warm
/// grey: `accent` is the stronger grey of a chip that matters now, like a
/// date due today, and a label wears its colour only as a dot. A list's chip
/// wears its list's colour, as the phone's do. Red, green and amber keep
/// their hues, as they mean overdue, done and priority.
enum NXTone: Equatable {
    case neutral, accent, over, green, amber
    case label(Color)
    /// A place's colour, its words on its wash, as the phone's capture sheet
    /// colours what it read: a date in Today's gold, an estimate in Work's.
    case place(text: Color, wash: Color)

    static func place(_ color: NXPlaceColor) -> NXTone { .place(text: color.text, wash: color.wash) }
}

struct NXChipModel: Identifiable {
    var id: String
    var label: String
    var icon: String?
    var tone: NXTone = .neutral
    var fill = false
    /// A list chip's list, whose glyph leads the label.
    var glyph: TaskList?
    /// When it plays chipIn on a task row, as the design's `fresh` key. On
    /// the voice card every chip pops but a `.never` one.
    var pops: NXChipPop = .withRow
    /// A task's date or due time: on a row or the triage card, a click on it
    /// opens the Schedule popover (`NXScheduleChip`).
    var schedules = false
    /// A capture chip's typed words, which a click on it keeps as text.
    var raw: String?
    /// A list chip drawn as the list's glyph alone, with no pill, its name
    /// under the pointer and to VoiceOver.
    var glyphOnly = false
    /// Shown under the pointer, as a "+2" chip names the chips it folds.
    var help: String?
    /// What VoiceOver reads for it, when its label alone doesn't say.
    var spoken: String?

    /// The chip in words, for a "+N" chip that folds it: "Flagged",
    /// "Due Fri 25", a list's or label's name.
    var spokenName: String {
        switch id {
        case "star": "Flagged"
        case "due": spoken ?? "Due \(label)"
        case "planned": "Planned \(label)"
        default: spoken ?? label
        }
    }
}

/// When a task row's chip plays chipIn, as each of the design's row chips
/// sets its `fresh` key.
enum NXChipPop {
    /// With a fresh row and whenever the row's chips change, as most do.
    case withRow
    /// Only when the row's chips change: a list or star chip arrives with a new row.
    case onChange
    /// Never, as the subtask count and a done task's time.
    case never

    /// Whether the chip pops on a row that's `fresh` or whose chips `changed`.
    func plays(fresh: Bool, changed: Bool) -> Bool {
        switch self {
        case .withRow: fresh || changed
        case .onChange: changed
        case .never: false
        }
    }
}

struct NXChip: View {
    @Environment(\.nextStyle) private var style
    let chip: NXChipModel
    var fresh = false
    /// Starts hidden when the chip arrives fresh, so chipIn has somewhere to play from.
    @State private var appeared: Bool

    init(chip: NXChipModel, fresh: Bool = false) {
        self.chip = chip
        self.fresh = fresh
        _appeared = State(initialValue: !fresh)
    }

    var body: some View {
        if chip.glyphOnly, let list = chip.glyph {
            NXListGlyph(list: list, size: NXType.callout)
                .frame(minWidth: 14)
                .help(chip.label)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("List \(chip.label)")
        } else if chip.help != nil || chip.spoken != nil {
            pill
                .help(chip.help ?? chip.label)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(chip.spoken ?? chip.label)
        } else {
            pill
        }
    }

    private var pill: some View {
        let (fg, bg) = colors
        // A chip that is only a symbol, like the star, needs no box to read.
        let bare = chip.label.isEmpty && chip.glyph == nil
        return HStack(spacing: 4) {
            if case let .label(color) = chip.tone {
                Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true)
            }
            if let icon = chip.icon {
                Image(systemName: icon).font(.system(size: NXType.micro, weight: chip.fill ? .bold : .semibold))
            }
            if !chip.label.isEmpty {
                let size = NXType.caption
                Group {
                    if let list = chip.glyph {
                        // One run, as the design's `emoji + " " + name`, the emoji at the design's size.
                        Text("\(NXListGlyph.text(list, size: size)) \(chip.label)")
                            .accessibilityLabel(chip.label)
                    } else {
                        Text(chip.label)
                    }
                }
                .font(.system(size: size, weight: .semibold))
                // The design's 1.2 line box: a chip is 19.2 pt.
                .padding(.vertical, (size * 1.2 - NX.lineHeight(size)) / 2)
            }
        }
        .lineLimit(1)
        // The design's 200ms colour transition, as a chip changes tone in place.
        .animation(NX.ease(200)) { $0.foregroundStyle(fg) }
        .padding(.horizontal, bare ? 2 : 7)
        .padding(.vertical, 3)
        .animation(NX.ease(200)) {
            $0.background(bare ? Color.clear : bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .fixedSize()
        // With Reduce Motion chipIn only fades, as the overlay cards do.
        .scaleEffect(appeared || !style.slides ? 1 : 0.85)
        .offset(y: appeared || !style.slides ? 0 : 3)
        .opacity(appeared ? 1 : 0)
        .onChange(of: fresh, initial: true) { _, isFresh in if isFresh { pop() } }
    }

    private func pop() {
        withTransaction(\.disablesAnimations, true) { appeared = false }
        // Showing again on the next update keeps the two changes from
        // merging into none, which would skip chipIn. It plays at the
        // design's own speed whatever the Motion setting.
        Task { @MainActor in withAnimation(NX.ease(280)) { appeared = true } }
    }

    private var colors: (Color, Color) {
        // A list's chip in the ink on the chips' grey, its emoji saying
        // which: words are never in a list's colour.
        if chip.glyph != nil, chip.tone == .neutral {
            return (NX.textSecondary, NX.ink(0.05))
        }
        return switch chip.tone {
        case .neutral, .label: (NX.textTertiary, NX.ink(0.05))
        case .accent: (NX.textSecondary, NX.ink(0.05))
        // Late: red words and symbol on the chips' neutral fill, as the
        // phone's late chip, never a red slab.
        case .over: (NX.redText, NX.ink(0.05))
        case .green: (NX.greenText, NX.green.opacity(0.14))
        case .amber: (NX.amberText, NX.amber.opacity(0.18))
        case let .place(text, wash): (text, wash)
        }
    }
}

// MARK: - Priority

// MARK: - A list's tile

// MARK: - Keys & small controls

/// A monospaced key hint such as `N`, `⌘K` or `↩`.
struct NXKey: View {
    let text: String
    var opacity: Double = 0.6
    var size: CGFloat = NXType.micro

    init(_ text: String, opacity: Double = 0.6, size: CGFloat = NXType.micro) {
        self.text = text
        self.opacity = opacity
        self.size = size
    }

    var body: some View {
        Text(text).font(NX.mono(size)).opacity(opacity)
    }
}

/// A shortcut as keycaps, as the menus and System Settings show one: each
/// key in its own rounded cap, at 11pt in the secondary label colour, so it
/// reads at a glance. `onPrimary` sets it on a filled button.
struct NXKeycap: View {
    @Environment(\.nextStyle) private var style
    let keys: [String]
    var onPrimary = false

    /// "G I" is two keys pressed in turn; "⌘Z" one chord, in one cap.
    init(_ shortcut: String, onPrimary: Bool = false) {
        keys = shortcut.split(separator: " ").map(String.init)
        self.onPrimary = onPrimary
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: NXType.caption, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(onPrimary ? style.onAccent.opacity(0.85) : NX.textSecondary)
                    .frame(minWidth: 12)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(onPrimary ? style.onAccent.opacity(0.18) : NX.ink(0.06),
                                in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay {
                        if !onPrimary {
                            RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(NX.ink(0.1), lineWidth: 0.5)
                        }
                    }
            }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }
}

/// The design's 34×20 switch, for `NXSwitchToggleStyle`: the design's
/// `background 180ms ease` on the track and 200ms spring on the knob, at
/// those speeds whatever the Motion setting. On, its track is the accent as
/// a mark (`NextStyle.switchTint`) under a white knob. While the accent is
/// Neutral, On is the ink under a paper knob, as the primary button is: the
/// ink on white in light mode, and in dark mode a white track and a dark
/// knob, which stands off Off's grey track at 9:1 where the grey On did at
/// 3.3:1 and read as Off.
struct NXSwitch: View {
    @Environment(\.nextStyle) private var style
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    let isOn: Bool

    private var neutral: Bool { style.accentChoice == .neutral }
    private var onTrack: Color { neutral ? NX.primaryButton : style.switchTint }
    private var knob: Color { neutral && isOn ? NX.onPrimary : .white }

    var body: some View {
        Capsule()
            .animation(NX.ease(180)) { $0.foregroundStyle(isOn ? onTrack : NX.ink(0.16)) }
            .frame(width: 34, height: 20)
            .overlay(alignment: .leading) {
                // With Differentiate Without Color, On also carries the
                // switch's "I" mark, as the system's labelled switches do.
                if withoutColor && isOn {
                    Capsule().fill(knob).frame(width: 1.5, height: 8).offset(x: 9).accessibilityHidden(true)
                }
            }
            .overlay(alignment: .leading) {
                Circle().fill(knob)
                    .frame(width: 16, height: 16)
                    .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
                    .offset(x: isOn ? 16 : 2)
                    .animation(NX.ease(200), value: isOn)
            }
    }
}

/// A `Toggle` drawn as `NXSwitch`: the honey on whatever window it's in.
/// The system's switch greys its on-state whenever its window isn't key,
/// so On and Off told apart only by the knob, the Settings window's most
/// of the time; this one keeps the accent, as the phone's does. VoiceOver,
/// Tab and Space reach it as the system's switch.
struct NXSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        NXSwitchToggleBody(configuration: configuration)
    }
}

private struct NXSwitchToggleBody: View {
    @Environment(\.isEnabled) private var isEnabled
    let configuration: ToggleStyleConfiguration
    @FocusState private var focused: Bool

    var body: some View {
        NXSwitch(isOn: configuration.isOn)
            .contentShape(Capsule())
            .onTapGesture { if isEnabled { configuration.isOn.toggle() } }
            // A stop for Tab only with Keyboard navigation on, as the
            // system's switch is, so a window opening never rings it.
            .focusable(isEnabled && NSApp.isFullKeyboardAccessEnabled)
            .focused($focused)
            .focusEffectDisabled()
            .overlay { if focused { Capsule().inset(by: -2.5).strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 2.5) } }
            .onKeyPress(.space) { configuration.isOn.toggle(); return .handled }
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

// MARK: - Hover

/// A plain button whose background appears on hover. `rest` is the fill at
/// rest; the hover fill replaces it, as the design's style-hover does: at
/// once, with no transition, and with no pressed state, as it has none.
struct NXHoverButtonStyle: ButtonStyle {
    var hover: Color = NX.ink(0.06)
    var rest: Color = .clear
    var radius: CGFloat = 7
    var padding: EdgeInsets = EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8)
    var foreground: Color = NX.ink(0.6)
    var hoverForeground: Color?
    /// A hairline drawn with the fill, so it gives with it on a press.
    var border: Color?

    func makeBody(configuration: Configuration) -> some View {
        HoverBody(configuration: configuration, style: self)
    }

    private struct HoverBody: View {
        let configuration: Configuration
        let style: NXHoverButtonStyle
        @State private var hovering = false

        var body: some View {
            let pressed = configuration.isPressed
            let shape = RoundedRectangle(cornerRadius: style.radius, style: .continuous)
            configuration.label
                .padding(style.padding)
                .foregroundStyle(hovering ? (style.hoverForeground ?? style.foreground) : style.foreground)
                .background(hovering || pressed ? style.hover : style.rest, in: shape)
                .overlay { if let border = style.border { NXHairlineBorder(shape, border) } }
                .contentShape(Rectangle())
                // A press gives a little under the pointer and springs back
                // as it lets go, so a click always feels heard. Only the
                // scale animates: a label the action changes changes at once.
                // Reduce Motion keeps the fill alone.
                .nxPress(pressed)
                .onHover { hovering = $0 }
        }
    }
}

/// A button that draws its own hover, with only the press's give, as
/// `NXHoverButtonStyle` presses.
struct NXPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration)
    }

    private struct PressBody: View {
        let configuration: Configuration

        var body: some View {
            configuration.label.nxPress(configuration.isPressed)
        }
    }
}

extension View {
    /// A tooltip only where there's something the control doesn't already say.
    @ViewBuilder func nxHelp(_ text: String?) -> some View {
        if let text { help(text) } else { self }
    }

    /// Overlays get a deeper shadow. In-flow cards only need an edge.
    func nxCardShadow(radius: CGFloat = 12, drop: Double = 0.03, y: CGFloat = 1, blur: CGFloat = 0) -> some View {
        self
            .overlay(NXHairlineBorder(RoundedRectangle(cornerRadius: radius, style: .continuous), NX.border))
            .shadow(color: NX.shadowWarm.opacity(drop), radius: blur / 2, y: y)
    }
}

// MARK: - Screen header

/// Settings' header, the last page with a tile: a quiet tile with its
/// symbol, the title and a line under it. Every other page draws the bare
/// 2030 title (`NXBarePageHeader`).
struct NXScreenHeader: View {
    enum Tile { case icon(String) }
    let tile: Tile
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(NX.ink(0.05))
                if case let .icon(name) = tile {
                    Image(systemName: name).font(.system(size: NXGlyph.tile, weight: .semibold)).foregroundStyle(NX.ink(0.6))
                }
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 5) {
                NXHeaderTitle(text: title)
                // Wraps, as the design's, rather than cut off in a narrow window.
                // Its 12px/1.2 line box over SwiftUI's line.
                Text(subtitle)
                    .font(.system(size: NXType.callout, weight: .medium))
                    .foregroundStyle(NX.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, (NXType.callout * 1.2 - NX.lineHeight(NXType.callout)) / 2)
            }
        }
    }
}

/// Screen titles wrap at narrow window sizes and retain their heading trait.
struct NXHeaderTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .modifier(NXHeaderTitleType())
            // Long names wrap, as the design's header does, rather than truncate.
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The header title's face.
private struct NXHeaderTitleType: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: NXType.screenTitle, weight: .medium))
            .kerning(-1.056)
            .foregroundStyle(NX.ink)
    }
}

/// A label's icon and title 4pt apart.
struct NXTightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }
    }
}

/// Segmented control used by Calendar's range picker, the Schedule popover's
/// Due, Repeat and Reminder tabs and Work history's tabs. The white pill
/// moves at once, as the design's.
struct NXSegmented<Value: Hashable>: View {
    let options: [(Value, String)]
    let selection: Value
    /// Options that can't be chosen, each with why, which its help and
    /// VoiceOver say.
    var disabled: [Value: String] = [:]
    var onSelect: (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, label in
                let reason = disabled[value]
                // One that can't be chosen is never drawn as chosen.
                let isSelected = selection == value && reason == nil
                Button { onSelect(value) } label: {
                    // The design's 500 12/1, so the control is its 28pt: 2 + 6 + 12 + 6 + 2.
                    Text(label)
                        .font(.system(size: NXType.callout, weight: .medium))
                        .foregroundStyle(reason != nil ? NX.textQuaternary : isSelected ? NX.ink : NX.textTertiary)
                        .padding(.vertical, (NXType.callout - NX.lineHeight(NXType.callout)) / 2)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(NX.surface)
                                    .shadow(color: NX.ink(0.12), radius: 1, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(NXPressStyle())
                .disabled(reason != nil)
                .help(reason ?? "")
                .accessibilityHint(reason ?? "")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// Modifiers for current keyboard state.
enum NXModifiers {
    static var command: Bool { NSEvent.modifierFlags.contains(.command) }
    static var shift: Bool { NSEvent.modifierFlags.contains(.shift) }
}

// MARK: - Flow

/// Left-to-right wrapping layout for pills.
struct NXFlow: Layout {
    var spacing: CGFloat = 6
    /// Where shorter views sit in a row of taller ones.
    var alignment: VerticalAlignment = .top
    /// The design's `flex:1` spacer before a final view: the last view sits on the
    /// trailing edge of whichever line it wraps onto.
    var pinsLastToTrailing = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * spacing
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                let inset = alignment == .center ? (row.height - size.height) / 2
                    : alignment == .bottom ? row.height - size.height : 0
                if pinsLastToTrailing, index == subviews.indices.last { x = bounds.maxX - size.width }
                subviews[index].place(at: CGPoint(x: x, y: y + inset), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.indices.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
