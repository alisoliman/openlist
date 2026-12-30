import SwiftUI
import UIKit

/// Lock the direction at the start. Only an intentional pull on an undated
/// card, starting with the page at its top, can become a Trash gesture.
struct FilingCardDrag {
    enum Direction { case across, down }
    enum Decision { case file, snooze, trash }

    let direction: Direction
    let translation: CGPoint
    private static let threshold: CGFloat = 110

    static func direction(velocity: CGPoint, canPullDown: Bool) -> Direction? {
        if TaskSwipeMotion.isHorizontal(x: velocity.x, y: velocity.y) { return .across }
        if canPullDown && velocity.y > abs(velocity.x) * 1.5 { return .down }
        return nil
    }

    var offset: CGSize {
        switch direction {
        case .across: CGSize(width: translation.x, height: 0)
        case .down: CGSize(width: 0, height: min(max(0, translation.y), 180))
        }
    }

    /// Check distance and direction again on release. No momentum or
    /// projected end point can commit a short pull or a sideways swipe.
    var decision: Decision? {
        switch direction {
        case .across:
            guard abs(translation.x) > Self.threshold,
                  TaskSwipeMotion.isHorizontal(x: translation.x, y: translation.y) else { return nil }
            return translation.x > 0 ? .file : .snooze
        case .down:
            guard translation.y > Self.threshold, translation.y > abs(translation.x) * 1.5 else { return nil }
            return .trash
        }
    }

    var horizontalProgress: CGFloat { min(1, abs(offset.width) / Self.threshold) }

    /// The cue, the haptic and the release must agree, including when a
    /// destination is missing or the last event has changed direction.
    func armed(canFile: Bool) -> Decision? {
        let choice = decision
        return choice == .file && !canFile ? nil : choice
    }

    func released(after preview: FilingCardDrag?, canFile: Bool) -> Decision? {
        guard let choice = armed(canFile: canFile), choice == preview?.decision else { return nil }
        return choice
    }
}

/// A vertical pan up, or down from further into a long card, belongs to
/// the page's scroll view. Measure in the window as the card itself moves.
struct FilingCardPan: UIGestureRecognizerRepresentable {
    let canPullDown: Bool
    let changed: (FilingCardDrag?, UIGestureRecognizer.State) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        context.coordinator.canPullDown = canPullDown
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.canPullDown = canPullDown
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let drag = context.coordinator.direction.map {
            FilingCardDrag(direction: $0, translation: pan.translation(in: pan.view?.window))
        }
        changed(drag, pan.state)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var canPullDown = false
        var direction: FilingCardDrag.Direction?

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let window = pan.view?.window else { return false }
            let velocity = pan.velocity(in: window)
            guard !HorizontalTaskPan.startsAtBackEdge(locationX: pan.location(in: window).x - window.bounds.minX,
                                                      translationX: pan.translation(in: window).x,
                                                      velocityX: velocity.x) else { return false }
            direction = FilingCardDrag.direction(velocity: velocity, canPullDown: canPullDown)
            return direction != nil
        }
    }
}
