//
//  OLButtons.swift
//  OpenlistiOS
//

import SwiftUI

/// Every tappable surface's press: 0.94 and a touch lighter, over 150 ms,
/// or just the lightening under Reduce motion. The design defines no pressed
/// states; this is the iPhone's answer to the Mac's hover. Disabled, it dims
/// to 0.4, as a text link does.
///
/// Under an iPad's pointer it takes the system's effect, as a standard
/// button would: the highlight behind a control on a clear background, or
/// `lift` for one drawn on an opaque fill, such as a card (Pointing devices ›
/// Standard pointers and effects). A label that isn't a rectangle gives its
/// shape as `.contentShape(.hoverEffect, …)`, so the effect takes that shape.
struct OLPressStyle: ButtonStyle {
    var scale: CGFloat = 0.94
    var hover: HoverEffect = .highlight
    @Environment(\.olStyle) private var style
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !style.reduceMotion ? scale : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .animation(style.animation(OLStyle.press), value: configuration.isPressed)
            .hoverEffect(hover, isEnabled: isEnabled)
    }
}

// MARK: - C9 Icon buttons

/// A round icon button (`.ib`): 44, or `lg` 56, `xl` 72.
struct OLIconButton: View {
    enum Kind: Equatable {
        /// `sunken` behind an `ink` icon.
        case plain
        /// No fill: top-bar icons.
        case bare
        /// `accent` behind `onAccent`, the Now card's play and Working's pause.
        case accent
        /// Already done: `successSoft` behind `successText`.
        case ok
        /// Delete: `dangerSoft` behind `danger`.
        case bad
        /// Working's Done: `success` behind `onSuccess`.
        case success
        /// On the canvas with a card shadow: Task detail's trash.
        case raised
    }

    enum Size: CGFloat {
        case regular = 44
        case large = 56
        case extraLarge = 72

        var icon: CGFloat {
            switch self {
            case .regular: 20
            case .large: 22
            case .extraLarge: 28
            }
        }
    }

    let symbol: String
    /// One of the mockups' own glyphs, drawn in place of `symbol`.
    var icon: OLIcon?
    let label: String
    var kind: Kind = .plain
    var size: Size = .regular
    /// The icon's point size, when not the size's own (22 in top bars).
    var iconSize: CGFloat?
    var tint: Color?
    let action: () -> Void
    /// How far Dynamic Type has grown the text beside it: top bars' links.
    @ScaledMetric(relativeTo: .body) private var iconScale: CGFloat = 1

    init(_ symbol: String, label: String, kind: Kind = .plain, size: Size = .regular, iconSize: CGFloat? = nil,
         tint: Color? = nil, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.kind = kind
        self.size = size
        self.iconSize = iconSize
        self.tint = tint
        self.action = action
    }

    /// A button drawing one of the mockups' own glyphs.
    init(icon: OLIcon, label: String, kind: Kind = .plain, size: Size = .regular, iconSize: CGFloat? = nil,
         tint: Color? = nil, action: @escaping () -> Void) {
        self.init("", label: label, kind: kind, size: size, iconSize: iconSize, tint: tint, action: action)
        self.icon = icon
    }

    var body: some View {
        Button(action: action) {
            glyph
                .foregroundStyle(tint ?? foreground)
                .frame(width: size.rawValue, height: size.rawValue)
                .background { background }
                .contentShape(.circle)
                .contentShape(.hoverEffect, .circle)
        }
        // A bare glyph takes the pointer's highlight; one on a disc lifts.
        .buttonStyle(OLPressStyle(hover: kind == .bare ? .highlight : .lift))
        .accessibilityLabel(label)
        // A glyph that keeps its size at every text size shows large on a
        // long press, with its label (Accessibility › Vision).
        .accessibilityShowsLargeContentViewer()
    }

    @ViewBuilder private var glyph: some View {
        if let icon {
            OLIconView(icon: icon, size: scaledIcon)
        } else {
            // A glyph that changes (star to filled star, play to pause)
            // morphs into the next rather than swapping.
            Image(systemName: symbol)
                .font(.system(size: scaledIcon, weight: size == .regular ? .medium : .semibold))
                .contentTransition(.symbolEffect(.replace))
        }
    }

