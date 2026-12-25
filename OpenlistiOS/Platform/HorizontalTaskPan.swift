import SwiftUI
import UIKit

/// Recognizes horizontal motion only. A vertical drag fails before beginning,
/// leaving the enclosing native scroll view and edge-back gesture in charge.
/// A two-finger swipe across an iPad's trackpad moves the row as a finger
/// does, as the system's swipe actions answer it (Pointing devices › Best
/// practices: "Be consistent when responding to mouse and trackpad
/// gestures").
struct HorizontalTaskPan: UIGestureRecognizerRepresentable {
    /// The pan's state, how far it has moved across and how fast, in points
    /// a second.
    let changed: (UIGestureRecognizer.State, _ translation: CGFloat, _ velocity: CGFloat) -> Void
    /// Off, the row doesn't swipe: a vertical scroll and taps go on as ever.
    var isEnabled = true
    /// A step's back gesture leaves left swipes to the row's Trash action.
    var rightOnly = false

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(rightOnly: rightOnly) }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        // Continuous scrolling only: a mouse wheel's steps aren't a swipe.
        recognizer.allowedScrollTypesMask = .continuous
        recognizer.delegate = context.coordinator
        recognizer.isEnabled = isEnabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        if recognizer.isEnabled != isEnabled { recognizer.isEnabled = isEnabled }
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        changed(recognizer.state, recognizer.translation(in: recognizer.view).x, recognizer.velocity(in: recognizer.view).x)
    }

    /// UIKit asks after the finger has already moved. Recover the original
    /// window position so entering a row from the screen edge never takes
    /// over a back gesture, regardless of the row's margins or current offset.
    static func startsAtBackEdge(locationX: CGFloat, translationX: CGFloat, velocityX: CGFloat) -> Bool {
        velocityX > 0 && locationX - translationX <= 24
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let rightOnly: Bool

        init(rightOnly: Bool = false) { self.rightOnly = rightOnly }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            if rightOnly && velocity.x <= 0 { return false }
            if let window = pan.view?.window,
               HorizontalTaskPan.startsAtBackEdge(locationX: pan.location(in: window).x - window.bounds.minX,
                                                   translationX: pan.translation(in: window).x, velocityX: velocity.x) {
                return false
            }
            return TaskSwipeMotion.isHorizontal(x: velocity.x, y: velocity.y)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // Our task pan waits for the native edge recognizer to fail,
            // giving navigation priority before a row can start moving.
            otherGestureRecognizer is UIScreenEdgePanGestureRecognizer
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // SwiftUI's gesture wrapper must not cancel an edge pop when
            // the moving navigation page crosses a task row. The origin
            // check above still prevents that touch from changing the task.
            otherGestureRecognizer is UIScreenEdgePanGestureRecognizer
        }
    }
}
