//
//  OLUtilityParts.swift
//  OpenlistiOS
//

import SwiftUI

// Settings', Select's and Trash's parts (session D of the ios-taste pass),
// kept here until they're promoted beside the foundation's components.

// MARK: - App mark

/// Openlist's icon, drawn from its own layers (`openlist/Openlist.icon`):
/// the near-black squircle and the three slanted bars and tick, in the
/// icon's own colours rather than the palette's, as a brand mark is. The
/// identity at the top of Settings. Decorative: the name beside it says
/// what it is.
struct OLAppMark: View {
    var size: CGFloat = 64

    /// The icon's fill and glyph colours (`icon.json`, `List.svg`).
    private static let fill = Color(red: 0.0235, green: 0.0275, blue: 0.0392)
    private static let lift = Color(red: 0.16, green: 0.17, blue: 0.20)
    private static let glyph = Color(red: 0.929, green: 0.961, blue: 1)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
        Canvas { context, canvas in
            let scale = canvas.width / 1024
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * scale, y: y * scale) }
            func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
                var path = Path()
                path.addLines(points.map { point($0.0, $0.1) })
                path.closeSubpath()
                return path
            }
            let bars = [
                polygon([(558, 312), (764, 312), (710, 366), (504, 366)]),
                polygon([(314, 492), (764, 492), (710, 546), (260, 546)]),
                polygon([(314, 672), (628, 672), (574, 726), (260, 726)]),
            ]
            let tick = polygon([(260, 340), (298, 302), (348, 352), (438, 262), (514, 262), (348, 428)])
            for path in bars + [tick] { context.fill(path, with: .color(Self.glyph)) }
        }
        .frame(width: size, height: size)
        .background(LinearGradient(colors: [Self.lift, Self.fill], startPoint: .top, endPoint: .bottom), in: shape)
        .olDarkRing(shape)
        .olShadow(.card)
        .accessibilityHidden(true)
    }
}

// MARK: - Tinted settings rows

/// A settings row's square in one of the app's own set's colours (Health's
/// colour per domain): the collection's fill, the glyph in ink on it, as its
/// fills carry ink at 4.5:1 (7:1). Without a colour, the grey well of
/// `OLSettingsTile`, for rows about the app rather than a setting.
struct OLTintTile: View {
    let symbol: String
    var icon: OLIcon?
    var colour: OLCollectionColor?
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 30

    init(_ symbol: String, colour: OLCollectionColor?) {
        self.symbol = symbol
        self.colour = colour
    }

    init(icon: OLIcon, colour: OLCollectionColor?) {
        self.init("", colour: colour)
        self.icon = icon
    }

    var body: some View {
        let side = min(self.side, 44)
        Group {
            if let icon { OLIconView(icon: icon, size: side * 0.6) }
            else { Image(systemName: symbol).font(.system(size: side * 0.5, weight: .semibold)) }
        }
        .foregroundStyle(colour == nil ? OL.muted : OL.ink)
        .frame(width: side, height: side)
        .background(colour?.fill ?? OL.sunken, in: RoundedRectangle(cornerRadius: side * 0.27, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// `OLSettingsRow` with an `OLTintTile`: the tile, the title and its value
/// or control, 52 pt at least; a value too long to sit beside the title
/// goes under it whole, as it does at the accessibility sizes.
struct OLTintedSettingsRow<Trailing: View>: View {
    let title: String
    let tile: OLTintTile
    var separator: OLSeparator
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: String, tile: OLTintTile, separator: OLSeparator = .none, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.tile = tile
        self.separator = separator
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            tile
            if dynamicTypeSize.isAccessibilitySize {
                stacked(spacing: 8)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        titleLabel
                        trailing
                    }
                    stacked(spacing: 4)
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .overlay(alignment: .top) { OLSeparatorLine(separator: separator) }
    }

    private func stacked(spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            titleLabel
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleLabel: some View {
        Text(title)
            .font(OLFont.rowTitle)
            .foregroundStyle(OL.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Pill toggle activation

extension View {
    /// Points an `OLPillToggle`'s activation at the part that changes it:
    /// On while it's off, Off while it's on. VoiceOver's double tap and an
    /// automated tap both land there and flip it, as they flip a switch,
    /// rather than landing between the two parts.
    func olPillActivation(isOn: Bool) -> some View {
        accessibilityActivationPoint(UnitPoint(x: isOn ? 0.25 : 0.75, y: 0.5))
    }
}

// MARK: - Select bar

/// Select's actions in the dock's place, with the design DNA's hierarchy:
/// the one primary (Mark done) as a filled honey capsule with its words,
/// the moves as white glyphs, and the destructive one last, set apart by
/// a rule rather than by red. On the `floatingBar` slab, 64 high. Text holds at
/// the largest standard size, as the dock's does, with the Large Content
/// Viewer for more.
struct OLSelectBar: View {
    struct Action: Identifiable {
        let symbol: String
        let label: String
        var isEnabled = true
        let perform: () -> Void
        var id: String { label }

        init(symbol: String, label: String, isEnabled: Bool = true, perform: @escaping () -> Void) {
            self.symbol = symbol
            self.label = label
            self.isEnabled = isEnabled
            self.perform = perform
        }
    }

    let primary: Action
    let moves: [Action]
    let destructive: Action

    var body: some View {
        HStack(spacing: 4) {
            Button(action: primary.perform) {
                Label(primary.label, systemImage: primary.symbol)
                    .font(OLFont.buttonSmall)
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
                    .foregroundStyle(primary.isEnabled ? OL.onAccent : OL.onTray.opacity(0.7))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(primary.isEnabled ? OL.accent : OL.onTray.opacity(0.14), in: .capsule)
                    .contentShape(.capsule)
                    .contentShape(.hoverEffect, .capsule)
            }
            .buttonStyle(OLPressStyle(hover: .lift))
            .disabled(!primary.isEnabled)
            .fixedSize()
            .accessibilityShowsLargeContentViewer()
            ForEach(moves) { glyph($0) }
            Rectangle()
                .fill(OL.onTray.opacity(0.28))
                .frame(width: 1, height: 28)
                .padding(.horizontal, 2)
                .accessibilityHidden(true)
            glyph(destructive)
                .frame(maxWidth: 56)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 10)
        .frame(height: OLMetrics.dockHeight)
        .background { Capsule(style: .continuous).fill(OL.floatingBar).olShadow(.float) }
        .padding(.horizontal, OLMetrics.gutter)
        .frame(maxWidth: OLMetrics.paperWidth)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions for selected tasks")
    }

    private func glyph(_ action: Action) -> some View {
        Button(action: action.perform) {
            Image(systemName: action.symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(OL.onTray)
                .frame(maxWidth: .infinity, minHeight: 52)
                .contentShape(.rect)
        }
        // Disabled, the press style dims it.
        .buttonStyle(OLPressStyle())
        .disabled(!action.isEnabled)
        .accessibilityLabel(action.label)
        .accessibilityShowsLargeContentViewer {
            Label(action.label, systemImage: action.symbol)
        }
    }
}
