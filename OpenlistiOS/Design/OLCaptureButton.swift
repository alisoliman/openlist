import SwiftUI
import UIKit

struct OLCaptureButton: UIViewRepresentable {
    let label: String
    @Binding var isPressed: Bool
    var sayTasks: (() -> Void)?
    /// The + held and dragged (`PhoneMagicPlus`): lifted, moved to a point
    /// in the window, dropped there, or let go without a drop.
    var drag: OLPlusDragHandlers?
    /// What dragging the + does, for VoiceOver: "Add to Inbox", "New heading".
    var actions: [OLPlusAction] = []
    let typeTask: () -> Void

    func makeUIView(context: Context) -> CaptureControl { CaptureControl() }

    /// What the + does, for VoiceOver: holding it to say a task and
    /// dragging it to place one only where it does them (the iPad's + only
    /// listens).
    static func hint(says: Bool, drags: Bool) -> String {
        switch (says, drags) {
        case (false, _): "Opens a new task with the keyboard."
        case (true, false): "Tap to type a new task. Touch and hold, then let go, to say one."
        case (true, true):
            "Tap to type a new task. Touch and hold, then let go, to say one; hold and drag to add it where you let go."
        }
    }

    func updateUIView(_ control: CaptureControl, context: Context) {
        control.accessibilityLabel = label
        control.accessibilityIdentifier = "dock.capture"
        control.accessibilityHint = Self.hint(says: sayTasks != nil, drags: drag != nil)
        control.pressing = { isPressed = $0 }
        control.drag = drag
        control.perform = { action in
            switch action {
            case .typed: typeTask()
            case .voice: sayTasks?()
            }
        }
        if control.hold.isEnabled != (sayTasks != nil) { control.hold.isEnabled = sayTasks != nil }
        control.accessibilityCustomActions = (sayTasks == nil ? [] : [
            UIAccessibilityCustomAction(name: "Say tasks", target: control, selector: #selector(CaptureControl.accessibilitySayTasks))
        ]) + actions.map { action in
            UIAccessibilityCustomAction(name: action.name) { _ in
                action.perform()
                return true
            }
        }
    }

    final class CaptureControl: UIControl {
        var pressing: (Bool) -> Void = { _ in }
        var perform: (CapturePress.Action) -> Void = { _ in }
        var drag: OLPlusDragHandlers?
        private(set) var press = CapturePress()
        private(set) lazy var hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        /// Where and when, by the touch's own clock, the press went down, and
        /// whether the finger stayed within the hold's allowance since.
        private var touchStart: (time: TimeInterval, point: CGPoint)?
        private var stayedPut = false
        private var heldLongEnough = false

        init() {
            super.init(frame: .zero)
            isAccessibilityElement = true
            accessibilityTraits = .button
            isExclusiveTouch = true
            hold.minimumPressDuration = 0.45
            hold.allowableMovement = 16
            hold.cancelsTouchesInView = false
            addGestureRecognizer(hold)
            addTarget(self, action: #selector(began), for: .touchDown)
            addTarget(self, action: #selector(endedInside), for: .touchUpInside)
            addTarget(self, action: #selector(cancelled), for: [.touchUpOutside, .touchCancel, .touchDragExit])
        }

        required init?(coder: NSCoder) { nil }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let touch = touches.first {
                touchStart = (touch.timestamp, touch.location(in: self))
                stayedPut = true
                heldLongEnough = false
            }
            super.touchesBegan(touches, with: event)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let touch = touches.first, let touchStart {
                let point = touch.location(in: self)
                if hypot(point.x - touchStart.point.x, point.y - touchStart.point.y) > hold.allowableMovement { stayedPut = false }
            }
            super.touchesMoved(touches, with: event)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            // Before super, which sends Touch Up Inside.
            if let touch = touches.first, let touchStart {
                heldLongEnough = stayedPut && touch.timestamp - touchStart.time >= hold.minimumPressDuration
            }
            super.touchesEnded(touches, with: event)
        }

        @objc private func began() {
            press.begin()
            pressing(true)
        }

        @objc private func endedInside() {
            let action = press.end(inside: true, heldLongEnough: heldLongEnough)
            heldLongEnough = false
            pressing(false)
            if let action { perform(action) }
        }

        @objc private func cancelled() {
            // A lifted + is the hold's: dragged off the control, it goes on.
            guard !press.isLifted else { return }
            press.cancel()
            pressing(false)
        }

        @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
            let point = recognizer.location(in: window)
            switch recognizer.state {
            case .began:
                if press.recognizeHold(at: point) { drag?.lifted() }
            case .changed:
                if press.move(to: point) { drag?.moved(point) }
            case .ended:
                let dragged = press.isDragging
                let action = press.endHold()
                pressing(false)
                if dragged { drag?.dropped(point) } else {
                    drag?.settled()
                    if let action { perform(action) }
                }
            case .cancelled, .failed:
                let lifted = press.isLifted
                press.reset()
                pressing(false)
                if lifted { drag?.settled() }
            default: break
            }
        }

        override func accessibilityActivate() -> Bool {
            press.reset()
            pressing(false)
            perform(.typed)
            return true
        }

        @objc func accessibilitySayTasks() -> Bool {
            press.reset()
            pressing(false)
            perform(.voice)
            return true
        }
    }
}

/// One of the +'s VoiceOver actions, for what only dragging it does.
struct OLPlusAction {
    let name: String
    let perform: () -> Void
}

/// What the + tells as it's held and dragged (`PhoneMagicPlus`): points in
/// the window's coordinates.
struct OLPlusDragHandlers {
    /// Held long enough: it lifts.
    var lifted: () -> Void
    /// Moved while lifted, to a point.
    var moved: (CGPoint) -> Void
    /// Let go after a drag, at a point.
    var dropped: (CGPoint) -> Void
    /// Let go without a drag, or the hold was cancelled: it settles home.
    var settled: () -> Void
}
