//
//  SwipeBack.swift
//  OpenlistiOS
//

import UIKit

/// Screens draw the design's own top bar and hide the navigation bar, which
/// turns off UIKit's edge swipe back. This keeps it on for every pushed
/// screen, as a native back button would have it.
///
/// The gesture delegate belongs to the stack. NavigationTests checks when
/// it allows a swipe and when the page must stay in place.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // Not mid-push or mid-pop: a swipe that starts during a transition
        // leaves the stack frozen. Nor while a mode over the page is up,
        // which a swipe would take away with the page under it.
        gestureRecognizer !== interactivePopGestureRecognizer
            || (viewControllers.count > 1 && transitionCoordinator == nil && SwipeBack.suspensions.isEmpty)
    }

    // A step's system swipe actions can take even a rightward drag at the
    // edge. Give the stack first refusal there, just like our task rows do.
    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                  shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer === interactivePopGestureRecognizer
            && otherGestureRecognizer is UIPanGestureRecognizer
            && !(otherGestureRecognizer is UIScreenEdgePanGestureRecognizer)
    }
}

/// Modes drawn over a pushed page (Select's), during which swiping back is
/// off: their own Done ends them, and only then does the page go back.
@MainActor
enum SwipeBack {
    private(set) static var suspensions: Set<UUID> = []

    static func suspend(_ suspended: Bool, for token: UUID) {
        if suspended { suspensions.insert(token) } else { suspensions.remove(token) }
    }
}
