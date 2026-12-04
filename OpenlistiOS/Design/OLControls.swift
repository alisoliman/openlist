//
//  OLControls.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C12 Chips

/// A capsule chip (`.chip`): 36 high, 15/20 medium on `sunken`; `small` 30
/// and 13 pt. `on` is the picked one, in the accent; `ink` inverts.
struct OLChip: View {
    enum Style: Equatable {
        case plain
        case on
        case ink
        /// Inside a search field: 28 high on `surface`.
        case token
    }

    let label: String
    var symbol: String?
    /// One of the mockups' own glyphs, in place of `symbol`.
    var icon: OLIcon?
    /// A leading emoji, a list's glyph: "🗻 Weekend in Kyoto". The Inbox
    /// takes `symbol: "tray"` instead, the glyph the dock and sidebar draw.
    var glyph: String?
    var style: Style = .plain
    var small = false
    /// The text's colour when not `on`: a parsed date in `accentText`, a
    /// priority in `danger`.
    var tint: Color?
    /// A label's own colour, drawn as a dot before its name: the one colour
    /// a label shows.
    var dot: Color?
    /// How far Dynamic Type has grown the chip's words, which its glyph
    /// grows with.
    @ScaledMetric private var scale: CGFloat = 1

    init(_ label: String, symbol: String? = nil, icon: OLIcon? = nil, glyph: String? = nil, style: Style = .plain,
         small: Bool = false, tint: Color? = nil, dot: Color? = nil) {
        self.label = label
        self.symbol = symbol
        self.icon = icon
        self.glyph = glyph
        self.style = style
        self.small = small
        self.tint = tint
        self.dot = dot
        _scale = ScaledMetric(wrappedValue: 1, relativeTo: small || style == .token ? .footnote : .subheadline)
    }

    var body: some View {
        // The glyph's sizes at the default text size, scaled as the words are.
        HStack(spacing: 6) {
            if let dot { OLLabelDot(color: dot) }
            if let glyph { Text(glyph).font(.system(size: (small ? 14 : 17) * scale)) }
            if let icon { OLIconView(icon: icon, size: (small ? 16 : 18) * scale) }
            else if let symbol { Image(systemName: symbol).font(.system(size: (small ? 14 : 17) * scale, weight: .medium)) }
            if !label.isEmpty { Text(label) }
        }
        .font(small || style == .token ? OLFont.chipSmall : OLFont.chip)
        .foregroundStyle(foreground)
        .lineLimit(1)
        // A glyph alone keeps the chip's own sides, as the design's calendar chip.
        .padding(.horizontal, small || style == .token ? 12 : 14)
        .frame(minHeight: height)
        .background(background, in: .capsule)
        .accessibilityAddTraits(style == .on ? .isSelected : [])
    }

    var height: CGFloat {
        style == .token ? 28 : small ? 30 : 36
    }

    private var foreground: Color {
        switch style {
        case .on: OL.onAccent
        case .ink: OL.canvas
        case .plain, .token: tint ?? OL.ink
        }
    }

    private var background: Color {
        switch style {
        case .plain: OL.sunken
        case .on: OL.accent
        case .ink: OL.ink
        case .token: OL.surface
        }
    }
}

/// A chip that's a button: a destination, a filter, a triage choice.
struct OLChipButton: View {
    let chip: OLChip
    let action: () -> Void

    init(_ chip: OLChip, action: @escaping () -> Void) {
        self.chip = chip
        self.action = action
    }

    var body: some View {
        // A 44 pt target around the 28–36 pt capsule, which keeps its own
        // height in the layout, as `OLGroupAction` does.
        let slack = max(0, (44 - chip.height) / 2)
        Button(action: action) {
            chip
                .contentShape(.hoverEffect, .capsule)
                .padding(.vertical, slack)
                .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle(scale: 0.96))
        .padding(.vertical, -slack)
        .olFeedback(.selection, trigger: chip.style == .on)
    }
}

// MARK: - Labels

/// A label's own colour as a dot, the only colour a label shows: before its
/// name in a chip, a row or a field, which stay grey, as on the Mac.
struct OLLabelDot: View {
    let color: Color
    var size: CGFloat = 7

    var body: some View {
        Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true)
    }
}

extension Text {
    /// A label inside a line of text: its dot, then its name, so it wraps
    /// with the words around it. Give the line a plain accessibility label;
    /// the dot is a symbol VoiceOver would name.
    static func olLabel(_ name: String, color: Color) -> Text {
        let dot = Text(Image(systemName: "circle.fill")).font(.system(size: 7)).baselineOffset(1.5).foregroundStyle(color)
        return Text("\(dot) \(name)")
    }

