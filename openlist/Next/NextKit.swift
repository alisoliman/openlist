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
    /// the capture card every chip pops but a `.never` one.
    var pops: NXChipPop = .withRow
    /// A task's date or due time: on a row or the triage card, a click on it
    /// opens the Schedule popover (`NXScheduleChip`).
    var schedules = false
    /// A capture chip's typed words, which a click on it keeps as text.
    var raw: String?
    /// A list chip drawn as the list's glyph alone, with no pill, its name
    /// under the pointer and to VoiceOver.
    var glyphOnly = false
    /// A priority chip, drawn as its flag and level word, with no pill
    /// (`NXPriorityFlag`).
    var priority: TaskPriority?
    /// Shown under the pointer, as a "+2" chip names the chips it folds.
    var help: String?
    /// What VoiceOver reads for it, when its label alone doesn't say.
    var spoken: String?

    /// The chip in words, for a "+N" chip that folds it: "Starred",
    /// "Due Fri 25", a list's or label's name.
    var spokenName: String {
        switch id {
        case "star": "Starred"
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
        if let priority = chip.priority {
            // The checkbox already tells VoiceOver the priority.
            NXPriorityFlag(priority: priority)
                .help(chip.label)
                .accessibilityHidden(true)
        } else if chip.glyphOnly, let list = chip.glyph {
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
        .animation(NX.cssEase(200)) { $0.foregroundStyle(fg) }
        .padding(.horizontal, bare ? 2 : 7)
        .padding(.vertical, 3)
        .animation(NX.cssEase(200)) {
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

/// A task's priority as the phone and the widgets mark it
/// (`OLRowPriorityFlag`): SF Symbols' `flag.fill` one step smaller than its
/// words, then the level's word, "Low", "Medium" or "High", both in the ink
/// at every level. The word says the level, so it reads without colour or a
/// count of bars, and red stays lateness's alone. `word: false` leaves the
/// flag alone where there's no room, with the level under the pointer.
/// Decorative: the checkbox or the words beside it say the priority.
struct NXPriorityFlag: View {
    let priority: TaskPriority
    var word = true
    var size: CGFloat = NXType.caption

    var body: some View {
        if priority != .none {
            HStack(spacing: 3) {
                Image(systemName: "flag.fill").imageScale(.small)
                if word { Text(priority.title) }
            }
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(NX.ink)
            .lineLimit(1)
            .fixedSize()
            .accessibilityHidden(true)
        }
    }
}

// MARK: - A list's tile

/// A list's emoji on its tile, wherever one sits on a tile (its card in
/// Lists, its page's header): a neutral well, the same as the places' page
/// tiles (`NXPlaceColor`), never a tint of the list's colour, so the emoji is
/// the only colour on it and the tile reads on a card and on the page, in
/// light, dark and Increase Contrast. The list's colour stays on its
/// progress fill and its dot.
enum NXListTile {
    static var fill: Color { NXPlaceColor.olive.wash }
}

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

/// The design's 34×20 switch.
struct NXToggle: View {
    let isOn: Bool
    /// What VoiceOver announces; the visible label sits beside the switch.
    var label: String = ""
    /// Held where it is by something else, as a task due today is on Today
    /// whatever its switch says: On with a lock on its knob and its track a
    /// step dimmer, so it reads as on and unavailable, never as Off, and a
    /// click does nothing. VoiceOver hears it dimmed, with the hint saying why.
    var locked = false
    var action: () -> Void

    var body: some View {
        Button(action: action) { NXSwitch(isOn: isOn, locked: locked) }
        .buttonStyle(NXSwitchButtonStyle())
        .disabled(locked)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// A switch's button: no pressed or disabled dimming, which on the honey in
/// dark mode turns On into a muddy track that reads as Off. A switch that
/// can't change says so with its lock (`NXSwitch.locked`); one that fades
/// does it itself.
private struct NXSwitchButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Capsule())
    }
}

/// The switch itself, as the inspector draws it: the design's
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
    /// A lock on the knob: on, and held there. The track dims a step, as a
    /// switch that can't change does, and still stands off Off at 3:1.
    var locked = false

    private var neutral: Bool { style.accentChoice == .neutral }
    private var onTrack: Color { neutral ? NX.primaryButton : style.switchTint }
    private var knob: Color { neutral && isOn ? NX.onPrimary : .white }

    var body: some View {
        Capsule()
            .animation(NX.cssEase(180)) { $0.foregroundStyle(isOn ? onTrack : NX.ink(0.16)) }
            .opacity(locked && isOn ? 0.6 : 1)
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
                    .overlay {
                        if locked {
                            // The switch's own track colour, so it reads as
                            // part of the switch.
                            Image(systemName: "lock.fill")
                                .font(.system(size: NXGlyph.check, weight: .bold))
                                .foregroundStyle(isOn ? onTrack : NX.textTertiary)
                                .accessibilityHidden(true)
                        }
                    }
                    .offset(x: isOn ? 16 : 2)
                    .animation(style.bounce(200), value: isOn)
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
        @Environment(\.nextStyle) private var nextStyle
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
                .animation(NX.ease(pressed ? 90 : 180)) { $0.scaleEffect(pressed && nextStyle.slides ? 0.97 : 1) }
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
        @Environment(\.nextStyle) private var nextStyle
        let configuration: Configuration

        var body: some View {
            let pressed = configuration.isPressed
            configuration.label
                .animation(NX.ease(pressed ? 90 : 180)) { $0.scaleEffect(pressed && nextStyle.slides ? 0.97 : 1) }
        }
    }
}

extension View {
    /// A tooltip only where there's something the control doesn't already say.
    @ViewBuilder func nxHelp(_ text: String?) -> some View {
        if let text { help(text) } else { self }
    }

    /// The design's warm card shadow: hairline plus a soft drop.
    func nxCardShadow(radius: CGFloat = 12, hairline: Double = 0.12, drop: Double = 0.09, y: CGFloat = 14, blur: CGFloat = 40) -> some View {
        self
            .overlay(NXHairlineBorder(RoundedRectangle(cornerRadius: radius, style: .continuous), NX.ink(hairline)))
            .shadow(color: NX.shadowWarm.opacity(drop), radius: blur / 2, y: y)
    }
}

// MARK: - Screen header

/// A screen title renamed in place, like a list's: a click on it starts,
/// Return or clicking away commits, Esc cancels.
struct NXTitleRename {
    var isEditing: Binding<Bool>
    /// What the field starts from, all selected: the title as stored, or
    /// nothing for a title still to be given.
    var value: String
    var placeholder: String
    var commit: (String) -> Void
}

struct NXScreenHeader<Trailing: View>: View {
    @Environment(\.nextStyle) private var style
    enum Tile { case icon(String), list(TaskList) }
    let tile: Tile
    /// An icon tile's symbol: its place's colour (`place`), or grey; a
    /// label's screen gives its label's.
    var color: Color = NX.ink(0.6)
    /// The place the screen is, whose colour its tile wears as the sidebar's
    /// row does: the symbol in its words' tone on its wash.
    var place: NXPlaceColor?
    let title: String
    let subtitle: String
    var progress: (done: Int, total: Int)?
    /// Makes the title editable in place.
    var rename: NXTitleRename?
    /// Makes a list's tile open its Icon & Colour.
    var appearance: Binding<Bool>?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        NXHeaderFlow(gap: 12) {
            HStack(alignment: .center, spacing: 12) {
                if case let .list(list) = tile, let appearance {
                    ListAppearanceTile(list: list, isPresented: appearance) { tileView }
                } else {
                    tileView
                }

                VStack(alignment: .leading, spacing: 5) {
                    if let rename {
                        NXHeaderTitleField(title: title, rename: rename)
                    } else {
                        NXHeaderTitle(text: title)
                    }
                    // Wraps, as the design's, rather than cut off in a narrow window.
                    // Its 12px/1.2 line box over SwiftUI's line.
                    Text(subtitle)
                        .font(.system(size: NXType.callout, weight: .medium))
                        .foregroundStyle(NX.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.numericText())
                        .padding(.vertical, (NXType.callout * 1.2 - NX.lineHeight(NXType.callout)) / 2)
                }
            }
            if let progress, progress.total > 0 {
                NXProgress(done: progress.done, total: progress.total, color: listMark)
            }
            trailing()
        }
    }

    /// A list's progress in its own colour, as its card in Lists draws it.
    private var listMark: Color? {
        if case let .list(list) = tile { return NXListTone.text(list.nxHex) }
        return nil
    }

    /// Its place's wash, or a list's neutral tile (`NXListTile.fill`), or
    /// the ink's grey.
    private var tileFill: Color {
        if let place { return place.wash }
        if case .list = tile { return NXListTile.fill }
        return NX.ink(0.05)
    }

    private var tileView: some View {
        ZStack {
            // A quiet tile: a grey symbol, or a list's own glyph.
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tileFill)
            switch tile {
            case let .icon(name):
                Image(systemName: name).font(.system(size: NXGlyph.tile, weight: .semibold)).foregroundStyle(place?.text ?? color)
            case let .list(list):
                // Large enough that an emoji drawn small in its own box,
                // like 🗻, still fills the tile as 🌱 does.
                NXListGlyph(list: list, size: 26)
            }
        }
        .frame(width: 44, height: 44)
    }
}

