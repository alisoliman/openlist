//
//  OLStyle.swift
//  OpenlistiOS
//

import SwiftUI

/// The per-device settings every component reads while it draws, set once at
/// the root from `AppSettings` and the system's accessibility settings.
struct OLStyle: Equatable {
    /// The in-app Reduce motion toggle or the system's: either drops slides,
    /// springs and scale, keeping state changes as fades.
    var reduceMotion = false
    /// The Haptics toggle.
    var haptics = true
    /// The undo window: how long a ticked task dwells before it's written, 2–8 s.
    var dwell: Double = 5

    /// `animation`, or none under Reduce motion: movement and scale stop.
    func animation(_ animation: Animation) -> Animation? { reduceMotion ? nil : animation }

    /// `animation`, or a short cross-fade (`crossFade`) under Reduce motion,
    /// for changes that should still be seen to happen.
    func fading(_ animation: Animation) -> Animation { reduceMotion ? Self.crossFade : animation }

    // MARK: The 2030 motion (docs/design/openlist-2030/PLAN.md, "Motion")
    //
    // Springs, not curves: `snappy` for state changes, `smooth` for sheets
    // and panels, `bouncy` only for the completion tick and the lifted +;
    // linear only for timers and progress that drains. Reduce Motion swaps
    // movement and scale for `crossFade` and drops the bounce.

    /// A press: 0.96 over 100 ms, and back.
    static let press = Animation.easeOut(duration: 0.1)
    /// A state change: a row moving, a fold opening, a count rolling.
    static let snappy = Animation.snappy(duration: 0.3)
    /// A sheet or panel coming or going.
    static let smooth = Animation.smooth(duration: 0.35)
    /// The completion tick and the lifted +.
    static let bouncy = Animation.bouncy(duration: 0.4)
    /// Under Reduce Motion: a cross-fade under 200 ms.
    static let crossFade = Animation.easeOut(duration: 0.18)
    /// What a custom tappable shrinks to while pressed.
    static let pressScale: CGFloat = 0.96

    static let progress = snappy
    static let checkbox = press
    static let fold = snappy
}

/// The 2030 plan's haptics, by what happened (PLAN.md, "Haptics"): light
/// impact on completing; selection on a chip, tile, segment or swipe
/// threshold; success on filing; rigid on picking up the +, soft on
/// dropping it; warning on Trash. Played through `sensoryFeedback`, and only
/// while the Haptics setting is on.
enum OLHaptic {
    case completed, selection, filed, pickedUp, dropped, warning

    var feedback: SensoryFeedback {
        switch self {
        case .completed: .impact(weight: .light)
        case .selection: .selection
        case .filed: .success
        case .pickedUp: .impact(flexibility: .rigid)
        case .dropped: .impact(flexibility: .soft)
        case .warning: .warning
        }
    }
}

extension EnvironmentValues {
    @Entry var olStyle = OLStyle()
}

extension View {
    /// Plays `feedback` when `trigger` changes, if the Haptics setting is on.
    func olFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T) -> some View {
        modifier(OLFeedback(feedback: feedback, trigger: trigger, condition: nil))
    }

    /// Plays `feedback` when `trigger` changes and `condition` holds for the
    /// old and new values, if the Haptics setting is on.
    func olFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T,
                                  condition: @escaping (T, T) -> Bool) -> some View {
        modifier(OLFeedback(feedback: feedback, trigger: trigger, condition: condition))
    }

    /// One of the plan's haptics (`OLHaptic`) when `trigger` changes.
    func olHaptic<T: Equatable>(_ haptic: OLHaptic, trigger: T) -> some View {
        olFeedback(haptic.feedback, trigger: trigger)
    }

    /// One of the plan's haptics when `trigger` changes and `condition` holds.
    func olHaptic<T: Equatable>(_ haptic: OLHaptic, trigger: T, condition: @escaping (T, T) -> Bool) -> some View {
        olFeedback(haptic.feedback, trigger: trigger, condition: condition)
    }

    /// `animation` tied to `value`, dropped under Reduce motion.
    func olAnimation<V: Equatable>(_ animation: Animation, value: V) -> some View {
        modifier(OLAnimation(animation: animation, value: value))
    }
}

private struct OLFeedback<T: Equatable>: ViewModifier {
    let feedback: SensoryFeedback
    let trigger: T
    let condition: ((T, T) -> Bool)?
    @Environment(\.olStyle) private var style

    func body(content: Content) -> some View {
        content.sensoryFeedback(feedback, trigger: trigger) { old, new in
            style.haptics && (condition?(old, new) ?? true)
        }
    }
}

private struct OLAnimation<V: Equatable>: ViewModifier {
    let animation: Animation
    let value: V
    @Environment(\.olStyle) private var style

    func body(content: Content) -> some View {
        content.animation(style.animation(animation), value: value)
    }
}
