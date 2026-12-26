//
//  OLPageParts.swift
//  OpenlistiOS
//

import SwiftUI

// The design canvas's page parts (docs/design/artboards, the
// iPhone artboards): round glass buttons over the page, the day's event
// lines, the "3 to file" pill, Up next, and a section's quiet header.

// MARK: - Round buttons

/// A page's 44 pt round button (`⋯`, `+`, back, share), in the glass the
/// canvas gives what floats over the page: white at .7 over the blur with a
/// white rim in light, white at .07 in dark.
struct OLRoundButton: View {
    let symbol: String
    let label: String
    var identifier: String?
    let action: () -> Void
    @Environment(\.olTopBarCovered) private var covered

    init(_ symbol: String, label: String, identifier: String? = nil, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        Button(action: action) { OLRoundGlyph(symbol: symbol) }
            .buttonStyle(OLPressStyle())
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier ?? "", isEnabled: identifier != nil)
            .accessibilityHidden(covered)
    }
}

/// `OLRoundButton`'s look, for a menu's label.
struct OLRoundGlyph: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: symbol == "ellipsis" ? 17 : 17, weight: .semibold))
            .foregroundStyle(OL.ink)
            .frame(width: 44, height: 44)
            .background { OLGlassCapsule(shadow: nil) }
            .contentShape(.circle)
            .contentShape(.hoverEffect, .circle)
    }
}

/// A page's row of round buttons over its title: a leading one (the way
/// back) and trailing ones, 8 pt apart, as the canvas's top bar.
struct OLPageBar<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(\.olTopBarCovered) private var covered
    @Environment(\.phoneSelection) private var selection
    @Environment(\.olSelectionScope) private var selectionScope
    @Environment(\.olStyle) private var style

    init(@ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.leading = leading()
        self.trailing = trailing()
    }

    // Keep the same gap between round buttons in the compact bar.
    private var actions: some View {
        HStack(spacing: 8) { trailing }
    }

    var body: some View {
        let selecting = selection?.isSelecting(in: selectionScope) == true
        ZStack {
            // Keep the page's title measurement when selection takes over.
            // Upcoming's title lives here and also anchors the compact bar.
            HStack(spacing: 8) {
                // Hiding the whole row only during selection would override
                // the covered buttons' visibility when selection is off.
                leading
                    .accessibilityHidden(true, isEnabled: selecting)
                Spacer(minLength: 0)
                if !selecting {
                    actions
                        .accessibilityHidden(covered)
                }
            }
            .opacity(selecting ? 0 : 1)
            .allowsHitTesting(!selecting)
            if selecting, let selection {
                // Selecting, "3 selected" and Done take the bar (`PhoneSelect`).
                OLSelectionHeader(count: selection.count) { selection.end() }
                    .accessibilityHidden(covered)
                    .transition(.opacity)
            }
        }
        .frame(minHeight: 44)
        .animation(style.fading(OLStyle.snappy), value: selecting)
        .preference(key: OLScreenTrailingKey.self,
                    value: Trailing.self == EmptyView.self || selecting ? nil : OLScreenTrailing(view: AnyView(actions)))
    }
}

extension OLPageBar where Leading == EmptyView {
    init(@ViewBuilder trailing: () -> Trailing) {
        self.init(leading: { EmptyView() }, trailing: trailing)
    }
}

/// The round way back, which names where it goes to VoiceOver and gives the
/// compact bar its chevron once the page scrolls.
struct OLRoundBackButton: View {
    let title: String
    /// ‹, or ⌄ for a page that closes downward (a task's), or × for one that
    /// closes beside its page (an iPad's task column).
    var symbol = "chevron.left"
    /// Its name where it isn't "Back to …", and its identifier.
    var label: String?
    var identifier = "page.back"
    let action: () -> Void

    init(_ title: String, symbol: String = "chevron.left", label: String? = nil, identifier: String = "page.back",
         action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.label = label
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        OLRoundButton(symbol, label: label ?? "Back to \(title)", identifier: identifier, action: action)
            // The compact bar's own way back keeps a page's other glyph, name
            // and identifier; a plain way back's stays as it was.
            .modifier(OLScreenBackMark(title: title, action: action, symbol: symbol, label: label,
                                       identifier: identifier == "page.back" ? nil : identifier))
    }
}

