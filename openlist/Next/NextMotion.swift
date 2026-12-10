//
//  NextMotion.swift
//  openlist
//
//  Openlist 2030's motion, in one place for every milestone (PLAN.md,
//  "Motion and micro-interactions"): springs for state, panels and the
//  completion tick, the one press every custom tappable shares, hover wells,
//  and what Reduce Motion swaps them for.
//

import SwiftUI

/// The 2030 motion constants. Read through a `NextStyle`, whose `slides` is
/// off with Reduce Motion (the system's or the app's): movement and scale
/// then give way to cross-fades of 200 ms or less, without bounce.
enum NXMotion {
    /// State changes: a row's chip, a selection moving, lists re-sorting.
    static let snappy = Animation.snappy(duration: 0.3)
    /// Sheets and panels: the date panel, the schedule rail.
    static let smooth = Animation.smooth(duration: 0.35)
    /// Only the completion tick and the lifted +.
    static let bouncy = Animation.bouncy(duration: 0.4, extraBounce: 0.12)
    /// What every movement becomes with Reduce Motion.
    static let fade = Animation.easeInOut(duration: 0.18)
    /// Hover wells arrive and leave over 120 ms.
    static let hover = Animation.easeOut(duration: 0.12)
    /// A press: down to 0.96 over 100 ms, and back.
    static let press = Animation.easeOut(duration: 0.1)
    static let pressScale: CGFloat = 0.96
    /// A filled button under the pointer dims to .94, the design's
    /// brightness(.94), which multiplies each channel.
    static let filledHoverBrightness: Double = 0.94
    /// The toast rises this far as it fades in, and stays this long.
    static let toastRise: CGFloat = 12
    static let toastDwell: Double = 4
    /// The date panel grows from its chip from this scale.
    static let panelGrowth: CGFloat = 0.6

    static func state(_ style: NextStyle) -> Animation { style.slides ? snappy : fade }
    static func panel(_ style: NextStyle) -> Animation { style.slides ? smooth : fade }
    static func tick(_ style: NextStyle) -> Animation { style.slides ? bouncy : fade }
    /// `transition`, or a cross-fade with Reduce Motion.
    static func transition(_ transition: AnyTransition, _ style: NextStyle) -> AnyTransition {
        style.slides ? transition : .opacity
    }

    /// Numbers and words that change in place roll (`numericText`), or
    /// cross-fade with Reduce Motion.
    static func number(_ style: NextStyle) -> ContentTransition { style.slides ? .numericText() : .opacity }

    /// Rows coming into and leaving a list: they move and fade, never jump.
    static func row(_ style: NextStyle) -> AnyTransition {
        transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: -8)),
                               removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .leading))), style)
    }
}

extension NX {
    /// A hover well: the ink at 6%, white at 7% in dark mode.
    static let hoverWell = dynamicAlpha(light: (0x111214, 0.06), dark: (0xFFFFFF, 0.07),
                                        increasedLight: (0x111214, 0.12), increasedDark: (0xFFFFFF, 0.14))
}

/// The one press every button style shares: down to 0.96 over 100 ms and
/// back, or a dim with Reduce Motion. Only the press animates, so a label
/// the action changes changes at once.
struct NXPressEffect: ViewModifier {
    @Environment(\.nextStyle) private var style
    let pressed: Bool

    func body(content: Content) -> some View {
        let slides = style.slides
        content.animation(NXMotion.press) {
            $0.scaleEffect(pressed && slides ? NXMotion.pressScale : 1)
                .opacity(pressed && !slides ? 0.8 : 1)
        }
    }
}

extension View {
    /// The shared press (`NXPressEffect`).
    func nxPress(_ pressed: Bool) -> some View { modifier(NXPressEffect(pressed: pressed)) }
}

/// The one press of the 2030 design: every custom tappable scales to 0.96
/// over 100 ms and back. `hover` adds the Mac's hover: a well (120 ms) under
/// a quiet button, or a filled button dimming to .94. Reduce Motion keeps
/// the hover and drops the scale.
struct NXPressable: ButtonStyle {
    enum Hover: Equatable {
        case none
        /// A well of `radius` under the label.
        case well(CGFloat)
        /// A filled button dims.
        case dim
    }

    var hover: Hover = .none

    init(_ hover: Hover = .none) { self.hover = hover }

    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration, hover: hover)
    }

    private struct PressBody: View {
        @Environment(\.isEnabled) private var isEnabled
        let configuration: Configuration
        let hover: Hover
        @State private var hovering = false

        var body: some View {
            let pressed = configuration.isPressed
            let lit = hovering && isEnabled
            configuration.label
                .background {
                    if case let .well(radius) = hover {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(lit || pressed ? NX.hoverWell : .clear)
                            .animation(NXMotion.hover, value: lit || pressed)
                    }
                }
                // The design's brightness(.94): every channel times .94.
                .animation(NXMotion.hover) { $0.colorMultiply(Color(white: hover == .dim && lit ? NXMotion.filledHoverBrightness : 1)) }
                .nxPress(pressed)
                .onHover { hovering = $0 }
        }
    }
}
