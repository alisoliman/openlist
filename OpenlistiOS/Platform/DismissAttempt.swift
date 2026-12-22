//
//  DismissAttempt.swift
//  OpenlistiOS
//

import SwiftUI
import UIKit

extension View {
    /// Runs `action` when a swipe down tries to close the sheet this view is
    /// in while `interactiveDismissDisabled` holds it there, so a sheet with
    /// unsaved work asks rather than springing back without a word (Sheets ›
    /// iOS, iPadOS: "If people have unsaved changes in the sheet when they
    /// begin swiping to dismiss it, use an action sheet to let them confirm
    /// their action").
    func onDismissAttempt(_ action: @escaping () -> Void) -> some View {
        background(DismissAttempt(action: action).frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

/// SwiftUI has no word for the attempt; UIKit tells the sheet's presentation
/// controller's delegate. This sits in for that delegate while the sheet is
/// on screen and hands everything else on to SwiftUI's own, which keeps the
/// sheet's binding.
private struct DismissAttempt: UIViewControllerRepresentable {
    let action: () -> Void

    func makeUIViewController(context: Context) -> Listener { Listener() }

    func updateUIViewController(_ listener: Listener, context: Context) {
        listener.relay.attempted = action
        listener.install()
    }

    final class Listener: UIViewController {
        let relay = Relay()

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            relay.uninstall()
        }

        /// The sheet's presentation controller, once this is in its
        /// hierarchy: the topmost parent's, which is the one presented.
        func install() {
            var top: UIViewController = self
            while let parent = top.parent { top = parent }
            guard top.presentingViewController != nil, let controller = top.presentationController else { return }
            relay.install(on: controller)
        }
    }

    final class Relay: NSObject, UIAdaptivePresentationControllerDelegate {
        var attempted: () -> Void = {}
        private weak var controller: UIPresentationController?
        /// SwiftUI's delegate, which hears everything but the attempt from
        /// here, and the attempt too. UIKit asks after it on the main thread
        /// only, from the overrides below, which NSObject declares nonisolated.
        nonisolated(unsafe) private weak var original: (any UIAdaptivePresentationControllerDelegate)?

        func install(on controller: UIPresentationController) {
            guard controller.delegate !== self else { return }
            original = controller.delegate
            self.controller = controller
            controller.delegate = self
        }

        func uninstall() {
            guard let controller, controller.delegate === self else { return }
            controller.delegate = original
        }

        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            original?.presentationControllerDidAttemptToDismiss?(presentationController)
            attempted()
        }

        nonisolated override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || original?.responds(to: selector) == true
        }

        nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
            original?.responds(to: selector) == true ? original : nil
        }
    }
}