/// A page's large title as the canvas sets it: 34 pt bold, 4 pt in from the
/// gutter, 4 pt under the bar; 40 pt in the iPad's main column (`Pad`).
struct OLPageTitle: View {
    let text: String
    @Environment(\.olPadMetrics) private var pad

    init(_ text: String) { self.text = text }

    /// `Pad`'s title.
    static let padSize: CGFloat = 40

    var body: some View {
        OLTitle(text, size: pad ? Self.padSize : OLMetrics.titleSize)
            .padding(.horizontal, OLMetrics.contentInset)
            .padding(.top, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - The day's events

/// A calendar event as a line of Today's or Calendar's (`10:30  Morning
/// coffee with Robin`): its calendar's colour as a 3 pt bar, the time in
/// tabular secondary digits, its title in ink. One that's over is quieter:
/// its bar faded and its title grey.
struct OLEventLine: View {
    let time: String
    let title: String
    let color: Color
    /// Calendar's lines are taller, their words a step larger.
    var isLarge = false
    /// Over already (Today's, opened to the whole day).
    var isOver = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .footnote) private var timeWidth: CGFloat = 40

    var body: some View {
        let gap: CGFloat = isLarge ? 12 : 10
        HStack(alignment: .firstTextBaseline, spacing: gap) {
            HStack(spacing: gap) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(color.opacity(isOver ? 0.4 : 1))
                    .frame(width: 3, height: isLarge ? 18 : 16)
                Text(time)
                    .font((isLarge ? OLFont.meta : Font.subheadline).monospacedDigit())
                    .foregroundStyle(OL.muted)
                    .frame(minWidth: isLarge ? timeWidth + 4 : timeWidth, alignment: .leading)
            }
            .fixedSize()
            Text(title)
                .font(isLarge ? OLFont.note : Font.subheadline)
                .foregroundStyle(isOver ? OL.muted : OL.ink)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, typeSize.isAccessibilitySize && isLarge ? 6 : 0)
        // Calendar's are targets (a planned session opens its task): 44 pt.
        .frame(minHeight: isLarge ? 44 : 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isOver ? "\(time), \(title), over" : "\(time), \(title)")
    }
}

// MARK: - To file

/// Today's link to the Inbox: "3 to file" on a 44 pt pill of white over the
/// ground, the tray glyph before it and a chevron after. Hidden at zero by
/// its page.
struct OLFilePill: View {
    let count: Int
    let action: () -> Void
    @Environment(\.olStyle) private var style
    /// On an iPad's page the pill fits its words (`Pad`), on a phone it
    /// runs the page's width.
    @Environment(\.olPadMetrics) private var pad

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                OLTrayGlyph()
                    .foregroundStyle(OL.ink)
                    .frame(width: 18, height: 18)
                Text("\(count) to file")
                    .font(OLFont.note)
                    .foregroundStyle(OL.ink)
                    .frame(maxWidth: pad ? nil : .infinity, alignment: .leading)
                    .contentTransition(.numericText(value: Double(count)))
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OL.muted)
            }
            .padding(.leading, 16)
            .padding(.trailing, 14)
            .frame(minHeight: 44)
            .background(OL.Tint.pill.color, in: .capsule)
            .contentShape(.capsule)
            .contentShape(.hoverEffect, .capsule)
        }
        .buttonStyle(OLPressStyle())
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(style.fading(OLStyle.snappy), value: count)
        .accessibilityLabel(count == 1 ? "1 task to file" : "\(count) tasks to file")
        .accessibilityHint("Files them one by one")
        .accessibilityIdentifier("today.toFile")
    }
}