    /// Labels as one line of text, each a dot and a name, a few spaces apart.
    static func olLabels(_ labels: [(name: String, color: Color)]) -> Text {
        labels.enumerated().reduce(Text(verbatim: "")) { line, item in
            let label = olLabel(item.element.name, color: item.element.color)
            return item.offset == 0 ? label : Text("\(line)   \(label)")
        }
    }
}

/// Chips that wrap onto more lines (`.chips`), 8 pt apart.
nonisolated struct OLFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal: proposal, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(proposal: ProposedViewSize(width: bounds.width, height: nil), subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = Self.size(of: subviews[index], within: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    /// A subview at its own width, or, wider than the row, at the row's:
    /// a long list's chip shortens its name rather than running off the
    /// card's edge.
    private static func size(of subview: LayoutSubview, within limit: CGFloat) -> CGSize {
        let size = subview.sizeThatFits(.unspecified)
        guard size.width > limit, limit.isFinite, limit > 0 else { return size }
        return subview.sizeThatFits(ProposedViewSize(width: limit, height: nil))
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> [Row] {
        let limit = proposal.width ?? .infinity
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = Self.size(of: subviews[index], within: limit)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > limit, !row.indices.isEmpty {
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

/// Chips in one line that scroll sideways, edge to edge past the gutters:
/// the capture sheet's destinations.
struct OLChipScroller<Content: View>: View {
    @ViewBuilder var content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) { content }
                .padding(.horizontal, OLMetrics.gutter)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -OLMetrics.gutter)
    }
}

// MARK: - C13 Segmented

/// A segmented control (`.seg`): a `sunken` track, 32 pt segments, the
/// picked one raised out of it (`OLPickedPart`) with its label in bold ink.
struct OLSegmented<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    @Environment(\.olStyle) private var style
    @Namespace private var namespace

    init(_ options: [(value: Value, title: String)], selection: Binding<Value>) {
        self.options = options
        _selection = selection
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let isOn = option.value == selection
                Button {
                    withAnimation(style.animation(.snappy(duration: 0.22))) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(OLFont.segment(picked: isOn))
                        .foregroundStyle(isOn ? OL.ink : OL.muted)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background {
                            if isOn {
                                OLPickedPart().matchedGeometryEffect(id: "segment", in: namespace)
                            }
                        }
                        .contentShape(.capsule)
                        .contentShape(.hoverEffect, .capsule)
                }
                .buttonStyle(.plain)
                // The highlight a system segmented control has under a pointer.
                .hoverEffect(.highlight)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3)
        .background(OL.sunken, in: .capsule)
        .olFeedback(.selection, trigger: selection)
    }
}