/// The design's header row, which wraps: the tile and title lead, and the
/// progress and any controls sit on the same line's trailing edge, the flex
/// spacer's two gaps from the title at least. When they don't all fit beside
/// the title, they flow onto lines of their own below it, from the leading
/// edge, one gap apart and one gap down, and the title takes the whole width.
private struct NXHeaderFlow: Layout {
    var gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for placement in arrange(width: bounds.width, subviews: subviews).placements {
            subviews[placement.index].place(at: CGPoint(x: bounds.minX + placement.origin.x, y: bounds.minY + placement.origin.y),
                                            proposal: ProposedViewSize(placement.size))
        }
    }

    private struct Placement { var index: Int; var origin: CGPoint; var size: CGSize }

    private func arrange(width proposed: CGFloat?, subviews: Subviews) -> (placements: [Placement], size: CGSize) {
        guard let lead = subviews.first else { return ([], .zero) }
        let trail = Array(subviews.indices.dropFirst())
        let ideals = trail.map { subviews[$0].sizeThatFits(.unspecified) }
        let trailWidth = ideals.reduce(0) { $0 + $1.width } + gap * CGFloat(max(0, ideals.count - 1))
        let oneLine = lead.sizeThatFits(.unspecified).width + (trail.isEmpty ? 0 : 2 * gap + trailWidth)
        let width = proposed.flatMap { $0.isFinite ? $0 : nil } ?? oneLine

        if trail.isEmpty || oneLine <= width {
            // One line: what trails ends at the trailing edge, and the title
            // has all that's left, as a title being renamed fills it.
            let leadWidth = trail.isEmpty ? width : width - 2 * gap - trailWidth
            let leadSize = lead.sizeThatFits(ProposedViewSize(width: leadWidth, height: nil))
            let height = max(leadSize.height, ideals.map(\.height).max() ?? 0)
            var placements = [Placement(index: 0, origin: CGPoint(x: 0, y: (height - leadSize.height) / 2), size: leadSize)]
            var x = width - trailWidth
            for (index, size) in zip(trail, ideals) {
                placements.append(Placement(index: index, origin: CGPoint(x: x, y: (height - size.height) / 2), size: size))
                x += size.width + gap
            }
            return (placements, CGSize(width: width, height: height))
        }

        let leadSize = lead.sizeThatFits(ProposedViewSize(width: width, height: nil))
        var placements = [Placement(index: 0, origin: .zero, size: leadSize)]
        var y = leadSize.height + gap
        var line: [(index: Int, size: CGSize)] = []
        var x: CGFloat = 0
        func endLine() {
            let height = line.map(\.size.height).max() ?? 0
            var left: CGFloat = 0
            for item in line {
                placements.append(Placement(index: item.index, origin: CGPoint(x: left, y: y + (height - item.size.height) / 2),
                                            size: item.size))
                left += item.size.width + gap
            }
            y += height + gap
            line = []
            x = 0
        }
        for (index, ideal) in zip(trail, ideals) {
            // No wider than the header, so the progress can drop its count.
            let size = ideal.width > width ? subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
            if !line.isEmpty, x + size.width > width { endLine() }
            line.append((index, size))
            x += size.width + gap
        }
        endLine()
        return (placements, CGSize(width: width, height: y - gap))
    }
}