/// The canvas's "to file" glyph: a tray under two lines, the stack waiting.
struct OLTrayGlyph: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 24
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: x * scale, y: y * scale, width: w * scale, height: h * scale)
            }
            var path = Path(roundedRect: rect(4, 8, 16, 12), cornerRadius: 3 * scale)
            path.move(to: CGPoint(x: 7 * scale, y: 5 * scale))
            path.addLine(to: CGPoint(x: 17 * scale, y: 5 * scale))
            path.move(to: CGPoint(x: 9 * scale, y: 2 * scale))
            path.addLine(to: CGPoint(x: 15 * scale, y: 2 * scale))
            context.stroke(path, with: .foreground,
                           style: StrokeStyle(lineWidth: 2 * scale, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Up next

/// What's next on the day (`PhoneToday`'s "Up next"): an eyebrow, "Next ·
/// 14:00 · 90 min", over its title, and ▶ in a 44 pt well that starts focus.
struct OLUpNext: View {
    let eyebrow: String
    let title: String
    var playLabel = "Start focus"
    let open: () -> Void
    let play: () -> Void
    /// `Pad` sets it larger: a 14 pt eyebrow, an 18 pt title and ▶ in a
    /// 48 pt well.
    @Environment(\.olPadMetrics) private var pad
    @ScaledMetric(relativeTo: .subheadline) private var padEyebrow: CGFloat = 14
    @ScaledMetric(relativeTo: .body) private var padTitle: CGFloat = 18
    @Environment(\.olFocusZoom) private var focusZoom

    var body: some View {
        HStack(spacing: pad ? 14 : 12) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(eyebrow)
                        .font((pad ? .system(size: padEyebrow, weight: .semibold) : OLFont.meta.weight(.semibold))
                            .monospacedDigit())
                        .foregroundStyle(OL.ink)
                    Text(title)
                        .font(pad ? .system(size: padTitle, weight: .semibold) : OLFont.rowTitle.weight(.semibold))
                        .foregroundStyle(OL.ink)
                        .lineSpacing(2)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .olTaskRowButton()
            .olTaskHighlight(false)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the task")
            Button(action: play) {
                Image(systemName: "play.fill")
                    .font(.system(size: pad ? 16 : 14, weight: .semibold))
                    .foregroundStyle(OL.ink)
                    .frame(width: pad ? 48 : 44, height: pad ? 48 : 44)
                    .background(OL.Tint.wellStrong.color, in: .circle)
                    .contentShape(.circle)
                    .contentShape(.hoverEffect, .circle)
            }
            .buttonStyle(OLPressStyle())
            // Focus zooms from it (`PhoneNavigator.focusSource`).
            .olFocusSource("upnext", zoom: focusZoom)
            .accessibilityLabel(playLabel)
            .accessibilityIdentifier("today.upNext.play")
        }
        .padding(.horizontal, OLMetrics.contentInset)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Up next")
        .accessibilityIdentifier("today.upNext")
    }
}

// MARK: - Quiet section header

/// A quiet section's header in a page's flow: "Tonight" after the moon, 13
/// pt semibold in the secondary grey.
struct OLQuietHeader: View {
    let title: String
    var symbol: String?
    /// 14 pt in the iPad's main column (`Pad`'s "Tonight").
    @Environment(\.olPadMetrics) private var pad
    @ScaledMetric(relativeTo: .subheadline) private var padSize: CGFloat = 14

    init(_ title: String, symbol: String? = nil) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 14)
            }
            Text(title)
        }
        .font(pad ? Font.system(size: padSize, weight: .semibold) : OLFont.meta.weight(.semibold))
        .foregroundStyle(OL.muted)
        .padding(.horizontal, OLMetrics.contentInset)
        .frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A fold in a page's flow (`Done today`, `Archived · Lantern 0.8 · 6
/// tasks`): a chevron that turns a quarter, then its words, 14 pt in the
/// secondary grey, 36 pt tall; what it holds follows when open.
struct OLQuietFold<Content: View>: View {
    let title: String
    var identifier: String?
    /// How many it holds, after its words ("Done today · 3"), rolling as
    /// it changes.
    var count: Int?
    let showsCountWhenExpanded: Bool
    @Binding var isExpanded: Bool
    @ViewBuilder var content: Content
    @Environment(\.olStyle) private var style

    init(_ title: String, identifier: String? = nil, count: Int? = nil, showsCountWhenExpanded: Bool = true,
         isExpanded: Binding<Bool>, @ViewBuilder content: () -> Content) {
        self.title = title
        self.identifier = identifier
        self.count = count
        self.showsCountWhenExpanded = showsCountWhenExpanded
        _isExpanded = isExpanded
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(style.fading(OLStyle.fold)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 14)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    Group {
                        if let count, showsCountWhenExpanded || !isExpanded {
                            Text("\(title) · \(count)")
                                .monospacedDigit()
                                .contentTransition(.numericText(value: Double(count)))
                                .animation(style.fading(OLStyle.snappy), value: count)
                        } else {
                            Text(title)
                        }
                    }
                    .font(.subheadline.weight(.medium))
                }
                .foregroundStyle(OL.muted)
                .padding(.horizontal, OLMetrics.contentInset)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .olTaskRowButton()
            .olTaskHighlight(false)
            .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityIdentifier(identifier ?? "", isEnabled: identifier != nil)
            if isExpanded {
                content
                    .transition(style.reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -8)))
            }
        }
        // Clip the collapsing rows vertically, leaving the rounded ends
        // of a row's selection background visible in the page gutters.
        .padding(.horizontal, OLTaskRowMetrics.highlightOutset)
        .clipped()
        .padding(.horizontal, -OLTaskRowMetrics.highlightOutset)
    }
}