/// The picked part of a control on a `sunken` well: a segment, a view, a
/// pill's part. It stands out of the well in both appearances (`raised` is
/// lighter than the well in dark too, where a card's `surface` would sit
/// darker than it): with a soft shadow in light, and in dark, where a
/// shadow doesn't show, a `lineStrong` hairline, Increase Contrast's edge
/// drawn finer, so the picked part reads as a raised piece rather than a
/// muddy patch. With Increase Contrast the edge is 1.5 pt in both, so the
/// choice reads without its fill.
struct OLPickedPart: View {
    var fill: Color = OL.raised
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Capsule(style: .continuous)
            .fill(fill)
            .shadow(color: OL.Pair.warmShadow.resolved(.light).opacity(scheme == .dark ? 0 : 0.14), radius: 2, y: 1)
            .overlay {
                if contrast == .increased {
                    Capsule(style: .continuous).strokeBorder(OL.lineStrong, lineWidth: 1.5)
                } else if scheme == .dark {
                    Capsule(style: .continuous).strokeBorder(OL.lineStrong, lineWidth: 1)
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - C14 Toggle

extension View {
    /// A native switch, where one must stay (a form inside a sheet): on in
    /// the accent. Prefer `OLPillToggle` (ios-taste: a toggle in a section is
    /// a pill or segment).
    func olToggle() -> some View { tint(OL.controlTint) }
}

/// A binary setting as a two-part pill, "Off | On", the picked part raised
/// out of the track with its word in bold ink, whichever it is: one picked
/// look, the segmented pickers' (`OLViewPicker`), so Off and On don't read
/// as two kinds of selection. Disabled, it stays readable rather than
/// fading: the picked part is drawn as an outline on the track rather than
/// raised, its word still in ink, so it says what's set and that it can't
/// be changed.
/// It is a switch to VoiceOver and Voice Control (`accessibilityRepresentation`
/// is a `Toggle`), so give it an identifier as you would a switch. A tap on either part sets
/// it, with the selection haptic. With Differentiate Without Color on, the
/// picked part also carries a tick.
struct OLPillToggle: View {
    let title: String
    @Binding var isOn: Bool
    var offLabel: String
    var onLabel: String
    @Environment(\.olStyle) private var style
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiates
    @Environment(\.isEnabled) private var isEnabled
    @Namespace private var namespace

    init(_ title: String, isOn: Binding<Bool>, offLabel: String = "Off", onLabel: String = "On") {
        self.title = title
        _isOn = isOn
        self.offLabel = offLabel
        self.onLabel = onLabel
    }

    var body: some View {
        HStack(spacing: 0) {
            part(false, label: offLabel)
            part(true, label: onLabel)
        }
        .padding(3)
        .background(OL.sunken, in: .capsule)
        .olFeedback(.selection, trigger: isOn)
        .accessibilityRepresentation {
            Toggle(title, isOn: $isOn)
        }
    }

    private func part(_ value: Bool, label: String) -> some View {
        let picked = isOn == value
        return Button {
            withAnimation(style.animation(.snappy(duration: 0.22))) { isOn = value }
        } label: {
            HStack(spacing: 4) {
                if picked && differentiates {
                    Image(systemName: "checkmark").font(.caption2.weight(.bold))
                }
                Text(label)
            }
            .font(OLFont.segment(picked: picked))
            .foregroundStyle(picked ? OL.ink : OL.muted)
            .padding(.horizontal, 14)
            .frame(minWidth: 52, minHeight: 32)
            .background {
                if picked {
                    Group {
                        if isEnabled {
                            OLPickedPart()
                        } else {
                            Capsule(style: .continuous).strokeBorder(OL.lineStrong, lineWidth: 1)
                        }
                    }
                    .matchedGeometryEffect(id: "pill", in: namespace)
                }
            }
            .contentShape(.capsule)
            .contentShape(.hoverEffect, .capsule)
            // A 44 pt target around the 32 pt part, which keeps its height.
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(PillPartStyle())
        .padding(.vertical, -6)
        .hoverEffect(.highlight)
    }

    /// The plain style's press, without its dimming when disabled: a locked
    /// pill keeps its words readable, the outline saying it's locked.
    private struct PillPartStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
        }
    }
}

// MARK: - View picker

/// A quiet, full-width switch between a screen's views, with a complete
/// 44-point target for each: Lists' Cards and Tasks, Triage's Inbox and No
/// date. The view on show is raised out of the track (`OLPickedPart`), its
/// name in bold ink; the others are muted. Each view's glyph goes before its
/// name, except at accessibility text sizes.
struct OLViewPicker<Value: Hashable>: View {
    struct Option {
        let value: Value
        let title: String
        let symbol: String
        /// For UI tests: "lists.view.cards".
        let identifier: String
    }

    /// What VoiceOver calls the switch: "Lists view".
    let label: String
    let options: [Option]
    @Binding var selection: Value
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ label: String, options: [Option], selection: Binding<Value>) {
        self.label = label
        self.options = options
        _selection = selection
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.value) { option in
                let isOn = selection == option.value
                Button {
                    selection = option.value
                } label: {
                    HStack(spacing: 6) {
                        if !dynamicTypeSize.isAccessibilitySize { Image(systemName: option.symbol) }
                        Text(option.title)
                    }
                        .font(OLFont.segment(picked: isOn))
                        .foregroundStyle(isOn ? OL.ink : OL.muted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { if isOn { OLPickedPart() } }
                        .contentShape(.capsule)
                        .contentShape(.hoverEffect, .capsule)
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier(option.identifier)
            }
        }
        .padding(3)
        .background(OL.sunken, in: .capsule)
        .olFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

// MARK: - View toggle

/// A page's two views, List and Calendar: their glyphs in a `sunken`
/// capsule, the one on show in ink on a raised pill (`OLPickedPart`). A page
/// that has just taken over from the other view (`from`) draws the pill
/// there and slides it across as it appears.
struct OLViewToggle: View {
    enum Mode: Hashable { case list, calendar }

    let selection: Mode
    var listIdentifier: String?
    var calendarIdentifier: String?
    /// Called as it appears, to mark the switch read.
    var arrived: () -> Void
    let select: (Mode) -> Void
    @State private var pill: Mode
    @State private var taps = 0
    @Environment(\.olStyle) private var style
    @Namespace private var namespace

    init(selection: Mode, from: Mode? = nil, listIdentifier: String? = nil, calendarIdentifier: String? = nil,
         arrived: @escaping () -> Void = {}, select: @escaping (Mode) -> Void) {
        self.selection = selection
        self.listIdentifier = listIdentifier
        self.calendarIdentifier = calendarIdentifier
        self.arrived = arrived
        self.select = select
        _pill = State(initialValue: from ?? selection)
    }

    var body: some View {
        HStack(spacing: 2) {
            segment(.list, label: "List", identifier: listIdentifier) {
                Image(systemName: "list.bullet").font(.system(size: 16, weight: .semibold))
            }
            segment(.calendar, label: "Calendar", identifier: calendarIdentifier) {
                OLIconView(icon: .calendar, size: 18)
            }
        }
        .padding(3)
        .background(OL.sunken, in: .capsule)
        .olFeedback(.selection, trigger: taps)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("View")
        .onAppear {
            arrived()
            guard pill != selection else { return }
            // A turn after the first frame, so the slide is drawn.
            Task { @MainActor in
                withAnimation(style.animation(.snappy(duration: 0.32))) { pill = selection }
            }
        }
        .onChange(of: selection) { _, new in
            withAnimation(style.animation(.snappy(duration: 0.32))) { pill = new }
        }
    }

    private func segment(_ mode: Mode, label: String, identifier: String?,
                         @ViewBuilder glyph: () -> some View) -> some View {
        let on = pill == mode
        return Button {
            guard mode != selection else { return }
            taps += 1
            withAnimation(style.animation(.snappy(duration: 0.32))) { pill = mode }
            select(mode)
        } label: {
            // Ink on the picked part: the honey words' tone sits too close
            // to `raised` in dark.
            glyph()
                .foregroundStyle(on ? OL.ink : OL.muted)
                .frame(width: 44, height: 32)
                .background {
                    if on { OLPickedPart().matchedGeometryEffect(id: "pill", in: namespace) }
                }
                .contentShape(.hoverEffect, .capsule)
                // A 44 pt target around the 32 pt segment, which keeps its
                // height in the layout.
                .padding(.vertical, 6)
                .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle(scale: 0.94))
        .padding(.vertical, -6)
        .accessibilityLabel(label)
        .accessibilityAddTraits(mode == selection ? .isSelected : [])
        .accessibilityIdentifier(identifier ?? "view.\(label.lowercased())")
    }
}

// MARK: - C15 Estimate

/// The estimate as a slider over friendly stops, 5 min to 8 h, closer
/// together where estimates usually fall. The value beside its label follows
/// the thumb with a tick at each stop, and the change is made once, on
/// letting go. VoiceOver, or a keyboard, moves it a stop at a time, each
/// made at once.
struct OLEstimateSlider: View {
    let value: Int
    var identifier: String?
    let commit: (Int) -> Void
    @State private var sliding: Double?
    @State private var isDragging = false

    static let stops = [5, 10, 15, 20, 25, 30, 40, 45, 50, 60, 75, 90, 105, 120, 150, 180, 210, 240, 300, 360, 420, 480]

    /// The stops, with an estimate between them (one made on the Mac) in
    /// its place, so the thumb starts where it is.
    private var stops: [Int] {
        Self.stops.contains(value) || value <= 0 ? Self.stops : (Self.stops + [value]).sorted()
    }

    var body: some View {
        let stops = stops
        let current = Double(stops.firstIndex(of: value) ?? 0)
        let shown = stops[min(stops.count - 1, max(0, Int((sliding ?? current).rounded())))]
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Estimate").font(OLFont.rowTitle).foregroundStyle(OL.ink)
                Spacer(minLength: 8)
                Text(Self.label(shown))
                    .font(OLFont.rowTitle.weight(.semibold).monospacedDigit())
                    .foregroundStyle(sliding == nil ? OL.ink : OL.accentText)
                    .contentTransition(.numericText(value: Double(shown)))
            }
            .accessibilityHidden(true)
            Slider(value: Binding(get: { sliding ?? current }, set: { position in
                // Moved without a drag, by VoiceOver or a keyboard: made at once.
                guard isDragging else { return settle(position, stops: stops) }
                sliding = position
            }), in: 0...Double(stops.count - 1), step: 1) { editing in
                isDragging = editing
                guard !editing, let sliding else { return }
                settle(sliding, stops: stops)
            }
            .tint(OL.accent)
            .accessibilityLabel("Estimate")
            .accessibilityValue(Self.spoken(shown))
            .accessibilityIdentifier(identifier ?? "estimate")
            HStack {
                Text(Self.label(stops[0]))
                Spacer()
                Text(Self.label(stops[stops.count - 1]))
            }
            .font(OLFont.meta)
            .foregroundStyle(OL.muted)
            .accessibilityHidden(true)
        }
        .olFeedback(.selection, trigger: shown)
    }

    private func settle(_ position: Double, stops: [Int]) {
        sliding = nil
        let picked = stops[min(stops.count - 1, max(0, Int(position.rounded())))]
        if picked != value { commit(picked) }
    }

    /// "45 minutes", "1 hour 30 minutes", for VoiceOver.
    static func spoken(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        let parts = [hours > 0 ? "\(hours) \(hours == 1 ? "hour" : "hours")" : nil,
                     rest > 0 ? "\(rest) \(rest == 1 ? "minute" : "minutes")" : nil]
        return parts.compactMap(\.self).joined(separator: " ")
    }

    /// "45 min", "1 h", "1 h 30 min".
    static func label(_ minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }
}

// MARK: - C17 Progress

/// A 4 pt progress bar (`.prog`): `sunken` track, the accent's ring tone
/// filling it, turning `success` when full. The fill eases over 560 ms.
struct OLProgressBar: View {
    let value: Double
    var tint: Color = OL.accentRing
    var track: Color = OL.sunken
    var height: CGFloat = 4
    var turnsGreenWhenFull = true
    @Environment(\.olStyle) private var style