/// A screen header's title: serif 34 on the design's 1.05 line box, or bold
/// 27 on its 1.1 without serif titles. VoiceOver reads it as a heading.
struct NXHeaderTitle: View {
    @Environment(\.nextStyle) private var style
    let text: String

    var body: some View {
        Text(text)
            .modifier(NXHeaderTitleType())
            // Long names wrap, as the design's header does, rather than truncate.
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            // The design's 34px/1.05 line box, not the serif's taller metrics,
            // or its sans 27px/1.1 over SwiftUI's line.
            .padding(.vertical, style.serifTitles ? NX.serifLeading(34, lineHeight: 1.05) : (NXType.display * 1.1 - NX.lineHeight(NXType.display)) / 2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The header title's face, shared by the title and the field renaming it.
private struct NXHeaderTitleType: ViewModifier {
    @Environment(\.nextStyle) private var style

    func body(content: Content) -> some View {
        content
            .font(style.serifTitles ? NX.serif(34) : .system(size: NXType.display, weight: .bold))
            .kerning(style.serifTitles ? 0 : -0.27)
            .foregroundStyle(NX.ink)
    }
}

/// The header's title renamed in place. The field sits on the title's own
/// line box, which keeps laying out what's typed, so the header keeps its
/// metrics while the title is written.
private struct NXHeaderTitleField: View {
    let title: String
    let rename: NXTitleRename
    @State private var draft = ""
    @State private var selection: TextSelection?
    @FocusState private var focused: Bool

    var body: some View {
        if rename.isEditing.wrappedValue {
            NXHeaderTitle(text: draft.isEmpty ? rename.placeholder : draft)
                .opacity(0)
                // The field over it is what VoiceOver reads.
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    TextField(rename.placeholder, text: $draft, selection: $selection, axis: .vertical)
                        .textFieldStyle(.plain)
                        .modifier(NXHeaderTitleType())
                        .lineLimit(1...2)
                        .focused($focused)
                        .onSubmit(commit)
                        .onExitCommand { rename.isEditing.wrappedValue = false }
                        .accessibilityLabel("Title")
                }
                .onAppear {
                    draft = rename.value
                    selection = TextSelection(range: draft.startIndex..<draft.endIndex)
                    // Once the field is on screen, or the focus can miss it.
                    DispatchQueue.main.async { focused = true }
                }
                .onChange(of: focused) { _, now in if !now { commit() } }
        } else {
            NXHeaderTitle(text: title)
                .contentShape(Rectangle())
                .onTapGesture { rename.isEditing.wrappedValue = true }
                .pointerStyle(.horizontalText)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: "Rename") { rename.isEditing.wrappedValue = true }
        }
    }

    /// Return or clicking away: a name that isn't empty, and has changed, is
    /// kept, on one line, as a paste's or ⌥↩'s breaks become spaces.
    private func commit() {
        guard rename.isEditing.wrappedValue else { return }
        rename.isEditing.wrappedValue = false
        let name = BlockNSTextView.joiningLines(NSAttributedString(string: draft)).string
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name != rename.value { rename.commit(name) }
    }
}

extension NXScreenHeader where Trailing == EmptyView {
    init(tile: Tile, color: Color = NX.ink(0.6), place: NXPlaceColor? = nil, title: String, subtitle: String,
         progress: (done: Int, total: Int)? = nil) {
        self.init(tile: tile, color: color, place: place, title: title, subtitle: subtitle, progress: progress) { EmptyView() }
    }
}

struct NXProgress: View {
    @Environment(\.nextStyle) private var style
    let done: Int
    let total: Int
    /// The bar's colour, a list's own on its page; the accent otherwise.
    var color: Color?