// MARK: - Rows on the page

/// Task rows straight on the page, as the canvas lays them out: Today's
/// with a hairline above each (and above the first), a list's without.
struct OLPageRows<Item: Identifiable, Row: View>: View where Item.ID: Equatable {
    let items: [Item]
    var lined = true
    var lazy = false
    var depth: (Item) -> Int = { _ in 0 }
    @ViewBuilder var row: (Item, _ separator: OLSeparator) -> Row

    init(_ items: [Item], lined: Bool = true, lazy: Bool = false, depth: @escaping (Item) -> Int = { _ in 0 },
         @ViewBuilder row: @escaping (Item, _ separator: OLSeparator) -> Row) {
        self.items = items
        self.lined = lined
        self.lazy = lazy
        self.depth = depth
        self.row = row
    }

    @Environment(\.olStyle) private var style

    var body: some View {
        Group {
            if lazy {
                LazyVStack(spacing: 0) { rows }
            } else {
                VStack(spacing: 0) { rows }
            }
        }
        .padding(.horizontal, OLMetrics.contentInset)
        // Rows never jump: one added fades in where it goes, one done slides
        // right as it collapses and the rest close up with it (DESIGN.md,
        // "Finishing", "Lists never jump").
        .animation(style.fading(OLStyle.snappy), value: items.map(\.id))
    }

    private var rows: some View {
        ForEach(items) { item in
            row(item, lined ? .inset(OLMetrics.taskIndent(depth(item))) : .none)
                .transition(.olRow(slide: 70, reduceMotion: style.reduceMotion))
        }
    }
}

/// A row leaving a page collapses from its foot as it fades, so the rows
/// below, which close up in the same animation, never pass under it: no
/// text drawn over text (DESIGN.md, "Lists never jump"). Under Reduce Motion
/// it only fades, with no scale or slide.
struct OLRowCollapse: ViewModifier {
    /// 1 on show, 0 gone.
    let shown: Double

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: 1, y: max(0.001, shown), anchor: .top)
            .opacity(shown)
    }
}

extension AnyTransition {
    /// A page's row: it fades in where it goes, and leaves collapsing as it
    /// fades (`OLRowCollapse`), sliding `slide` points sideways as it goes
    /// (a done row's 70 to the right); under Reduce Motion it only fades.
    static func olRow(slide: CGFloat = 0, reduceMotion: Bool = false) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let collapse = AnyTransition.modifier(active: OLRowCollapse(shown: 0), identity: OLRowCollapse(shown: 1))
        return .asymmetric(insertion: .opacity,
                           removal: slide == 0 ? collapse : collapse.combined(with: .offset(x: slide)))
    }
}

// MARK: - Back mark

/// `OLRoundBackButton`'s word to its screen, for the compact bar's chevron.
private struct OLScreenBackMark: ViewModifier {
    let title: String
    let action: () -> Void
    var symbol = "chevron.left"
    var label: String?
    var identifier: String?
    @State private var bottom: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(OLScreenTitleMark.space)).maxY } action: {
                bottom = $0
            }
            .preference(key: OLScreenBackKey.self,
                        value: OLScreenBack(title: title, bottom: bottom, action: action, symbol: symbol, label: label,
                                            identifier: identifier))
    }
}

// MARK: - Lists

/// A list as the design canvas draws it: a progress ring in its colour (the
/// default list icon; DESIGN.md, "List icons"), or the Inbox's tray in ink
/// on a faint well.
struct OLListRing: View {
    let hex: UInt32
    let progress: Double
    var size: CGFloat = 28
    /// Fills from nothing the first time it shows (Lists' tiles).
    var drawsIn = false

    var body: some View {
        OLProgressGlyph(progress: progress, drawsIn: drawsIn)
            .foregroundStyle(OLColorPair.color(hex))
            .frame(width: size, height: size)
    }
}