    var body: some View {
        let fraction = min(1, max(0, value.isFinite ? value : 0))
        Capsule(style: .continuous)
            .fill(track)
            .frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule(style: .continuous)
                        .fill(fraction >= 1 && turnsGreenWhenFull ? OL.success : tint)
                        .frame(width: proxy.size.width * fraction)
                }
            }
            .clipShape(.capsule)
            .animation(style.animation(OLStyle.progress), value: fraction)
            .accessibilityElement()
            .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}

/// Progress as a ring, for a screen whose progress is the thing to see at a
/// glance (Working's minutes, a day's tasks): the arc runs clockwise from
/// twelve on a `sunken` track, with `content` in its middle. Its stroke is
/// the brand's gradient (`OL.ringColors`, amber through honey to gold) along
/// the arc, unless a `tint` is given. A `value` of 0 draws the empty track:
/// the skeleton a ring shows before there's anything in it.
struct OLProgressRing<Content: View>: View {
    let value: Double
    /// One colour instead of the gradient: a paused session's grey.
    var tint: Color?
    var track: Color = OL.sunken
    var lineWidth: CGFloat = 10
    @ViewBuilder var content: Content
    @Environment(\.olStyle) private var style
    /// The arc as drawn: set apart from `value` so that only its own change
    /// animates, in a transaction of its own. An implicit animation on the
    /// arc also caught the layout settling as a cover opened, and the arc
    /// slid apart from its track.
    @State private var drawn: Double?