    var body: some View {
        // Wrapped under the title and still too narrow, it drops the count, then the bar.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Text("\(done) of \(total) done")
                    .font(.system(size: NXType.caption, weight: .medium))
                    .foregroundStyle(NX.textTertiary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .fixedSize()
                bar
            }
            bar
            Color.clear.frame(width: 0, height: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) of \(total) done")
    }

    private var bar: some View {
        let fraction = total > 0 ? Double(done) / Double(total) : 0
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 3).fill(NX.track)
            RoundedRectangle(cornerRadius: 3).fill(fraction >= 1 ? NX.green : color ?? style.accentMark)
                .frame(width: 110 * fraction)
        }
        .frame(width: 110, height: 4)
        .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.56), value: fraction)
    }
}

/// Today's progress as the phone's hero shows it: a ring in the honey's
/// gradient with the done count at its centre in SF Rounded, over "of N",
/// and beside it what's left and what's overdue. The ring fills from the
/// top; the figure is the subject, the words say what it means.
struct NXDayProgress: View {
    @Environment(\.nextStyle) private var style
    let done: Int
    let total: Int
    var overdue = 0

    var body: some View {
        let fraction = total > 0 ? Double(done) / Double(total) : 0
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(NX.track, lineWidth: 6)
                Circle()
                    .trim(from: 0, to: max(0.001, fraction))
                    .stroke(fraction >= 1 ? AnyShapeStyle(NX.green) : AnyShapeStyle(style.accentMark),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .opacity(done > 0 ? 1 : 0)
                VStack(spacing: 0) {
                    Text("\(done)")
                        .font(NX.rounded(NXType.largeTitle))
                        .foregroundStyle(style.accentText)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("of \(total)")
                        .font(.system(size: NXType.micro, weight: .semibold))
                        .kerning(0.4)
                        .textCase(.uppercase)
                        .foregroundStyle(NX.textTertiary)
                        .monospacedDigit()
                }
            }
            .frame(width: 58, height: 58)
            .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.56), value: fraction)
            VStack(alignment: .leading, spacing: 3) {
                Text(total - done > 0 ? "\(total - done) to go" : "All done")
                    .font(.system(size: NXType.headline, weight: .semibold))
                    .foregroundStyle(NX.ink)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if overdue > 0 {
                    Label("\(overdue) overdue", systemImage: "exclamationmark.circle.fill")
                        .labelStyle(NXTightLabel())
                        .font(.system(size: NXType.callout, weight: .semibold))
                        .foregroundStyle(NX.redText)
                } else {
                    Text("\(done) done")
                        .font(.system(size: NXType.callout, weight: .medium))
                        .foregroundStyle(NX.textTertiary)
                }
            }
            .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) of \(total) done")
        .accessibilityValue(overdue > 0 ? "\(total - done) to go, \(overdue) overdue" : "\(total - done) to go")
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
    var onSelect: (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, label in
                Button { onSelect(value) } label: {
                    // The design's 500 12/1, so the control is its 28pt: 2 + 6 + 12 + 6 + 2.
                    Text(label)
                        .font(.system(size: NXType.callout, weight: .medium))
                        .foregroundStyle(selection == value ? NX.ink : NX.textTertiary)
                        .padding(.vertical, (NXType.callout - NX.lineHeight(NXType.callout)) / 2)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background {
                            if selection == value {
                                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(NX.surface)
                                    .shadow(color: NX.ink(0.12), radius: 1, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .padding(2)
        .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// Breathing dot used by the notch and the "Planned now" banner.
struct NXBreathingDot: View {
    @Environment(\.nextStyle) private var style
    var color: Color
    var active = true
    var size: CGFloat = 7
    @State private var dim = false

    var body: some View {
        Circle().fill(color)
            .frame(width: size, height: size)
            .opacity(active && dim ? 0.45 : 1)
            .scaleEffect(active && dim ? 0.8 : 1)
            .onAppear { restart() }
            .onChange(of: active) { _, _ in restart() }
            .onChange(of: style.slides) { _, _ in restart() }
    }

    private func restart() {
        // Stops a breath already running, which would otherwise repeat on.
        withTransaction(Transaction(animation: nil)) { dim = false }
        // Reduce Motion holds it still: a pulse that never ends is the kind
        // of motion it asks to stop.
        guard active, style.slides else { return }
        withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
    }
}

/// Modifiers for current keyboard state.
enum NXModifiers {
    static var command: Bool { NSEvent.modifierFlags.contains(.command) }
    static var shift: Bool { NSEvent.modifierFlags.contains(.shift) }
}
