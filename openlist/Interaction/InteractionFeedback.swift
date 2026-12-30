import SwiftUI

/// The first few items lead the eye in reading order. Even in a very
/// long list, the remaining items start together within 180 ms.
enum InteractionStagger {
    private static let last = 4

    static func delay(at index: Int) -> TimeInterval {
        Double(min(last, max(0, index))) * 0.045
    }

    /// Mutate a whole group at once when several items share a start time.
    static func groups(count: Int, animated: Bool) -> [Range<Int>] {
        guard count > 0 else { return [] }
        let together = animated ? min(last, count - 1) : 0
        return (0..<together).map { $0..<($0 + 1) } + [together..<count]
    }
}

extension Animation {
    func staggered(at index: Int) -> Animation {
        delay(InteractionStagger.delay(at: index))
    }
}

/// Shared controls use the same motion preference as the surrounding page,
/// including Openlist's own Reduce Motion switch.
extension EnvironmentValues {
    var reducesInteractionMotion: Bool {
        #if os(macOS)
        accessibilityReduceMotion || !nextStyle.slides
        #else
        accessibilityReduceMotion || olStyle.reduceMotion
        #endif
    }

    var interactionAnimation: Animation {
        #if os(macOS)
        reducesInteractionMotion ? NXMotion.fade : NXMotion.snappy
        #else
        reducesInteractionMotion ? OLStyle.crossFade : OLStyle.snappy
        #endif
    }
}

/// The glyph keeps the same footprint open and closed. Under Reduce
/// Motion two stationary glyphs cross-fade, including inside animated rows.
struct DisclosureChevron: View {
    let expanded: Bool
    var pointsDownWhenClosed = false
    @Environment(\.layoutDirection) private var direction
    @Environment(\.reducesInteractionMotion) private var reduced
    @Environment(\.interactionAnimation) private var animation

    var body: some View {
        let turn = pointsDownWhenClosed ? 180.0 : direction == .rightToLeft ? -90.0 : 90.0
        ZStack {
            Image(systemName: pointsDownWhenClosed ? "chevron.down" : "chevron.forward")
                .rotationEffect(.degrees(expanded ? turn : 0))
                .id(reduced && expanded)
                .transition(.opacity)
        }
        .animation(animation, value: expanded)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Apply to the selected option's background or outline only. Matching
    /// geometry under a fade would still move the selection between options.
    func selectionIndicator(_ id: String, in namespace: Namespace.ID) -> some View {
        modifier(SelectionIndicator(id: id, namespace: namespace))
    }

    /// Keep a count's animation local to its digits, even when its parent
    /// replaces a row or changes selection in the same update.
    func rollingCount(_ value: Int) -> some View {
        monospacedDigit().modifier(RollingValue(value: value, transition: .numericText(value: Double(value))))
    }

    /// Dates and labels can contain several numbers and change words too.
    func rollingValue(_ value: String) -> some View {
        modifier(RollingValue(value: value, transition: .numericText()))
    }
}

private struct SelectionIndicator: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    @Environment(\.reducesInteractionMotion) private var reduced

    func body(content: Content) -> some View {
        if reduced {
            content.transition(.opacity)
        } else {
            content.matchedGeometryEffect(id: id, in: namespace)
        }
    }
}

private struct RollingValue<Value: Equatable>: ViewModifier {
    let value: Value
    let transition: ContentTransition
    @Environment(\.reducesInteractionMotion) private var reduced
    @Environment(\.interactionAnimation) private var animation

    func body(content: Content) -> some View {
        content
            .contentTransition(reduced ? .opacity : transition)
            .animation(animation, value: value)
    }
}

/// The button and the expiry task share one deadline, even if a different
/// screen starts displaying the same message partway through its lifetime.
struct TrayCountdown: Equatable {
    let deadline: ContinuousClock.Instant
    let duration: Duration

    init(seconds: Double, startingAt start: ContinuousClock.Instant = .now) {
        duration = .seconds(seconds)
        deadline = start + duration
    }

    func remaining(at time: ContinuousClock.Instant) -> Double {
        guard duration > .zero else { return 0 }
        return min(1, max(0, (deadline - time) / duration))
    }
}

/// A fine line inside Undo's existing circle. A held or untimed message
/// has no countdown, and Reduce Motion keeps the button still.
struct TrayUndoRing: View {
    let countdown: TrayCountdown?
    @Environment(\.reducesInteractionMotion) private var reduced

    var body: some View {
        if let countdown, !reduced {
            TimelineView(.animation(minimumInterval: 1.0 / 24)) { _ in
                Circle()
                    .trim(from: 0, to: countdown.remaining(at: .now))
                    .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(1)
                    .opacity(0.65)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Arrange two groups at opposite edges, or stack them when space is
/// tight. Each picker and the animated selection stay mounted exactly once,
/// including while an iPad detail column is changing width.
nonisolated struct AdaptiveControlLine: Layout {
    let spacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(width: proposal.width, subviews: subviews)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? frames.last?.maxX ?? 0
        return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(width: CGFloat?, subviews: Subviews) -> [CGRect] {
        guard subviews.count == 2 else { return [] }
        let left = subviews[0].sizeThatFits(.unspecified)
        let right = subviews[1].sizeThatFits(.unspecified)
        let required = left.width + spacing + right.width
        let available = width.flatMap { $0.isFinite ? $0 : nil } ?? required
        if required <= available {
            let mid = max(left.height, right.height) / 2
            return [
                CGRect(origin: CGPoint(x: 0, y: mid - left.height / 2), size: left),
                CGRect(origin: CGPoint(x: available - right.width, y: mid - right.height / 2), size: right),
            ]
        }
        let proposal = ProposedViewSize(width: available, height: nil)
        let first = subviews[0].sizeThatFits(proposal)
        let second = subviews[1].sizeThatFits(proposal)
        return [
            CGRect(origin: .zero, size: first),
            CGRect(origin: CGPoint(x: 0, y: first.height + lineSpacing), size: second),
        ]
    }
}