    /// The icon's own size at the default text size, growing with the text
    /// as far as the button's fixed disc leaves it room; the Large Content
    /// Viewer shows it larger still (Typography › Supporting Dynamic Type:
    /// "Increase the size of meaningful interface icons").
    private var scaledIcon: CGFloat {
        let base = iconSize ?? size.icon
        return max(base, min(base * iconScale, size.rawValue * 0.7))
    }

    private var foreground: Color {
        switch kind {
        case .plain, .bare: OL.ink
        case .accent: OL.onAccent
        case .ok: OL.successText
        case .bad, .raised: OL.danger
        case .success: OL.onSuccess
        }
    }

    @ViewBuilder private var background: some View {
        switch kind {
        case .plain: Circle().fill(OL.sunken)
        case .bare: Color.clear
        case .accent:
            Circle().fill(OL.accent).olShadow(size == .regular ? .card : .fab)
        case .ok: Circle().fill(OL.successSoft)
        case .bad: Circle().fill(OL.dangerSoft)
        case .success: Circle().fill(OL.success)
        case .raised: Circle().fill(OL.surface).olShadow(.card).olDarkRing(Circle())
        }
    }
}

// MARK: - C10 Buttons

/// A capsule button (`.btn`): 48 high, 16/20 semibold.
struct OLButtonStyle: ButtonStyle {
    enum Kind: Equatable {
        /// `sunken` and `ink`.
        case neutral
        /// `accent` and `onAccent`.
        case primary
        /// `ink` and `canvas`: Triage's Later. Light in dark mode, as the
        /// design's ink surfaces are.
        case ink
        /// `dangerSoft` and `danger`: Hold to empty Trash.
        case danger
    }

    enum Size: Equatable {
        /// 48 high, 22 pt sides.
        case regular
        /// 56 high, 17 pt: Start working, Later.
        case large
        /// 36 high, 15 pt: the capture sheet's Add.
        case small

        var height: CGFloat {
            switch self {
            case .regular: 48
            case .large: 56
            case .small: 36
            }
        }

        var padding: CGFloat {
            switch self {
            case .regular: 22
            case .large: 26
            case .small: 18
            }
        }

        var font: Font {
            switch self {
            case .regular: OLFont.button
            case .large: OLFont.buttonLarge
            case .small: OLFont.buttonSmall
            }
        }
    }

    var kind: Kind = .neutral
    var size: Size = .regular
    /// Full width (`.block`).
    var block = false
    /// The FAB's glow, for Start working.
    var glows = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func makeBody(configuration: Configuration) -> some View {
        // A 44 pt target around the 36 pt capsule (Add, Set, Save), which
        // keeps its own height in the layout, as `OLChipButton` does.
        let slack = max(0, (44 - size.height) / 2)
        configuration.label
            .font(size.font)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: !block && !dynamicTypeSize.isAccessibilitySize,
                       vertical: dynamicTypeSize.isAccessibilitySize)
            .foregroundStyle(foreground)
            .padding(.horizontal, size.padding)
            .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 10 : 0)
            .frame(maxWidth: block ? .infinity : nil)
            .frame(minHeight: size.height)
            .background {
                if glows && isEnabled {
                    Capsule(style: .continuous).fill(background).olShadow(.fab)
                } else {
                    Capsule(style: .continuous).fill(background)
                }
            }
            // The pointer lifts the capsule it sees, its opaque fill and all.
            .contentShape(.hoverEffect, Capsule(style: .continuous))
            .padding(.vertical, slack)
            .contentShape(.rect)
            .padding(.vertical, -slack)
            .scaleEffect(configuration.isPressed && !style.reduceMotion ? 0.97 : 1)
            .animation(style.animation(OLStyle.press), value: configuration.isPressed)
            .hoverEffect(.lift, isEnabled: isEnabled)
    }

    // Disabled, any kind is a grey well with muted words, as the system's
    // buttons are, rather than its colours faded: a faded Add read as a
    // grey pill with white words that were hard to make out.
    private var foreground: Color {
        guard isEnabled else { return OL.muted }
        return switch kind {
        case .neutral: OL.ink
        case .primary: OL.onAccent
        case .ink: OL.canvas
        case .danger: OL.danger
        }
    }

    private var background: Color {
        guard isEnabled else { return OL.sunken }
        return switch kind {
        case .neutral: OL.sunken
        case .primary: OL.accent
        case .ink: OL.ink
        case .danger: OL.dangerSoft
        }
    }
}