/// The ten symbols a list can wear instead of its ring (`PhoneListStyle`),
/// stored in `TaskList.icon` as their SF Symbol names.
enum OLListSymbol: String, CaseIterable, Identifiable {
    case folder, note, bolt, cloud, palette, key, code, hand, bell, flag

    var id: String { rawValue }

    var systemName: String {
        switch self {
        case .folder: "folder"
        case .note: "note.text"
        case .bolt: "bolt"
        case .cloud: "cloud"
        case .palette: "paintpalette"
        case .key: "key"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .hand: "hand.raised"
        case .bell: "bell"
        case .flag: "flag"
        }
    }

    var title: String { ListIcon.title(for: systemName) }

    /// What the icon stores to go back to the ring: the default the model
    /// gives a new list, an emoji, which isn't drawn.
    static let ring = ListIcon.ring

    /// The symbol `icon` names, or nil for the ring (an emoji, or a symbol
    /// from elsewhere).
    init?(icon: String) {
        guard let match = Self.allCases.first(where: { $0.systemName == icon }) else { return nil }
        self = match
    }
}

extension OLListSymbol {
    /// The SF Symbol a list's icon draws as beside its name, in a chip or a
    /// line of words, or nil: an emoji, from older versions or other
    /// devices, isn't drawn (DESIGN.md, "List icons").
    nonisolated static func drawn(_ icon: String?) -> String? {
        guard let icon, ListIcon.isSymbolName(icon) else { return nil }
        return icon
    }
}

/// A list's mark: its symbol in its colour, else its progress ring.
struct OLListMark: View {
    let symbol: OLListSymbol?
    let hex: UInt32
    var progress: Double = 0
    var size: CGFloat = 28
    var drawsIn = false

    init(symbol: OLListSymbol?, hex: UInt32, progress: Double = 0, size: CGFloat = 28, drawsIn: Bool = false) {
        self.symbol = symbol
        self.hex = hex
        self.progress = progress
        self.size = size
        self.drawsIn = drawsIn
    }

    init(list: TaskList, progress: Double, size: CGFloat = 28, drawsIn: Bool = false) {
        self.init(symbol: OLListSymbol(icon: list.icon), hex: list.accent.hex, progress: progress, size: size,
                  drawsIn: drawsIn)
    }

    var body: some View {
        if let symbol {
            Image(systemName: symbol.systemName)
                .font(.system(size: size * 0.78, weight: .medium))
                .foregroundStyle(OLColorPair.color(hex))
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            OLListRing(hex: hex, progress: progress, size: size, drawsIn: drawsIn)
        }
    }
}

/// The Inbox's mark: the tray in ink on a faint, rounded well.
struct OLInboxMark: View {
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: "tray")
            .font(.system(size: size * 0.5, weight: .medium))
            .foregroundStyle(OL.ink)
            .frame(width: size, height: size)
            .background(OL.ink.opacity(0.06), in: .rect(cornerRadius: size / 3, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A list's tile on Lists: its ring, or its symbol, in its colour over its name, 16 pt
/// semibold, on white over the ground, 104 pt tall at least.
struct OLListTileCard: View {
    let title: String
    let hex: UInt32
    var symbol: OLListSymbol?
    let progress: Double
    let value: String
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.olStyle) private var style

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    OLListMark(symbol: symbol, hex: hex, progress: progress, drawsIn: true)
                    Spacer(minLength: 0)
                    Text(value)
                        .font(OLFont.trailing)
                        .foregroundStyle(OL.muted)
                        .multilineTextAlignment(.trailing)
                        .contentTransition(.numericText())
                        .animation(style.animation(OLStyle.snappy), value: value)
                }
                Text(title)
                    .font(OLFont.rowTitle.weight(.semibold))
                    .foregroundStyle(OL.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background(OL.Tint.panel.color, in: .rect(cornerRadius: 24, style: .continuous))
            .contentShape(.rect(cornerRadius: 24, style: .continuous))
            .contentShape(.hoverEffect, .rect(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

/// A quiet link, such as Done on the Lists page, 36 pt on a
/// well, a glyph before its word.
struct OLChipLink: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                Text(title)
                    .font(.subheadline.weight(.medium))
            }
            .foregroundStyle(OL.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(OL.sunken, in: .capsule)
            .contentShape(.hoverEffect, .capsule)
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
    }
}
