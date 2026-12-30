//
//  OLButtons.swift
//  OpenlistiOS
//

import SwiftUI

extension View {
    /// Scope the animation to the press. Changing a button's title, enabled
    /// state or selection on release must not animate its whole subtree.
    func olPress(_ pressed: Bool, scale: CGFloat = OLStyle.pressScale, opacity: Double = 0.85) -> some View {
        modifier(OLPressEffect(pressed: pressed, scale: scale, opacity: opacity))
    }
}

private struct OLPressEffect: ViewModifier {
    let pressed: Bool
    let scale: CGFloat
    let opacity: Double
    @Environment(\.olStyle) private var style

    func body(content: Content) -> some View {
        content.animation(OLStyle.press) {
            $0.scaleEffect(pressed && !style.reduceMotion ? scale : 1)
                .opacity(pressed ? opacity : 1)
        }
    }
}

/// Every custom tappable's press, the design's one press: 0.96 and a
/// touch lighter over 100 ms (`OLStyle.press`), and back; just the
/// lightening under Reduce motion. Disabled, it dims to 0.4, as a text link
/// does.
///
/// Under an iPad's pointer it takes the system's effect, as a standard
/// button would: the highlight behind a control on a clear background, or
/// `lift` for one drawn on an opaque fill, such as a card (Pointing devices ›
/// Standard pointers and effects). A label that isn't a rectangle gives its
/// shape as `.contentShape(.hoverEffect, …)`. A button drawing its own
/// highlight opts out of the system effect with `hover: nil`.
struct OLPressStyle: ButtonStyle {
    var scale: CGFloat = OLStyle.pressScale
    var hover: HoverEffect? = .highlight
    @Environment(\.isEnabled) private var isEnabled

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .opacity(isEnabled ? 1 : 0.4)
            .olPress(configuration.isPressed && isEnabled, scale: scale)
        if let hover {
            label.hoverEffect(hover, isEnabled: isEnabled)
        } else {
            label.hoverEffectDisabled()
        }
    }
}

// MARK: - C9 Icon buttons

/// A 44 pt icon button on a disc or with a clear background.
struct OLIconButton: View {
    enum Kind { case plain, bare }

    static let size: CGFloat = 44
    let symbol: String
    let label: String
    let kind: Kind
    let iconSize: CGFloat
    let tint: Color
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var iconScale: CGFloat = 1

    init(_ symbol: String, label: String, kind: Kind = .plain, iconSize: CGFloat,
         tint: Color = OL.ink, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.kind = kind
        self.iconSize = iconSize
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: scaledIcon, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(tint)
                .frame(width: Self.size, height: Self.size)
                .background {
                    if kind == .plain { Circle().fill(OL.sunken) }
                }
                .contentShape(.circle)
                .contentShape(.hoverEffect, .circle)
        }
        // A bare glyph takes the pointer's highlight; one on a disc lifts.
        .buttonStyle(OLPressStyle(hover: kind == .bare ? .highlight : .lift))
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer()
    }

    /// The icon grows with the text as far as the disc leaves it room.
    private var scaledIcon: CGFloat {
        max(iconSize, min(iconSize * iconScale, Self.size * 0.7))
    }
}

// MARK: - C10 Buttons

/// The sheet's confirm button. Disabled, it keeps muted text on a grey well.
struct OLSheetConfirmStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let wraps = dynamicTypeSize.isAccessibilitySize
        configuration.label
            .font(OLFont.buttonSmall)
            .lineLimit(wraps ? nil : 1)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: !wraps, vertical: wraps)
            .foregroundStyle(isEnabled ? OL.onAccent : OL.muted)
            .padding(.horizontal, 16)
            .padding(.vertical, wraps ? 10 : 0)
            .frame(minHeight: 44)
            .background(isEnabled ? OL.accent : OL.sunken, in: shape)
            .contentShape(.hoverEffect, shape)
            .contentShape(.rect)
            .olPress(configuration.isPressed && isEnabled)
            .hoverEffect(.lift, isEnabled: isEnabled)
    }
}

// MARK: - C11 Text link

/// A text button in the accent text (`.tlink`): Cancel, Done, Select all,
/// Look at tomorrow. 44 high, 17/22 medium, semibold when `strong`.
struct OLTextLinkStyle: ButtonStyle {
    var strong = false
    /// Restore in Trash's rows is 15 pt.
    var small = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(small ? OLFont.buttonSmall : strong ? OLFont.linkStrong : OLFont.link)
            .foregroundStyle(OL.accentText)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.4)
            .olPress(configuration.isPressed && isEnabled, scale: 1, opacity: 0.6)
            // The highlight behind it under a pointer, as a bar button has.
            .hoverEffect(.highlight, isEnabled: isEnabled)
    }
}

extension ButtonStyle where Self == OLTextLinkStyle {
    static func olLink(strong: Bool = false, small: Bool = false) -> OLTextLinkStyle {
        OLTextLinkStyle(strong: strong, small: small)
    }
}

// MARK: - Button hierarchy

extension View {
    /// The screen's primary action, full width when `block`.
    func olPrimaryButton(block: Bool = false) -> some View {
        modifier(OLPrimaryButton(block: block))
    }
}

private struct OLPrimaryButton: ViewModifier {
    let block: Bool

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: block ? .infinity : nil)
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 6))
            .controlSize(.large)
            .tint(OL.accent)
            // `OLScreen` gives its column ink, which would otherwise win over
            // `.borderedProminent`'s white: ink on the accent is under 4:1.
            .foregroundStyle(OL.onAccent)
            .fontWeight(.semibold)
    }
}