extension ButtonStyle where Self == OLButtonStyle {
    static func ol(_ kind: OLButtonStyle.Kind = .neutral, size: OLButtonStyle.Size = .regular,
                   block: Bool = false, glows: Bool = false) -> OLButtonStyle {
        OLButtonStyle(kind: kind, size: size, block: block, glows: glows)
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
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            // The highlight behind it under a pointer, as a bar button has.
            .hoverEffect(.highlight, isEnabled: isEnabled)
    }
}

extension ButtonStyle where Self == OLTextLinkStyle {
    static func olLink(strong: Bool = false, small: Bool = false) -> OLTextLinkStyle {
        OLTextLinkStyle(strong: strong, small: small)
    }
}

// MARK: - Button hierarchy (design DNA)

extension View {
    /// The screen's one primary action (the DNA's filled primary): the
    /// system's `.borderedProminent` at `.large`, a capsule in the accent with
    /// white words, full width when `block`. One per screen; everything else
    /// is secondary (`.olOutline()`) or a text link (`.olLink()`).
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
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(OL.accent)
            // `OLScreen` gives its column ink, which would otherwise win over
            // `.borderedProminent`'s white: ink on the accent is under 4:1.
            .foregroundStyle(OL.onAccent)
            .fontWeight(.semibold)
    }
}

/// A secondary action (the DNA's outline): the accent's words in a capsule
/// drawn by a 1.5 pt accent ring, nothing filled, as large as the primary
/// beside it. Pressed, it fills faintly.
struct OLOutlineButtonStyle: ButtonStyle {
    var block = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(OLFont.buttonLarge)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? OL.accentText : OL.muted)
            .padding(.horizontal, 22)
            .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 10 : 0)
            .frame(maxWidth: block ? .infinity : nil)
            .frame(minHeight: 50)
            .background {
                Capsule(style: .continuous)
                    .fill(configuration.isPressed ? OL.accentSoft : .clear)
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(isEnabled ? OL.accentRing : OL.lineStrong, lineWidth: 1.5)
            }
            .contentShape(.capsule)
            .contentShape(.hoverEffect, .capsule)
            .scaleEffect(configuration.isPressed && !style.reduceMotion ? 0.97 : 1)
            .animation(style.animation(OLStyle.press), value: configuration.isPressed)
            .hoverEffect(.highlight, isEnabled: isEnabled)
    }
}

extension ButtonStyle where Self == OLOutlineButtonStyle {
    static func olOutline(block: Bool = false) -> OLOutlineButtonStyle { OLOutlineButtonStyle(block: block) }
}

/// A destructive action set apart by where it is, not by red (the DNA's
/// Contacts and Fitness): last on the screen, alone in its own card 32 pt
/// below everything else, its words in ink. VoiceOver hears it as
/// destructive. Keep `.ol(.danger)` for a hold-to-confirm that must look
/// dangerous, such as emptying Trash.
struct OLDestructiveAction: View {
    let title: String
    var symbol: String?
    var identifier: String?
    let action: () -> Void

    init(_ title: String, symbol: String? = nil, identifier: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        Button(role: .destructive, action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(OLFont.button)
            .foregroundStyle(OL.ink)
            .frame(maxWidth: .infinity, minHeight: OLMetrics.rowHeight)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle(scale: 0.98))
        .olCard()
        .padding(.top, 32)
        .accessibilityIdentifier(identifier ?? "", isEnabled: identifier != nil)
    }
}
