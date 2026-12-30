//
//  NextMotion.swift
//  openlist
//
//  Motion, in one place (docs/DESIGN.md, "Motion"): springs for state, panels and the
//  completion tick, the one press every custom tappable shares, hover wells,
//  and what Reduce Motion swaps them for.
//

import SwiftUI

/// The motion constants. Read through a `NextStyle`, whose `slides` is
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
    /// Dropping an overlay takes less time than opening it.
    static let dismiss = Animation.easeOut(duration: 0.16)
    /// Hover wells arrive and leave over 120 ms.
    static let hover = Animation.easeOut(duration: 0.12)
    /// A press: down to 0.96 over 100 ms, and back.
    static let press = Animation.easeOut(duration: 0.1)
    static let pressScale: CGFloat = 0.96
    /// A light fill or well under the pointer dims to .94, the design's
    /// brightness(.94), which multiplies each channel.
    static let filledHoverBrightness: Double = 0.94
    /// The toast rises this far as it fades in, and stays this long.
    static let toastRise: CGFloat = 12
    static let toastDwell: Double = 4

    static func state(_ style: NextStyle) -> Animation { style.slides ? snappy : fade }
    static func panel(_ style: NextStyle) -> Animation { style.slides ? smooth : fade }
    static func tick(_ style: NextStyle) -> Animation { style.slides ? bouncy : fade }

    /// Keep a group readable as it arrives, even for long transcripts.
    /// The last item starts within 180 ms, or immediately with Reduce Motion.
    static func stagger(_ style: NextStyle, index: Int, _ animation: Animation = smooth) -> Animation {
        style.slides ? animation.staggered(at: index) : fade
    }

    /// Calendar rows and filing cards actually leave their collections.
    /// Use the same deadlines as an animated delay, without scheduling
    /// separate work for every item or adding up time spent rendering.
    @MainActor static func animateBatch<Item>(_ items: [Item], style: NextStyle,
                                             update: (ArraySlice<Item>) -> Void) async {
        let start = ContinuousClock.now
        for group in InteractionStagger.groups(count: items.count, animated: style.slides) {
            if group.lowerBound > 0 {
                let deadline = start + .seconds(InteractionStagger.delay(at: group.lowerBound))
                do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            }
            guard !Task.isCancelled else { return }
            withAnimation(state(style)) { update(items[group]) }
        }
    }

    /// `transition`, or a cross-fade with Reduce Motion.
    static func transition(_ transition: AnyTransition, _ style: NextStyle) -> AnyTransition {
        style.slides ? transition : .opacity
    }

    /// Keep a large panel legible while it grows from its control.
    static func datePanel(at anchor: UnitPoint, _ style: NextStyle) -> AnyTransition {
        guard style.slides else { return .opacity }
        return .asymmetric(insertion: .scale(scale: 0.95, anchor: anchor).combined(with: .opacity),
                           removal: .scale(scale: 0.98, anchor: anchor).combined(with: .opacity))
    }

    /// What moves aside as something comes or goes. With Reduce Motion
    /// only the arriving or departing view fades.
    static func layout(_ style: NextStyle, _ animation: Animation = snappy) -> Animation? {
        style.slides ? animation : nil
    }

    static func appearing(_ transition: AnyTransition, _ style: NextStyle) -> AnyTransition {
        style.slides ? transition : .opacity.animation(fade)
    }

    /// Numbers and words that change in place roll (`numericText`), or
    /// cross-fade with Reduce Motion.
    static func number(_ style: NextStyle) -> ContentTransition { style.slides ? .numericText() : .opacity }

    /// Rows coming into and leaving a list: they move and fade, never jump.
    static func row(_ style: NextStyle) -> AnyTransition {
        appearing(.asymmetric(insertion: .opacity.combined(with: .offset(y: -8)),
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

/// The one press of the design: every custom tappable scales to 0.96
/// over 100 ms and back. `hover` adds the Mac's hover: a well (120 ms) under
/// a quiet button, a light fill dimming to .94, or an ink fill lifting a step
/// toward the ground, as `NX.primaryButtonHover`. Reduce Motion keeps the
/// hover and drops the scale.
struct NXPressable: ButtonStyle {
    enum Hover: Equatable {
        case none
        /// A well of `radius` under the label.
        case well(CGFloat)
        /// A light fill or well dims to .94, its ink words all but unchanged.
        case dim
        /// An ink fill lifts a step toward the ground (`NX.primaryButtonHover`),
        /// its words on it unchanged.
        case lift
    }

    var hover: Hover = .none

    init(_ hover: Hover = .none) { self.hover = hover }

    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration, hover: hover)
    }

    private struct PressBody: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorScheme) private var scheme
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
                .animation(NXMotion.hover) { $0.modifier(NXHoverTone(hover: hover, lit: lit, dark: scheme == .dark)) }
                .nxPress(pressed)
                .onHover { hovering = $0 }
        }
    }
}

/// A filled button's hover. The ink is near black in light mode and near
/// white in dark, so a light fill or well dims (light mode: every channel
/// times .94, the design's brightness(.94); dark: a lift, as its well's
/// white grows) and an ink fill moves toward the ground: lighter in light
/// mode, darker in dark, about as far as `NX.primaryButtonHover`. Each keeps
/// the words on it as they were: white stays white under a lift, and ink
/// under a .94 multiply moves a shade.
private struct NXHoverTone: ViewModifier {
    let hover: NXPressable.Hover
    let lit: Bool
    let dark: Bool

    func body(content: Content) -> some View {
        let fill = lit && (hover == .dim || hover == .lift)
        // Light mode's ink lifts, dark mode's light fills dim: a multiply.
        let multiplies = (hover == .dim && !dark) || (hover == .lift && dark)
        content
            .colorMultiply(Color(white: fill && multiplies ? (hover == .lift ? 0.89 : NXMotion.filledHoverBrightness) : 1))
            .brightness(fill && !multiplies ? (hover == .lift ? 0.1 : 0.04) : 0)
    }
}