    init(value: Double, tint: Color? = nil, track: Color = OL.sunken, lineWidth: CGFloat = 10,
         @ViewBuilder content: () -> Content) {
        self.value = value
        self.tint = tint
        self.track = track
        self.lineWidth = lineWidth
        self.content = content()
    }

    var body: some View {
        let fraction = Self.clamped(value)
        let arc = drawn ?? fraction
        ZStack {
            Circle()
                .stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: arc)
                .stroke(stroke(arc), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            content
                .padding(lineWidth * 2)
        }
        .padding(lineWidth / 2)
        .onChange(of: fraction) { _, new in
            withAnimation(style.animation(OLStyle.progress)) { drawn = new }
        }
    }

    /// The gradient spread along the arc drawn, so a short arc still runs
    /// from its first colour to its last.
    private func stroke(_ arc: Double) -> AnyShapeStyle {
        if let tint { return AnyShapeStyle(tint) }
        return AnyShapeStyle(AngularGradient(colors: OL.ringColors, center: .center,
                                             startAngle: .zero, endAngle: .degrees(360 * max(arc, 0.01))))
    }

    private static func clamped(_ value: Double) -> Double { min(1, max(0, value.isFinite ? value : 0)) }
}

extension OLProgressRing where Content == EmptyView {
    /// A ring with nothing in its middle: a card's small gauge.
    init(value: Double, tint: Color? = nil, track: Color = OL.sunken, lineWidth: CGFloat = 10) {
        self.init(value: value, tint: tint, track: track, lineWidth: lineWidth) { EmptyView() }
    }
}
